import Testing
@testable import TaxEngine

private func starts(_ day: String, _ lines: [(ItemCategory, Int)]) throws -> [TaxStart] {
    TaxEngine(rules: try .colorado()).stateTaxStarting(after: Receipt(date: TaxDate(day)!, placeID: "fort-collins", lines: lines.map { .init(category: $0.0, cents: $0.1) }, printedTaxCents: 0))
}

@Test func softwareBoughtIn2026WarnsAbout2027() throws {
    let all = try starts("2026-12-31", [(.downloadedSoftware, 15_00), (.downloadedSoftware, 5_00), (.general, 40_00)])
    let start = try #require(all.first)
    #expect(all.count == 1 && start.from == TaxDate("2027-01-01") && start.priceCents == 20_00 && start.cents == 58)
    #expect(start.reason.decision == "hb26-1223" && start.source.contains("tax.colorado.gov"))
    #expect(start.detail(price: "$20.00") == "State sales tax, 2.9% of $20.00" && start.title == "Sales tax starts in 2027")
}

@Test func noWarningWhenItIsTaxedOrFarOff() throws {
    #expect(try starts("2027-01-01", [(.downloadedSoftware, 20_00)]).isEmpty)
    #expect(try starts("2025-12-31", [(.downloadedSoftware, 20_00)]).isEmpty)
    #expect(try starts("2026-12-31", ItemCategory.allCases.filter { $0 != .downloadedSoftware }.map { ($0, 20_00) }).isEmpty)
    #expect(try starts("2026-12-31", [(.downloadedSoftware, 20_00), (.downloadedSoftware, -20_00)]).isEmpty)
}
