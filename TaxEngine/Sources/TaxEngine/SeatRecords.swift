import Foundation

/// How legislators got their seats: official general election results, and appointments to empty seats.
public struct SeatRecords: Codable, Sendable {
    public struct Appointment: Codable, Sendable, Equatable {
        public enum By: String, Codable, Sendable {
            /// A committee of the party that held the seat.
            case committee
            case governor
        }

        public let id: String
        public let chamber: Legislator.Chamber
        public let district: Int
        public let year: Int
        /// The day they were chosen, when it's known. They may have taken office later.
        public let date: TaxDate?
        public let by: By
        public let source: String
    }

    /// A committee put them on the ballot after the primary, but voters gave them the seat.
    public struct Nomination: Codable, Sendable, Equatable {
        public let id: String
        public let chamber: Legislator.Chamber
        public let year: Int
        public let source: String
    }

    /// A general election this person won.
    public struct Win: Codable, Sendable, Equatable {
        public struct RunnerUp: Codable, Sendable, Equatable {
            public let name: String, party: String
            public let votes: Int
            public let writeIn: Bool?
        }

        public let id: String
        public let year: Int
        public let chamber: Legislator.Chamber
        public let district: Int
        public let votes: Int
        /// Votes for every candidate, including write-ins.
        public let total: Int
        /// Nil when nobody ran against them.
        public let runnerUp: RunnerUp?

        /// How many more votes they got than the runner-up. Nil when nobody ran against them.
        public var margin: Int? { runnerUp.map { votes - $0.votes } }
        /// The margin as a share of all votes. 12.34 points is 1234.
        public var marginHundredths: Int? { margin.map { ($0 * 10_000 + total / 2) / total } }
    }

    public let asOf: TaxDate
    /// Wins before this year aren't listed.
    public let electionsFrom: Int
    /// Official results, by year and chamber, such as "2024-house".
    public let electionSources: [String: String]
    public let appointments: [Appointment]
    public let nominatedByCommittee: [Nomination]
    /// People in office when the seat history begins who are confirmed to have been elected to that chamber, not appointed.
    public let electedFirst: [String]
    public let elections: [Win]

    public func source(of win: Win) -> String? { electionSources["\(win.year)-\(win.chamber.rawValue)"] }
}

/// How someone got their seat in one chamber.
public enum SeatPath: String, Sendable {
    /// Voters put them in.
    case elected
    /// Appointed, and hasn't won a general election for that chamber since.
    case appointed
    /// Appointed first, then won a general election for that chamber.
    case appointedThenElected
    /// In office before the records begin, with no source for how they got there.
    case notConfirmed
}

extension TaxRules {
    /// Newest first. Leave out the chamber for both.
    public func wins(of id: String, in chamber: Legislator.Chamber? = nil) -> [SeatRecords.Win] {
        (seatRecords?.elections ?? []).filter { $0.id == id && (chamber == nil || $0.chamber == chamber) }.sorted { $0.year > $1.year }
    }

    /// Oldest first. Leave out the chamber for both.
    public func appointments(of id: String, in chamber: Legislator.Chamber? = nil) -> [SeatRecords.Appointment] {
        (seatRecords?.appointments ?? []).filter { $0.id == id && (chamber == nil || $0.chamber == chamber) }.sorted { $0.year < $1.year }
    }

    /// Nil for someone who never held or won a seat in that chamber.
    public func seatPath(of id: String, in chamber: Legislator.Chamber) -> SeatPath? {
        guard let records = seatRecords else { return nil }
        let wins = wins(of: id, in: chamber)
        let firstYear = seatHistory?.terms(of: id).filter { $0.chamber == chamber }.map(\.year).min()
        if let appointed = appointments(of: id, in: chamber).first {
            // Elections are in November, so a win in the same year came after the appointment. The one exception is a December appointment.
            let laterWin = wins.contains { $0.year > appointed.year || $0.year == appointed.year && (appointed.date?.month ?? 1) < 11 }
            return laterWin ? .appointedThenElected : .appointed
        }
        guard firstYear != nil || !wins.isEmpty else { return nil }
        // The first list of members includes people elected long before it, and some who may have been appointed.
        if let firstYear, firstYear <= records.electionsFrom + 1, !records.electedFirst.contains(id) { return .notConfirmed }
        return .elected
    }

    /// How someone first got into the legislature, in either chamber.
    public func firstSeatPath(of id: String) -> SeatPath? {
        let chambers = [Legislator.Chamber.house, .senate].compactMap { chamber -> (year: Int, path: SeatPath)? in
            guard let path = seatPath(of: id, in: chamber) else { return nil }
            let years = [appointments(of: id, in: chamber).first?.year, wins(of: id, in: chamber).last?.year,
                         seatHistory?.terms(of: id).filter { $0.chamber == chamber }.map(\.year).min()]
            return (years.compactMap { $0 }.min() ?? .max, path)
        }
        return chambers.min { $0.year < $1.year }?.path
    }

    /// How someone got this seat and what they last won it by, in a sentence or two. Counts only what had happened by the date given, so an old vote isn't shown beside a later election. Nil when nothing is on record.
    public func seatSummary(of id: String, in chamber: Legislator.Chamber, on date: TaxDate, isPast: Bool = false) -> String? {
        // Winners are known in November and take office in January.
        let win = wins(of: id, in: chamber).first { $0.year < date.year || $0.year == date.year && date.month == 12 }
        func happened(_ a: SeatRecords.Appointment) -> Bool { a.date.map { $0 <= date } ?? (a.year <= date.year) }
        func words(_ a: SeatRecords.Appointment) -> String { a.by == .governor ? "ppointed by the governor in \(a.year)." : "ppointed in \(a.year)." }
        var parts: [String] = []
        if let here = appointments(of: id, in: chamber).first(where: happened) {
            parts.append("A" + words(here))
            // Someone appointed before the election before the first one on file may have won that one.
            if win == nil, here.year > (seatRecords?.electionsFrom ?? 0) - 2 { parts.append(isPast ? "Hadn't won an election for this seat yet." : "Hasn't won an election for this seat.") }
        } else if let earlier = appointments(of: id).first(where: happened), earlier.year < win?.year ?? .max {
            parts.append("First appointed to the \(earlier.chamber == .house ? "House" : "Senate") in \(earlier.year).")
        } else if let nomination = seatRecords?.nominatedByCommittee.first(where: { $0.id == id && $0.chamber == chamber && $0.year <= date.year }) {
            parts.append("Put on the ballot by a party committee in \(nomination.year).")
        }
        if let win {
            let result = win.margin.map { "by \(grouped($0)) vote\($0 == 1 ? "" : "s")\(win.runnerUp?.writeIn == true ? " over a write-in candidate" : "")" } ?? "with no opponent"
            parts.append("Won in \(win.year) \(result).")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    /// 24181 is "24,181".
    private func grouped(_ number: Int) -> String {
        number < 1_000 ? "\(number)" : grouped(number / 1_000) + "," + String(String(1_000 + number % 1_000).dropFirst())
    }

    func validateSeatRecords() throws {
        func check(_ ok: Bool, _ message: String) throws { if !ok { throw TaxError.invalidRules(message) } }
        guard let records = seatRecords else { return }
        let people = Set((legislature?.members ?? []).map(\.id)).union((seatHistory?.people ?? []).map(\.id))
        for id in records.appointments.map(\.id) + records.nominatedByCommittee.map(\.id) + records.electedFirst + records.elections.map(\.id) {
            try check(people.contains(id), "seat records: unknown legislator \(id)")
        }
        for a in records.appointments { try check(a.date.map { $0.year == a.year } ?? true, "\(a.id): appointment dates don't match") }
        var seats: Set<String> = []
        for w in records.elections {
            try check(seats.insert("\(w.year) \(w.chamber) \(w.district)").inserted, "\(w.year) \(w.chamber) \(w.district): two winners")
            try check(w.year >= records.electionsFrom && w.year % 2 == 0 && records.source(of: w) != nil, "\(w.id): election without a source")
            try check(w.votes > w.runnerUp?.votes ?? 0 && w.votes + (w.runnerUp?.votes ?? 0) <= w.total, "\(w.id): votes don't add up")
        }
    }
}
