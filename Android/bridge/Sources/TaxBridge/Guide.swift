import Foundation
import TaxEngine

/// What first-time users see: the charges the state added, what they cost, the local changes, and who voted for them (GuideView).
extension Screen {
    /// The city page starts in the year Gov. Polis was elected. The rest of the app goes back to 2008.
    private static var cityStart: Int { 2018 }

    private var charges: [StateCharge] { rules.stateCharges ?? [] }
    private var allLaws: [StateLaw] { rules.stateLaws ?? [] }
    private var cities: [Place] { rules.places.filter { $0.partOf == nil && ($0.coverageFrom ?? rules.coverageFrom) <= rules.coverageFrom }.sorted { $0.name < $1.name } }
    private var perMonth: [String: Int] {
        ["gas": 40, "delivery": 4, "ride": 2, "bag": 10].merging(params.compactMapValues { Int($0) }.filter { key, _ in charges.contains { $0.id == key } }) { $1 }
    }

    func guide() -> Page {
        let last = 6, step = min(max(params["step"].flatMap { Int($0) } ?? 0, 0), last)
        var page = Page()
        page.sections = [welcome, lawHistory, added, yearly, city, theirVotes, finish][step]()
        (page.step, page.lastStep) = (step, last)
        page.next = step == 0 ? "Show me" : step < last ? "Next" : settings["guideSeen"] == "yes" ? "Done" : "Add my first receipt"
        return page
    }

    private func heading(_ title: String, _ text: String) -> Section { Section(isPlain: true, [.text(title, "title"), .text(text, "gray")]) }

    private func welcome() -> [Section] {
        let local = rules.localIncreases(through: today)
        return [Section(isPlain: true, [
            .logo, .text("Why does Colorado cost so much?", "big"), .text("Part of the answer was voted on at the State Capitol. More of it was approved close to home.", "large"),
            .text("Since 2008, state lawmakers have passed at least \(allLaws.count) laws that added or raised taxes, fees, surcharges and other charges on what you buy, drive or pay each month. \(allLaws.count { $0.year >= Self.cityStart }) of them came since \(Self.cityStart)."),
            .text("Local governments added more. In the \(cities.count) cities with a full history in this app, voters approved at least \(local.byVoters) local tax increases, and city councils approved \(local.byOfficials) without a new public vote."),
            .text("This short guide shows what they are, what they cost you, and who voted for them. Every fact links to its source.", "gray"),
        ])]
    }

    private func lawHistory() -> [Section] {
        let local = rules.localIncreases(through: today)
        return [heading("\(allLaws.count) state laws since 2008", "Each one added or raised a tax or fee. \(allLaws.count { $0.ballot != nil }) of them also needed voters to say yes.")]
            + Dictionary(grouping: allLaws, by: \.year).sorted { $0.key > $1.key }.map { year, laws in Section(String(year), laws.map(row)) }
            + [Section("Approved locally", footer: "The state list is what we could confirm, so there may be more. It leaves out income and property taxes, laws that only affect businesses, and laws that only restored a tax. A later page shows your city.",
                       [.text("In the \(cities.count) cities with a full history in this app, voters approved at least \(local.byVoters) local tax increases since 2008. City councils approved \(local.byOfficials) more without a new public vote. Counties and special districts are included.", "small")])]
    }

    /// One state law: what it did, its alleged purpose, the votes, and the source (StateLawRow).
    private func row(_ law: StateLaw) -> Element {
        let record = law.decision.flatMap { rules.decisions?[$0] }
        var rows: [Element] = [.text(law.name, "headline"), .text("\(law.summary ?? record?.summary ?? "").", "small"), .text("Alleged Purpose: \(law.purpose)", "faint")]
        rows.append(rules.votes(on: law).map { .text("House \($0.house.yes)–\($0.house.no), Senate \($0.senate.yes)–\($0.senate.no)", "small") } ?? .text("Final vote count not confirmed", "faint"))
        if let governor = law.signedBy ?? record?.signedBy { rows.append(.text("Signed by \(governor)", "small")) }
        if let ballot = law.ballot { rows.append(.text("Took effect after voters approved \(ballot)", "small")) }
        if let note = law.note ?? (law.ballot == nil ? record?.note : nil) { rows.append(.text(note, "faint")) }
        rows.append(.links([("Official record", law.source ?? record?.source)]))
        return .stack(rows)
    }

    private func added() -> [Section] {
        [heading("The newest everyday fees", "None of these existed before July 2022. Two of the laws on the previous page created them."),
         Section(charges.map { charge in
             let steps = rules.steps(of: charge).filter { $0.from <= today }
             let began = steps.first.map { steps.count > 1 ? "Started at \($0.cents)¢ on \($0.from.short)." : "Started \($0.from.short)." } ?? ""
             return .stack([.pair(charge.name, "\(rules.cents(for: charge, on: today))¢ a \(charge.unit)", style: "red"), .text(began, "small"), .text(charge.note, "faint"), .links([("Source", charge.source)])])
         }),
         Section("The laws behind them", allLaws.filter { law in charges.contains { $0.decision == law.decision } }.map(row))]
    }

    private func yearly() -> [Section] {
        let many = ["gallon": "gallons of gas", "delivery": "home deliveries", "ride": "Uber or Lyft rides", "bag": "store bags"]
        let one = ["gallon": "gallon of gas", "delivery": "home delivery", "ride": "Uber or Lyft ride", "bag": "store bag"]
        return [heading("What that costs you", "These numbers are only examples. Change them to match your typical month."),
                Section([.stack([.text(money(rules.yearlyCents(perMonth: perMonth, on: today)), "red"), .text("a year in fees that didn't exist before July 2022", "gray")])]),
                Section("Each month", footer: "An estimate at today's amounts. It assumes the store passes the charge on to you.", charges.map { charge in
                    let n = perMonth[charge.id] ?? 0
                    return .stepper("\(n) \((n == 1 ? one : many)[charge.unit] ?? charge.unit)", charge.id, n, by: charge.id == "gas" ? 5 : 1, detail: "\(rules.cents(for: charge, on: today))¢ each")
                })]
    }

    private func city() -> [Section] {
        let id = params["city"].flatMap { id in cities.contains { $0.id == id } ? id : nil } ?? "denver"
        let receipt = Receipt(date: today, placeID: id, lines: [.init(category: .general, cents: 100_00)], printedTaxCents: 0)
        var top: [Element] = [.pick("City", "city", id, cities.map { .init(id: $0.id, name: Marked($0.name)) })], sections: [Section] = []
        if let result = try? engine.compare(receipt, yearsAgo: today.year - Self.cityStart) {
            let year = result.earlierDate.year, changes = result.changes.filter { $0.cents != 0 }
            top.append(.stack([.text("Sales tax on $100", "faint"), .text("\(money(result.earlierTaxCents)) → \(money(result.currentTaxCents))", "title"), .text("\(year) to today", "faint")]))
            if let power = rules.buyingPower(since: year, on: today) { top.append(buyingPower(power)) }
            sections.append(Section("What changed the sales tax", footer: "Amounts are on a $100 purchase and include taxes that ended. Some goods, such as groceries, are taxed differently.",
                                    changes.isEmpty ? [.text("Nothing. The rate here is the same as in \(year).", "small")] : changes.map { change in
                .stack([.pair(change.reason?.heading ?? change.name, signed(change.cents), style: "medium")]
                    + (change.reason.map { [.text("\(change.effectiveOn.short). Brought about by \($0.authority).", "faint"), .links([("Source", $0.source)])] } ?? []))
            }))
        }
        return [heading("What changed in your city", "Local sales taxes changed too. These were mostly decided by voters, not the legislature."), Section(top)] + sections
    }

    private func theirVotes() -> [Section] {
        var ids: [String] = []
        for c in charges where !ids.contains(c.decision) { ids.append(c.decision) }
        let laws = ids.compactMap { id in rules.decisions?[id].map { (id: id, law: $0) } }
        let when = "extra a year, by my estimate"
        func yearly(_ used: [StateCharge]) -> Int { rules.yearlyCents(perMonth: perMonth, on: today) { c in used.contains { $0.id == c.id } } }
        func what(_ used: [StateCharge]) -> String {
            let names = ["gas": "gas", "delivery": "deliveries", "ride": "rides", "bag": "store bags"]
            return "in state fees on \(list(used.compactMap { names[$0.id] }))"
        }
        var sections = [heading("Did yours vote for it?", "Pick your districts. Your choice stays on this phone."), Section(districtPickers() + [Self.findDistrict])]
        for member in mine {
            var rows = laws.map { _, law in Element.stack(lawVote(law, member.id) + (law.vote(of: member.id) == .notInOffice ? [.text("Wasn't in the legislature", "faint")] : [])) }
            // Counts only the charges from laws this person backed.
            let backed = charges.filter { c in rules.decisions?[c.decision]?.isBacked(by: member.id) ?? false && perMonth[c.id] ?? 0 > 0 }
            let used = laws.map(\.id).filter { id in backed.contains { $0.decision == id } }
            if ThankYou(self, people: [member], laws: used, cents: yearly(backed), when: when, what: what(backed)) != nil {
                rows.append(.button("Make thank-you images", icon: "thanks", route: "thankYou", ["laws": used.joined(separator: separator), "people": member.id, "cents": String(yearly(backed)), "when": when, "what": what(backed)]))
            }
            sections.append(Section(member.title, rows))
        }
        let signed = rules.signedLaws.filter { law in charges.contains { $0.decision == law.id } }
        for governor in rules.governors.filter({ g in signed.contains { $0.governor == g } }) {
            let theirs = signed.filter { $0.governor == governor }, used = charges.filter { c in theirs.contains { $0.id == c.decision } && perMonth[c.id] ?? 0 > 0 }
            let thanked = theirs.filter { law in used.contains { $0.decision == law.id } }
            var rows: [Element] = [.text("Signed \(list(theirs.map(\.name))) into law.", "small")]
            if ThankYou(self, governorFor: thanked, cents: yearly(used), when: when, what: what(used)) != nil {
                rows.append(.button("Thank \(governor)", icon: "sign", route: "thankYou", ["signed": thanked.map(\.id).joined(separator: separator), "cents": String(yearly(used)), "when": when, "what": what(used)]))
            }
            sections.append(Section(governor, rows))
        }
        return sections
    }

    private func finish() -> [Section] {
        [heading("Now check your own receipts", "Scan a receipt to see who got the tax, whether it looks right, what changed, and who voted for it."),
         Section("Good to know", [
             .iconText("Your receipts and choices stay on this phone.", "lock"),
             .iconText("This app covers sales and excise taxes, Specific Ownership Tax, fees, surcharges and other charges, and shows national inflation for comparison. Housing, insurance and wages also drive the cost of living, and it doesn't measure those.", "chart"),
             .iconText("Covers all of Colorado. Rates go back to 2008 in \(list(cities.map(\.name))), and to 2022 everywhere else.", "map"), .iconText("To see this guide again, tap the people icon.", "people"),
         ])]
    }
}
