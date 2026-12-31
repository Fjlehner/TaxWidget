import Testing
@testable import TaxEngine

private func result(_ area: String, _ category: ItemCategory, _ cents: Int, fee: Int, tax: Int, on day: String = "2026-12-20") throws -> TaxBreakdown {
    try TaxEngine(rules: .colorado()).breakdown(of: Receipt(date: TaxDate(day)!, placeID: "lakewood-\(area)", lines: [.init(category: category, cents: cents)],
                                                            printedTaxCents: tax, printedFeeCents: ["lakewood-\(area)-pif": fee]))
}

/// The city publishes these worked examples. The first two are Belmar's, then Colorado Mills', then Creekside's.
@Test(arguments: [("belmar", ItemCategory.general, 7_500, 188, 423), ("belmar", .groceries, 1_600, 40, 8), ("mills", .general, 4_300, 60, 327),
                  ("mills", .groceries, 1_600, 22, 8), ("creekside", .general, 9_000, 135, 685)])
func cityExamplesMatch(_ area: String, _ category: ItemCategory, _ cents: Int, _ fee: Int, _ tax: Int) throws {
    let r = try result(area, category, cents, fee: fee, tax: tax)
    #expect(r.verdict == .matches && r.fees.first?.status == .matches && r.expectedLowCents == tax, "\(r.expectedLowCents) \(r.fees)")
}

@Test func lakewoodStoppedTaxingGroceries() throws {
    let r = try TaxEngine(rules: .colorado()).compare(Receipt(date: TaxDate("2026-12-20")!, placeID: "lakewood", lines: [.init(category: .groceries, cents: 10_000)], printedTaxCents: 50), to: TaxDate("2008-12-20")!)
    #expect(r.earlierTaxCents == 350 && r.currentTaxCents == 50 && r.changes.map(\.cents) == [-300] && r.changes[0].reason != nil)
}

/// $100 of recreational marijuana: 15% state, 0.5% county, 3% city, 1.1% RTD and SCFD. No fire tax.
@Test(arguments: ["2026-12-20", "2027-01-02"])
func lakewoodMarijuana(_ day: String) throws {
    let r = try TaxEngine(rules: .colorado()).breakdown(of: Receipt(date: TaxDate(day)!, placeID: "lakewood", lines: [.init(category: .retailMarijuana, cents: 10_000)], printedTaxCents: 1960))
    #expect(r.expectedLowCents == 1960 && r.verdict == .matches)
}
