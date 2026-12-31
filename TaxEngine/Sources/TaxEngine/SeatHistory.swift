import Foundation

/// Who held each legislative seat, year by year.
public struct SeatHistory: Codable, Sendable {
    public struct Term: Codable, Sendable, Equatable {
        public let year: Int
        /// The seat held that year.
        public let chamber: Legislator.Chamber
        public let district: Int
        public let party: String
    }

    public struct Person: Codable, Sendable, Identifiable {
        public let id: String, name: String
        /// Newest first.
        public let terms: [Term]
    }

    public let asOf: TaxDate
    /// Districts were redrawn before this year's session, so earlier numbers cover other areas.
    public let newDistricts: Int
    public let people: [Person]

    public func terms(of id: String) -> [Term] { people.first { $0.id == id }?.terms ?? [] }
}

/// The people who have held one seat, with their years in office.
public struct SeatRecord: Sendable {
    public struct Member: Sendable, Identifiable {
        public let id: String, name: String, party: String
        public let terms: [SeatHistory.Term]
    }

    /// Nil when the seat is open. Includes years in other seats this person held.
    public let current: Member?
    /// Earlier members for the present district, newest first, with only their years in this seat.
    public let past: [Member]
    /// Members for the district that had this number before the lines were redrawn.
    public let beforeNewDistricts: [Member]
}

extension TaxRules {
    public func seatRecord(_ chamber: Legislator.Chamber, district: Int, on date: TaxDate) -> SeatRecord? {
        guard let history = seatHistory, let legislature else { return nil }
        let now = legislature.member(chamber, district: district, on: date)
        func members(_ years: (Int) -> Bool) -> [SeatRecord.Member] {
            history.people.compactMap { person -> SeatRecord.Member? in
                let here = person.terms.filter { $0.chamber == chamber && $0.district == district && years($0.year) }
                guard person.id != now?.id, let latest = here.first else { return nil }
                return .init(id: person.id, name: person.name, party: latest.party, terms: here)
            }
        }
        var past = members { $0 >= history.newDistricts }
        // Someone who left too soon to be in the yearly lists still held the seat.
        for m in legislature.members where m.chamber == chamber && m.district == district && m.until.map({ $0 <= date }) ?? false {
            if m.id != now?.id && !past.contains(where: { $0.id == m.id }) { past.append(.init(id: m.id, name: m.name, party: m.party, terms: [])) }
        }
        // A member without years is a recent one, so they go first.
        func newestFirst(_ list: [SeatRecord.Member]) -> [SeatRecord.Member] {
            list.sorted { ($0.terms.first?.year ?? .max, $0.terms.last?.year ?? .max, $1.name) > ($1.terms.first?.year ?? .max, $1.terms.last?.year ?? .max, $0.name) }
        }
        return SeatRecord(current: now.map { .init(id: $0.id, name: $0.name, party: $0.party, terms: history.terms(of: $0.id)) },
                          past: newestFirst(past), beforeNewDistricts: newestFirst(members { $0 < history.newDistricts }))
    }

    /// Laws in the rules whose roll calls are known, newest first.
    public var taxLaws: [Decision] {
        (decisions ?? [:]).values.filter { $0.kind == .legislature && $0.house != nil }.sorted { ($0.house!.date, $0.name) > ($1.house!.date, $1.name) }
    }

    func validateSeatHistory() throws {
        func check(_ ok: Bool, _ message: String) throws { if !ok { throw TaxError.invalidRules(message) } }
        guard let history = seatHistory else { return }
        try check(Set(history.people.map(\.id)).count == history.people.count, "seat history: someone is listed twice")
        for p in history.people {
            try check(!p.terms.isEmpty && zip(p.terms, p.terms.dropFirst()).allSatisfy { $0.year > $1.year }, "\(p.name): years out of order")
        }
    }
}
