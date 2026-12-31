import Foundation

public struct Legislator: Codable, Sendable, Equatable {
    public enum Chamber: String, Codable, Sendable { case senate, house }
    public let id: String, name: String
    public let chamber: Chamber
    public let party: String
    public let district: Int
    /// The first day in this seat, and the day someone else takes it. Nil means no known change.
    public let from: TaxDate?, until: TaxDate?

    public func serves(on date: TaxDate) -> Bool { from.map { $0 <= date } ?? true && until.map { date < $0 } ?? true }
}

public struct Legislature: Codable, Sendable {
    public let asOf: TaxDate
    /// Members elected in the latest election take office on this date.
    public let newTermStarts: TaxDate
    public let source: String
    /// Includes members who are leaving and arriving. Someone changing chambers is listed once for each.
    public let members: [Legislator]

    /// Nil when the seat is open.
    public func member(_ chamber: Legislator.Chamber, district: Int, on date: TaxDate) -> Legislator? {
        members.first { $0.chamber == chamber && $0.district == district && $0.serves(on: date) }
    }

    public func districts(_ chamber: Legislator.Chamber) -> [Int] { Set(members.filter { $0.chamber == chamber }.map(\.district)).sorted() }

    /// Reads a saved choice: a district number, or a member's id as earlier versions saved it.
    public func district(saved: String, _ chamber: Legislator.Chamber) -> Int? {
        let district = Int(saved) ?? members.first { $0.id == saved && $0.chamber == chamber }?.district
        return district.flatMap { districts(chamber).contains($0) ? $0 : nil }
    }
}

/// Who decided on a tax change: the legislature, or voters.
public struct Decision: Codable, Sendable {
    public enum Kind: String, Codable, Sendable { case legislature, voters }

    /// A chamber's last vote on the whole bill.
    public struct RollCall: Codable, Sendable {
        public let date: TaxDate
        public let yes: Int, no: Int
        public let source: String
        /// Everyone who voted, by id.
        public let votedYes: [String], votedNo: [String]
        /// Names of voters who left before the seat history begins, so they have no id.
        public let othersYes: [String]?, othersNo: [String]?
        /// In office but excused from this vote.
        public let excused: [String]?
        /// Who held each district, by id or by the name in `othersYes` or `othersNo`. Only for votes before the seat history begins, which lists districts from then on.
        public let seats: [String: String]?
    }

    /// Whoever held one seat when the bill passed.
    public struct SeatVote: Sendable, Equatable {
        public let id: String?, name: String
        /// Nil when they were excused.
        public let isYes: Bool?
        public let sponsorship: Sponsorship?
        public let date: TaxDate
    }

    /// Lawmakers named on the bill. "Original" means named on the version first introduced.
    public struct Sponsors: Codable, Sendable {
        /// Everyone on the introduced bill, including former members, with titles.
        public let originalNames: [String]
        /// Everyone named, by id, including former members who have one.
        public let original: [String], later: [String]
        public let source: String
    }

    public enum Sponsorship: Equatable, Sendable { case original, later, none }

    /// How a council or board voted to put a measure on the ballot.
    public struct Referral: Codable, Sendable {
        /// Nil when a report gives no totals.
        public let yes: Int?, no: Int?
        /// Everyone who voted no. Empty means the vote was unanimous.
        public let votedNo: [String]
        public let absent: [String]?
        public let source: String
    }

    public enum Count: String, Codable, Sendable { case final, reported, electionNight }

    public let kind: Kind
    public let name: String
    public let source: String?
    public let note: String?
    /// What the law did to the taxes in these rules.
    public let summary: String?
    /// The charge in a few words, for a thank-you image.
    public let charge: String?
    public let signedBy: String?
    public let house: RollCall?, senate: RollCall?
    /// 56.35% is 5635.
    public let yesHundredths: Int?
    public let count: Count?
    /// Where the vote count is from, when a law also went to voters.
    public let resultSource: String?
    public let placedBy: String?
    public let referral: Referral?
    public let sponsors: Sponsors?

    public enum Vote: Equatable, Sendable {
        case yes(Legislator.Chamber), no(Legislator.Chamber)
        case excused(Legislator.Chamber)
        /// Not listed in either roll call, because they weren't in the legislature.
        case notInOffice
    }

    /// Nil when the sponsors aren't known.
    public func sponsorship(of id: String) -> Sponsorship? {
        sponsors.map { $0.original.contains(id) ? .original : $0.later.contains(id) ? .later : .none }
    }

    /// True for someone who voted for the final bill or put their name on it.
    public func isBacked(by id: String) -> Bool {
        if case .yes = vote(of: id) { return true }
        return sponsorship(of: id) == .original || sponsorship(of: id) == .later
    }

    /// Nil when the roll calls aren't known. A member may have voted in the other chamber at the time.
    public func vote(of id: String) -> Vote? {
        guard let house, let senate else { return nil }
        for (chamber, call) in [(Legislator.Chamber.house, house), (.senate, senate)] {
            if call.votedYes.contains(id) { return .yes(chamber) }
            if call.votedNo.contains(id) { return .no(chamber) }
            if call.excused?.contains(id) ?? false { return .excused(chamber) }
        }
        return .notInOffice
    }
}

extension TaxRules {
    /// How a seat's holder at the time voted, for when today's member wasn't in office. Nil when it isn't known.
    public func vote(on decision: Decision, from chamber: Legislator.Chamber, district: Int) -> Decision.SeatVote? {
        guard let call = chamber == .house ? decision.house : decision.senate else { return nil }
        let voted = call.votedYes + call.votedNo + (call.excused ?? [])
        let holder = call.seats?[String(district)] ?? seatHistory?.people.first { person in
            voted.contains(person.id) && person.terms.contains { $0.year == call.date.year && $0.chamber == chamber && $0.district == district }
        }?.id
        guard let holder else { return nil }
        let isYes = (call.votedYes + (call.othersYes ?? [])).contains(holder) ? true : (call.votedNo + (call.othersNo ?? [])).contains(holder) ? false : nil
        let person = seatHistory?.people.first { $0.id == holder }
        return .init(id: person?.id, name: person?.name ?? holder, isYes: isYes, sponsorship: person.flatMap { decision.sponsorship(of: $0.id) }, date: call.date)
    }

    public func decision(for reason: Reason) -> Decision? { reason.decision.flatMap { decisions?[$0] } }

    /// Nil for charges no state law created, such as a shopping center's.
    public func law(behind chargeID: String, on date: TaxDate? = nil) -> ChargeLaw? {
        if let tax = exciseTaxes?.first(where: { $0.id == chargeID }), let reason = tax.reason { return ChargeLaw(from: tax.from, reason: reason, note: nil, explainedBy: nil) }
        if let tax = hiddenTaxes?.first(where: { $0.id == chargeID }) { return date.map(tax.law) ?? tax.rates.last.map { tax.law(on: $0.from) } }
        let law = chargeLaws?[chargeID]
        // Before a law raised an older charge, it wasn't behind it.
        if let date, let from = law?.from, date < from, listedCharge(chargeID)?.earlierLawCents != nil { return nil }
        return law
    }

    func validateDecisions() throws {
        func check(_ ok: Bool, _ message: String) throws { if !ok { throw TaxError.invalidRules(message) } }
        let members = Set((legislature?.members ?? []).map(\.id)).union((seatHistory?.people ?? []).map(\.id))
        for (_, seat) in Dictionary(grouping: legislature?.members ?? [], by: { "\($0.chamber) \($0.district)" }) {
            for a in seat { try check(seat.filter { $0.serves(on: a.from ?? legislature!.asOf) }.count == 1, "\(a.name): two people in one seat") }
        }
        for (id, d) in decisions ?? [:] {
            try check((d.house == nil) == (d.senate == nil), "\(id): only one chamber's vote")
            try check(d.yesHundredths.map { (5_000...10_000).contains($0) && d.count != nil && d.source != nil } ?? true, "\(id): bad result")
            if let v = d.referral {
                try check(d.placedBy != nil && (v.yes == nil) == (v.no == nil), "\(id): incomplete ballot vote")
                try check(v.no.map { $0 == v.votedNo.count } ?? true, "\(id): no votes don't match the names")
            }
            if let v = d.sponsors {
                try check(Set(v.original + v.later).count == v.original.count + v.later.count, "\(id): sponsor listed twice")
                for name in v.original + v.later { try check(members.contains(name), "\(id): unknown sponsor \(name)") }
            }
            var seen: Set<String> = []
            for call in [d.house, d.senate].compactMap({ $0 }) {
                try check(call.votedYes.count + (call.othersYes ?? []).count == call.yes && call.votedNo.count + (call.othersNo ?? []).count == call.no, "\(id): names don't match the totals")
                if let seats = call.seats {
                    try check(Set(seats.values) == Set(call.votedYes + call.votedNo + (call.excused ?? []) + (call.othersYes ?? []) + (call.othersNo ?? [])) && Set(seats.values).count == seats.count, "\(id): seats don't match the voters")
                }
                for name in call.votedYes + call.votedNo + (call.excused ?? []) {
                    try check(members.contains(name), "\(id): unknown legislator \(name)")
                    try check(seen.insert(name).inserted, "\(id): \(name) voted twice")
                }
            }
        }
        let reasons = jurisdictions.flatMap { j in
            j.rates.flatMap { [$0.reason, $0.endReason] } + j.categories.values.joined().map(\.reason)
        } + (deliveryFees + (rideFees ?? [])).map(\.reason) + (exciseTaxes ?? []).map(\.reason) + (hiddenTaxes ?? []).flatMap { [$0.reason] + $0.rates.compactMap(\.reason) } + (chargeLaws ?? [:]).values.map(\.reason)
        for case let id? in reasons.map({ $0?.decision }) { try check(decisions?[id] != nil, "unknown decision \(id)") }
    }
}
