import Testing
@testable import TaxEngine

private func tax(_ place: String, _ day: String, _ category: ItemCategory = .general, _ cents: Int = 100_000) throws -> TaxBreakdown {
    try TaxEngine(rules: .colorado()).breakdown(of: Receipt(date: TaxDate(day)!, placeID: place, lines: [.init(category: category, cents: cents)], printedTaxCents: 0))
}

/// Total tax on $1,000 in the eight cities added together. The 2026 totals are the ones each city publishes.
private let newCityRates: [String: [String: Int]] = [
    "greeley": ["2008-01-01": 6360, "2015-12-31": 6360, "2016-01-01": 7010, "2026-12-31": 7010, "2027-01-01": 7010],
    "windsor": ["2008-01-01": 6100, "2014-12-31": 6100, "2015-01-01": 6850, "2023-01-01": 6550, "2027-01-01": 6550],
    "windsor-larimer": ["2008-01-01": 6900, "2015-01-01": 7500, "2023-01-01": 7350, "2026-01-01": 7600, "2027-01-01": 7900],
    "aurora": ["2008-01-01": 8100, "2012-01-01": 8000, "2027-01-01": 8000], "aurora-adams": ["2026-12-31": 8500], "aurora-douglas": ["2026-12-31": 8750],
    "centennial": ["2008-01-01": 6850, "2012-01-01": 6750, "2026-12-31": 6750],
    "arvada": ["2008-01-01": 8060, "2012-01-01": 7960, "2027-01-01": 7960], "arvada-adams": ["2026-12-31": 8210],
    "westminster": ["2008-01-01": 8700, "2012-01-01": 8600, "2025-12-31": 8600, "2026-01-01": 9000, "2027-01-01": 9000],
    "westminster-jefferson": ["2025-12-31": 8350, "2026-01-01": 8750],
    "thornton": ["2008-01-01": 8600, "2012-01-01": 8500, "2027-01-01": 8500],
    "pueblo": ["2008-01-01": 7400, "2017-12-31": 7400, "2018-01-01": 7600, "2026-12-31": 7600, "2027-01-01": 7767]]

@Test func newCityTotals() throws {
    for (place, totals) in newCityRates { for (day, cents) in totals { #expect(try tax(place, day).expectedLowCents == cents, "\(place) \(day)") } }
}

/// Greeley's food rate leaves out the street tax. Jefferson County taxes groceries and Adams County doesn't.
@Test(arguments: [("greeley", 3460), ("windsor", 3650), ("windsor-larimer", 3650), ("aurora", 0), ("centennial", 0), ("arvada", 3960), ("arvada-adams", 3460),
                  ("westminster", 4250), ("westminster-jefferson", 4750), ("thornton", 3750), ("pueblo", 0)])
func newCityGroceries(_ place: String, _ cents: Int) throws { #expect(try tax(place, "2026-12-20", .groceries).expectedLowCents == cents) }

@Test func newCityCigarettes() throws {
    #expect(try tax("aurora", "2019-11-30", .cigarettes).expectedLowCents == 4000 && tax("aurora", "2019-12-01", .cigarettes).expectedLowCents == 7750)
    #expect(try tax("westminster", "2020-12-31", .cigarettes).expectedLowCents == 4000 && tax("westminster", "2026-12-20", .cigarettes).expectedLowCents == 8250)
    #expect(try tax("thornton", "2026-12-20", .cigarettes).expectedLowCents == 4000 && tax("pueblo", "2026-12-20", .cigarettes).expectedLowCents == 2900)
    // The city's rule isn't known, so the app doesn't claim a match.
    for city in ["greeley", "windsor", "arvada"] { #expect(try tax(city, "2026-12-20", .cigarettes).unverifiedItems.map(\.jurisdictionID) == [city]) }
}

@Test func newCityMarijuana() throws {
    // 15% state, the county, RTD and SCFD, and the city's regular and added rates.
    #expect(try tax("aurora", "2026-12-20", .retailMarijuana).expectedLowCents == 25_100 && tax("aurora", "2019-12-20", .retailMarijuana).expectedLowCents == 24_100)
    // The state lists Adams County as not taxing it in 2025 and 2026.
    #expect(try tax("thornton", "2024-12-20", .retailMarijuana).expectedLowCents == 25_600 && tax("thornton", "2027-02-01", .retailMarijuana).expectedLowCents == 25_600)
    #expect(try tax("thornton", "2026-12-20", .retailMarijuana).expectedLowCents == 24_850 && tax("thornton", "2026-12-20", .medicalMarijuana).expectedLowCents == 13_500)
}

/// Senate Bill 26-172 lists the rail district's cities.
@Test func onlyTheDistrictsCitiesPayTheRailTax() throws {
    let rules = try TaxRules.colorado()
    let paying = Set(rules.places.filter { $0.jurisdictions.contains("frpr") && $0.isFromStateTables != true && $0.partOf == nil && $0.localFees == nil }.map(\.id))
    #expect(paying == ["denver", "lakewood", "wheat-ridge", "colorado-springs", "fort-collins", "loveland", "boulder", "longmont", "arvada", "centennial", "pueblo", "westminster"])
}

@Test func windsorsTwoChangesAreSeparate() throws {
    let r = try TaxEngine(rules: .colorado()).compare(Receipt(date: TaxDate("2023-06-01")!, placeID: "windsor", lines: [.init(category: .general, cents: 100_000)], printedTaxCents: 6550), yearsAgo: 1)
    #expect(r.changes.map(\.cents) == [-550, 250] && r.changes.allSatisfy { $0.reason != nil })
}

@Test func newFeeAreas() throws {
    // $100 plus the fee, then taxed: 2.4% and 7.1% at the outlets, 0.5% and 7.6% at Pueblo Crossing.
    for (area, fee, cents) in [("thornton-outlets", 240, 727), ("pueblo-crossing", 50, 764)] {
        let r = try TaxEngine(rules: .colorado()).breakdown(of: Receipt(date: TaxDate("2026-12-20")!, placeID: area, lines: [.init(category: .general, cents: 10_000)], printedTaxCents: cents, printedFeeCents: ["\(area)-pif": fee]))
        #expect(r.verdict == .matches && r.fees.first?.status == .matches && r.expectedLowCents == cents, "\(area) \(r.expectedLowCents)")
    }
}
