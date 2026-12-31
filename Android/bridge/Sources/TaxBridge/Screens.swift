import TaxEngine

struct Share: Encodable { let name: Marked, color: String, cents: Int, amount: String }

struct Home: Encodable {
    struct Row: Encodable { let title: String, detail: Marked, amount: String, isOff: Bool, isEstimated: Bool }
    let label: Marked, total: String
    let shares: [Share]
    let rows: [Row]
}

struct Law: Encodable {
    struct Link: Encodable { let title: String, url: String }
    let text: [Marked], links: [Link]
    /// The vote, shown in a box of its own. The first line is the count.
    let votes: [Marked], voteLinks: [Link]
}

struct ReceiptResult: Encodable {
    struct Line: Encodable { let name: Marked, value: String }
    struct Row: Encodable {
        let name: Marked
        let value: String
        let details: [Marked]
        let laws: [Law]
    }
    struct Section: Encodable { let title: Marked, footer: Marked, rows: [Row] }
    var title: String
    var problem: String?
    var place = Marked(""), total = "", charges = Marked("")
    var lines: [Line] = []
    /// "good", "off" or "unsure".
    var verdictKind = "unsure", verdict = Marked("")
    var shares: [Share] = []
    /// Said in place of the split when there was no sales tax.
    var noTaxNote = "No sales tax was charged."
    var unexplained: Line?
    var groceries: Row?
    var splitFooter: Marked?
    var sections: [Section] = []
    var lessCertain: [Marked] = []
}

extension Bridge {
    // MARK: - Home

    func home(_ forms: [Form]) -> Home {
        var cents: [String: Int] = [:], known: [String: TaxShare] = [:], fees = 0, total = 0
        func add(_ s: TaxShare) { cents[s.jurisdictionID, default: 0] += s.cents; known[s.jurisdictionID] = s }
        var rows: [Home.Row] = []
        for form in forms {
            let split = form.receipt.flatMap { try? engine.breakdown(of: $0) }
            split?.shares.forEach(add)
            for (id, amount) in [(FeeCheck.exciseID, form.exciseCents), (FeeCheck.driverSupportID, form.driverSupportCents)] where amount > 0 {
                add(TaxShare(jurisdictionID: id, name: rules.name(of: id), kind: .state, cents: amount))
            }
            let fuel = fuel(form)
            for c in fuel where c.kind != .fee && c.cents > 0 { add(TaxShare(jurisdictionID: c.id, name: c.name, kind: .state, cents: c.cents)) }
            fees += form.allFeeCents + fuel.reduce(0) { $0 + ($1.kind == .fee ? $1.cents : 0) }
            total += paid(form)
            rows.append(.init(title: form.merchant.isEmpty ? "Receipt" : form.merchant, detail: Marked(placeAndDate(form)), amount: money(paid(form)),
                              isOff: split?.verdict == .higher || split?.verdict == .lower, isEstimated: form.taxIsEstimated == true))
        }
        let label = chargesLabel(hasExcise: cents.keys.contains { $0 == FeeCheck.exciseID || FuelTax.shareIDs.contains($0) }, hasFees: fees != 0, hasDriverSupport: cents[FeeCheck.driverSupportID] != nil)
        var shares = known.values.map { TaxShare(jurisdictionID: $0.jurisdictionID, name: $0.name, kind: $0.kind, cents: cents[$0.jurisdictionID]!) }
            .sorted { ($0.cents, $1.name) > ($1.cents, $0.name) }.map(share)
        if fees != 0 { shares.append(Share(name: Marked("Fees"), color: "yellow", cents: fees, amount: money(fees))) }
        return Home(label: Marked("\(label.prefix(1).uppercased() + label.dropFirst()) on \(forms.count) \(forms.count == 1 ? "receipt" : "receipts")"),
                    total: money(total), shares: shares, rows: rows)
    }

    private func placeAndDate(_ form: Form) -> String { [rules.place(form.placeID)?.name, form.date?.short].compactMap { $0 }.joined(separator: " · ") }

    private func chargesLabel(hasExcise: Bool, hasFees: Bool, hasDriverSupport: Bool) -> String {
        let parts = [hasExcise ? "taxes" : "sales tax"] + (hasFees ? ["fees"] : []) + (hasDriverSupport ? ["DSO funding"] : [])
        return parts.count > 1 ? parts.dropLast().joined(separator: ", ") + " and " + parts[parts.count - 1] : parts[0]
    }

    private func share(_ s: TaxShare) -> Share {
        let color = switch s.kind {
        case .state where FuelTax.shareIDs.contains(s.jurisdictionID): s.jurisdictionID == "co-fuel-tax" ? "blue" : s.jurisdictionID == "us-fuel-tax" ? "gray" : "green"
        case .state: s.jurisdictionID == FeeCheck.exciseID ? "red" : s.jurisdictionID == FeeCheck.driverSupportID ? "brown" : "indigo"
        case .county: "orange"
        case .city: "teal"
        case .specialDistrict: ["rtd": "pink", "pprta": "pink", "scfd": "purple", "football-stadium": "brown", "rfta-aspen": "pink", "aspen-fire": "green",
                                "west-metro-fire": "green", "early-childhood": "purple"][s.jurisdictionID] ?? "gray"
        }
        return Share(name: Marked(s.name), color: color, cents: s.cents, amount: money(s.cents))
    }

    // MARK: - One receipt

    func result(_ form: Form) -> any Encodable {
        var r = ReceiptResult(title: form.merchant.isEmpty ? "Receipt" : form.merchant)
        guard let receipt = form.receipt else { r.problem = "Something about this receipt is missing. Tap Edit to check it."; return r }
        let b: TaxBreakdown
        do { b = try engine.breakdown(of: receipt) } catch {
            r.problem = switch error as? TaxError {
            case .dateNotCovered: "Rates for this place don't go back to that date yet."
            case .negativeCategoryTotal: "The discounts add up to more than the items. Tap Edit to check the amounts."
            default: "Something about this receipt couldn't be calculated. Tap Edit to check it."
            }
            return r
        }
        let isEstimated = form.taxIsEstimated == true, hidden = engine.hiddenTaxes(in: receipt), fuel = fuel(form)
        (r.place, r.total) = (Marked(placeAndDate(form)), money(paid(form)))
        r.charges = Marked(chargesLabel(hasExcise: form.exciseCents != 0 || fuel.contains { $0.kind != .fee }, hasFees: form.allFeeCents != 0 || fuel.contains { $0.kind == .fee }, hasDriverSupport: form.driverSupportCents != 0)
            + (form.totalCents.map { ", out of \(money($0)) paid" } ?? " on \(money(form.subtotalCents))"))
        r.lines = [.init(name: Marked(isEstimated ? "Sales tax, estimated" : "Sales tax"), value: money(b.printedTaxCents))]
        if !fuel.isEmpty { r.lines.append(.init(name: Marked("Taxes and fees in the fuel price"), value: money(fuel.reduce(0) { $0 + $1.cents }))) }
        if form.exciseCents != 0 { r.lines.append(.init(name: Marked(rules.name(of: FeeCheck.exciseID)), value: money(form.exciseCents))) }
        if form.allFeeCents != 0 { r.lines.append(.init(name: Marked("Fees"), value: money(form.allFeeCents))) }
        if form.driverSupportCents != 0 { r.lines.append(.init(name: Marked(rules.name(of: FeeCheck.driverSupportID)), value: money(form.driverSupportCents))) }
        r.lines += hidden.map { .init(name: Marked($0.tax.name), value: $0.tax.jurisdiction == nil ? "Hidden in the price" : "Not counted") }
        r.verdictKind = isEstimated ? "unsure" : b.verdict == .matches ? "good" : b.verdict == .higher || b.verdict == .lower ? "off" : "unsure"
        r.verdict = Marked(verdict(b, isEstimated: isEstimated))

        r.shares = b.shares.map(share)
        if b.unattributedCents != 0 { r.unexplained = .init(name: Marked(b.unattributedCents > 0 ? "Not explained" : "Less than expected"), value: money(b.unattributedCents)) }
        let food = b.groceryShares.reduce(0) { $0 + $1.cents }
        if food > 0 { r.groceries = .init(name: Marked("Tax on groceries"), value: money(food), details: [Marked("Included above. Charged by \(list(b.groceryShares.map(\.name))).")], laws: []) }
        if b.printedTaxCents != 0 {
            r.splitFooter = Marked("\(isEstimated ? "The receipt doesn't show the sales tax, so it is estimated." : "The sales tax comes from the receipt.") The split is calculated from the rates on that date.")
        }

        func charges(_ title: String, _ footer: String, where include: (FeeCheck) -> Bool) {
            let rows = b.fees.filter(include).map { fee in
                let detail = switch fee.status {
                case .matches: "Matches the expected amount"
                case .higher, .lower: "Expected \(money(fee.expectedCents ?? 0))"
                case .notShown: "Not on the receipt. The seller may have paid it."
                case .notChecked: "No amount to check against"
                }
                return ReceiptResult.Row(name: Marked(fee.name), value: money(fee.printedCents ?? 0), details: [Marked(detail)], laws: rules.law(behind: fee.id).map { [law($0)] } ?? [])
            }
            if !rows.isEmpty { r.sections.append(.init(title: Marked(title), footer: Marked(footer), rows: rows)) }
        }
        charges("Excise tax", "This tax is charged separately from sales tax.") { $0.id == FeeCheck.exciseID }
        if !fuel.isEmpty {
            if receipt.isOnlyFuel { r.noTaxNote = "None was charged. Fuel is taxed by the gallon instead." }
            r.sections.append(.init(title: Marked("Hidden in the fuel price"),
                                    footer: Marked("Worked out from \(FuelCharge.gallons(receipt.lines.reduce(0) { $0 + ($1.gallonThousandths ?? 0) })) gallons and the rates on that date. Fuel suppliers pay these, and the pump price covers them."),
                                    rows: fuel.map { c in .init(name: Marked(c.name), value: money(c.cents), details: [Marked("\(list(c.perGallon.map(FuelCharge.rate))) a gallon")], laws: rules.law(behind: c.id).map { [law($0)] } ?? []) }))
        }
        for (tax, price) in hidden { if let section = section(tax, priceCents: price, on: receipt.date) { r.sections.append(section) } }
        let named = engine.namedTaxes(in: receipt).map { tax in
            ReceiptResult.Row(name: Marked(tax.name), value: money(tax.cents),
                              details: [Marked("\(percent(Double(tax.ratePer100k) / 1000, digits: 2)) of \(money(tax.priceCents)), charged by \(rules.name(of: tax.jurisdictionID))")], laws: tax.laws.map(law))
        }
        if !named.isEmpty {
            r.sections.append(.init(title: Marked("Special taxes in the sales tax"), footer: Marked("Already counted in the sales tax above. Calculated from the rates on that date."), rows: named))
        }
        charges("Fees", "Fees are charged separately from sales tax.") { $0.id != FeeCheck.exciseID && $0.id != FeeCheck.driverSupportID }
        charges("DSO funding", "The state calls this \"DSO Funding\", paid by ride companies as \"TNC Contributions\". It is charged separately from sales tax.") { $0.id == FeeCheck.driverSupportID }

        r.lessCertain = b.unverifiedItems.map { Marked("How \(rules.name(of: $0.jurisdictionID)) treats \($0.category == .ride ? "rides" : $0.category.title.lowercased()) isn't confirmed.") }
            + b.weakRates.map { Marked("The rate for \(rules.name(of: $0.jurisdictionID)) \($0.confidence == .secondary ? "comes from a secondary source" : "isn't confirmed for this date").") }
        return r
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

    /// A tax the store's supplier paid, which no receipt shows.
    private func section(_ tax: HiddenTax, priceCents: Int, on date: TaxDate) -> ReceiptResult.Section? {
        guard let rate = tax.rate(on: date) else { return nil }
        func amount(_ r: HiddenTax.Rate) -> String { r.packCents.map(money) ?? percent(Double(r.ratePer100k ?? 0) / 1000, digits: 1) }
        let who = rules.jurisdictions.first { $0.id == tax.jurisdiction }.map { "The \($0.name) charges" } ?? "The state charges the wholesaler"
        let next = tax.nextRate(after: date).map { ", going to \(amount($0)) on \($0.from.short)" } ?? ""
        var details: [String] = []
        if let pack = rate.packCents {
            details.append("\(who) \(amount(rate)) for each pack of 20 cigarettes\(next). A carton of 10 packs is \(money(pack * 10)).")
        } else {
            details.append("The state charges the \(tax.payer ?? "distributor") \(amount(rate)) of \(tax.basis ?? "the manufacturer's list price")\(next).")
        }
        if let most = tax.mostCents(inPrice: priceCents, on: date) {
            details.append("Usually no more than about \(money(most)) of the \(money(priceCents)) price. It could be more if the supplier gave a discount or the store sold at a loss.")
        }
        if let note = rate.note { details.append(note) }
        let footer = (rate.packCents == nil ? "Receipts don't show \(tax.basis == nil ? "the list price" : "that amount"), so the exact amount isn't known and isn't in the total above. "
            : "The app doesn't count packs, so this isn't in the total above. ") + tax.footnote
        return .init(title: Marked(tax.jurisdiction == nil ? "Hidden in the price" : "City tax"), footer: Marked(footer),
                     rows: [.init(name: Marked(tax.name), value: rate.packCents == nil ? "Amount not shown" : "\(amount(rate)) a pack", details: details.map(Marked.init), laws: [law(tax.law(on: date))])])
    }

    // MARK: - The law and the votes behind a charge

    private func law(_ law: ChargeLaw) -> Law {
        var links = [Law.Link(title: "Source", url: law.reason.source)]
        if let url = law.explainedBy { links.append(.init(title: "Uber's explanation", url: url)) }
        let (votes, voteLinks) = rules.decision(for: law.reason).map(votes) ?? ([], [])
        return Law(text: [Marked((law.from.map { "Since \($0.short). " } ?? "") + "Brought about by \(law.reason.authority)." + (law.note.map { " " + $0 } ?? "")),
                          Marked("Alleged Purpose: \(law.reason.purpose)")],
                   links: links, votes: votes.map(Marked.init), voteLinks: voteLinks)
    }

    private func votes(_ d: Decision) -> ([String], [Law.Link]) {
        var text: [String] = [], links: [Law.Link] = []
        func link(_ title: String, _ url: String?) { if let url { links.append(.init(title: title, url: url)) } }
        func share(_ hundredths: Int) -> String { percent(Double(hundredths) / 100, digits: 2) }
        switch d.kind {
        case .legislature:
            if let house = d.house, let senate = d.senate {
                text.append("House \(house.yes)–\(house.no), Senate \(senate.yes)–\(senate.no)")
                if let yes = d.yesHundredths { text.append("Voters then approved it: \(share(yes)) yes, \(share(10_000 - yes)) no") }
                if let governor = d.signedBy { text.append("Signed by \(governor)") }
                if let sponsors = d.sponsors { text.append("Original sponsors: \(list(sponsors.originalNames))") }
                if let note = d.note { text.append(note) }
                link("House vote", house.source); link("Senate vote", senate.source); link("Original bill", d.sponsors?.source); link("Result", d.resultSource)
            } else {
                text.append("\(d.name): individual votes weren't found.")
                if let signed = rules.signedLaws.first(where: { $0.name == d.name }) { text.append("Signed by \(signed.governor)") }
            }
        case .voters:
            text.append(d.yesHundredths.map { "Voters: \(share($0)) yes, \(share(10_000 - $0)) no" } ?? "Voters approved this. The vote count wasn't found.")
            if d.yesHundredths != nil, d.count == .electionNight { text.append("Election-night count. The final count may differ slightly.") }
            if d.yesHundredths != nil, d.count == .reported { text.append("As reported, not checked against the certified count.") }
            if let by = d.placedBy { text.append(by == "a citizen petition" ? "Put on the ballot by a citizen petition." : "Put on the ballot by \(by).") }
            text.append("Voters decided this, not your state legislators.")
            link("Result", d.source); link("Vote to put it on the ballot", d.referral?.source)
        }
        return (text, links)
    }
}
