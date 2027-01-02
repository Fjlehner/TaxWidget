/// One of the sales tax lines a store lists by rate, such as "6.050% Tax B 0.36".
public struct PrintedTax: Codable, Sendable, Equatable {
    /// The store's own label. Nil when it prints only the rate.
    public let letter: String?
    public let ratePer100k: Int, cents: Int
    public init(letter: String?, ratePer100k: Int, cents: Int) { (self.letter, self.ratePer100k, self.cents) = (letter, ratePer100k, cents) }

    public var name: String { letter.map { "Tax \($0)" } ?? "Tax at \(rateText(ratePer100k))" }
    public var nameAndRate: String { letter == nil ? name : "\(name), \(rateText(ratePer100k))" }
}

/// The lines again, with what each was charged on and who gets it.
public struct PrintedTaxes: Sendable {
    public struct Line: Sendable {
        public let tax: PrintedTax
        /// Nil when the items on the receipt don't explain it.
        public let detail: String?
        /// What it was charged on.
        public let baseCents: Int?
    }
    public let lines: [Line]
    /// Why some items pay more than one of them.
    public let explanation: String?
    public static let footer = "These are the store's own labels. They are all sales tax, and they add up to the sales tax above."
}

extension TaxRules {
    public static func ageNote(_ names: [String]) -> String {
        "The receipt marks \(sentence(names.map { "\"\($0)\"" })) as age-restricted, so \(names.count == 1 ? "it's" : "they're") listed as alcohol. Change the type if it's tobacco or something else."
    }
}

extension TaxEngine {
    /// Nil when the receipt lists fewer than two, or they don't add up to its sales tax.
    /// Some stores print food's rate on everything and the rest of the rate on other goods. Others print one full rate for each.
    public func printedTaxes(_ taxes: [PrintedTax]?, in receipt: Receipt) -> PrintedTaxes? {
        guard let taxes, taxes.count > 1, taxes.reduce(0, { $0 + $1.cents }) == receipt.printedTaxCents else { return nil }
        let plain = PrintedTaxes(lines: taxes.map { .init(tax: $0, detail: nil, baseCents: nil) }, explanation: nil)
        /// What each government charges on one kind of item, per 100,000.
        func rates(_ category: ItemCategory) -> [(name: String, rate: Int)]? {
            let test = Receipt(date: receipt.date, placeID: receipt.placeID, lines: [.init(category: category, cents: 100_000)], printedTaxCents: 0)
            guard let result = try? breakdown(of: test), result.unverifiedItems.isEmpty else { return nil }
            return result.shares.map { ($0.name, $0.cents) }
        }
        func near(_ a: Int, _ b: Int) -> Bool { abs(a - b) <= 5 }
        func total(_ r: [(name: String, rate: Int)]) -> Int { r.reduce(0) { $0 + $1.rate } }
        guard let food = rates(.groceries), let goods = rates(.general), case let (low, high) = (total(food), total(goods)), high > low else { return plain }
        var lowKinds: [ItemCategory] = [], highKinds: [ItemCategory] = [], lowCents = 0, highCents = 0
        for line in receipt.lines {
            guard let rate = rates(line.category).map(total) else { return plain }
            if near(rate, high) { highCents += line.cents; if !highKinds.contains(line.category) { highKinds.append(line.category) } }
            else if near(rate, low) { lowCents += line.cents; if !lowKinds.contains(line.category) { lowKinds.append(line.category) } }
            else { return plain }
        }
        let rest = goods.compactMap { g in let rate = g.rate - (food.first { $0.name == g.name }?.rate ?? 0); return rate > 0 ? (name: g.name, rate: rate) : nil }
        let isStacked = low > 0 && !near(high - low, high) && taxes.contains { near($0.ratePer100k, high - low) } && !taxes.contains { near($0.ratePer100k, high) }
        func kinds(_ list: [ItemCategory]) -> String { sentence(list.map { $0 == .alcohol ? "alcohol" : $0 == .general ? "general goods" : $0.title.lowercased() }) }
        var lines: [PrintedTaxes.Line] = []
        for tax in taxes {
            let (base, what, who): (Int, String, [(name: String, rate: Int)])
            if isStacked && near(tax.ratePer100k, high - low) { (base, what, who) = (highCents, kinds(highKinds), rest) }
            else if near(tax.ratePer100k, low) { (base, what, who) = isStacked ? (lowCents + highCents, "everything here", food) : (lowCents, kinds(lowKinds), food) }
            else if near(tax.ratePer100k, high) { (base, what, who) = (highCents, kinds(highKinds), goods) }
            else { return plain }
            guard base > 0, abs(base * tax.ratePer100k - tax.cents * 100_000) <= 100_000 else { return plain }
            let names = sentence(who.map { who.count == 1 ? $0.name : "\($0.name) (\(rateText($0.rate)))" })
            lines.append(.init(tax: tax, detail: "\(rateText(tax.ratePer100k)) of \(dollars(base)), for \(what). It goes to the \(names).", baseCents: base))
        }
        guard isStacked, let lowTax = taxes.first(where: { near($0.ratePer100k, low) }) else { return .init(lines: lines, explanation: nil) }
        let why = highKinds.contains(.alcohol) ? " The state doesn't count alcohol as food, so it gets the full rate." : ""
        let some = lowKinds.isEmpty ? "" : " Only \(lowTax.name) applies to \(kinds(lowKinds))."
        return .init(lines: lines, explanation: "Both apply to \(kinds(highKinds)), \(rateText(high)) in all.\(some)\(why)")
    }
}

enum TaxEngineText {
    /// "6.05%"
    static func rate(_ ratePer100k: Int) -> String {
        let digits = String(ratePer100k % 1000 + 1000).dropFirst(), end = digits.lastIndex { $0 != "0" }
        return "\(ratePer100k / 1000)" + (end.map { "." + digits[...$0] } ?? "") + "%"
    }
}
private func rateText(_ ratePer100k: Int) -> String { TaxEngineText.rate(ratePer100k) }
private func dollars(_ cents: Int) -> String { "$\(cents / 100)." + (cents % 100 < 10 ? "0" : "") + "\(cents % 100)" }
private func sentence(_ words: [String]) -> String {
    words.count < 3 ? words.joined(separator: " and ") : words.dropLast().joined(separator: ", ") + ", and " + words.last!
}
