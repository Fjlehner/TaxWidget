import SwiftUI
import TaxEngine

/// What first-time users see: the charges the state added, what they cost, the local changes, and who voted for them.
struct GuideView: View {
    static let seenKey = "guideSeen"
    /// The city page starts in the year Gov. Polis was elected. The rest of the app goes back to 2008.
    private static let cityStart = 2018

    @AppStorage(MyLegislators.senatorKey) private var senator = ""
    @AppStorage(MyLegislators.representativeKey) private var representative = ""
    @AppStorage(seenKey) private var isSeen = false
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0
    @State private var perMonth = ["gas": 40, "delivery": 4, "ride": 2, "bag": 10]
    @State private var placeID = "denver"
    @State private var thanks: ThankYou?

    private let rules = taxEngine.rules, today = MyLegislators.today
    private var charges: [StateCharge] { rules.stateCharges ?? [] }
    private let last = 6

    var body: some View {
        NavigationStack {
            List {
                switch page {
                case 0: welcome
                case 1: lawHistory
                case 2: added
                case 3: yearly
                case 4: city
                case 5: legislators
                default: finish
                }
            }
            .id(page)
            .safeAreaInset(edge: .bottom) { controls }
            .navigationTitle("").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if page > 0 { ToolbarItem(placement: .cancellationAction) { Button("Back") { page -= 1 } } }
                if page < last { ToolbarItem(placement: .confirmationAction) { Button("Skip") { close() } } }
            }
        }
        .interactiveDismissDisabled()
        .sheet(item: $thanks) { ThankYouView(thanks: $0) }
    }

    private var controls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                ForEach(0...last, id: \.self) { Circle().fill($0 == page ? Color.accentColor : Color(.tertiaryLabel)).frame(width: 7, height: 7) }
            }
            .accessibilityElement().accessibilityLabel("Step \(page + 1) of \(last + 1)")
            Button { if page < last { page += 1 } else { close() } } label: {
                Text(page == 0 ? "Show me" : page < last ? "Next" : isSeen ? "Done" : "Add my first receipt").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
        }
        .padding().background(.bar)
    }

    private func close() { isSeen = true; dismiss() }

    private func heading(_ title: String, _ text: String) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text(marking: title).font(.title.bold()).accessibilityAddTraits(.isHeader)
                Text(marking: text).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 12, leading: 8, bottom: 12, trailing: 8))
        }
    }

    // MARK: Pages

    @ViewBuilder private var welcome: some View {
        Section {
            VStack(alignment: .leading, spacing: 16) {
                Image("Logo").resizable().frame(width: 96, height: 96).clipShape(.rect(cornerRadius: 22)).accessibilityHidden(true)
                Text("Why does Colorado cost so much?").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                Text("Part of the answer was voted on at the State Capitol. More of it was approved close to home.").font(.title3)
                Text(marking: "Since 2008, state lawmakers have passed at least \(allLaws.count) laws that added or raised taxes, fees, surcharges and other charges on what you buy, drive or pay each month. \(allLaws.count { $0.year >= Self.cityStart }) of them came since \(String(Self.cityStart)).")
                Text(marking: "Local governments added more. In the \(cities.count) cities with a full history in this app, voters approved at least \(local.byVoters) local tax increases, and city councils approved \(local.byOfficials) without a new public vote.")
                Text("This short guide shows what they are, what they cost you, and who voted for them. Every fact links to its source.")
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 12, leading: 8, bottom: 12, trailing: 8))
        }
    }

    @ViewBuilder private var lawHistory: some View {
        heading("\(allLaws.count) state laws since 2008", "Each one added or raised a tax or fee. \(allLaws.count { $0.ballot != nil }) of them also needed voters to say yes.")
        ForEach(Dictionary(grouping: allLaws, by: \.year).sorted { $0.key > $1.key }, id: \.key) { year, laws in
            Section(String(year)) { ForEach(laws) { StateLawRow(law: $0) } }
        }
        Section {
            Text(marking: "In the \(cities.count) cities with a full history in this app, voters approved at least \(local.byVoters) local tax increases since 2008. City councils approved \(local.byOfficials) more without a new public vote. Counties and special districts are included.").font(.subheadline)
        } header: { Text("Approved locally") } footer: {
            Text("The state list is what we could confirm, so there may be more. It leaves out income and property taxes, laws that only affect businesses, and laws that only restored a tax. A later page shows your city.")
        }
    }

    @ViewBuilder private var added: some View {
        heading("The newest everyday fees", "None of these existed before July 2022. Two of the laws on the previous page created them.")
        Section {
            ForEach(charges) { charge in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(charge.name).font(.headline)
                        Spacer()
                        Text("\(rules.cents(for: charge, on: today))¢").font(.title2.bold()).monospacedDigit().foregroundStyle(Color.votedYes)
                        Text("a \(charge.unit)").foregroundStyle(.secondary)
                    }
                    Text(history(charge))
                    Text(charge.note).foregroundStyle(.secondary)
                    if let url = URL(string: charge.source) { Link("Source", destination: url).buttonStyle(.borderless) }
                }
                .font(.subheadline)
            }
        }
        Section("The laws behind them") { ForEach(allLaws.filter { law in charges.contains { $0.decision == law.decision } }) { StateLawRow(law: $0) } }
    }

    @ViewBuilder private var yearly: some View {
        heading("What that costs you", "These numbers are only examples. Change them to match your typical month.")
        Section {
            VStack(alignment: .leading, spacing: 2) {
                Text(rules.yearlyCents(perMonth: perMonth, on: today).dollars).font(.system(size: 52, weight: .heavy)).monospacedDigit()
                    .foregroundStyle(Color.votedYes).contentTransition(.numericText())
                Text(marking: "a year in fees that didn't exist before July 2022").foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
        Section {
            ForEach(charges) { charge in
                let count = Binding { perMonth[charge.id] ?? 0 } set: { new in withAnimation { perMonth[charge.id] = new } }
                Stepper(value: count, in: 0...500, step: charge.id == "gas" ? 5 : 1) {
                    VStack(alignment: .leading) {
                        Text(plural(charge, count.wrappedValue))
                        Text("\(rules.cents(for: charge, on: today))¢ each").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
        } header: { Text("Each month") } footer: {
            Text("An estimate at today's amounts. It assumes the store passes the charge on to you.")
        }
    }

    @ViewBuilder private var city: some View {
        heading("What changed in your city", "Local sales taxes changed too. These were mostly decided by voters, not the legislature.")
        Section {
            Picker("City", selection: $placeID) {
                ForEach(cities, id: \.id) { Text(marking: $0.name).tag($0.id) }
            }
            if let result = localChange {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sales tax on $100").font(.subheadline).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline) {
                        Text(result.earlierTaxCents.dollars).font(.title2).foregroundStyle(.secondary)
                        Image(systemName: "arrow.right").foregroundStyle(.secondary).accessibilityLabel("to")
                        Text(result.currentTaxCents.dollars).font(.largeTitle.bold())
                    }
                    .monospacedDigit()
                    Text("\(String(result.earlierDate.year)) to today").font(.subheadline).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                if let power = rules.buyingPower(since: result.earlierDate.year, on: today) { BuyingPowerView(power: power) }
            }
        }
        if let result = localChange {
            let changes = result.changes.filter { $0.cents != 0 }
            Section {
                if changes.isEmpty { Text("Nothing. The rate here is the same as in \(String(result.earlierDate.year)).").font(.subheadline) }
                ForEach(Array(changes.enumerated()), id: \.offset) { _, change in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(marking: change.heading).fontWeight(.medium)
                            Spacer()
                            Text(change.signedAmount).monospacedDigit()
                        }
                        if let reason = change.reason {
                            Text(marking: "\(change.effectiveOn.short). Brought about by \(reason.authority).").foregroundStyle(.secondary)
                            if let url = URL(string: reason.source) { Link("Source", destination: url).buttonStyle(.borderless) }
                        }
                    }
                    .font(.subheadline)
                }
            } header: { Text("What changed the sales tax") } footer: { Text("Amounts are on a $100 purchase and include taxes that ended. Some goods, such as groceries, are taxed differently.") }
        }
    }

    @ViewBuilder private var legislators: some View {
        heading("Did yours vote for it?", "Pick your districts. Your choice stays on this iPhone.")
        Section {
            DistrictPickers()
            Link("Find your district", destination: URL(string: "https://leg.colorado.gov/find-my-legislator")!)
        }
        ForEach(MyLegislators.current(senator: senator, representative: representative), id: \.id) { member in
            Section(member.title) {
                ForEach(laws, id: \.name) { law in
                    VStack(alignment: .leading, spacing: 4) {
                        LawVoteRow(law: law, id: member.id)
                        if law.vote(of: member.id) == .notInOffice { Text("Wasn't in the legislature").foregroundStyle(.secondary) }
                    }
                    .font(.subheadline)
                }
                if let image = yearlyThanks(member) {
                    Button("Make thank-you images", systemImage: "heart.text.square") { thanks = image }
                }
            }
        }
        ForEach(rules.governors.filter { g in signed.contains { $0.governor == g } }, id: \.self) { governor in
            let theirs = signed.filter { $0.governor == governor }
            Section(governor) {
                Text("Signed \(theirs.map(\.name).formatted(.list(type: .and))) into law.").font(.subheadline)
                if let image = yearlyThanks(theirs) {
                    Button("Thank \(governor)", systemImage: "signature") { thanks = image }
                }
            }
        }
    }

    @ViewBuilder private var finish: some View {
        heading("Now check your own receipts", "Scan a receipt to see who got the tax, whether it looks right, what changed, and who voted for it.")
        Section("Good to know") {
            Label("Your receipts and choices stay on this iPhone.", systemImage: "lock")
            Label { Text(marking: "This app covers sales and excise taxes, Specific Ownership Tax, fees, surcharges and other charges, and shows national inflation for comparison. Housing, insurance and wages also drive the cost of living, and it doesn't measure those.") } icon: { Image(systemName: "chart.pie") }
            Label("Covers all of Colorado. Rates go back to 2008 in \(cities.map(\.name).formatted(.list(type: .and))), and to 2022 everywhere else.", systemImage: "map")
            Label("To see this guide again, tap the people icon.", systemImage: "person.2")
        }
    }

    // MARK: Facts

    private var allLaws: [StateLaw] { rules.stateLaws ?? [] }
    private var local: LocalIncreases { rules.localIncreases(through: today) }

    private var laws: [Decision] {
        var ids: [String] = []
        for c in charges where !ids.contains(c.decision) { ids.append(c.decision) }
        return ids.compactMap { rules.decisions?[$0] }
    }

    private var cities: [Place] { rules.places.filter { $0.partOf == nil && ($0.coverageFrom ?? rules.coverageFrom) <= rules.coverageFrom }.sorted { $0.name < $1.name } }

    private var localChange: TaxComparison? {
        let receipt = Receipt(date: today, placeID: placeID, lines: [.init(category: .general, cents: 100_00)], printedTaxCents: 0)
        return try? taxEngine.compare(receipt, yearsAgo: today.year - Self.cityStart)
    }

    private func history(_ charge: StateCharge) -> String {
        let steps = rules.steps(of: charge).filter { $0.from <= today }
        guard let first = steps.first else { return "" }
        return steps.count > 1 ? "Started at \(first.cents)¢ on \(first.from.short)." : "Started \(first.from.short)."
    }

    private func plural(_ charge: StateCharge, _ count: Int) -> String {
        let many = ["gallon": "gallons of gas", "delivery": "home deliveries", "ride": "Uber or Lyft rides", "bag": "store bags"]
        let one = ["gallon": "gallon of gas", "delivery": "home delivery", "ride": "Uber or Lyft ride", "bag": "store bag"]
        return "\(count) \((count == 1 ? one : many)[charge.unit] ?? charge.unit)"
    }

    /// The laws behind the charges, with who signed them.
    private var signed: [SignedLaw] { rules.signedLaws.filter { law in charges.contains { $0.decision == law.id } } }

    /// Counts only the charges from laws this person backed.
    private func yearlyThanks(_ member: Legislator) -> ThankYou? {
        let backed = charges.filter { c in rules.decisions?[c.decision]?.isBacked(by: member.id) ?? false && perMonth[c.id] ?? 0 > 0 }
        let used = Set(backed.map(\.decision))
        return ThankYou(people: [member], laws: laws.filter { law in used.contains { rules.decisions?[$0]?.name == law.name } },
                        cents: yearly(backed), when: Self.estimate, what: what(backed))
    }

    /// The same for the governor who signed them.
    private func yearlyThanks(_ laws: [SignedLaw]) -> ThankYou? {
        let used = charges.filter { c in laws.contains { $0.id == c.decision } && perMonth[c.id] ?? 0 > 0 }
        return ThankYou(signed: laws.filter { law in used.contains { $0.decision == law.id } }, cents: yearly(used), when: Self.estimate, what: what(used))
    }

    private static let estimate = "extra a year, by my estimate"
    private func yearly(_ used: [StateCharge]) -> Int { rules.yearlyCents(perMonth: perMonth, on: today) { c in used.contains { $0.id == c.id } } }

    private func what(_ used: [StateCharge]) -> String {
        let names = ["gas": "gas", "delivery": "deliveries", "ride": "rides", "bag": "store bags"]
        return "in state fees on \(used.compactMap { names[$0.id] }.formatted(.list(type: .and)))"
    }
}

/// One state law: what it did, its alleged purpose, the votes, and the source.
struct StateLawRow: View {
    let law: StateLaw

    var body: some View {
        let record = law.decision.flatMap { taxEngine.rules.decisions?[$0] }
        VStack(alignment: .leading, spacing: 4) {
            Text(law.name).font(.headline)
            Text(marking: "\(law.summary ?? record?.summary ?? "").")
            Text(marking: "Alleged Purpose: \(law.purpose)").foregroundStyle(.secondary)
            if let v = taxEngine.rules.votes(on: law) { Text("House \(v.house.yes)–\(v.house.no), Senate \(v.senate.yes)–\(v.senate.no)") }
            else { Text("Final vote count not confirmed").foregroundStyle(.secondary) }
            if let governor = law.signedBy ?? record?.signedBy { Text("Signed by \(governor)") }
            if let ballot = law.ballot { Text("Took effect after voters approved \(ballot)") }
            if let note = law.note ?? (law.ballot == nil ? record?.note : nil) { Text(marking: note).foregroundStyle(.secondary) }
            if let source = (law.source ?? record?.source).flatMap(URL.init) { Link("Official record", destination: source).buttonStyle(.borderless) }
        }
        .font(.subheadline).fixedSize(horizontal: false, vertical: true)
    }
}

/// One law, how someone voted on it, and whether they sponsored it.
struct LawVoteRow: View {
    let law: Decision
    let id: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(law.name).fontWeight(.medium)
                Spacer()
                if let isYes = law.vote(of: id)?.isYes { VoteBadge(isYes: isYes) }
            }
            Text(marking: "\(law.summary ?? "").").fixedSize(horizontal: false, vertical: true)
            if case .excused = law.vote(of: id) { Text("Was excused from the final vote").foregroundStyle(.secondary) }
            if let role = law.sponsorship(of: id)?.words { Text(role).fontWeight(.semibold) }
        }
        .accessibilityElement(children: .combine)
    }
}

extension TaxComparison.Change {
    var heading: String {
        reason?.heading ?? name
    }
    var signedAmount: String { (cents > 0 ? "+" : "−") + abs(cents).dollars }
}

extension Reason {
    var heading: String { title.prefix(1).uppercased() + title.dropFirst() }
}
