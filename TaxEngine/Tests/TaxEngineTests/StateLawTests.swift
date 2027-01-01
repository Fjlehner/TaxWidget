import Testing
@testable import TaxEngine

@Test func stateLawsSince2008() throws {
    let rules = try TaxRules.colorado(), laws = try #require(rules.stateLaws)
    #expect(laws.count == 24 && laws.allSatisfy { $0.year >= 2008 } && laws.count { $0.year >= 2018 } == 15)
    #expect(laws.compactMap(\.ballot) == ["Proposition AA", "Proposition EE", "Proposition KK"])
    // Only these seven have no confirmed final vote.
    #expect(laws.filter { rules.votes(on: $0) == nil }.map(\.name) == ["Senate Bill 09-108", "House Bill 09-1342", "House Bill 10-1191", "House Bill 10-1192", "House Bill 13-1110", "House Bill 13-1272", "Senate Bill 14-029"])
    #expect(laws.allSatisfy { law in rules.votes(on: law).map { $0.house.yes > $0.house.no && $0.house.yes + $0.house.no <= 65 && $0.senate.yes > $0.senate.no && $0.senate.yes + $0.senate.no <= 35 } ?? true })
    // Every law behind a charge in the guide is on the list.
    #expect((rules.stateCharges ?? []).allSatisfy { c in laws.contains { $0.decision == c.decision } })
}

@Test func everyLawHasTheGovernorWhoSignedIt() throws {
    let rules = try TaxRules.colorado(), signed = rules.signedLaws
    #expect(rules.governors == ["Gov. Jared Polis", "Gov. John Hickenlooper", "Gov. Bill Ritter"])
    let terms = ["Gov. Bill Ritter": 2007...2010, "Gov. John Hickenlooper": 2011...2018, "Gov. Jared Polis": 2019...2026]
    #expect(signed.allSatisfy { terms[$0.governor]?.contains($0.year) ?? false })
    // The 24 laws, plus one that restored a tax and one that changed a phone charge.
    #expect(Set(signed.map(\.name)) == Set((rules.stateLaws ?? []).map(\.name) + ["Senate Bill 18-088", "House Bill 25-1154"]) && signed.count == 26)
    #expect(rules.governors.map { g in signed.count { $0.governor == g } } == [16, 6, 4])
    #expect(signed.filter(\.hadVoters).map(\.name) == ["House Bill 24-1349", "House Bill 20-1427", "House Bill 13-1318"])
    // A 2011 law that ended a tax earns no thanks.
    #expect(!signed.contains { $0.name == "House Bill 11-1293" })
}

@Test func localIncreasesCountEachMeasureOnce() throws {
    let rules = try TaxRules.colorado(), day = TaxDate("2026-12-30")!
    #expect(rules.localIncreases(through: TaxDate("2008-01-01")!) == LocalIncreases(byVoters: 0, byOfficials: 0))
    // Counted by hand from the rules. January 2027 adds Wheat Ridge, West Metro Fire, Larimer County and Pueblo.
    #expect(rules.localIncreases(through: day) == LocalIncreases(byVoters: 45, byOfficials: 7))
    #expect(rules.localIncreases(through: TaxDate("2027-01-01")!) == LocalIncreases(byVoters: 49, byOfficials: 7))
}
