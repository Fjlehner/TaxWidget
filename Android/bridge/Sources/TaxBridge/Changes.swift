import Foundation
import TaxEngine

/// What changes for one city in a year. The app shows next year's changes from November on.
struct YearOfChanges {
    let screen: Screen, place: Place
    let year: Int
    let list: [UpcomingChange]

    var start: TaxDate { TaxDate("\(year - 1)-12-31")! }
    var end: TaxDate { TaxDate("\(year)-12-31")! }

    init?(_ screen: Screen, placeID: String) {
        guard let place = screen.rules.place(placeID) else { return nil }
        (self.screen, self.place) = (screen, place)
        year = screen.today.month >= 11 ? screen.today.year + 1 : screen.today.year
        list = (try? screen.engine.changes(in: placeID, after: TaxDate("\(year - 1)-12-31")!, through: TaxDate("\(year)-12-31")!)) ?? []
    }

    var dates: [TaxDate] { Set(list.map(\.from)).sorted() }
    var nextDate: TaxDate? { dates.first { $0 > screen.today } }
    func on(_ date: TaxDate) -> [UpcomingChange] { list.filter { $0.from == date } }

    /// Sales tax on $100 at the start of the year, then after each date that changes it.
    var salesTax: [(date: TaxDate, cents: Int)] {
        let receipt = Receipt(date: end, placeID: place.id, lines: [.init(category: .general, cents: 100_00)], printedTaxCents: 0)
        guard let c = try? screen.engine.compare(receipt, to: start) else { return [] }
        var cents = c.earlierTaxCents, steps = [(date: start, cents: cents)]
        for date in dates {
            let more = c.changes.filter { $0.effectiveOn == date }.reduce(0) { $0 + $1.cents }
            if more != 0 { cents += more; steps.append((date, cents)) }
        }
        return steps
    }
    func salesTaxChange(on date: TaxDate) -> Int { on(date).reduce(0) { if case .salesTax(let cents, .general, _) = $1.amount { $0 + cents } else { $0 } } }

    /// Notifications can't strike out words, so this uses only official names and never says "fee" on its own.
    func reminder(_ date: TaxDate) -> String {
        let more = salesTaxChange(on: date)
        var parts: [String] = []
        if more != 0 { parts.append("\(place.name) sales tax: \(money(abs(more))) \(more > 0 ? "more" : "less") on every $100.") }
        let others = on(date).compactMap { change -> String? in
            if case .salesTax(_, let category, _) = change.amount { return category == .general ? nil : "sales tax on \(category.title.lowercased())" }
            return change.name
        }
        if !others.isEmpty { parts.append("\(more != 0 ? "Also changing" : "Changing"): \(TaxBridge.list(others)).") }
        return "From \(date.short). " + parts.joined(separator: " ")
    }
}

extension UpcomingChange {
    var heading: String { if case .salesTax = amount { reason?.heading ?? name } else { name } }

    var amountText: String {
        switch amount {
        case .salesTax(let cents, let category, _): signed(cents) + " on $100" + (category == .general ? "" : " of \(category.title.lowercased())")
        case .each(let was, let now, let unit): "\(Self.small(was)) to \(Self.small(now)) a \(unit == "gallon" ? "gallon of gas" : unit)"
        case .share(let was, let now): "\(Self.rate(was)) to \(Self.rate(now)) of the manufacturer's list price"
        case .notAnnounced(let cents, let unit): "Now \(Self.small(cents)) a \(unit). New amount not published yet."
        }
    }
    /// The amount without the details the full list gives.
    var shortAmount: String {
        switch amount {
        case .each(let was, let now, let unit): "\(Self.small(was)) to \(Self.small(now)) a \(unit)"
        case .share(let was, let now): "\(Self.rate(was)) to \(Self.rate(now))"
        case .notAnnounced: "New amount not published yet"
        case .salesTax: amountText
        }
    }
    var note: String? {
        switch amount {
        case .salesTax(_, _, true): "Your city may tax it too. That isn't confirmed yet."
        case .notAnnounced: "The state must publish it by April 15."
        case .each(_, _, "gallon"), .each(_, _, "pack"), .share: "It's part of the price, so receipts don't show it."
        default: nil
        }
    }
    private static func small(_ cents: Int) -> String { cents < 100 ? "\(cents)¢" : money(cents) }
    private static func rate(_ r: Int) -> String { percent(Double(r) / 1000, digits: 1) }
}

extension Screen {
    /// The cities to choose from. Shopping centers change with their city.
    private var cities: [Place] { rules.places.filter { $0.localFees == nil }.sorted { $0.name < $1.name } }

    /// The person's choice, or else the city on most of their receipts.
    var cityID: String {
        if let chosen = settings["changesCity"], cities.contains(where: { $0.id == chosen }) { return chosen }
        let ids = forms.compactMap(\.placeID).compactMap { id -> String? in
            guard let place = rules.place(id), place.localFees != nil else { return id }
            return cities.first { $0.jurisdictions == place.jurisdictions }?.id
        }
        return Dictionary(ids.map { ($0, 1) }, uniquingKeysWith: +).max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? "denver"
    }

    /// The home screen's warning about the next change (NextChangeRow).
    func nextChange(_ changes: YearOfChanges) -> Element {
        var rows: [Element] = []
        if let next = changes.nextDate {
            let list = changes.on(next), more = changes.salesTaxChange(on: next)
            rows.append(.text("Coming \(next.short) in \(changes.place.name)", "headline"))
            for change in list { rows += [.text(change.heading, "small"), .text(change.shortAmount, "faint")] }
            // Several sales tax changes at once also need their total.
            if list.filter({ if case .salesTax(_, .general, _) = $0.amount { true } else { false } }).count > 1, more != 0 {
                rows.append(.text("Sales tax in all: \(money(abs(more))) \(more > 0 ? "more" : "less") on $100", "smallStrong"))
            }
        } else {
            rows = [.text("What changed in \(changes.year)", "headline"), .text("\(changes.place.name) and all of Colorado", "faint")]
        }
        var go = Element.go("", "changes", icon: "soon")
        go.rows = rows
        return go
    }

    /// ChangesView.
    func changes() -> Page? {
        guard let changes = YearOfChanges(self, placeID: cityID) else { return nil }
        let steps = changes.salesTax
        var tax: [Element] = [.text("Sales tax on $100", "faint")] + steps.enumerated().map { i, step in
            .pair(i == 0 ? "End of \(changes.year - 1)" : step.date.short, money(step.cents), style: i == steps.count - 1 ? "largeValue" : "plainValue")
        }
        if steps.count == 1 { tax.append(.text("No change is known for \(changes.year).", "gray")) }
        var top: [Element] = [.pick("City", "changesCity", cityID, saves: true, cities.map { .init(id: $0.id, name: Marked($0.name)) }), .stack(tax)]

        // The same purchases at the later rates.
        let yours = engine.reprice(forms.compactMap(\.receipt), from: changes.start, to: changes.end), more = yours.after - yours.before
        if yours.count > 0, more != 0 {
            top.append(.stack([.text("Your \(yours.count == 1 ? "receipt" : "\(yours.count) receipts") at the end-of-\(changes.year) rates", "faint"), .text("\(money(abs(more))) \(more > 0 ? "more" : "less") sales tax", "title2"),
                               .text("Compared with the end of \(changes.year - 1), for the same items at the same prices.", "faint")]))
        }
        top.append(.go("Each tax and its exemptions", "localTaxes"))
        let isOn = settings["alerts"] == "yes"
        var page = Page(title: "Tax changes", sections: [
            Section(top), Section(footer: "A notification a week before and the day before, for this city and statewide changes.", [.toggle("Remind me before a change", "alerts", isOn: isOn, to: isOn ? "" : "yes", saves: true)]),
        ])
        for date in changes.dates {
            page.sections.append(Section("\(date <= today ? "Since" : "Starting") \(date.short)", changes.on(date).map { change in
                var rows: [Element] = [.text(change.heading, "smallMedium"), .text(change.amountText, "headline")]
                if let note = change.note { rows.append(.text(note, "faint")) }
                if let reason = change.reason {
                    rows += [.text("Brought about by \(reason.authority).", "small"), .text("Alleged Purpose: \(reason.purpose)", "small"), .links([("Source", reason.source)])] + decision(reason, thanksFor: change.heading, paidCents: 0)
                } else { rows.append(.text("Reason not confirmed.", "small")) }
                return .stack(rows)
            }))
        }
        page.sections.append(Section(isPlain: true, [.text("Changes known on \(rules.updated.short). More could be announced. This covers taxes on purchases, not income or property tax.", "note")]))
        return page
    }

    /// Who charges sales tax in the chosen city, how much, and what the state says each one leaves out (LocalTaxesView).
    func localTaxes() -> Page? {
        guard let changes = YearOfChanges(self, placeID: cityID) else { return nil }
        // Next year's rates once the app looks ahead to them.
        let place = changes.place, date = max(today, TaxDate("\(changes.year)-01-01")!), taxes = engine.taxes(in: place.id, on: date)
        let used = Set(taxes.flatMap { $0.exemptions ?? [] }.map(\.letter))
        return Page(title: "Taxes in \(place.name)", sections: [
            Section("On \(date.short)", footer: place.areaNote, taxes.map { tax in
                .stack([.pair(tax.name, tax.rateText), .text(tax.exemptionText, "faint")] + (tax.isUnconfirmed ? [.text("The rate isn't confirmed for this date.", "faint")] : []))
            }),
            Section("Exemption letters", footer: TaxRules.exemptionNote, (rules.exemptionLabels ?? []).filter { used.contains($0.letter) }.map { .text("\($0.letter) – \($0.label)") } + [.links([("Source", TaxRules.exemptionSource)])]),
        ])
    }

    struct Reminders: Encodable {
        /// `day` is when to send it, at 9 in the morning.
        struct One: Encodable { let id: String, day: String, title: String, text: String }
        var list: [One] = []
    }

    /// A week before and the day before each change. Empty when reminders are off.
    func reminders() -> Reminders {
        guard settings["alerts"] == "yes", let changes = YearOfChanges(self, placeID: cityID) else { return Reminders() }
        return Reminders(list: changes.dates.flatMap { date in
            [7, 1].compactMap { days in
                guard let day = date.daysEarlier(days), day >= today else { return nil }
                return .init(id: "\(date)-\(days)", day: day.description, title: days == 1 ? "Taxes change tomorrow" : "Taxes change in a week", text: changes.reminder(date))
            }
        })
    }
}

extension TaxDate {
    func daysEarlier(_ days: Int) -> TaxDate? {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let date = utc.date(from: DateComponents(year: year, month: month, day: day, hour: 12)).flatMap({ utc.date(byAdding: .day, value: -days, to: $0) }) else { return nil }
        let c = utc.dateComponents([.year, .month, .day], from: date)
        return TaxDate(String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!))
    }
}
