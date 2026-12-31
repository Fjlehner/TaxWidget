import Testing
@testable import TaxEngine

@Test func buyingPowerMatchesTheOfficialIndex() throws {
    let rules = try TaxRules.colorado()
    // November 2008 was 212.425 and November 2026 was 336.040.
    let b = try #require(rules.buyingPower(since: 2008, on: TaxDate("2026-12-28")!))
    #expect(b.from == TaxDate("2008-11-01") && b.to == TaxDate("2026-11-01"))
    #expect(b.worthCents == 63_21 && b.lostCents == 36_79)
}

@Test func buyingPowerOnlyUsesMatchingMonths() throws {
    let rules = try TaxRules.colorado()
    func months(_ year: Int, _ day: String) -> [TaxDate?] {
        let b = rules.buyingPower(since: year, on: TaxDate(day)!)
        return [b?.from, b?.to]
    }
    // October 2025 was never published, so both sides use September.
    #expect(months(2020, "2025-10-20") == [TaxDate("2020-09-01"), TaxDate("2025-09-01")])
    #expect(months(2025, "2026-10-20") == [TaxDate("2025-09-01"), TaxDate("2026-09-01")])
    // Later dates keep using the newest month, but never compare a month with itself or the future.
    #expect(months(2008, "2027-06-01") == [TaxDate("2008-11-01"), TaxDate("2026-11-01")])
    #expect(months(2026, "2027-06-01") == [nil, nil] && months(2027, "2026-12-01") == [nil, nil])
    #expect(rules.buyingPower(since: 2007, on: TaxDate("2026-12-28")!) == nil)
    // Prices fell in the year to July 2009.
    #expect(try #require(rules.buyingPower(since: 2008, on: TaxDate("2009-07-15")!)).lostCents < 0)
}
