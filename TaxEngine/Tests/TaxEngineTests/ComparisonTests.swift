import Foundation
import Testing
@testable import TaxEngine

private func buy(_ d: String, _ place: String, _ cents: Int, tax: Int, _ category: ItemCategory = .general,
                 delivery: Bool = false) -> Receipt {
    Receipt(date: date(d), placeID: place, lines: [.init(category: category, cents: cents)],
            printedTaxCents: tax, isDelivery: delivery)
}

@Test func realOnlineOrderComparedWithLastYear() throws {
    let r = try engine().compare(buy("2026-12-10", "loveland", 1199, tax: 83, delivery: true), yearsAgo: 1)
    #expect((r.earlierTaxCents, r.currentTaxCents) == (80, 83))
    #expect(r.deliveryFeeChanges.map(\.cents) == [3])
    #expect(r.sentences(comparedWith: "a year ago") == [
        "You paid 3¢ more tax than a year ago because of Larimer County's 0.25% early childhood tax, brought about by a county ballot measure voters approved in November 2025.",
        "The delivery fee was 3¢ more than a year ago because of the state's yearly delivery fee adjustment, brought about by state law, which resets the fee each July and lets it rise with inflation.",
    ])
}

@Test func storeOnOldRateDoesNotClaimYouPaidMore() throws {
    let r = try engine().compare(buy("2026-02-10", "fort-collins", 1771, tax: 143, .preparedFood), yearsAgo: 1)
    #expect(r.differenceCents == 4)
    #expect(!r.chargedAsExpected)
    #expect(r.sentences(comparedWith: "a year ago").first?.hasPrefix("The tax due was 4¢ more") == true)
}

@Test func eachIncreaseIsListedSeparately() throws {
    let r = try engine().compare(buy("2027-01-02", "fort-collins", 10_000, tax: 860), yearsAgo: 2)
    #expect((r.earlierTaxCents, r.currentTaxCents) == (805, 860))
    #expect(r.changes.map(\.cents) == [25, 30])
    #expect(r.changes.map(\.effectiveOn) == [date("2026-01-01"), date("2027-01-01")])
    #expect(r.changes.allSatisfy { $0.reason != nil })
}

@Test func newTaxAndEndedExemptionAreExplained() throws {
    let e = try engine()
    let rail = try e.compare(buy("2027-07-01", "loveland", 10_000, tax: 758), to: date("2027-06-30"))
    #expect(rail.changes.map(\.id) == ["frpr"] && rail.changes.map(\.cents) == [33])
    // Past the verified date, so it must not claim what was paid.
    #expect(!rail.chargedAsExpected)
    let software = try e.compare(buy("2027-01-01", "loveland", 10_000, tax: 290, .downloadedSoftware), to: date("2026-12-31"))
    #expect(software.changes.map(\.id) == ["co", "larimer", "larimer"] && software.changes.map(\.cents) == [290, 105, 30])
    // Larimer County's own increase starts the same day, and gets only its part.
    #expect(software.changes.map { $0.reason?.authority.contains("26-1223") } == [true, true, false])
    #expect(software.unverifiedItems.map(\.jurisdictionID) == ["loveland"])
}

@Test func noChangeSaysNothing() throws {
    let r = try engine().compare(buy("2025-06-01", "fort-collins", 10_000, tax: 805), yearsAgo: 1)
    #expect(r.differenceCents == 0 && r.sentences(comparedWith: "a year ago").isEmpty)
}

@Test func missingReasonIsAdmitted() throws {
    let e = try editedEngine("wheat-ridge") { j in
        var rates = j["rates"] as! [[String: Any]]
        rates[rates.count - 1]["reason"] = nil
        j["rates"] = rates
    }
    let r = try e.compare(buy("2027-01-02", "wheat-ridge-north", 10_000, tax: 900), to: date("2026-12-31"))
    #expect(r.sentences(comparedWith: "last week") == [
        "You paid $1.00 more tax than last week because of a change by City of Wheat Ridge (reason not confirmed)."])
}

/// The Colorado rules with one jurisdiction changed.
private func editedEngine(_ id: String, _ edit: (inout [String: Any]) -> Void) throws -> TaxEngine {
    var root = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(TaxRules.colorado())) as? [String: Any])
    var list = try #require(root["jurisdictions"] as? [[String: Any]])
    let i = try #require(list.firstIndex { $0["id"] as? String == id })
    edit(&list[i])
    root["jurisdictions"] = list
    return TaxEngine(rules: try TaxRules(json: JSONSerialization.data(withJSONObject: root)))
}

@Test func changesAlwaysAddUp() throws {
    let e = try engine()
    for place in ["fort-collins", "loveland", "loveland-centerra"] {
        for cents in stride(from: 1, through: 20_000, by: 13) {
            let r = try e.compare(buy("2027-07-02", place, cents, tax: 0), to: date("2024-01-01"))
            #expect(r.changes.reduce(0) { $0 + $1.cents } == r.differenceCents)
            let direct = try e.breakdown(of: buy("2024-01-01", place, cents, tax: 0)).expectedLowCents
            #expect(r.earlierTaxCents == direct)
        }
    }
}

@Test func manyReceiptsAreCombined() throws {
    let s = try engine().compare([
        buy("2026-06-01", "fort-collins", 10_000, tax: 830), buy("2026-07-01", "loveland", 20_000, tax: 1390),
        buy("2024-10-15", "loveland-centerra", 10_000, tax: 557)], yearsAgo: 1)
    #expect(s.changes.map(\.cents) == [75])
    #expect(s.skipped == [2])
}

@Test func comparisonDatesAreChecked() throws {
    let e = try engine(), r = buy("2026-06-01", "fort-collins", 100, tax: 8)
    #expect(throws: TaxError.comparisonNotEarlier) { try e.compare(r, to: r.date) }
    #expect(throws: TaxError.comparisonNotEarlier) { try e.compare(r, yearsAgo: 0) }
    #expect(throws: TaxError.dateNotCovered(date("2006-06-01"))) { try e.compare(r, yearsAgo: 20) }
    #expect(date("2028-02-29").yearsEarlier(1) == date("2027-02-28"))
    #expect(date("2026-12-31").nextDay == date("2027-01-01") && date("2028-02-28").nextDay == date("2028-02-29"))
}

@Test func denverSince2008ListsEveryMeasure() throws {
    let r = try engine().compare(buy("2026-12-27", "denver", 10_000, tax: 915), yearsAgo: 18)
    #expect((r.earlierTaxCents, r.currentTaxCents) == (772, 915))
    #expect(r.changes.map(\.cents) == [-10, 3, 25, 25, 8, 8, 25, 25, 34])
    #expect(r.changes.allSatisfy { $0.reason != nil })
    let lines = r.sentences(comparedWith: "in 2008")
    #expect(lines.count == 10)
    #expect(lines[0] == "In all, you paid $1.43 more tax than in 2008.")
    #expect(lines[1].hasPrefix("You paid 10¢ less tax than in 2008 because of the end of the 0.1% football stadium tax"))
}

@Test(arguments: [("2008-06-01", 772), ("2011-12-31", 772), ("2012-01-01", 762), ("2014-12-31", 762), ("2015-01-01", 765),
                  ("2018-12-31", 765), ("2019-01-01", 831), ("2021-01-01", 881), ("2024-12-31", 881), ("2025-01-01", 915)])
func denverRateOnEachDate(_ d: String, _ cents: Int) throws {
    let r = try engine().breakdown(of: buy(d, "denver", 10_000, tax: cents))
    #expect(r.expectedLowCents == cents && r.verdict == .matches)
}

@Test func denverRestaurantsOnlyLostTheStadiumTax() throws {
    let r = try engine().compare(buy("2026-12-27", "denver", 10_000, tax: 800, .preparedFood), yearsAgo: 18)
    #expect((r.earlierTaxCents, r.currentTaxCents) == (810, 800))
    #expect(r.changes.map(\.id) == ["football-stadium"])
}

@Test func softwareTaxOf2010CameAndWent() throws {
    let r = try engine().compare(buy("2027-01-02", "denver", 10_000, tax: 290, .downloadedSoftware), to: date("2009-01-01"))
    #expect(r.changes.map(\.cents) == [290, -290, 290])
    #expect(r.changes.allSatisfy { $0.reason != nil })
}

@Test func deliveryFeeCreationAndAdjustmentsAreSeparate() throws {
    let r = try engine().compare(buy("2026-12-10", "denver", 1_000, tax: 92, delivery: true), yearsAgo: 8)
    #expect(r.deliveryFeeChanges.map(\.cents) == [27, 4])
    #expect(r.deliveryFeeChanges.first?.reason?.authority.contains("21-260") == true)
}

/// Finding out a rule later must never look like a tax change.
@Test func newlyVerifiedRuleIsNotAnIncrease() throws {
    let e = try editedEngine("denver") {
        $0["categories"] = ["preparedFood": [["from": "2020-01-01", "treatment": "general", "source": "test"]]]
    }
    let r = try e.compare(buy("2020-06-01", "denver", 10_000, tax: 0, .preparedFood), to: date("2019-06-01"))
    #expect(r.changes.isEmpty && r.unverifiedItems.map(\.jurisdictionID) == ["denver"])
}

/// These places must always be able to say why a rate changed.
@Test(arguments: [("denver", "2008-01-01"), ("fort-collins", "2008-01-01"), ("loveland", "2008-01-01"),
                  ("wheat-ridge", "2008-01-01"), ("colorado-springs", "2008-01-01"), ("loveland-centerra", "2024-01-01"),
                  ("boulder", "2008-01-01"), ("longmont", "2008-01-01"), ("aspen", "2008-01-01"), ("wheat-ridge-north", "2008-01-01"), ("lakewood", "2008-01-01"), ("greeley", "2008-01-01"), ("windsor", "2008-01-01"), ("windsor-larimer", "2008-01-01"),
                  ("aurora", "2008-01-01"), ("aurora-adams", "2008-01-01"), ("aurora-douglas", "2008-01-01"), ("centennial", "2008-01-01"), ("arvada", "2008-01-01"),
                  ("arvada-adams", "2008-01-01"), ("westminster", "2008-01-01"), ("westminster-jefferson", "2008-01-01"), ("thornton", "2008-01-01"),
                  ("thornton-outlets", "2025-01-01"), ("pueblo", "2008-01-01"), ("pueblo-crossing", "2026-01-01"), ("lakewood-belmar", "2015-07-01")])
func everyChangeHasAReason(_ place: String, _ start: String) throws {
    let e = try engine()
    for category in ItemCategory.allCases {
        for cents in [1, 33, 1_999, 100_000] {
            let r = try e.compare(buy("2027-12-31", place, cents, tax: 0, category), to: date(start))
            // The state's lists of exemptions don't say who decided a change to them.
            let lists = Set(e.rules.jurisdictions.flatMap { j in (j.exemptions ?? []).map { "\(j.id) \($0.from)" } })
            for change in r.changes where !lists.contains("\(change.id) \(change.effectiveOn)") { #expect(change.reason != nil, "\(place) \(category) \(change.id)") }
            #expect(r.changes.reduce(0) { $0 + $1.cents } == r.differenceCents)
        }
    }
}

/// Total tax on $100 at each rate change, and on the day before some of them.
private let cityRates: [String: [String: Int]] = [
    "fort-collins": ["2008-01-01": 670, "2010-12-31": 670, "2011-01-01": 755, "2012-06-30": 755, "2012-07-01": 735,
                     "2015-01-01": 740, "2018-01-01": 730, "2019-01-01": 755, "2023-12-31": 755, "2024-01-01": 805,
                     "2025-12-31": 805, "2026-01-01": 830, "2027-01-01": 860],
    "loveland": ["2008-01-01": 670, "2012-07-01": 650, "2015-01-01": 655, "2018-01-01": 645, "2019-01-01": 670,
                 "2025-12-31": 670, "2026-01-01": 695, "2027-01-01": 725],
    "aspen": ["2008-01-01": 860, "2009-01-01": 910, "2009-08-31": 910, "2009-09-01": 900, "2013-01-01": 930, "2025-12-31": 930, "2026-01-01": 1035, "2027-01-01": 1035],
    "colorado-springs": ["2008-01-01": 740, "2012-12-31": 740, "2013-01-01": 763, "2016-01-01": 825,
                         "2020-12-31": 825, "2021-01-01": 820, "2027-01-01": 820],
    "wheat-ridge": ["2008-01-01": 760, "2011-12-31": 760, "2012-01-01": 750, "2016-12-31": 750,
                    "2017-01-01": 800, "2026-12-31": 800, "2027-01-01": 975],
    "lakewood": ["2008-01-01": 760, "2011-12-31": 760, "2012-01-01": 750, "2026-12-31": 750, "2027-01-01": 825],
    "wheat-ridge-north": ["2008-01-01": 760, "2012-01-01": 750, "2017-01-01": 800, "2026-12-31": 800, "2027-01-01": 900],
]

@Test(arguments: ["fort-collins", "loveland", "colorado-springs", "wheat-ridge", "wheat-ridge-north", "lakewood"])
func cityRateOnEachDate(_ place: String) throws {
    let e = try engine()
    for (d, cents) in try #require(cityRates[place]) {
        let r = try e.breakdown(of: buy(d, place, 10_000, tax: cents))
        #expect(r.expectedLowCents == cents && r.verdict == .matches, "\(place) \(d)")
    }
}

@Test(arguments: [("fort-collins", [85, -20, 10, -5, -10, 25, 50, 25]), ("loveland", [-20, 10, -5, -10, 25, 25]),
                  ("colorado-springs", [23, 62, -5]), ("wheat-ridge", [-10, 50])])
func changesSince2008(_ place: String, _ cents: [Int]) throws {
    let e = try engine()
    let now = try e.breakdown(of: buy("2026-12-27", place, 10_000, tax: 0)).expectedLowCents
    let r = try e.compare(buy("2026-12-27", place, 10_000, tax: now), yearsAgo: 18)
    #expect(r.changes.map(\.cents) == cents)
    #expect(r.changes.allSatisfy { $0.reason != nil })
}

@Test func lovelandGroceryTaxEnded() throws {
    let r = try engine().compare(buy("2024-01-02", "loveland", 10_000, tax: 0, .groceries), yearsAgo: 1)
    #expect((r.earlierTaxCents, r.currentTaxCents) == (300, 0))
    #expect(r.sentences(comparedWith: "a year ago").first?.contains("3% grocery tax, brought about by Question 300") == true)
}

private func ride(_ day: String, fee: Int) -> Receipt {
    Receipt(date: date(day), placeID: "fort-collins", lines: [ReceiptLine(category: .ride, cents: 1252)], printedTaxCents: 0,
            printedFeeCents: [FeeCheck.rideID: fee, FeeCheck.driverSupportID: 7])
}

@Test(arguments: [("2022-08-01", 30), ("2023-08-01", 31), ("2024-08-01", 32), ("2025-08-01", 34), ("2026-12-10", 36), ("2026-12-10", 19)])
func rideFeeMatches(_ day: String, _ cents: Int) throws {
    let r = try engine().breakdown(of: ride(day, fee: cents))
    #expect(r.fees.first { $0.id == FeeCheck.rideID }?.status == .matches)
    #expect(r.fees.first { $0.id == FeeCheck.driverSupportID }?.status == .notChecked)
    // Only the city's own treatment of rides is unconfirmed.
    #expect(r.verdict == .uncertain && r.expectedLowCents == 0 && r.unverifiedItems.map(\.jurisdictionID) == ["fort-collins"])
}

@Test func rideFeeHistory() throws {
    let e = try engine()
    #expect(try e.compare(ride("2026-12-10", fee: 36), yearsAgo: 18).deliveryFeeChanges.map(\.cents) == [30, 6])
    #expect(try e.compare(ride("2026-12-10", fee: 19), yearsAgo: 18).deliveryFeeChanges.map(\.cents) == [15, 4])
    #expect(try e.breakdown(of: ride("2026-12-10", fee: 50)).fees.first?.status == .higher)
}

/// Total tax on $1,000 at each change. These rates have half cents on $100.
@Test(arguments: [
    ("boulder", ["2008-01-01": 8160, "2011-01-01": 8310, "2012-01-01": 8210, "2014-01-01": 8360, "2015-01-01": 8845,
                 "2020-01-01": 8845, "2023-01-01": 9045, "2025-01-01": 9045, "2026-01-01": 9195, "2027-01-01": 9195]),
    ("longmont", ["2008-01-01": 8025, "2011-01-01": 8175, "2012-01-01": 8075, "2015-01-01": 8260, "2018-01-01": 8515,
                  "2023-01-01": 8715, "2026-01-01": 8865])])
func boulderCountyCitiesOnEachDate(_ place: String, _ rates: [String: Int]) throws {
    for (d, cents) in rates {
        let r = try engine().breakdown(of: buy(d, place, 100_000, tax: cents))
        #expect(r.expectedLowCents == cents && r.verdict == .matches, "\(place) \(d)")
    }
}

@Test func boulderFoodRates() throws {
    let e = try engine()
    // Matches the city's 2026 food service total of 9.345%.
    #expect(try e.breakdown(of: buy("2026-12-01", "boulder", 100_000, tax: 0, .preparedFood)).expectedLowCents == 9345)
    // Only the cities tax groceries, not the county.
    #expect(try e.breakdown(of: buy("2026-12-01", "boulder", 100_000, tax: 0, .groceries)).expectedLowCents == 3860)
    #expect(try e.breakdown(of: buy("2026-12-01", "longmont", 100_000, tax: 0, .groceries)).expectedLowCents == 3530)
}

/// One tax replaced another at the same rate, so both are listed and the total is unchanged.
@Test func replacedTaxesAreBothListed() throws {
    let e = try engine()
    let r = try e.compare(buy("2026-12-27", "boulder", 100_000, tax: 9195), yearsAgo: 18)
    #expect(r.changes.map(\.cents) == [150, -100, 150, 185, 300, -185, 185, 100, 100, -185, 185, 150])
    #expect(r.changes.reduce(0) { $0 + $1.cents } == r.differenceCents && r.differenceCents == 1035)
    let one = try e.compare(buy("2020-06-01", "longmont", 100_000, tax: 8515), yearsAgo: 1)
    #expect(one.differenceCents == 0 && one.changes.map(\.cents) == [-185, 185])
    #expect(one.sentences(comparedWith: "a year ago").first == "In all, the tax is the same as a year ago.")
    #expect(try e.compare(buy("2020-06-01", "longmont", 100_000, tax: 3530, .groceries), yearsAgo: 1).changes.isEmpty)
}
