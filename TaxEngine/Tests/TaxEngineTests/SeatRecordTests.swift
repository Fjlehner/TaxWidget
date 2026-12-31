import Testing
@testable import TaxEngine

private let rules = try! TaxRules.colorado()
private let today = TaxDate("2026-12-31")!

@Test(arguments: [
    ("javier-mabrey", Legislator.Chamber.house, SeatPath.elected),
    ("kyle-brown", .house, .appointedThenElected),
    ("dylan-roberts", .house, .appointedThenElected), ("dylan-roberts", .senate, .elected),
    ("jeff-bridges", .house, .elected), ("jeff-bridges", .senate, .appointedThenElected),
    // Appointed and elected in the same year.
    ("nick-hinrichsen", .senate, .appointedThenElected),
    // A committee put them on the ballot, but voters gave them the seat.
    ("junie-joseph", .house, .elected),
    ("maria-gonzalez", .house, .appointed), ("john-carson", .senate, .appointed), ("melissa-garland", .senate, .appointed),
    ("lois-court", .senate, .notConfirmed),
])
func seatPaths(_ id: String, _ chamber: Legislator.Chamber, _ path: SeatPath) { #expect(rules.seatPath(of: id, in: chamber) == path) }

@Test func firstSeatCountsEitherChamber() {
    #expect(rules.firstSeatPath(of: "dylan-roberts") == .appointedThenElected)
    #expect(rules.firstSeatPath(of: "jeff-bridges") == .elected && rules.firstSeatPath(of: "william-lindstedt") == .elected)
    #expect(rules.seatPath(of: "maria-gonzalez", in: .senate) == nil && rules.firstSeatPath(of: "nobody") == nil)
}

@Test func marginsAreFromOfficialResults() throws {
    // The closest race on file.
    let closest = try #require(rules.wins(of: "rebecca-keltie").first)
    #expect(closest.votes == 20_641 && closest.margin == 3 && closest.marginHundredths == 1 && closest.district == 16)
    let senate = try #require(rules.wins(of: "dylan-roberts", in: .senate).first)
    #expect(senate.year == 2026 && senate.margin == 45_256 - 30_373 && senate.total == 75_629)
    let unopposed = try #require(rules.wins(of: "jamie-jackson").first)
    #expect(unopposed.runnerUp == nil && unopposed.margin == nil && unopposed.marginHundredths == nil)
}

/// Published counts say 27 of 100 members in 2026 came in through a vacancy, including one who was only put on the ballot that way.
@Test func everyoneInOfficeIsExplained() throws {
    let records = try #require(rules.seatRecords), serving = try #require(rules.legislature).members.filter { $0.serves(on: today) }
    #expect(serving.count == 100)
    for m in serving { #expect(rules.seatPath(of: m.id, in: m.chamber).map { $0 != .notConfirmed } == true, "\(m.name)") }
    let appointed = Set(records.appointments.map(\.id) + records.nominatedByCommittee.map(\.id))
    #expect(serving.count { appointed.contains($0.id) } == 27)
    #expect(Set(serving.filter { rules.seatPath(of: $0.id, in: $0.chamber) == .appointed }.map(\.id)) == ["maria-gonzalez", "john-carson", "lynda-zamora-wilson"])
}

/// Every seat was up in every House election, and everyone new in January won or was chosen by a committee.
@Test func everyElectionIsComplete() throws {
    let records = try #require(rules.seatRecords)
    for year in stride(from: records.electionsFrom, through: 2026, by: 2) {
        #expect(records.elections.count { $0.year == year && $0.chamber == .house } == 65, "\(year)")
    }
    for m in try #require(rules.legislature).members where m.from != nil {
        #expect(rules.wins(of: m.id, in: m.chamber).contains { $0.year == 2026 && $0.district == m.district } || m.id == "melissa-garland", "\(m.name)")
    }
}

@Test(arguments: [
    ("kyle-brown", Legislator.Chamber.house, "2026-12-31", "Appointed in 2023. Won in 2026 by 30,459 votes."),
    // Before the November 2026 results.
    ("kyle-brown", .house, "2026-10-01", "Appointed in 2023. Won in 2024 by 27,576 votes."),
    ("dylan-roberts", .senate, "2026-12-31", "First appointed to the House in 2017. Won in 2026 by 14,883 votes."),
    ("jeff-bridges", .senate, "2026-12-31", "Appointed in 2019. Won in 2024 by 20,540 votes."),
    ("jeff-bridges", .house, "2026-12-31", "Won in 2018 by 8,566 votes."),
    ("junie-joseph", .house, "2026-12-31", "Put on the ballot by a party committee in 2022. Won in 2026 with no opponent."),
    ("barbara-kirkmeyer", .senate, "2026-12-31", "Won in 2024 by 73,877 votes over a write-in candidate."),
    ("rebecca-keltie", .house, "2026-12-31", "Won in 2024 by 3 votes."),
    ("maria-gonzalez", .house, "2026-12-31", "Appointed by the governor in 2026. Hasn't won an election for this seat."),
])
func seatSummaries(_ id: String, _ chamber: Legislator.Chamber, _ day: String, _ words: String) {
    #expect(rules.seatSummary(of: id, in: chamber, on: TaxDate(day)!) == words)
}

/// An old vote is shown with how they held the seat that day, not what they won later.
@Test func oldVotesIgnoreLaterElections() {
    #expect(rules.seatSummary(of: "kyle-brown", in: .house, on: TaxDate("2023-05-01")!, isPast: true) == "Appointed in 2023. Hadn't won an election for this seat yet.")
    #expect(rules.seatSummary(of: "lois-court", in: .senate, on: TaxDate("2019-05-01")!, isPast: true) == nil)
    // Won in 2016, before the results on file, so it can't say there was no win.
    #expect(rules.seatSummary(of: "rachel-zenzinger", in: .senate, on: TaxDate("2017-05-10")!, isPast: true) == "Appointed in 2013.")
}
