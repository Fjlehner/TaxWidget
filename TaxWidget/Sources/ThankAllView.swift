import SwiftUI
import TaxEngine

/// Thanks legislators, or a governor, for every tax law they backed, with what those laws have cost across all receipts.
struct ThankAllView: View {
    private enum Choice: Hashable { case legislators, member(String), governor(String) }

    let forms: [ReceiptForm]
    @State var use = ReceiptUse.all
    @AppStorage(MyLegislators.senatorKey) private var senator = ""
    @AppStorage(MyLegislators.representativeKey) private var representative = ""
    /// Nil until something is picked: the person's own legislators if they backed a law, otherwise the latest governor.
    @State private var choice: Choice?
    @State private var left: Set<String> = []
    @State private var showsPaid = true

    private let rules = taxEngine.rules

    var body: some View {
        let mine = MyLegislators.current(senator: senator, representative: representative)
        let backers = mine.filter { !rules.lawsBacked(by: $0.id).isEmpty }
        let chosen = choice(backers)
        let (names, laws) = gifts(chosen, backers)
        let shown = laws.filter { !left.contains($0.id) }
        let paid = forms.used(for: use).compactMap(\.receipt).map(taxEngine.paidByLaw).map { p in shown.reduce(0) { $0 + (p[$1.id] ?? 0) } }.filter { $0 > 0 }
        let isGovernor = if case .governor = chosen { true } else { false }
        List {
            Section {
                Picker("Thank", selection: Binding { chosen } set: { choice = $0 }) {
                    if backers.count > 1 { Text("Both my legislators").tag(Choice.legislators) }
                    ForEach(backers, id: \.id) { Text($0.title).tag(backers.count > 1 ? Choice.member($0.id) : .legislators) }
                    ForEach(rules.governors, id: \.self) { Text($0).tag(Choice.governor($0)) }
                }
                .pickerStyle(.navigationLink)
                UsePicker(forms: forms, use: $use)
            } footer: {
                if !mine.isEmpty, backers.isEmpty {
                    Text(marking: "\(mine.map(\.title).formatted(.list(type: .and))) didn't vote for or sponsor any of the state tax and fee laws in this app, so no thanks needed there.")
                }
            }
            Section {
                if shown.isEmpty { Text("Turn on at least one law below.").foregroundStyle(.secondary) } else {
                    ShareableCards(title: "Thank-you images", lines: use.signOffs, note: (isGovernor ? "" : "The images name your legislators, which hints at where you live. ") + "They never show stores, dates or items.") { line in
                        ThankAllCard.set(names: names, gifts: shown.map(\.gift), isGovernor: isGovernor, cents: showsPaid ? paid.reduce(0, +) : 0, receipts: paid.count, use: use, signOff: line)
                    }
                    .frame(maxWidth: .infinity)
                    .id(chosen)
                    .id(use)
                }
            }
            .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            Section {
                if !paid.isEmpty || !showsPaid { Toggle("Show what I paid", isOn: $showsPaid) }
                ForEach(laws, id: \.id) { law in
                    Toggle(isOn: Binding { !left.contains(law.id) } set: { if $0 { left.remove(law.id) } else { left.insert(law.id) } }) {
                        Text(marking: law.gift.what)
                        Text(law.gift.name)
                    }
                }
            } header: { Text("On the images") } footer: {
                Text(marking: "The amount counts what your receipts show, including gas fees when a receipt has the gallons. Other taxes hidden in a price aren't included, because receipts don't show them.")
            }
            if mine.isEmpty {
                Section {
                    DistrictPickers()
                    Link("Find your district", destination: URL(string: "https://leg.colorado.gov/find-my-legislator")!)
                } footer: { Text("Pick your districts to thank your own legislators too. Your choice stays on this iPhone.") }
            }
        }
        .navigationTitle("Thank your politicians").navigationBarTitleDisplayMode(.inline)
    }

    /// What's picked, or the first choice if that person is no longer listed.
    private func choice(_ backers: [Legislator]) -> Choice {
        let first = backers.isEmpty ? Choice.governor(rules.governors.first ?? "") : .legislators
        switch choice {
        case .governor(let name): return .governor(name)
        case .member(let id) where backers.count > 1 && backers.contains { $0.id == id }: return .member(id)
        default: return first
        }
    }

    /// Who to name, and every law any of them backed or signed, once each and newest first.
    private func gifts(_ choice: Choice, _ backers: [Legislator]) -> (names: [String], laws: [(id: String, gift: Gift)]) {
        if case .governor(let name) = choice { return ([name], rules.signedLaws.filter { $0.governor == name }.map { ($0.id, Gift($0)) }) }
        let people = backers.filter { if case .member(let id) = choice { $0.id == id } else { true } }
        var seen: Set<String> = []
        let laws = people.flatMap { rules.lawsBacked(by: $0.id) }.filter { seen.insert($0.id).inserted }
            .sorted { ($0.law.house?.date.description ?? "", $0.id) > ($1.law.house?.date.description ?? "", $1.id) }
        return (people.map(\.title), laws.map { ($0.id, Gift($0.law, from: people)) })
    }
}

struct ThankAllCard: View {
    let names: [String]
    let gifts: [Gift]
    let isGovernor: Bool
    let cents: Int, receipts: Int
    let use: ReceiptUse
    let signOff: String

    /// 0 is the thank-you itself. The rest list the laws.
    let page: Int

    private static let lawsPerPage = 3
    private let gold = Color.thanksGold

    /// The whole set. Each picture carries the names, so it still makes sense when shared alone.
    static func set(names: [String], gifts: [Gift], isGovernor: Bool, cents: Int, receipts: Int, use: ReceiptUse, signOff: String) -> [ThankAllCard] {
        (0...gifts.pages(ofAtMost: lawsPerPage).count).map { ThankAllCard(names: names, gifts: gifts, isGovernor: isGovernor, cents: cents, receipts: receipts, use: use, signOff: signOff, page: $0) }
    }

    var body: some View {
        let pages = gifts.pages(ofAtMost: Self.lawsPerPage), number = "\(page + 1) of \(pages.count + 1)"
        VStack(alignment: .leading, spacing: 0) {
            if page == 0 {
                ThanksHeader(names: names)
                Spacer(minLength: 8)
                if cents > 0 {
                    Text("for so generously helping \(use.payer) part with").font(.system(size: 17))
                    Text(cents.dollars).font(.system(size: 60, weight: .heavy)).foregroundStyle(gold).minimumScaleFactor(0.5).lineLimit(1)
                    Text("so far, on \(use.receipts(receipts))").font(.system(size: 17, weight: .semibold)).padding(.bottom, 8)
                }
                Text("\(cents > 0 ? "and for" : "for") the gift of \(gifts.count == 1 ? "a tax law" : "\(gifts.count) tax laws").").font(.system(size: 17))
                Spacer(minLength: 8)
                Rectangle().fill(.white.opacity(0.35)).frame(height: 1).padding(.bottom, 12)
                ThanksSignature(line: signOff, page: number)
            } else {
                GiftsPage(names: names, gifts: pages[page - 1], isOnly: gifts.count == 1, isGovernor: isGovernor, number: number)
            }
        }
        .modifier(CardFrame())
    }
}

/// The laws on a thank-you image, with what each person did for them. Fits three.
struct GiftsPage: View {
    let names: [String]
    let gifts: [Gift]
    /// Whether this is the only law in the set.
    let isOnly: Bool
    let isGovernor: Bool
    /// Such as "2 of 3".
    let number: String

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(isOnly ? "The gift from" : "The gifts from").font(.system(size: 24, design: .serif).italic()).foregroundStyle(Color.thanksGold)
                Text(names.map { $0.replacingOccurrences(of: " ", with: "\u{A0}") }.formatted(.list(type: .and))).font(.system(size: 17, weight: .bold)).minimumScaleFactor(0.7).lineLimit(2)
            }
            Spacer()
            CardLogo()
        }
        Spacer(minLength: 8)
        VStack(alignment: .leading, spacing: 12) {
            ForEach(gifts, id: \.name) { gift in
                VStack(alignment: .leading, spacing: isOnly ? 8 : 2) {
                    Text(marking: gift.what).font(.system(size: isOnly ? 26 : 17, weight: .bold)).lineLimit(isOnly ? 4 : 2)
                    Text(gift.record.replacingOccurrences(of: "co-sponsored", with: "co\u{2011}sponsored")).font(.system(size: isOnly ? 17 : 13)).foregroundStyle(.white.opacity(0.85)).lineLimit(isOnly ? 5 : 3)
                }
            }
        }
        .minimumScaleFactor(0.75)
        Spacer(minLength: 8)
        Text(isGovernor ? "Signed laws: leg.colorado.gov" : "Votes and sponsors: leg.colorado.gov").font(.system(size: 11)).foregroundStyle(.white.opacity(0.75))
        Rectangle().fill(.white.opacity(0.35)).frame(height: 1).padding(.vertical, 9)
        CardSignature(page: number)
    }
}

/// The top of every thank-you image.
struct ThanksHeader: View {
    let names: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                Text("Oh, thank you,").font(.system(size: 34, weight: .regular, design: .serif).italic()).foregroundStyle(Color.thanksGold)
                Spacer()
                CardLogo()
            }
            Text(names.formatted(.list(type: .and)) + "!").font(.system(size: 29, weight: .bold)).minimumScaleFactor(0.6).lineLimit(3)
        }
    }
}

/// The closing line and signature at the bottom of every thank-you image.
struct ThanksSignature: View {
    let line: String
    var page: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(line).font(.system(size: 19, weight: .regular, design: .serif).italic()).foregroundStyle(Color.thanksGold)
            CardSignature(page: page)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Signs the bottom of every shared image.
struct CardSignature: View {
    /// Such as "2 of 3", on a picture that belongs to a set.
    var page: String?

    var body: some View {
        HStack(alignment: .lastTextBaseline) {
            Text("Sincerely,\nA Colorado Taxpaying Widget").font(.system(size: 15, weight: .regular, design: .serif).italic())
            Spacer(minLength: 0)
            if let page { Text(page).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.75)) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The app's icon and name, in the corner of every shared image.
struct CardLogo: View {
    var body: some View {
        VStack(spacing: 3) {
            Image("Logo").resizable().frame(width: 40, height: 40).clipShape(.rect(cornerRadius: 9))
                .overlay { RoundedRectangle(cornerRadius: 9).stroke(.white.opacity(0.5), lineWidth: 1) }
            Text("TaxWidget").font(.system(size: 9, weight: .semibold))
        }
    }
}

extension Color {
    static let thanksNavy = Color(red: 0, green: 0x28 / 255, blue: 0x68 / 255), thanksGold = Color(red: 1, green: 0xD7 / 255, blue: 0)
}
