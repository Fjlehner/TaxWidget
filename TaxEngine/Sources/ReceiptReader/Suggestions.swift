import Foundation
import TaxEngine

/// What a language model says a receipt shows. Nothing in it is trusted until it is checked against the receipt.
public struct SuggestedReading: Sendable {
    public var items: [(name: String, price: String)]
    public var tax: String, total: String
    public init(items: [(name: String, price: String)], tax: String, total: String) { (self.items, self.tax, self.total) = (items, tax, total) }
}

/// Suggestions are only used when the receipt's own numbers allow them. Tax rates never come from a model.
extension ReceiptReader {
    /// Items whose type was only guessed from their names.
    func unsettledItems(_ draft: ReceiptDraft) -> [Int] {
        guard !draft.typesAreSettled else { return [] }
        return draft.items.indices.filter {
            draft.items[$0].cents > 0 && !draft.items[$0].category.isFuel && !(draft.items[$0].category == .ammunition && draft.feeCents[FeeCheck.exciseID] != nil)
        }
    }

    /// The new types can also show which part of a city the receipt is from.
    func applying(types: [Int: ItemCategory], to draft: ReceiptDraft) -> ReceiptDraft {
        let main = applyingTypes(types, to: draft)
        guard taxGap(main)?.fits == false else { return main }
        return otherParts(of: draft.placeID).lazy.map { var other = draft; other.placeID = $0; return applyingTypes(types, to: other) }
            .first { taxGap($0)?.fits == true } ?? main
    }

    private func applyingTypes(_ types: [Int: ItemCategory], to draft: ReceiptDraft) -> ReceiptDraft {
        let original = draft, open = Set(unsettledItems(draft))
        // The model has no kind for software, so its "other" says nothing against it.
        let types = types.filter { i, type in !(type == .general && draft.items.indices.contains(i) && [.downloadedSoftware, .alcohol].contains(draft.items[i].category)) }
        // Boulder's and Aspen's own taxes cover parts and liquid without nicotine. The state's doesn't.
        let sorted = draft.highestTaxPercent >= 50 ? types : types.filter { i, type in
            ![.vape, .nicotine].contains(type) || !(draft.items.indices.contains(i) && Self.lacksNicotineTax(draft.items[i].name))
        }
        // Nearly everywhere, nicotine products and cigars have the same sales tax as other goods, so the printed tax can't argue against them.
        var draft = draft
        for (i, type) in sorted where open.contains(i) && [.vape, .nicotine, .tobacco].contains(type) && draft.items[i].category == .general { draft.items[i].category = type }
        if let now = taxGap(draft), let before = taxGap(original), now.cents > before.cents { draft = original }
        else if draft.items != original.items { draft.doubts.append(.typesFromAI) }
        var new = draft
        for (i, type) in sorted where open.contains(i) { new.items[i].category = type }
        // A receipt is nearly always from a grocery store or a restaurant, not both, so the larger group decides.
        let food = open.filter { [.groceries, .preparedFood].contains(new.items[$0].category) }
        let prepared = food.filter { new.items[$0].category == .preparedFood }.count
        for i in food { new.items[i].category = prepared * 2 >= food.count ? .preparedFood : .groceries }

        // The state's ammunition tax was charged on whatever is ammunition, so the amounts have to agree.
        let ammunition = new.items.filter { $0.category == .ammunition }.reduce(0) { $0 + $1.cents }
        if ammunition > 0, new.items.map(\.category) != draft.items.map(\.category) {
            func fits(_ cents: Int) -> Bool {
                guard let date = draft.date, let excise = engine.exciseTax(on: date) else { return false }
                return cents >= 50 && abs(excise.cents(on: ammunition) - cents) <= 1
            }
            if let paid = draft.feeCents[FeeCheck.exciseID] {
                if !fits(paid) { return draft }
            } else if let total = draft.totalCents, let tax = draft.taxCents, tax > 0, !draft.doubts.contains(.taxFromTotal),
                      case let gap = total - draft.items.reduce(0, { $0 + $1.cents }) - tax - draft.tipCents - draft.feeCents.values.reduce(0, +), fits(gap) {
                new.feeCents[FeeCheck.exciseID] = gap
                new.doubts.append(.ammunitionTax)
            } else {
                for i in new.items.indices where new.items[i].category == .ammunition { new.items[i].category = draft.items[i].category }
            }
        }
        // The printed tax has to fit the official rates for these types.
        if let gap = taxGap(new), !gap.fits {
            guard !sorted.isEmpty else { return draft }
            if let corrected = correctedByTax(new, open: open.sorted()) { new = corrected }
            // Some stores charge a slightly wrong tax. Then the types only need to come close, and closer than before.
            else if let old = taxGap(draft), old.fits || gap.cents >= old.cents || gap.cents * 20 > draft.taxCents ?? 0 { return draft }
        }
        guard new.items.map(\.category) != draft.items.map(\.category) else { return draft }
        if !new.doubts.contains(.typesFromAI) { new.doubts.append(.typesFromAI) }
        return new
    }

    /// When the types are nearly right, the printed tax can show which item is wrong. Changes one item, or else two,
    /// between groceries and other goods, and only if exactly one such change fits.
    private func correctedByTax(_ draft: ReceiptDraft, open: [Int]) -> ReceiptDraft? {
        let items = open.filter { [.general, .groceries].contains(draft.items[$0].category) }
        guard (2...20).contains(items.count) else { return nil }
        func only(_ choices: [[Int]]) -> ReceiptDraft? {
            let fitting = choices.compactMap { picked -> (draft: ReceiptDraft, cents: Int)? in
                var new = draft
                for i in picked { new.items[i].category = new.items[i].category == .general ? .groceries : .general }
                return taxGap(new).flatMap { $0.fits ? (new, $0.cents) : nil }
            }
            // One that fits to the cent beats others that only fit after rounding.
            let exact = fitting.filter { $0.cents == 0 }
            return exact.count == 1 ? exact[0].draft : fitting.count == 1 ? fitting[0].draft : nil
        }
        let single = items.map { [$0] }
        if let one = only(single) { return one }
        // With few items, changing two would allow almost anything.
        guard items.count >= 5, !single.contains(where: { only([$0]) != nil }) else { return nil }
        return only(items.indices.flatMap { a in items[(a + 1)...].map { [items[a], $0] } })
    }

    /// How far the printed tax is from the official rates. Nil when there isn't enough to check.
    func taxGap(_ draft: ReceiptDraft) -> (cents: Int, fits: Bool)? {
        guard let result = breakdown(of: draft), let tax = draft.taxCents else { return nil }
        let cents = max(0, tax - result.expectedHighCents, result.expectedLowCents - tax)
        return (cents, cents <= result.toleranceCents)
    }

    /// Nil when something is missing, or the date is past the checked rates.
    func breakdown(of draft: ReceiptDraft) -> TaxBreakdown? {
        guard let date = draft.date, let place = draft.placeID, let tax = draft.taxCents else { return nil }
        let receipt = Receipt(date: date, placeID: place, lines: draft.items.map { .init(category: $0.category, cents: $0.cents, gallonThousandths: $0.gallonThousandths) },
                              printedTaxCents: tax, isDelivery: draft.isDelivery, printedFeeCents: draft.feeCents)
        guard let result = try? engine.breakdown(of: receipt), result.verdict != .notChecked else { return nil }
        return result
    }

    func needsReading(_ draft: ReceiptDraft) -> Bool {
        draft.lines.count > 3 && draft.doubts.contains { [.noItems, .itemsDoNotMatchSubtotal, .noTax].contains($0) }
    }

    /// Used only if every amount is printed on the receipt and together they add up to its total.
    func applying(_ reading: SuggestedReading, to draft: ReceiptDraft) -> ReceiptDraft {
        func cents(_ text: String) -> Int? { Self.splitAmount(text.replacing(/^\s*\$?\s*/, with: "")).1 }
        guard let tax = cents(reading.tax), let total = cents(reading.total), !reading.items.isEmpty else { return draft }
        let prices = reading.items.compactMap { cents($0.price) }
        guard prices.count == reading.items.count, prices.allSatisfy({ $0 != 0 }) else { return draft }

        var printed: [Int: Int] = [:]
        for line in draft.lines {
            for m in line.matches(of: /(\d{1,3}(?:,\d{3})+|\d*)\s?[.,]\s?(\d{2})(?!\d|\s?%)/) {
                if let part = Int(m.2) { printed[(Int(m.1.filter(\.isNumber)) ?? 0) * 100 + part, default: 0] += 1 }
            }
        }
        for amount in prices + [tax, total] {
            guard let left = printed[abs(amount)], left > 0 else { return draft }
            printed[abs(amount)] = left - 1
        }
        let sum = prices.reduce(0, +), fees = draft.feeCents.values.reduce(0, +)
        // Without a tax amount, the items could just as well be the total split up.
        guard sum > 0, tax > 0, tax <= sum * draft.highestTaxPercent / 100, [0, draft.tipCents].contains(total - sum - tax - fees) else { return draft }

        var new = draft
        let settled = draft.typesAreSettled ? draft.items.first?.category : nil
        new.items = zip(reading.items, prices).map { item, cents in
            let name = Self.itemName(item.name)
            return .init(name: name, cents: cents, category: settled ?? Self.guessCategory(name))
        }
        if settled == nil { new.typesAreSettled = false }
        (new.taxCents, new.totalCents) = (tax, total)
        new.doubts.removeAll { [.noItems, .itemsDoNotMatchSubtotal, .noTax, .taxFromTotal].contains($0) }
        new.doubts.append(.amountsFromAI)
        return new
    }

    /// Online orders print the buyer's name near the top, so their store is never guessed.
    func needsStore(_ draft: ReceiptDraft) -> Bool { draft.merchant == nil && !draft.isDelivery && !storeLines(draft).isEmpty }

    /// The top of the receipt, without lines that hold an address or a person's name.
    func storeLines(_ draft: ReceiptDraft) -> [String] {
        draft.lines.prefix(15).filter { line in
            line.firstMatch(of: /(?i)\b(server|cashier|customer|member|guest|name|clerk|host|ship|deliver\w*|bill|sold to|order\w*)\b/) == nil
                && line.firstMatch(of: /(?i)^\s*\d+\s.*\b(st|street|ave|avenue|rd|road|dr|drive|blvd|ln|lane|way|ct|court|pkwy|hwy|pl|cir)\b/) == nil
                && line.firstMatch(of: /(?i)^\s*\d{2,6}\s+([nsew]|[ns][ew]|north|south|east|west)\b/) == nil
                && line.firstMatch(of: /\bCO\.?\s+\d{5}/) == nil
        }
    }

    /// Used only if the name is printed on the receipt and isn't just a city.
    func applying(store: String, to draft: ReceiptDraft) -> ReceiptDraft {
        func key(_ s: String) -> String { String(s.lowercased().filter { $0.isLetter || $0.isNumber }) }
        let name = store.trimmingCharacters(in: .whitespacesAndNewlines), wanted = key(name)
        guard needsStore(draft), (3...40).contains(name.count), wanted.contains(where: \.isLetter),
              storeLines(draft).contains(where: { key($0).contains(wanted) }),
              !places.contains(where: { key($0.name) == wanted }) else { return draft }
        var new = draft
        new.merchant = name
        return new
    }
}
