import Foundation
import TaxEngine

extension Legislator.Chamber { var seatName: String { self == .senate ? "Senate" : "House" } }
extension Legislator { var title: String { "\(chamber == .senate ? "Sen." : "Rep.") \(name)" } }
extension Decision.Vote {
    /// Nil if they didn't vote.
    var isYes: Bool? {
        switch self {
        case .yes: true
        case .no: false
        case .excused, .notInOffice: nil
        }
    }
}
extension Decision.Sponsorship {
    var words: String? {
        switch self {
        case .original: "Original sponsor of the bill"
        case .later: "Signed on later as a co-sponsor"
        case .none: nil
        }
    }
}

extension Screen {
    // MARK: The districts someone picked (MyLegislators). Only these two choices are kept, never an address.

    var seats: [(chamber: Legislator.Chamber, district: Int)] {
        [("senator", Legislator.Chamber.senate), ("representative", .house)].compactMap { key, chamber in rules.legislature?.district(saved: settings[key] ?? "", chamber).map { (chamber, $0) } }
    }
    func member(_ chamber: Legislator.Chamber, _ district: Int) -> Legislator? { rules.legislature?.member(chamber, district: district, on: today) }
    /// The people now in the chosen seats.
    var mine: [Legislator] { seats.compactMap { member($0.chamber, $0.district) } }

    func districtPickers() -> [Element] {
        [("State senator", "senator", Legislator.Chamber.senate), ("State representative", "representative", .house)].map { title, key, chamber in
            let district = rules.legislature?.district(saved: settings[key] ?? "", chamber)
            return .pick(title, key, district.map(String.init) ?? "", saves: true, [.init(id: "", name: Marked("Not chosen"))] + (rules.legislature?.districts(chamber) ?? []).map { n in
                .init(id: String(n), name: Marked("District \(n): \(member(chamber, n).map { "\($0.name) (\($0.party))" } ?? "open seat")"))
            })
        }
    }
    static let findDistrict = Element.links([("Find your district", "https://leg.colorado.gov/find-my-legislator")])

    /// LegislatorsView.
    func legislators() -> Page {
        var page = Page(title: "Your legislators", sections: [Section(footer: "Your choice stays on this phone. It follows your district when someone new takes the seat.", districtPickers())])
        if !seats.isEmpty {
            page.sections.append(Section("Voting records", seats.map { .go("\($0.chamber.seatName) District \($0.district), now and before", "record", ["chamber": $0.chamber.rawValue, "district": String($0.district)]) }))
        }
        // Left out when this was opened from one receipt.
        if params["receipt"] == nil { page.sections.append(Section([.go("Thank them, or a governor", "thanks", icon: "thanks")])) }
        page.sections.append(Section([.button("Show the guide", icon: "guide", route: "guide")]))
        let l = rules.legislature
        page.sections.append(Section(footer: l.map { l in
            today >= l.newTermStarts ? "Members for the term that started \(l.newTermStarts.short). Last checked \(l.asOf.short), so later changes aren't included."
                : "Members as of \(l.asOf.short). This list switches to those elected in November 2026 on \(l.newTermStarts.short)."
        }, [Self.findDistrict]))
        return page
    }

    // MARK: How a change was decided (DecisionView)

    func decision(_ reason: Reason, thanksFor: String, paidCents: Int) -> [Element] {
        guard let id = reason.decision, let d = rules.decisions?[id] else { return [] }
        return [.box(d.kind == .legislature ? legislature(id, d, thanksFor, paidCents) : voters(d))]
    }

    private func percentText(_ hundredths: Int) -> String {
        let part = hundredths % 100
        return part == 0 ? "\(hundredths / 100)%" : "\(hundredths / 100).\(part < 10 ? "0" : "")\(part)%"
    }

    private func legislature(_ id: String, _ d: Decision, _ what: String, _ paidCents: Int) -> [Element] {
        let signed = rules.signedLaws.first { $0.name == d.name }, isBusiness = params["index"].flatMap { Int($0) }.map { forms.indices.contains($0) && forms[$0].isBusiness == true } ?? false
        let when = ReceiptUse.oneReceipt(isBusiness: isBusiness), use = (isBusiness ? ReceiptUse.business : .all).rawValue
        // Offered whichever legislators are chosen, since the governor signed it for everyone.
        let governor: [Element] = signed.flatMap { s in
            ThankYou(self, governorFor: [s], cents: paidCents, when: when, what: what).map { _ in
                [.button("Thank \(s.governor)", icon: "sign", route: "thankYou", ["signed": s.id, "cents": String(paidCents), "when": when, "what": what, "use": use])]
            }
        } ?? []
        guard let house = d.house, let senate = d.senate else {
            return [.text("\(d.name): individual votes weren't found.", "faint")] + (signed.map { [.text("Signed by \($0.governor)", "small")] } ?? []) + governor
        }
        var rows: [Element] = []
        for (chamber, district) in seats {
            if let member = member(chamber, district) { rows += yours(member, d) } else {
                rows.append(.text("State \(chamber.seatName) District \(district) is an open seat. No replacement was named when this list was last checked.", "small"))
                rows += before(chamber, district, d)
            }
        }
        if ThankYou(self, people: mine, laws: [id], cents: paidCents, when: when, what: what) != nil {
            rows.append(.button("Make thank-you images", icon: "thanks", route: "thankYou", ["laws": id, "people": mine.map(\.id).joined(separator: separator), "cents": String(paidCents), "when": when, "what": what, "use": use]))
        }
        rows += governor
        rows.append(.button(seats.isEmpty ? "See your legislators' votes" : "Voting records and districts", route: "legislators", ["receipt": "yes"]))
        rows.append(.text("House \(house.yes)–\(house.no), Senate \(senate.yes)–\(senate.no)", "smallMedium"))
        if let yes = d.yesHundredths { rows.append(.text("Voters then approved it: \(percentText(yes)) yes, \(percentText(10_000 - yes)) no", "smallMedium")) }
        if let governor = d.signedBy { rows.append(.text("Signed by \(governor)", "small")) }
        if let sponsors = d.sponsors { rows.append(.text("Original sponsors: \(list(sponsors.originalNames))", "small")) }
        if let note = d.note { rows.append(.text(note, "faint")) }
        rows.append(.links([("House vote", house.source), ("Senate vote", senate.source), ("Original bill", d.sponsors?.source), ("Result", d.resultSource)]))
        return rows
    }

    /// One of the chosen legislators.
    private func yours(_ l: Legislator, _ d: Decision) -> [Element] {
        let vote = d.vote(of: l.id), seat = rules.seatSummary(of: l.id, in: l.chamber, on: today), seatRow: [Element] = seat.map { [.text($0, "faint")] } ?? []
        if let vote, let isYes = vote.isYes {
            var note: String?
            if case .yes(let c) = vote, c != l.chamber { note = "Was in the \(c.seatName) then" }
            if case .no(let c) = vote, c != l.chamber { note = "Was in the \(c.seatName) then" }
            return [panel("Your \(l.chamber == .senate ? "senator" : "representative")", l.title, isYes, role: d.sponsorship(of: l.id)?.words, seat: seat, note: note)]
        }
        if case .excused = vote { return [.text("\(l.title) was excused from the final vote.", "small")] + seatRow }
        return [.text("\(l.title) wasn't in the legislature for this vote.", "small")] + seatRow + before(l.chamber, l.district, d)
    }

    /// Whoever held the seat when the bill passed.
    private func before(_ chamber: Legislator.Chamber, _ district: Int, _ d: Decision) -> [Element] {
        guard let then = rules.vote(on: d, from: chamber, district: district) else { return [] }
        let name = "\(chamber == .senate ? "Sen." : "Rep.") \(then.name)"
        guard let isYes = then.isYes else { return [.text("\(name) held \(chamber.seatName) District \(district) then and was excused from the final vote.", "small")] }
        let lines = rules.seatHistory.flatMap { then.date.year < $0.newDistricts ? "District lines were redrawn for \($0.newDistricts), so this may not have been your district then." : nil }
        return [panel("Held \(chamber.seatName) District \(district) then", name, isYes, role: then.sponsorship?.words,
                      seat: then.id.flatMap { rules.seatSummary(of: $0, in: chamber, on: then.date, isPast: true) }, note: lines)]
    }

    private func panel(_ caption: String, _ name: String, _ isYes: Bool, role: String?, seat: String?, note: String?) -> Element {
        .panel(isYes: isYes, [.text(caption, "note"), .vote(name, isYes: isYes, style: isYes ? "headline" : "medium")] + (role.map { [.text($0, "smallStrong")] } ?? []) + (seat.map { [.text($0, "small")] } ?? []) + (note.map { [.text($0, "faint")] } ?? []))
    }

    private func voters(_ d: Decision) -> [Element] {
        var rows: [Element] = []
        if let yes = d.yesHundredths {
            rows.append(.text("Voters: \(percentText(yes)) yes, \(percentText(10_000 - yes)) no", "smallMedium"))
            if d.count == .electionNight { rows.append(.text("Election-night count. The final count may differ slightly.", "faint")) }
            if d.count == .reported { rows.append(.text("As reported, not checked against the certified count.", "faint")) }
        } else { rows.append(.text("Voters approved this. The vote count wasn't found.", "small")) }
        if let by = d.placedBy {
            if let vote = d.referral {
                rows += [.text(ballotVote(vote, by), "small"), .text("That vote is from published reports, not the official minutes.", "faint")]
            } else { rows.append(.text(by == "a citizen petition" ? "Put on the ballot by a citizen petition." : "Put on the ballot by \(by). How each member voted wasn't found.", "small")) }
        }
        rows.append(.text("Voters decided this, not your state legislators.", "faint"))
        rows.append(.links([("Result", d.source), ("Vote to put it on the ballot", d.referral?.source)]))
        return rows
    }

    private func ballotVote(_ v: Decision.Referral, _ by: String) -> String {
        let tally = if let yes = v.yes, let no = v.no { " \(yes)–\(no)" } else { v.votedNo.isEmpty ? " unanimously" : "" }
        var text = "\(by.capitalizedFirst) voted\(tally) to put this on the ballot."
        if !v.votedNo.isEmpty { text += " \(list(v.votedNo)) voted no. Everyone else who voted said yes." } else if v.yes != nil { text += " No one voted no." }
        if let absent = v.absent { text += " \(list(absent)) was absent." }
        return text
    }

    // MARK: Everyone who has held one seat (VotingRecordView)

    func record() -> Page? {
        guard let chamber = params["chamber"].flatMap(Legislator.Chamber.init), let district = params["district"].flatMap({ Int($0) }), let history = rules.seatHistory,
              let seat = rules.seatRecord(chamber, district: district, on: today) else { return nil }
        func card(_ m: SeatRecord.Member, isCurrent: Bool = false) -> Element {
            var rows: [Element] = [.text("\(m.name) (\(m.party))", isCurrent ? "title" : "headline")]
            if let first = m.terms.last?.year, let last = m.terms.first?.year, !isCurrent { rows.append(.text(first == last ? "\(last) session" : "\(first)–\(last) sessions", "faint")) }
            let laws = rules.taxLaws.filter { $0.vote(of: m.id) != .notInOffice }
            rows += laws.map { .stack(lawVote($0, m.id)) }
            if laws.isEmpty { rows.append(.text("Wasn't in the legislature for the votes tracked here.", "faint")) }
            return .stack(rows)
        }
        var page = Page(title: "\(chamber.seatName) District \(district)", sections: [
            Section("Now", [seat.current.map { card($0, isCurrent: true) } ?? .text("This seat is open. No replacement was named when this list was last checked.")]),
            Section("Past members", footer: "Since the \(history.newDistricts) session. Someone who served only part of a term may be missing.",
                    seat.past.isEmpty ? [.text("No one else is listed for this seat since \(history.newDistricts).", "gray")] : seat.past.map { card($0) }),
        ])
        if !seat.beforeNewDistricts.isEmpty {
            page.sections.append(Section("Before the \(history.newDistricts) map", footer: "Districts were redrawn for \(history.newDistricts). The old District \(district) covered a different area, so these members may not have represented your home. These lists go back to 2019.",
                                         seat.beforeNewDistricts.map { card($0) }))
        }
        page.sections.append(Section([.text("The votes on taxes and charges come from the legislature's official records. Election margins come from the Secretary of State's official results since 2018. Appointments come mostly from news reports.", "small"),
                                      .links([("Election results", "https://www.coloradosos.gov/pubs/elections/Results/Archives.html")])]))
        return page
    }

    /// One law, how someone voted on it, and whether they sponsored it (LawVoteRow).
    func lawVote(_ law: Decision, _ id: String) -> [Element] {
        let vote = law.vote(of: id)
        var rows: [Element] = [.vote(law.name, isYes: vote?.isYes, style: "medium"), .text("\(law.summary ?? "").", "small")]
        if case .excused = vote { rows.append(.text("Was excused from the final vote", "faint")) }
        if let role = law.sponsorship(of: id)?.words { rows.append(.text(role, "smallStrong")) }
        return rows
    }
}
