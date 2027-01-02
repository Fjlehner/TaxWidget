import Foundation
import TaxEngine

extension Screen {
    // MARK: One receipt (ResultView)

    func receipt(_ form: Form) -> Page {
        var page = Page(title: form.merchant.isEmpty ? "Receipt" : form.merchant)
        func problem(_ text: String) -> Page { page.sections = [Section([.text(text)])]; return page }
        guard let receipt = form.receipt else { return problem("Something about this receipt is missing. Tap Edit to check it.") }
        let b: TaxBreakdown
        do { b = try engine.breakdown(of: receipt) } catch {
            let text = switch error as? TaxError {
            case .dateNotCovered: "Rates for this place don't go back to that date yet."
            case .negativeCategoryTotal: "The discounts add up to more than the items. Tap Edit to check the amounts."
            default: "Something about this receipt couldn't be calculated. Tap Edit to check it."
            }
            return problem(text)
        }
        let isEstimated = form.taxIsEstimated == true, hidden = engine.hiddenTaxes(in: receipt), fuel = bridge.fuel(form), named = engine.namedTaxes(in: receipt)

        // The amounts, and whether the sales tax looks right.
        let label = chargesLabel(hasExcise: form.exciseCents != 0 || fuel.contains { $0.kind != .fee }, hasFees: form.allFeeCents != 0 || fuel.contains { $0.kind == .fee }, hasDriverSupport: form.driverSupportCents != 0, hasOther: form.otherChargeCents != 0)
        var top: [Element] = [.stack([.text(placeAndDate(form), "faint"), .text(money(bridge.paid(form)), "big"),
                                      .text(label + (form.totalCents.map { ", out of \(money($0)) paid" } ?? (form.subtotalCents == 0 ? "" : " on \(money(form.subtotalCents))")), "gray")]),
                              .pair(isEstimated ? "Sales tax, estimated" : "Sales tax", money(b.printedTaxCents))]
        if !fuel.isEmpty { top.append(.pair("Taxes and fees in the fuel price", money(fuel.reduce(0) { $0 + $1.cents }))) }
        if form.exciseCents != 0 { top.append(.pair(rules.name(of: FeeCheck.exciseID), money(form.exciseCents))) }
        if form.allFeeCents != 0 { top.append(.pair("Fees", money(form.allFeeCents))) }
        if form.driverSupportCents != 0 { top.append(.pair(rules.name(of: FeeCheck.driverSupportID), money(form.driverSupportCents))) }
        if form.otherChargeCents != 0 { top.append(.pair("State charges", money(form.otherChargeCents))) }
        top += hidden.map { .pair($0.tax.name, $0.tax.jurisdiction == nil ? "Hidden in the price" : "Not counted") }
        top.append(.iconText(verdict(b, isEstimated: isEstimated), isEstimated ? "unsure" : b.verdict == .matches ? "good" : b.verdict == .higher || b.verdict == .lower ? "off" : "unsure"))
        page.sections.append(Section(top))

        // A tax that isn't on this receipt but will be on the next one.
        for start in engine.stateTaxStarting(after: receipt) {
            page.sections.append(Section(start.title, footer: TaxStart.footer, [.stack([.pair("The same purchase from \(start.from.short)", "+" + money(start.cents), detail: start.detail(price: money(start.priceCents)), style: "warning"),
                .text(start.explanation, "small"), .links([("The state's guide", start.source)])] + law(.init(from: nil, reason: start.reason, note: nil, explainedBy: nil), paidCents: 0))]))
        }

        // Who got the sales tax.
        var who = b.printedTaxCents == 0 && b.shares.isEmpty ? [Element.text(receipt.isOnlyFuel ? "None was charged. Fuel is taxed by the gallon instead." : "No sales tax was charged.", "gray")] : Element.split(b.shares.map(share))
        if b.unattributedCents != 0 { who.append(.pair(b.unattributedCents > 0 ? "Not explained" : "Less than expected", money(b.unattributedCents), style: "warning")) }
        let food = b.groceryShares.reduce(0) { $0 + $1.cents }
        if food > 0 { who.append(.pair("Tax on groceries", money(food), detail: "Included above. Charged by \(list(b.groceryShares.map(\.name))).")) }
        page.sections.append(Section("Who got the sales tax", footer: b.printedTaxCents == 0 ? nil
            : "\(isEstimated ? "The receipt doesn't show the sales tax, so it is estimated." : "The sales tax comes from the receipt.") The split is calculated from the rates on that date.", who))

        // The receipt's own tax lines, such as Tax A and Tax B.
        if let printed = engine.printedTaxes(form.printedTaxes, in: receipt) {
            page.sections.append(Section("The sales tax lines on the receipt", footer: PrintedTaxes.footer, printed.lines.map { .pair($0.tax.nameAndRate, money($0.tax.cents), detail: $0.detail) }
                + (printed.explanation.map { [.text($0, "small")] } ?? [])))
        }

        // Each charge, with the law behind it.
        func charges(_ title: String, _ footer: String, where include: (FeeCheck) -> Bool) {
            let rows = b.fees.filter(include).map { fee in
                let detail = switch fee.status {
                case .matches: "Matches the expected amount" + (fee.basis.map { ": \($0)" } ?? "")
                case .higher, .lower: "Expected \(money(fee.expectedCents ?? 0))"
                case .notShown: "Not on the receipt. The seller may have paid it."
                case .notChecked: "No amount to check against"
                }
                return Element.stack([.pair(fee.name, money(fee.printedCents ?? 0), detail: detail)] + (rules.law(behind: fee.id, on: receipt.date).map { law($0, paidCents: paid(fee, on: receipt)) } ?? []))
            }
            if !rows.isEmpty { page.sections.append(Section(title, footer: footer, rows)) }
        }
        charges("Excise tax", "This tax is charged separately from sales tax.") { $0.id == FeeCheck.exciseID }
        if !fuel.isEmpty {
            page.sections.append(Section("Hidden in the fuel price",
                                         footer: "Worked out from \(FuelCharge.gallons(receipt.lines.reduce(0) { $0 + ($1.gallonThousandths ?? 0) })) gallons and the rates on that date. Fuel suppliers pay these, and the pump price covers them.",
                                         fuel.map { c in .stack([.pair(c.name, money(c.cents), detail: "\(list(c.perGallon.map(FuelCharge.rate))) a gallon")] + (rules.law(behind: c.id).map { law($0, paidCents: c.cents) } ?? [])) }))
        }
        for (tax, price) in hidden { if let s = section(tax, priceCents: price, on: receipt.date) { page.sections.append(s) } }
        if !named.isEmpty {
            page.sections.append(Section("Special taxes in the sales tax", footer: "Already counted in the sales tax above. Calculated from the rates on that date.", named.map { tax in
                .stack([.pair(tax.name, money(tax.cents), detail: "\(percent(Double(tax.ratePer100k) / 1000, digits: 2)) of \(money(tax.priceCents)), charged by \(rules.name(of: tax.jurisdictionID))")] + tax.laws.flatMap { law($0, paidCents: 0) })
            }))
        }
        charges("Fees", "Fees are charged separately from sales tax.") { ![FeeCheck.exciseID, FeeCheck.driverSupportID].contains($0.id) && !FeeCheck.otherChargeIDs.contains($0.id) }
        charges("DSO funding", "The state calls this \"DSO Funding\", paid by ride companies as \"TNC Contributions\". It is charged separately from sales tax.") { $0.id == FeeCheck.driverSupportID }
        charges("State charges", "State law calls these a charge, surcharge, assessment or tax. They are charged separately from sales tax.") { FeeCheck.otherChargeIDs.contains($0.id) }

        let ids = b.fees.map(\.id) + hidden.map(\.tax.id) + fuel.map(\.id)
        page.sections.append(history(receipt, votesShown: Set(ids.compactMap { rules.law(behind: $0, on: receipt.date)?.reason.decision } + named.flatMap(\.laws).compactMap(\.reason.decision))))

        let unsure = b.unverifiedItems.map { "How \(rules.name(of: $0.jurisdictionID)) treats \($0.category == .ride ? "rides" : $0.category.title.lowercased()) isn't confirmed." }
            + b.weakRates.map { "The rate for \(rules.name(of: $0.jurisdictionID)) \($0.confidence == .secondary ? "comes from a secondary source" : "isn't confirmed for this date")." }
        if !unsure.isEmpty { page.sections.append(Section("Less certain", unsure.map { .text($0, "faint") })) }
        return page
    }

    /// What the shopper paid because of the charge, with any sales tax added on top of the ammunition tax.
    private func paid(_ fee: FeeCheck, on receipt: Receipt) -> Int {
        guard fee.id == FeeCheck.exciseID, let start = engine.exciseTax(on: receipt.date)?.from.yearsEarlier(1), let before = try? engine.compare(receipt, to: start),
              let law = rules.law(behind: fee.id)?.reason.decision else { return engine.centsFromLaw(fee.printedCents ?? 0, for: fee.id, on: receipt.date) }
        return before.paidIncreases(on: receipt)[law] ?? fee.printedCents ?? 0
    }

    private func verdict(_ r: TaxBreakdown, isEstimated: Bool) -> String {
        if isEstimated { return "The receipt doesn't show the sales tax, so this is an estimate from that day's rates." }
        switch r.verdict {
        case .matches: return "The sales tax matches the expected amount."
        case .higher:
            let start = "The sales tax looks \(money(r.printedTaxCents - r.expectedHighCents)) higher than expected."
            guard let early = r.chargedEarly else { return start }
            return start + " It fits a rate for \(rules.name(of: early.jurisdictionID)) that doesn't start until \(early.startsOn.short)."
        case .lower:
            let start = "The sales tax looks \(money(r.expectedLowCents - r.printedTaxCents)) lower than expected."
            guard let old = r.outdatedRate else { return start }
            return start + " It fits a rate for \(rules.name(of: old.jurisdictionID)) that ended \(old.endedOn.short), so the store may not have updated its register."
        case .uncertain: return (r.printedTaxCents == 0 ? "No sales tax was charged. That" : "The sales tax") + " could be right, but some of the rules aren't confirmed."
        case .notChecked: return "Rates for this date haven't been checked yet, so this is an estimate."
        }
    }

    // MARK: A tax the store's supplier paid, which no receipt shows (HiddenTaxSection)

    private func amount(_ r: HiddenTax.Rate) -> String { r.perVolume ?? r.packCents.map(money) ?? percent(Double(r.ratePer100k ?? 0) / 1000, digits: 1) }

    private func section(_ tax: HiddenTax, priceCents: Int, on date: TaxDate) -> Section? {
        guard let rate = tax.rate(on: date) else { return nil }
        let who = rules.jurisdictions.first { $0.id == tax.jurisdiction }.map { "The \($0.name) charges" } ?? "The state charges the wholesaler"
        let next = tax.nextRate(after: date).map { ", going to \(amount($0)) on \($0.from.short)" } ?? ""
        var details: [String] = []
        if let pack = rate.packCents {
            details.append("\(who) \(amount(rate)) for each pack of 20 cigarettes\(next). A carton of 10 packs is \(money(pack * 10)).")
        } else if let volume = rate.perVolume {
            details.append("The state charges the \(tax.payer ?? "distributor") \(volume).")
        } else {
            details.append("The state charges the \(tax.payer ?? "distributor") \(amount(rate)) of \(tax.basis ?? "the manufacturer's list price")\(next).")
        }
        if let most = tax.mostCents(inPrice: priceCents, on: date) {
            details.append("Usually no more than about \(money(most)) of the \(money(priceCents)) price. It could be more if the supplier gave a discount or the store sold at a loss.")
        }
        if let note = rate.note { details.append(note) }
        let footer = (rate.packCents == nil ? "Receipts don't show \(rate.perVolume != nil ? "the volume" : tax.basis == nil ? "the list price" : "that amount"), so the exact amount isn't known and isn't in the total above. "
            : "The app doesn't count packs, so this isn't in the total above. ") + tax.footnote
        return Section(tax.jurisdiction == nil ? "Hidden in the price" : "City tax", footer: footer,
                       [.stack([.pair(tax.name, rate.packCents == nil ? "Amount not shown" : "\(amount(rate)) a pack")] + details.map { .text($0, "small") } + law(tax.law(on: date), paidCents: 0))])
    }

    // MARK: What changed (HistorySection)

    private func history(_ receipt: Receipt, votesShown: Set<String>) -> Section {
        let place = rules.place(receipt.placeID), start = place?.coverageFrom ?? rules.coverageFrom
        let years = place == nil ? [] : (start.year..<max(start.year, receipt.date.year)).filter { y in receipt.date.yearsEarlier(receipt.date.year - y).map { $0 >= start } ?? false }
        let footer = "Tax amounts compare the same items at the same prices, so inflation isn't counted in them."
        // Opens on the year before.
        guard let year = params["year"].flatMap({ Int($0) }).flatMap({ years.contains($0) ? $0 : nil }) ?? years.last, let result = try? engine.compare(receipt, yearsAgo: receipt.date.year - year) else {
            return Section("What changed", footer: footer, [.text("There are no earlier rates for this place yet.", "gray")])
        }
        var rows: [Element] = [.pick("Compare with", "year", String(year), years.reversed().map { .init(id: String($0), name: Marked(String($0))) })]
        if let power = rules.buyingPower(since: year, on: receipt.date) { rows.append(buyingPower(power)) }
        if result.changes.isEmpty && !result.unverifiedItems.isEmpty {
            rows.append(.text("Sales tax can't be compared, because some of the rules for these items aren't confirmed.", "gray"))
        } else {
            if let fuel = result.fuelHeadline(comparedWith: "in \(year)") { rows.append(.text(fuel, "headline")) }
            if !receipt.isOnlyFuel { rows.append(.text(result.headline(comparedWith: "in \(year)"), "headline")) }
        }
        let then = receipt.date.yearsEarlier(receipt.date.year - year)
        if let then, then < TaxDate("2014-01-01")!, receipt.lines.contains(where: { $0.category == .retailMarijuana }) {
            rows.append(.text("Stores couldn't legally sell recreational marijuana until January 2014, so this compares with the regular sales tax in \(year).", "gray"))
        }
        for (tax, _) in engine.hiddenTaxes(in: receipt) {
            guard let now = tax.rate(on: receipt.date), let then else { continue }
            let old = tax.rate(on: then)
            if old.map(amount) != amount(now) {
                rows.append(.text("The \(tax.name) is \(amount(now)) \(now.packCents == nil ? "of \(tax.basis ?? "the manufacturer's list price")" : "a pack"). " + (old.map { "It was \(amount($0)) in \(year)." } ?? "It didn't exist in \(year)."), "headline"))
            }
        }
        let paid = result.paidIncreases(on: receipt)
        func add(_ changes: [TaxComparison.Change], salesTax: [TaxComparison.Change] = []) {
            let shown = changes.filter { $0.cents != 0 }
            for (i, change) in shown.enumerated() {
                // A law can appear more than once, so offer its image with the first.
                let law = change.reason?.decision
                let isFirst = shown.firstIndex { $0.reason?.decision == law } == i && !salesTax.contains { $0.cents != 0 && $0.reason?.decision == law }
                rows.append(row(change, paidCents: isFirst ? law.flatMap { paid[$0] } ?? 0 : 0, showsVotes: !(law.map(votesShown.contains) ?? false)))
            }
        }
        add(result.changes)
        for id in Set(result.deliveryFeeChanges.map(\.id)).sorted() {
            let changes = result.deliveryFeeChanges.filter { $0.id == id }, cents = changes.reduce(0) { $0 + $1.cents }
            rows.append(.text("The \(changes[0].name) is \(money(abs(cents))) \(cents > 0 ? "higher" : "lower") than in \(year).", "headline"))
            add(changes, salesTax: result.changes)
        }
        if let then = receipt.date.yearsEarlier(receipt.date.year - year) {
            rows += engine.unconfirmedCharges(on: receipt, since: then).map { .text("The \($0) amount for \(year) isn't confirmed, so it isn't compared.", "gray") }
        }
        return Section("What changed", footer: footer, rows)
    }

    private func row(_ change: TaxComparison.Change, paidCents: Int, showsVotes: Bool) -> Element {
        var rows: [Element] = [.pair(change.reason?.heading ?? change.name, signed(change.cents), style: "medium")]
        if let reason = change.reason {
            rows += [.text("Since \(change.effectiveOn.short). Brought about by \(reason.authority).", "small"), .text("Alleged Purpose: \(reason.purpose)", "small"), .links([("Source", reason.source)])]
            if showsVotes { rows += decision(reason, thanksFor: change.reason?.heading ?? change.name, paidCents: paidCents) }
        } else { rows.append(.text("Since \(change.effectiveOn.short). Reason not confirmed.", "small")) }
        return .stack(rows)
    }

    /// What inflation took, kept apart from the taxes (BuyingPowerView).
    func buyingPower(_ p: BuyingPower) -> Element {
        func month(_ d: TaxDate) -> String { "\(monthNames[d.month - 1].prefix(3)) \(d.year)" }
        return .stack([.text("Buying power \(p.lostCents < 0 ? "gained" : "lost") on $100", "faint"), .text((p.lostCents < 0 ? "+" : "−") + money(abs(p.lostCents)), "title"),
                       .text("$100 in \(month(p.to)) bought what \(money(p.worthCents)) did in \(month(p.from)).", "small"), .text("National inflation, separate from the tax changes.", "faint")]
            + (rules.priceIndex.map { [.links([("Source: \($0.publisher)", $0.source)])] } ?? []))
    }

    /// The law behind a charge, what it is for, and the votes on it (ChargeLawView).
    func law(_ law: ChargeLaw, paidCents: Int) -> [Element] {
        [.text((law.from.map { "Since \($0.short). " } ?? "") + "Brought about by \(law.reason.authority)." + (law.note.map { " " + $0 } ?? ""), "small"),
         .text("Alleged Purpose: \(law.reason.purpose)", "small"), .links([("Source", law.reason.source), ("Uber's explanation", law.explainedBy)])]
            + decision(law.reason, thanksFor: law.reason.heading, paidCents: paidCents)
    }
}

extension Reason { var heading: String { title.capitalizedFirst } }
