import Foundation
import TaxEngine

/// One law on a thank-you image, and what the people named did for it.
struct Gift {
    let name: String, what: String, record: String

    init(_ law: SignedLaw) {
        (name, what) = (law.name, law.charge)
        record = Self.text(law.name, "Signed into law in \(law.year)", law.hadVoters)
    }

    init(_ law: Decision, from people: [Legislator]) {
        (name, what) = (law.name, law.charge ?? law.name)
        let did = people.filter { law.isBacked(by: $0.id) }.map { p in (name: p.name.split(separator: " ").dropFirst().joined(separator: " "), words: Self.did(law, p.id)) }
        func after(_ name: String, _ words: String) -> String { "\(name) \(words.prefix(1).lowercased() + words.dropFirst())" }
        let all = if people.count == 1 { did[0].words }
            else if did.count > 1, Set(did.map(\.words)).count == 1 { after("Both", did[0].words) }
            else { did.map { after($0.name, $0.words) }.joined(separator: "; ") }
        record = Self.text(law.name, all, law.yesHundredths != nil)
    }

    /// Such as "Sponsored and voted for".
    private static func did(_ law: Decision, _ id: String) -> String {
        let role = switch law.sponsorship(of: id) {
        case .original: "Sponsored"
        case .later: "Co-sponsored"
        case .some(.none), nil: ""
        }
        if law.vote(of: id)?.isYes ?? false { return role.isEmpty ? "Voted for" : "\(role) and voted for" }
        // Named a sponsor without a yes vote: say how they voted.
        if case .no = law.vote(of: id) { return "\(role), but voted against" }
        return role
    }

    /// The bill, what was done, and whether voters approved it as well.
    private static func text(_ bill: String, _ did: String, _ hadVoters: Bool) -> String {
        "\(bill.replacingOccurrences(of: "House Bill ", with: "HB").replacingOccurrences(of: "Senate Bill ", with: "SB")). \(did)." + (hadVoters ? " Voters then approved it." : "")
    }
}

/// The facts on a thank-you image. Only legislators who voted for a law or sponsored it, or the governor who signed it, are ever named.
struct ThankYou {
    let names: [String], gifts: [Gift]
    let isGovernor: Bool
    let cents: Int
    /// Completes the amount, such as "extra on one receipt".
    let when: String, what: String

    /// Nil when none of these people backed every one of these laws, or nothing extra was paid.
    init?(_ screen: Screen, people: [Legislator], laws ids: [String], cents: Int, when: String, what: String) {
        let laws = ids.compactMap { screen.rules.decisions?[$0] }
        let backers = people.filter { p in !laws.isEmpty && laws.count == ids.count && laws.allSatisfy { $0.isBacked(by: p.id) } }
        guard !backers.isEmpty, cents > 0 else { return nil }
        (names, gifts, isGovernor) = (backers.map(\.title), laws.map { Gift($0, from: backers) }, false)
        (self.cents, self.when, self.what) = (cents, when, what)
    }

    /// Thanks the governor who signed these laws. Nil when they weren't all signed by the same one, or nothing extra was paid.
    init?(_ screen: Screen, governorFor laws: [SignedLaw], cents: Int, when: String, what: String) {
        guard let governor = laws.first?.governor, laws.allSatisfy({ $0.governor == governor }), cents > 0 else { return nil }
        (names, gifts, isGovernor) = ([governor], laws.map(Gift.init), true)
        (self.cents, self.when, self.what) = (cents, when, what)
    }

    static let signOffs = [
        "Truly, you shouldn't have. No, really.",
        // Politicians in general say Colorado is unaffordable. These don't claim that the people named on the image said it.
        "Colorado is unaffordable, they say. I wonder why.", "Nothing says \"affordable Colorado\" like one more tax.",
        "Who knew an affordable Colorado would cost so much?", "Any more affordable and I'll have to move to Wyoming.",
        "Let me know when the affordable part starts.",
        "I was only going to waste it on groceries.", "What would I ever do with my own money?",
        "I'm sure you needed it more than I did.", "My wallet has never felt lighter.", "It's the thought that counts. And the cents.",
        "Keeping it myself would have been so awkward.", "And here I thought I had enough bills.", "Please, don't go to any more trouble.",
        "I'll treasure the receipt always.",
    ]
}

extension Screen {
    private var line: Int { (params["line"].flatMap { Int($0) } ?? 0) % ThankYou.signOffs.count }
    private var anotherLine: Element { .button("Try another line", icon: "again", set: "line", to: String((line + 1) % ThankYou.signOffs.count)) }

    /// The first picture, then the laws, three to a picture. Each carries the names, so it still makes sense when shared alone.
    private func cards(_ names: [String], _ gifts: [Gift], isGovernor: Bool, _ middle: [Card.Part]) -> [Card] {
        let pages = gifts.pages(ofAtMost: 3), isOnly = gifts.count == 1
        let first = Card(top: [.text("Oh, thank you,", 34, serif: true, color: "gold")],
                         parts: [.text(list(names) + "!", 29, bold: true, lines: 3), .space] + middle + [.space, .rule, .text(ThankYou.signOffs[line], 19, serif: true, color: "gold", gap: 10)], page: "1 of \(pages.count + 1)")
        // Names and "co-sponsored" stay on one line.
        let joined = list(names.map { $0.replacingOccurrences(of: " ", with: "\u{A0}") })
        return [first] + pages.enumerated().map { i, gifts in
            Card(top: [.text(isOnly ? "The gift from" : "The gifts from", 24, serif: true, color: "gold"), .text(joined, 17, bold: true, lines: 2, gap: 2)],
                 parts: [.space] + gifts.enumerated().flatMap { n, gift -> [Card.Part] in
                     [.text(gift.what, isOnly ? 26 : 17, bold: true, lines: isOnly ? 4 : 2, gap: n == 0 ? 0 : 12),
                      .text(gift.record.replacingOccurrences(of: "co-sponsored", with: "co\u{2011}sponsored"), isOnly ? 17 : 13, color: "soft", lines: isOnly ? 5 : 3, gap: isOnly ? 8 : 2)]
                 } + [.space, .text(isGovernor ? "Signed laws: leg.colorado.gov" : "Votes and sponsors: leg.colorado.gov", 11, color: "soft"), .rule],
                 page: "\(i + 2) of \(pages.count + 1)")
        }
    }

    /// ThankYouView, opened from one law. The image is worked out again here, so it can only name people who backed the law.
    func thankYou() -> Page? {
        let cents = params["cents"].flatMap { Int($0) } ?? 0, when = params["when"] ?? "", what = params["what"] ?? ""
        let thanks: ThankYou?
        if let ids = params["signed"]?.parts {
            thanks = ThankYou(self, governorFor: rules.signedLaws.filter { ids.contains($0.id) }, cents: cents, when: when, what: what)
        } else {
            let people = Set((params["people"] ?? "").parts)
            thanks = ThankYou(self, people: mine.filter { people.contains($0.id) }, laws: (params["laws"] ?? "").parts, cents: cents, when: when, what: what)
        }
        guard let t = thanks else { return nil }
        let cards = cards(t.names, t.gifts, isGovernor: t.isGovernor, [
            .text("for so generously helping me part with"), .text(money(t.cents), 60, bold: true, color: "gold", lines: 1), .text(t.when, bold: true), .text(t.what, lines: 3, gap: 4),
        ])
        return Page(title: "Thank-you images", sections: [Section(isPlain: true, [.cards(cards), anotherLine]
            + note(t.isGovernor ? "The images don't show the store, the date or your items." : "The images name your legislators, which hints at where you live. They don't show the store, the date or your items.", cards))])
    }

    /// Thanks legislators, or a governor, for every tax law they backed, with what those laws have cost across all receipts (ThankAllView).
    func thankAll() -> Page {
        let mine = mine, backers = mine.filter { !rules.lawsBacked(by: $0.id).isEmpty }, who = params["who"] ?? ""
        // The person's own legislators if they backed a law, otherwise the latest governor.
        let chosen = who.hasPrefix("governor:") || (backers.count > 1 && backers.contains { "member:\($0.id)" == who }) ? who : backers.isEmpty ? "governor:\(rules.governors.first ?? "")" : "legislators"
        let isGovernor = chosen.hasPrefix("governor:")
        let names: [String], laws: [(id: String, gift: Gift)]
        if isGovernor {
            names = [String(chosen.dropFirst("governor:".count))]
            laws = rules.signedLaws.filter { $0.governor == names[0] }.map { ($0.id, Gift($0)) }
        } else {
            let people = backers.filter { chosen == "legislators" || "member:\($0.id)" == chosen }
            var seen: Set<String> = []
            laws = people.flatMap { rules.lawsBacked(by: $0.id) }.filter { seen.insert($0.id).inserted }
                .sorted { ($0.law.house?.date.description ?? "", $0.id) > ($1.law.house?.date.description ?? "", $1.id) }.map { ($0.id, Gift($0.law, from: people)) }
            names = people.map(\.title)
        }
        let left = Set((params["left"] ?? "").parts), shown = laws.filter { !left.contains($0.id) }
        let paid = forms.compactMap(\.receipt).map(engine.paidByLaw).map { p in shown.reduce(0) { $0 + (p[$1.id] ?? 0) } }.filter { $0 > 0 }
        let showsPaid = params["paid"] != "no", cents = showsPaid ? paid.reduce(0, +) : 0

        var options: [Element.Option] = backers.count > 1 ? [.init(id: "legislators", name: Marked("Both my legislators"))] : []
        options += backers.map { .init(id: backers.count > 1 ? "member:\($0.id)" : "legislators", name: Marked($0.title)) } + rules.governors.map { .init(id: "governor:\($0)", name: Marked($0)) }
        var page = Page(title: "Thank your politicians", sections: [
            Section(footer: !mine.isEmpty && backers.isEmpty ? "\(list(mine.map(\.title))) didn't vote for or sponsor any of the state tax and fee laws in this app, so no thanks needed there." : nil, [.pick("Thank", "who", chosen, options)]),
        ])
        if shown.isEmpty { page.sections.append(Section([.text("Turn on at least one law below.", "gray")])) } else {
            let middle: [Card.Part] = cents > 0 ? [.text("for so generously helping me part with"), .text(money(cents), 60, bold: true, color: "gold", lines: 1), .text("so far, on \(count(paid.count, "receipt"))", bold: true)] : []
            let cards = cards(names, shown.map(\.gift), isGovernor: isGovernor, middle + [.text("\(cents > 0 ? "and for" : "for") the gift of \(shown.count == 1 ? "a tax law" : "\(shown.count) tax laws").", gap: cents > 0 ? 8 : 0)])
            page.sections.append(Section(isPlain: true, [.cards(cards), anotherLine] + note(isGovernor ? "The images never show stores, dates or items." : "The images name your legislators, which hints at where you live. They never show stores, dates or items.", cards)))
        }
        page.sections.append(Section("On the images", footer: "The amount counts what your receipts show, including gas fees when a receipt has the gallons. Other taxes hidden in a price aren't included, because receipts don't show them.",
                                     (!paid.isEmpty || !showsPaid ? [.toggle("Show what I paid", "paid", isOn: showsPaid, to: showsPaid ? "no" : "yes")] : []) + laws.map { law in
            .toggle(law.gift.what, "left", isOn: !left.contains(law.id), to: left.symmetricDifference([law.id]).sorted().joined(separator: separator), detail: law.gift.name)
        }))
        if mine.isEmpty {
            page.sections.append(Section(footer: "Pick your districts to thank your own legislators too. Your choice stays on this phone.", districtPickers() + [Self.findDistrict]))
        }
        return page
    }
}
