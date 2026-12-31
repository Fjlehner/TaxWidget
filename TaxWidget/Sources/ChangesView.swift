import SwiftUI
import TaxEngine
import UserNotifications

/// What changes for one city in a year. The app shows next year's changes from November on.
struct YearOfChanges {
    static let cityKey = "changesCity"

    let place: Place
    let year: Int
    let list: [UpcomingChange]
    private let today: TaxDate

    var start: TaxDate { TaxDate("\(year - 1)-12-31")! }
    var end: TaxDate { TaxDate("\(year)-12-31")! }

    init?(placeID: String, today: TaxDate = MyLegislators.today) {
        guard let place = taxEngine.rules.place(placeID) else { return nil }
        self.place = place
        self.today = today
        year = today.month >= 11 ? today.year + 1 : today.year
        list = (try? taxEngine.changes(in: placeID, after: TaxDate("\(year - 1)-12-31")!, through: TaxDate("\(year)-12-31")!)) ?? []
    }

    /// Next year's rates once the app looks ahead to them.
    var firstDay: TaxDate { max(today, TaxDate("\(year)-01-01")!) }
    var dates: [TaxDate] { Set(list.map(\.from)).sorted() }
    var nextDate: TaxDate? { dates.first { $0 > today } }
    func on(_ date: TaxDate) -> [UpcomingChange] { list.filter { $0.from == date } }
    func hasStarted(_ date: TaxDate) -> Bool { date <= today }

    /// Sales tax on $100 at the start of the year, then after each date that changes it.
    var salesTax: [(date: TaxDate, cents: Int)] {
        let receipt = Receipt(date: end, placeID: place.id, lines: [.init(category: .general, cents: 100_00)], printedTaxCents: 0)
        guard let c = try? taxEngine.compare(receipt, to: start) else { return [] }
        var cents = c.earlierTaxCents, steps = [(date: start, cents: cents)]
        for date in dates {
            let more = c.changes.filter { $0.effectiveOn == date }.reduce(0) { $0 + $1.cents }
            if more != 0 { cents += more; steps.append((date, cents)) }
        }
        return steps
    }
    func salesTaxChange(on date: TaxDate) -> Int {
        on(date).reduce(0) { if case .salesTax(let cents, .general, _) = $1.amount { $0 + cents } else { $0 } }
    }

    /// The cities to choose from. Shopping centers change with their city.
    static var cities: [Place] { taxEngine.rules.places.filter { $0.localFees == nil }.sorted { $0.name < $1.name } }

    /// The person's choice, or else the city on most of their receipts.
    static func cityID(chosen: String, forms: [ReceiptForm]) -> String {
        if cities.contains(where: { $0.id == chosen }) { return chosen }
        let ids = forms.compactMap(\.placeID).compactMap { id -> String? in
            guard let place = taxEngine.rules.place(id), place.localFees != nil else { return id }
            return cities.first { $0.jurisdictions == place.jurisdictions }?.id
        }
        let counts = Dictionary(ids.map { ($0, 1) }, uniquingKeysWith: +)
        return counts.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? "denver"
    }
}

extension UpcomingChange {
    var heading: String {
        switch amount {
        case .salesTax: reason?.heading ?? name
        default: name
        }
    }

    var amountText: String {
        switch amount {
        case .salesTax(let cents, let category, _):
            (cents > 0 ? "+" : "−") + abs(cents).dollars + " on $100" + (category == .general ? "" : " of \(category.title.lowercased())")
        case .each(let was, let now, let unit): "\(Self.small(was)) to \(Self.small(now)) a \(unit == "gallon" ? "gallon of gas" : unit)"
        case .share(let was, let now): "\(Self.percent(was)) to \(Self.percent(now)) of the manufacturer's list price"
        case .notAnnounced(let cents, let unit): "Now \(Self.small(cents)) a \(unit). New amount not published yet."
        }
    }

    /// The amount without the details the full list gives.
    var shortAmount: String {
        switch amount {
        case .each(let was, let now, let unit): "\(Self.small(was)) to \(Self.small(now)) a \(unit)"
        case .share(let was, let now): "\(Self.percent(was)) to \(Self.percent(now))"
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

    private static func small(_ cents: Int) -> String { cents < 100 ? "\(cents)¢" : cents.dollars }
    private static func percent(_ rate: Int) -> String { (Double(rate) / 100_000).formatted(.percent.precision(.fractionLength(0...1))) }
}

/// The home screen's warning about the next change.
struct NextChangeRow: View {
    let changes: YearOfChanges

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: "calendar.badge.exclamationmark").foregroundStyle(.orange).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                if let next = changes.nextDate {
                    let list = changes.on(next), more = changes.salesTaxChange(on: next)
                    Text("Coming \(next.short) in \(changes.place.name)").font(.headline)
                    ForEach(Array(list.enumerated()), id: \.offset) { _, change in
                        VStack(alignment: .leading, spacing: 0) {
                            Text(marking: change.heading).fixedSize(horizontal: false, vertical: true)
                            Text(change.shortAmount).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                    // Several sales tax changes at once also need their total.
                    if list.filter({ if case .salesTax(_, .general, _) = $0.amount { true } else { false } }).count > 1, more != 0 {
                        Text("Sales tax in all: \(abs(more).dollars) \(more > 0 ? "more" : "less") on $100").fontWeight(.semibold)
                    }
                } else {
                    Text("What changed in \(String(changes.year))").font(.headline)
                    Text("\(changes.place.name) and all of Colorado").foregroundStyle(.secondary)
                }
            }
            .font(.subheadline)
        }
        .accessibilityElement(children: .combine)
    }
}

struct ChangesView: View {
    let forms: [ReceiptForm]
    @AppStorage(YearOfChanges.cityKey) private var chosen = ""
    @AppStorage(ChangeAlerts.key) private var alerts = false
    @State private var alertsRefused = false
    @Environment(\.openURL) private var openURL

    private var cityID: String { YearOfChanges.cityID(chosen: chosen, forms: forms) }

    var body: some View {
        List {
            if let changes = YearOfChanges(placeID: cityID) {
                Section {
                    ChoiceButton(title: "City", selection: Binding { cityID } set: { if let id = $0 { chosen = id } }, groups: [.init(choices: YearOfChanges.cities.map { ($0.id, $0.name) })])
                    salesTax(changes)
                    yours(changes)
                    NavigationLink("Each tax and its exemptions") { LocalTaxesView(place: changes.place, date: changes.firstDay) }
                }
                Section {
                    Toggle("Remind me before a change", isOn: Binding { alerts } set: { $0 ? turnOn() : turnOff() })
                } footer: { Text("A notification a week before and the day before, for this city and statewide changes.") }
                ForEach(changes.dates, id: \.self) { date in
                    Section(changes.hasStarted(date) ? "Since \(date.short)" : "Starting \(date.short)") {
                        ForEach(Array(changes.on(date).enumerated()), id: \.offset) { UpcomingRow(change: $1) }
                    }
                }
                Section {} footer: {
                    Text("Changes known on \(taxEngine.rules.updated.short). More could be announced. This covers taxes on purchases, not income or property tax.")
                }
            }
        }
        .navigationTitle("Tax changes").navigationBarTitleDisplayMode(.inline)
        .onChange(of: cityID) { _, id in ChangeAlerts.refresh(cityID: id) }
        .alert("Notifications are off for TaxWidget", isPresented: $alertsRefused) {
            Button("Open Settings") { if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) } }
            Button("Not now", role: .cancel) {}
        } message: { Text("Turn them on in Settings, then try again.") }
    }

    @ViewBuilder private func salesTax(_ changes: YearOfChanges) -> some View {
        let steps = changes.salesTax
        VStack(alignment: .leading, spacing: 6) {
            Text("Sales tax on $100").font(.subheadline).foregroundStyle(.secondary)
            ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                HStack(alignment: .firstTextBaseline) {
                    Text(i == 0 ? "End of \(String(changes.year - 1))" : step.date.short)
                    Spacer()
                    Text(step.cents.dollars).font(i == steps.count - 1 ? .title2.bold() : .body).monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            }
            if steps.count == 1 { Text("No change is known for \(String(changes.year)).").foregroundStyle(.secondary) }
        }
    }

    /// The same purchases at the later rates.
    @ViewBuilder private func yours(_ changes: YearOfChanges) -> some View {
        let result = taxEngine.reprice(forms.compactMap(\.receipt), from: changes.start, to: changes.end), more = result.after - result.before
        if result.count > 0, more != 0 {
            VStack(alignment: .leading, spacing: 2) {
                Text("Your \(result.count == 1 ? "receipt" : "\(result.count) receipts") at the end-of-\(String(changes.year)) rates").font(.subheadline).foregroundStyle(.secondary)
                Text("\(abs(more).dollars) \(more > 0 ? "more" : "less") sales tax").font(.title2.bold()).monospacedDigit()
                Text("Compared with the end of \(String(changes.year - 1)), for the same items at the same prices.").font(.subheadline).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func turnOn() {
        Task {
            if await ChangeAlerts.allow() { alerts = true; ChangeAlerts.refresh(cityID: cityID) } else { alertsRefused = true }
        }
    }

    private func turnOff() { alerts = false; ChangeAlerts.refresh(cityID: cityID) }
}

/// One change, the law behind it, and the votes.
struct UpcomingRow: View {
    let change: UpcomingChange

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(marking: change.heading).fontWeight(.medium)
            Text(change.amountText).font(.headline).monospacedDigit()
            if let note = change.note { Text(note).foregroundStyle(.secondary) }
            if let reason = change.reason {
                Text(marking: "Brought about by \(reason.authority).")
                Text(marking: "Alleged Purpose: \(reason.purpose)")
                if let url = URL(string: reason.source) { Link("Source", destination: url).buttonStyle(.borderless) }
                if let decision = taxEngine.rules.decision(for: reason) { DecisionView(decision: decision, thanksFor: change.heading, paidCents: 0) }
            } else { Text("Reason not confirmed.") }
        }
        .font(.subheadline)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Reminders scheduled on this iPhone. Nothing is sent to a server.
enum ChangeAlerts {
    static let key = "changeAlerts"
    private static let prefix = "tax-change-"

    static func allow() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    @MainActor private static var refreshing: Task<Void, Never>?

    /// Replaces every reminder, so a new city or a rules update is picked up.
    /// Each refresh waits for the one before it, or an older one could remove what a newer one just added.
    @MainActor static func refresh(cityID: String) {
        let before = refreshing
        refreshing = Task {
            await before?.value
            let center = UNUserNotificationCenter.current()
            let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
            center.removePendingNotificationRequests(withIdentifiers: old)
            guard UserDefaults.standard.bool(forKey: key) else { return }
            for request in requests(cityID: cityID) { try? await center.add(request) }
        }
    }

    private static func requests(cityID: String) -> [UNNotificationRequest] {
        guard let changes = YearOfChanges(placeID: cityID) else { return [] }
        let calendar = Calendar(identifier: .gregorian)
        return changes.dates.flatMap { date in
            [7, 1].compactMap { days -> UNNotificationRequest? in
                guard let day = calendar.date(byAdding: .day, value: -days, to: date.asDate), let time = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day), time > .now else { return nil }
                let content = UNMutableNotificationContent()
                content.title = days == 1 ? "Taxes change tomorrow" : "Taxes change in a week"
                content.body = text(changes, date)
                content.sound = .default
                #if DEBUG
                // -alertsNow YES sends them within seconds, to check how they look.
                if UserDefaults.standard.bool(forKey: "alertsNow") {
                    return UNNotificationRequest(identifier: "\(prefix)\(date)-\(days)", content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 12, repeats: false))
                }
                #endif
                return UNNotificationRequest(identifier: "\(prefix)\(date)-\(days)", content: content,
                                             trigger: UNCalendarNotificationTrigger(dateMatching: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: time), repeats: false))
            }
        }
    }

    /// Notifications can't strike out words, so this uses only official names and never says "fee" on its own.
    static func text(_ changes: YearOfChanges, _ date: TaxDate) -> String {
        let more = changes.salesTaxChange(on: date)
        var parts: [String] = []
        if more != 0 { parts.append("\(changes.place.name) sales tax: \(abs(more).dollars) \(more > 0 ? "more" : "less") on every $100.") }
        let others = changes.on(date).compactMap { change -> String? in
            if case .salesTax(_, let category, _) = change.amount { return category == .general ? nil : "sales tax on \(category.title.lowercased())" }
            return change.name
        }
        if !others.isEmpty { parts.append("\(more != 0 ? "Also changing" : "Changing"): \(others.formatted(.list(type: .and))).") }
        return "From \(date.short). " + parts.joined(separator: " ")
    }
}
