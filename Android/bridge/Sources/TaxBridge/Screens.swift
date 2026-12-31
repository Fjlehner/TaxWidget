import Foundation
import TaxEngine

/// Everything one screen needs. Each function describes a screen or part of one, following the iPhone view it names.
struct Screen {
    let bridge: Bridge
    let forms: [Form]
    let params: [String: String], settings: [String: String]
    let today: TaxDate

    var rules: TaxRules { bridge.rules }
    var engine: TaxEngine { bridge.engine }

    func page(_ route: String) -> Page? {
        switch route {
        case "home": home()
        case "receipt": params["index"].flatMap { Int($0) }.flatMap { forms.indices.contains($0) ? receipt(forms[$0]) : nil }
        case "months": months()
        case "period": period()
        case "taxes": taxes()
        case "shareTaxes": shareTaxes()
        case "changes": changes()
        case "localTaxes": localTaxes()
        case "legislators": legislators()
        case "record": record()
        case "thanks": thankAll()
        case "thankYou": thankYou()
        case "guide": guide()
        case "backup": backup()
        default: nil
        }
    }

    // MARK: Totals (RunningTotal, TotalsView)

    struct Total {
        var receipts = 0, cents = 0, feeCents = 0
        var shares: [TaxShare] = []
        var label = ""
    }

    func total(_ forms: [Form]) -> Total {
        var cents: [String: Int] = [:], known: [String: TaxShare] = [:], t = Total(receipts: forms.count)
        func add(_ s: TaxShare) { cents[s.jurisdictionID, default: 0] += s.cents; known[s.jurisdictionID] = s }
        for form in forms {
            form.receipt.flatMap { try? engine.breakdown(of: $0) }?.shares.forEach(add)
            for (id, amount) in [(FeeCheck.exciseID, form.exciseCents), (FeeCheck.driverSupportID, form.driverSupportCents)] + FeeCheck.otherChargeIDs.map({ ($0, form.feeCents[$0] ?? 0) }) where amount > 0 {
                add(TaxShare(jurisdictionID: id, name: rules.name(of: id), kind: .state, cents: amount))
            }
            let fuel = bridge.fuel(form)
            for c in fuel where c.kind != .fee && c.cents > 0 { add(TaxShare(jurisdictionID: c.id, name: c.name, kind: .state, cents: c.cents)) }
            t.feeCents += form.allFeeCents + fuel.reduce(0) { $0 + ($1.kind == .fee ? $1.cents : 0) }
            t.cents += bridge.paid(form)
        }
        t.shares = known.values.map { TaxShare(jurisdictionID: $0.jurisdictionID, name: $0.name, kind: $0.kind, cents: cents[$0.jurisdictionID]!) }.sorted { ($0.cents, $1.name) > ($1.cents, $0.name) }
        t.label = chargesLabel(hasExcise: cents.keys.contains { $0 == FeeCheck.exciseID || FuelTax.shareIDs.contains($0) }, hasFees: t.feeCents != 0, hasDriverSupport: cents[FeeCheck.driverSupportID] != nil,
                               hasOther: FeeCheck.otherChargeIDs.contains { cents[$0] != nil }).capitalizedFirst
        return t
    }

    func shares(_ t: Total) -> [Share] { t.shares.map(share) + (t.feeCents != 0 ? [Share(name: Marked("Fees"), color: "yellow", cents: t.feeCents, amount: money(t.feeCents))] : []) }

    func chargesLabel(hasExcise: Bool, hasFees: Bool, hasDriverSupport: Bool, hasOther: Bool) -> String {
        let parts = [hasExcise ? "taxes" : "sales tax"] + (hasFees ? ["fees"] : []) + (hasDriverSupport ? ["DSO funding"] : []) + (hasOther ? ["state charges"] : [])
        return parts.count > 1 ? parts.dropLast().joined(separator: ", ") + " and " + parts[parts.count - 1] : parts[0]
    }

    func share(_ s: TaxShare) -> Share {
        let color = switch s.kind {
        case .state where FuelTax.shareIDs.contains(s.jurisdictionID): s.jurisdictionID == "co-fuel-tax" ? "blue" : s.jurisdictionID == "us-fuel-tax" ? "gray" : "green"
        case .state: s.jurisdictionID == FeeCheck.exciseID ? "red" : s.jurisdictionID == FeeCheck.driverSupportID || FeeCheck.otherChargeIDs.contains(s.jurisdictionID) ? "brown" : "indigo"
        case .county: "orange"
        case .city: "teal"
        case .specialDistrict: ["rtd": "pink", "pprta": "pink", "scfd": "purple", "football-stadium": "brown", "rfta-aspen": "pink", "aspen-fire": "green",
                                "west-metro-fire": "green", "early-childhood": "purple"][s.jurisdictionID] ?? "gray"
        }
        return Share(name: Marked(s.name), color: color, cents: s.cents, amount: money(s.cents))
    }

    // MARK: Personal and small business (UsePicker)

    /// The chosen receipts, or all once the last one of that kind is gone.
    var chosenUse: ReceiptUse { (params["use"].flatMap(ReceiptUse.init) ?? .all).ifOffered(forms.map { $0.isBusiness == true }) }
    /// The receipts that reports and images cover.
    var chosenForms: [Form] { let use = chosenUse; return forms.filter { use.includes(isBusiness: $0.isBusiness == true) } }

    /// Only shows once a receipt is tagged small business.
    func usePicker() -> [Element] {
        let choices = ReceiptUse.choices(forms.map { $0.isBusiness == true })
        return choices.isEmpty ? [] : [.pick("Receipts", "use", chosenUse.rawValue, choices.map { .init(id: $0.rawValue, name: Marked($0 == .all ? "Both" : $0.title)) })]
    }

    private func totals(_ shown: [Form], _ period: Period) -> [Element] {
        let t = total(shown)
        return [.stack([.text("\(t.label) on \(chosenUse.receipts(t.receipts))\(period == .all ? "" : " in \(period.title)")", "faint"), .text(money(t.cents), "big")])] + Element.split(shares(t))
    }

    // MARK: Home (HomeView)

    func placeAndDate(_ form: Form) -> String { [rules.place(form.placeID)?.name, form.date?.short, form.isBusiness == true ? ReceiptUse.business.title : nil].compactMap { $0 }.joined(separator: " · ") }

    private func receiptRows(_ period: Period) -> [Element] {
        let use = chosenUse
        return forms.enumerated().filter { period.contains($1.date) && use.includes(isBusiness: $1.isBusiness == true) }.map { i, form in
            let verdict = form.receipt.flatMap { try? engine.breakdown(of: $0) }?.verdict
            var row = Element.go(form.merchant.isEmpty ? "Receipt" : form.merchant, "receipt", ["index": String(i)], detail: placeAndDate(form), value: money(bridge.paid(form)))
            if form.taxIsEstimated == true { row.style = "estimated" }
            if verdict == .higher || verdict == .lower { row.isOn = false }
            return row
        }
    }

    /// The chosen period, or all time once its last receipt is gone.
    private var chosenPeriod: Period {
        let p = Period(params["period"])
        return chosenForms.contains { p.contains($0.date) } ? p : .all
    }

    private func periodPicker(_ chosen: Period) -> Element {
        let months = Set(chosenForms.compactMap(\.date).map { $0.year * 12 + $0.month - 1 }).sorted(by: >).map { Period.month($0 / 12, $0 % 12 + 1) }
        return .pick("Show", "period", chosen.id, [.init(id: "all", name: Marked("All time"))] + months.map { .init(id: $0.id, name: Marked($0.title), group: "Months") }
            + years.map { .init(id: String($0), name: Marked(String($0)), group: "Years") })
    }
    private var years: [Int] { Set(chosenForms.compactMap { $0.date?.year }).sorted(by: >) }

    private func home() -> Page {
        let period = chosenPeriod, use = chosenUse.rawValue
        var page = Page(title: "TaxWidget")
        if let changes = YearOfChanges(self, placeID: cityID), !changes.list.isEmpty { page.sections.append(Section([nextChange(changes)])) }
        page.sections += [
            Section([periodPicker(period)] + usePicker() + totals(chosenForms.filter { period.contains($0.date) }, period) + [
                .go("What each tax cost you", "taxes", ["period": period.id, "use": use]), .go("Month by month", "months", ["use": use]), .go("Thank your politicians", "thanks", ["use": use]),
            ]),
            Section("Receipts", receiptRows(period)),
            Section([.go("Back up and restore", "backup"), .links([("Troubleshooting", Self.pages + "TROUBLESHOOTING.md")]),
                     .links([("Contact the developer", Self.pages + "PRIVACY-Android.md#contacting-the-developer")]), .links([("Privacy policy", Self.pages + "PRIVACY-Android.md")])]),
        ]
        return page
    }
    static let pages = "https://github.com/Fjlehner/TaxWidget-privacy/blob/main/"

    // MARK: Month by month (MonthsView, PeriodView)

    private func months() -> Page {
        let use = chosenUse, forms = chosenForms
        let year = params["year"].flatMap { Int($0) }.flatMap { years.contains($0) ? $0 : nil } ?? years.first ?? today.year
        let months = (1...12).map { m in (number: m, total: total(forms.filter { Period.month(year, m).contains($0.date) })) }
        let all = total(forms.filter { $0.date?.year == year }), undated = forms.filter { $0.date == nil }.count
        var top: [Element] = usePicker() + (years.count > 1 ? [.pick("Year", "year", String(year), years.map { .init(id: String($0), name: Marked(String($0))) })] : [])
        top.append(.stack([.text("\(all.label)\(use.onReceipts) in \(year)", "faint"), .text(money(all.cents), "big")]))
        top.append(.chart(months.map { .init(name: monthNames[$0.number - 1], letter: String(monthNames[$0.number - 1].prefix(1)), cents: $0.total.cents, amount: money($0.total.cents)) }))
        return Page(title: "Month by month", sections: [
            Section(footer: "By the date on each receipt." + (undated > 0 ? " \(undated == 1 ? "1 receipt has" : "\(undated) receipts have") no date, so \(undated == 1 ? "it's" : "they're") only in the all-time total." : ""), top),
            Section("Months", months.reversed().filter { $0.total.receipts > 0 }.map { m in
                .go(monthNames[m.number - 1], "period", ["period": Period.month(year, m.number).id, "use": use.rawValue], detail: use.receipts(m.total.receipts), value: money(m.total.cents))
            }),
        ])
    }

    private func period() -> Page {
        let p = Period(params["period"])
        return Page(title: p.title, sections: [Section(totals(chosenForms.filter { p.contains($0.date) }, p) + [.go("What each tax cost you", "taxes", ["period": p.id, "use": chosenUse.rawValue])]), Section("Receipts", receiptRows(p))])
    }

    // MARK: What each tax cost you (TaxReport, TaxesView, ShareTaxesView)

    struct Report {
        let total: Total, paid: PaidByTax
        /// Tax that couldn't be tied to a law, and how many receipts it's from.
        let unsorted: Int, unsortedCount: Int
        /// "At least" when older increases can't be separated, or some tax couldn't be sorted.
        let addedText: String
    }
    private var start: String { String(rules.coverageFrom.year) }

    private func report(_ shown: [Form]) -> Report {
        let paid = engine.paidByTax(on: shown.compactMap(\.receipt))
        // Receipts missing a date, city or tax can't be split at all, but their charges are still in the total.
        let unread = shown.filter { $0.receipt == nil && bridge.paid($0) != 0 }
        let unsorted = paid.unsortedCents + unread.reduce(0) { $0 + bridge.paid($1) }
        let hasGaps = unsorted != 0 || paid.older.contains { $0.from.map { $0 > rules.coverageFrom } ?? false }
        return Report(total: total(shown), paid: paid, unsorted: unsorted, unsortedCount: paid.unsortedReceipts + unread.count, addedText: "\(hasGaps ? "At least " : "")\(money(paid.addedCents))")
    }
    private func title(_ line: PaidByTax.Line) -> String { line.officialName ?? line.law?.reason.heading ?? "A change by \(line.charger ?? "a government")" }
    private func dollars(_ cents: Int) -> String { (cents < 0 ? "−" : "") + money(abs(cents)) }

    private func taxes() -> Page {
        let period = chosenPeriod, use = chosenUse, r = report(chosenForms.filter { period.contains($0.date) }), paid = r.paid
        var top: [Element] = [.text("\(r.total.label)\(use.onReceipts)\(period == .all ? "" : " in \(period.title)")", "faint"), .text(money(r.total.cents), "big")]
        if paid.addedCents > 0 { top.append(.text("\(r.addedText) of it comes from taxes added since \(start).")) }
        var page = Page(title: "What each tax cost you", sections: [Section([periodPicker(period)] + usePicker() + [.stack(top)] + (r.total.cents > 0 ? [.button("Share as images", icon: "share", route: "shareTaxes", ["period": period.id, "use": use.rawValue])] : []))])
        if !paid.added.isEmpty {
            page.sections.append(Section("Added since \(start)", footer: "The most expensive first. Sales tax amounts are calculated from the rates on each receipt's date.", paid.added.map { line in
                .stack([.pair(title(line), dollars(line.cents), style: "headline")] + (line.cents < 0 ? [.text("This change lowered your tax.", "faint")] : [])
                    + (line.law.map { law($0, paidCents: 0) } ?? [.text("\(line.from.map { "Since \($0.short). " } ?? "")Reason not confirmed.", "small")]))
            }))
        }
        if !paid.centers.isEmpty {
            page.sections.append(Section("Shopping center charges", footer: "Added by the shopping center, not by a tax law in this app.", paid.centers.map { .pair($0.officialName ?? $0.id, money($0.cents)) }))
        }
        // Records for some places begin later, so their rates are kept apart.
        for from in Set(paid.older.compactMap(\.from)).sorted() {
            let isLate = from > rules.coverageFrom
            page.sections.append(Section(isLate ? "Rates before \(from.short)" : "Older rates",
                                         footer: isLate ? "The app's records for these cities or shopping centers begin \(from.short), so any earlier increases are included here."
                                             : "What the tax rates already in place at the start of \(start), when the app's records begin, still cost you.",
                                         paid.older.filter { $0.from == from }.map { .pair($0.charger ?? $0.id, money($0.cents)) }))
        }
        if r.unsorted != 0 {
            page.sections.append(Section(footer: "From \(count(r.unsortedCount, "receipt")) with no date or city, or with sales tax that doesn't clearly match the rates.", [.pair("Not broken down", money(r.unsorted))]))
        }
        return page
    }

    private func shareTaxes() -> Page {
        let period = chosenPeriod, use = chosenUse, r = report(chosenForms.filter { period.contains($0.date) }), added = r.paid.added
        let usual = Set(added.prefix(6).map(\.id)), flipped = Set((params["flipped"] ?? "").parts)
        func isNamed(_ id: String) -> Bool { usual.contains(id) != flipped.contains(id) }
        let cards = taxCards(r, named: added.filter { isNamed($0.id) }, period: period, use: use)
        var page = Page(title: "Share the report", sections: [Section(isPlain: true, [.cards(cards)] + note("The names of cities and counties hint at where you live or shop. The images never show stores, dates or items.", cards))])
        if !added.isEmpty {
            page.sections.append(Section("Named on the images", footer: "Anything you turn off is counted under other changes, so the images still add up.", added.map { line in
                .toggle(title(line), "flipped", isOn: isNamed(line.id), to: flipped.symmetricDifference([line.id]).sorted().joined(separator: separator), detail: dollars(line.cents))
            }))
        }
        return page
    }

    private func taxCards(_ r: Report, named: [PaidByTax.Line], period: Period, use: ReceiptUse) -> [Card] {
        let span = switch period { case .all: ""; case .year: " in one year"; case .month: " in one month" }
        let pages = named.pages(ofAtMost: 3), source = Card.Part.text("Sales tax amounts are calculated from published rates.", 11, color: "soft", lines: 1)
        let centers = r.paid.centers.reduce(0) { $0 + $1.cents }, older = r.paid.older.reduce(0) { $0 + $1.cents }
        var rows: [Card.Part] = []
        if r.paid.addedCents != 0 { rows.append(.row("Taxes added since \(start)", dollars(r.paid.addedCents), bold: true)) }
        if centers != 0 { rows.append(.row("Shopping center charges", dollars(centers), gap: 10)) }
        if older != 0 { rows.append(.row("Older sales tax rates", dollars(older), gap: 10)) }
        if r.unsorted != 0 { rows.append(.row("Not broken down", dollars(r.unsorted), gap: 10)) }
        let first = Card(top: [.text("What Colorado taxes cost \(use.payer)", 29, bold: true)],
                         parts: [.text(money(r.total.cents), 60, bold: true, color: "gold", lines: 1, gap: 6), .text("on \(use.receipts(r.total.receipts))\(span)", bold: true), .space] + rows + [.space, source, .rule],
                         page: pages.isEmpty ? nil : "1 of \(pages.count + 1)")
        let others = r.paid.addedCents - named.reduce(0) { $0 + $1.cents }, hidden = r.paid.added.count - named.count
        return [first] + pages.enumerated().map { i, lines in
            var rows = lines.enumerated().map { n, line in
                Card.Part.row(title(line), dollars(line.cents), detail: line.law.flatMap { rules.decision(for: $0.reason) }.map(decided), bold: true, gap: n == 0 ? 0 : 12)
            }
            if i == pages.count - 1, hidden > 0 { rows.append(.row("\(hidden) other \(hidden == 1 ? "change" : "changes") since \(start)", dollars(others), gap: 12)) }
            return Card(top: [.text("Colorado taxes added since \(start)", 22, bold: true), .text("What they cost \(use.payer)\(span)", 15, gap: 2)], parts: [.space] + rows + [.space, source, .rule], page: "\(i + 2) of \(pages.count + 1)")
        }
    }

    /// Who decided on it, in a few words.
    private func decided(_ d: Decision) -> String {
        d.kind == .legislature ? "\(d.name), passed by the legislature" + (d.yesHundredths == nil ? "" : ", then approved by voters") : "Approved by voters"
    }

    func note(_ text: String, _ cards: [Card]) -> [Element] { [.text(text + (cards.count > 4 ? " X allows 4 images in one post." : ""), "note")] }

    // MARK: Back up and restore (BackupView)

    private func backup() -> Page {
        var page = Page(title: "Back up and restore")
        if !forms.isEmpty {
            page.sections.append(Section(footer: "Puts \(count(forms.count, "receipt")) in a file, where you choose. The file lists stores, dates and items, plus your city and districts, and isn't locked with a password. It has no photos.",
                                         [.button("Save a backup", icon: "save", route: "saveBackup")]))
        }
        page.sections.append(Section(footer: "Adds the receipts in a backup to the ones already here. Receipts you already have aren't added twice. A backup from the iPhone app works too.", [.button("Restore a backup", icon: "restore", route: "openBackup")]))
        return page
    }

    // MARK: Home screen widget (RunningTotalView)

    struct WidgetTotals: Encodable {
        struct One: Encodable { let label: Marked, total: String, receipts: String; let shares: [Share], rows: [Share] }
        var all: One?
        /// By "2026" and "2026-12". Only this month and year onward, since the widget never looks back.
        var periods: [String: One] = [:]
        /// The same for "personal" and "business" receipts alone.
        var byUse: [String: WidgetTotals]?
    }

    func widget() -> WidgetTotals {
        var result = widget(.all)
        result.byUse = [ReceiptUse.personal.rawValue: widget(.personal), ReceiptUse.business.rawValue: widget(.business)]
        return result
    }

    private func widget(_ use: ReceiptUse) -> WidgetTotals {
        let forms = forms.filter { use.includes(isBusiness: $0.isBusiness == true) }
        func one(_ forms: [Form]) -> WidgetTotals.One? {
            let t = total(forms), shown = t.shares.count > 4 ? 3 : 4, rest = t.shares.dropFirst(shown).reduce(0) { $0 + $1.cents }
            guard t.receipts > 0 else { return nil }
            var rows = t.shares.prefix(shown).map(share)
            if rest != 0 { rows.append(Share(name: Marked("Others"), color: "gray", cents: rest, amount: money(rest))) }
            if t.feeCents != 0 { rows.append(Share(name: Marked("Fees"), color: "yellow", cents: t.feeCents, amount: money(t.feeCents))) }
            return .init(label: Marked(t.label), total: money(t.cents), receipts: use.receipts(t.receipts), shares: shares(t), rows: rows)
        }
        var result = WidgetTotals(all: one(forms))
        let dates = forms.compactMap(\.date)
        for y in Set(dates.map(\.year)) where y >= today.year { result.periods[String(y)] = one(forms.filter { $0.date?.year == y }) }
        for key in Set(dates.filter { ($0.year, $0.month) >= (today.year, today.month) }.map { $0.year * 12 + $0.month - 1 }) {
            let p = Period.month(key / 12, key % 12 + 1)
            result.periods[p.id] = one(forms.filter { p.contains($0.date) })
        }
        return result
    }
}
