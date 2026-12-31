import Testing
@testable import TaxEngine

@Test func earlierMemberIsFound() throws {
    let rules = try TaxRules.colorado(), nicotine = try #require(rules.decisions?["hb20-1427"])
    let then = try #require(rules.vote(on: nicotine, from: .house, district: 53))
    #expect(then.name == "Jennifer Arndt" && then.isYes == true && then.date.year == 2020)
    // Someone who left before the seat history begins is known by name only.
    let marijuana = try #require(rules.decisions?["sb17-267"])
    let senator = try #require(rules.vote(on: marijuana, from: .senate, district: 14))
    #expect(senator.name == "John Kefalas" && senator.isYes == true && senator.id == nil)
}

/// Every seat has one holder for every vote, and together they make up the official totals.
@Test func everySeatHasAVote() throws {
    let rules = try TaxRules.colorado()
    for law in rules.taxLaws {
        for (chamber, seats, call) in [(Legislator.Chamber.house, 65, law.house!), (.senate, 35, law.senate!)] {
            let votes = (1...seats).compactMap { rules.vote(on: law, from: chamber, district: $0) }
            #expect(votes.count == seats && Set(votes.map(\.name)).count == seats, "\(law.name) \(chamber)")
            #expect(votes.count { $0.isYes == true } == call.yes && votes.count { $0.isYes == false } == call.no, "\(law.name) \(chamber)")
        }
    }
}
