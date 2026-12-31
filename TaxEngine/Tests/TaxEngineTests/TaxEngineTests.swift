import Foundation
import Testing
@testable import TaxEngine

/// The same file will test the Android engine.
struct Case: Decodable, Sendable, CustomTestStringConvertible {
    struct Line: Decodable, Sendable { let category: ItemCategory; let cents: Int }
    struct Expect: Decodable, Sendable {
        let lowCents: Int, highCents: Int, verdict: String
        let shares: [String: Int], unattributedCents: Int, earlyJurisdiction: String?
        let outdatedJurisdiction: String?, fees: [String: String]?
    }
    let name: String, date: TaxDate, place: String, lines: [Line], printedTaxCents: Int, expect: Expect
    let isDelivery: Bool?, printedFeeCents: [String: Int]?
    var testDescription: String { name }

    static let all: [Case] = {
        let url = Bundle.module.url(forResource: "receipts", withExtension: "json")!
        return try! JSONDecoder().decode([Case].self, from: Data(contentsOf: url))
    }()
}

func date(_ s: String) -> TaxDate { TaxDate(s)! }
func engine() throws -> TaxEngine { TaxEngine(rules: try .colorado()) }

@Test(arguments: Case.all)
func sharedReceipt(_ c: Case) throws {
    let r = try engine().breakdown(of: Receipt(
        date: c.date, placeID: c.place,
        lines: c.lines.map { ReceiptLine(category: $0.category, cents: $0.cents) },
        printedTaxCents: c.printedTaxCents,
        isDelivery: c.isDelivery ?? false, printedFeeCents: c.printedFeeCents ?? [:]))
    #expect(r.expectedLowCents == c.expect.lowCents)
    #expect(r.expectedHighCents == c.expect.highCents)
    #expect(r.verdict.rawValue == c.expect.verdict)
    #expect(Dictionary(uniqueKeysWithValues: r.shares.map { ($0.jurisdictionID, $0.cents) }) == c.expect.shares)
    #expect(r.unattributedCents == c.expect.unattributedCents)
    #expect(r.chargedEarly?.jurisdictionID == c.expect.earlyJurisdiction)
    #expect(r.outdatedRate?.jurisdictionID == c.expect.outdatedJurisdiction)
    #expect(Dictionary(uniqueKeysWithValues: r.fees.map { ($0.id, $0.status.rawValue) }) == c.expect.fees ?? [:])
}

/// Checking every place takes a while, so tests that do it run in parts at the same time.
let everyPlace = 0..<16
func places(_ rules: TaxRules, part: Int) -> [Place] { rules.places.enumerated().filter { $0.offset % everyPlace.count == part }.map(\.element) }

@Test(arguments: everyPlace) func sharesAlwaysAddUpToPrintedTax(_ part: Int) throws {
    let e = try engine()
    for place in places(e.rules, part: part) {
        for day in ["2026-01-01", "2026-12-31", "2027-01-01", "2027-07-01"] {
            for cents in stride(from: 1, through: 30_000, by: 37) {
                let lines = [ReceiptLine(category: .general, cents: cents), .init(category: .groceries, cents: cents / 3)]
                for printed in [0, cents / 12, cents / 5] {
                    let r = try e.breakdown(of: Receipt(date: date(day), placeID: place.id, lines: lines, printedTaxCents: printed))
                    // Recording hundreds of thousands of passes takes longer than the math.
                    if r.shares.reduce(0, { $0 + $1.cents }) + r.unattributedCents != printed { Issue.record("\(place.id) \(day) \(cents) \(printed)") }
                }
            }
        }
    }
}

@Test func roundingNeverLooksLikeAnOvercharge() throws {
    // Stores that round every line, or every jurisdiction, up or down must still match.
    let e = try engine()
    for cents in 1...3_000 {
        let perLine = (cents * 9150 + 50_000) / 100_000 * 5
        let perJurisdiction = [2900, 5150, 1000, 100].reduce(0) { $0 + (cents * 5 * $1 + 50_000) / 100_000 }
        for printed in [perLine, perJurisdiction] {
            let r = try e.breakdown(of: Receipt(date: date("2026-12-27"), placeID: "denver",
                lines: Array(repeating: .init(category: .general, cents: cents), count: 5), printedTaxCents: printed))
            #expect(r.verdict == .matches, "5 × \(cents) cents, tax \(printed)")
        }
    }
}

@Test func softwareBecomesTaxableByStateIn2027() throws {
    func low(_ d: String) throws -> TaxBreakdown {
        try engine().breakdown(of: Receipt(date: date(d), placeID: "fort-collins",
            lines: [.init(category: .downloadedSoftware, cents: 10_000)], printedTaxCents: 290))
    }
    // Fort Collins taxed it before the state and county did.
    let before = try low("2026-12-31"), after = try low("2027-01-01")
    #expect(before.expectedLowCents == 435 && before.unverifiedItems.isEmpty)
    #expect(after.expectedLowCents == 435 + 290 + 135 && after.unverifiedItems.isEmpty)
    // The city's guide is from September 2024.
    #expect(try low("2024-09-03").unverifiedItems.map(\.jurisdictionID) == ["fort-collins"])
}

/// Local taxes the state collects follow its rule. Cities that collect their own don't.
@Test func stateCollectedTaxesFollowTheSoftwareRule() throws {
    for j in try engine().rules.jurisdictions where j.id != "co" {
        let rules = j.categories["downloadedSoftware"]
        if j.kind != .city || j.exemptions != nil && j.collectsOwnTax != true { #expect(rules?.map(\.treatment) == [.exempt, .general] && rules?.last?.from == date("2027-01-01"), "\(j.id)") }
        else { #expect(rules == nil || j.id == "fort-collins", "\(j.id)") }
    }
}

@Test func deliveryFeePartsAddUp() throws {
    let e = try engine()
    #expect(e.deliveryFee(on: date("2026-06-30"))?.totalCents == 28)
    let fee = try #require(e.deliveryFee(on: date("2026-12-27")))
    #expect(fee.components.count == 6)
    #expect(fee.components.reduce(0) { $0 + $1.hundredthsOfCent } == 3100)
    #expect(e.deliveryFee(on: date("2027-07-01")) == nil)
}

@Test func discountsReduceTheTaxedAmount() throws {
    let r = try engine().breakdown(of: Receipt(date: date("2026-12-27"), placeID: "denver",
        lines: [.init(category: .general, cents: 12_000), .init(category: .general, cents: -2_000)], printedTaxCents: 915))
    #expect(r.verdict == .matches)
}

@Test func weakRatesAreReported() throws {
    let r = try engine().breakdown(of: Receipt(date: date("2027-01-05"), placeID: "denver",
        lines: [.init(category: .general, cents: 10_000)], printedTaxCents: 915))
    #expect(r.weakRates == [.init(jurisdictionID: "denver", confidence: .unconfirmed)])
}

@Test func centerraGroceryFeesAreUnverified() throws {
    let r = try engine().breakdown(of: Receipt(date: date("2026-12-27"), placeID: "loveland-centerra",
        lines: [.init(category: .groceries, cents: 1_000)], printedTaxCents: 0))
    #expect(r.verdict == .uncertain)
    #expect(r.unverifiedItems.map(\.jurisdictionID) == ["centerra-pif", "centerra-rsf"])
}

@Test func badInputIsRejected() throws {
    let e = try engine()
    func run(_ d: String, _ place: String, _ cents: Int) throws {
        _ = try e.breakdown(of: Receipt(date: date(d), placeID: place,
            lines: [.init(category: .general, cents: cents)], printedTaxCents: 0))
    }
    #expect(throws: TaxError.unknownPlace("cheyenne")) { try run("2026-12-27", "cheyenne", 100) }
    #expect(throws: TaxError.dateNotCovered(date("2007-12-31"))) { try run("2007-12-31", "denver", 100) }
    #expect(throws: TaxError.negativeCategoryTotal(.general)) { try run("2026-12-27", "denver", -100) }
    for bad in ["2026-02-29", "2026-13-01", "2026-1-1", "12/27/2026", "+026-01-01"] { #expect(TaxDate(bad) == nil) }
}

@Test func overlappingRatesAreRejected() throws {
    let encoded = try JSONEncoder().encode(TaxRules.colorado())
    var root = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    var list = try #require(root["jurisdictions"] as? [[String: Any]])
    let rates = try #require(list[0]["rates"] as? [[String: Any]])
    list[0]["rates"] = rates + rates
    root["jurisdictions"] = list
    let broken = try JSONSerialization.data(withJSONObject: root)
    #expect(throws: TaxError.self) { try TaxRules(json: broken) }
}

/// Ammunition for $79.98 with the state's 6.5% tax, and 8.3% sales tax charged on both.
private func ammunition(tax: Int = 707, fee: Int? = 520) -> Receipt {
    Receipt(date: date("2026-12-29"), placeID: "fort-collins", lines: [.init(category: .ammunition, cents: 7998)],
            printedTaxCents: tax, printedFeeCents: fee.map { [FeeCheck.exciseID: $0] } ?? [:])
}

@Test func ammunitionTax() throws {
    let e = try engine()
    let r = try e.breakdown(of: ammunition())
    #expect(r.verdict == .matches && r.expectedLowCents == 707)
    #expect(r.fees.map(\.status) == [.matches] && r.fees[0].expectedCents == 520)
    // A store that leaves the state's tax out of the sales tax also matches, and one that pays it says nothing.
    #expect(try e.breakdown(of: ammunition(tax: 664)).verdict == .matches)
    let hidden = try e.breakdown(of: ammunition(tax: 664, fee: nil))
    #expect(hidden.verdict == .matches && hidden.fees.map(\.status) == [.notShown])
}

@Test func ammunitionTaxHistory() throws {
    let r = try engine().compare(ammunition(), yearsAgo: 2)
    #expect(r.changes.reduce(0) { $0 + $1.cents } == r.differenceCents)
    let onTop = try #require(r.changes.first { $0.id == FeeCheck.exciseID })
    // 8.05% of $5.20 when it started. Larimer County's later increase adds the other cent.
    #expect(onTop.cents == 42 && onTop.effectiveOn == date("2025-04-01"))
    #expect(r.deliveryFeeChanges.map(\.cents) == [520])
    #expect(r.paidIncreases(on: ammunition())["hb24-1349"] == 562)
    // The tax already existed a year earlier.
    let recent = try engine().compare(ammunition(), yearsAgo: 1)
    #expect(recent.deliveryFeeChanges.isEmpty && !recent.changes.contains { $0.id == FeeCheck.exciseID })
}

@Test func groceryTaxIsShownOnItsOwn() throws {
    let r = try engine().breakdown(of: Receipt(date: date("2026-12-29"), placeID: "fort-collins",
        lines: [.init(category: .groceries, cents: 1297), .init(category: .general, cents: 948)], printedTaxCents: 108, printedFeeCents: [FeeCheck.bagID: 10]))
    #expect(r.verdict == .matches && r.groceryShares.map(\.cents) == [29] && r.groceryShares[0].jurisdictionID == "fort-collins")
    #expect(r.fees.map(\.status) == [.matches])
}
