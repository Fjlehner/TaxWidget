import Testing
@testable import TaxEngine

private func fuel(_ category: ItemCategory = .gasoline, gallons: Int = 12500, cents: Int = 4499, on date: String = "2026-10-16", place: String = "greeley") -> Receipt {
    Receipt(date: TaxDate(date)!, placeID: place, lines: [.init(category: category, cents: cents, gallonThousandths: gallons)], printedTaxCents: 0)
}

/// 12.5 gallons at 22¢, 18.4¢, 6¢, 0.9375¢, 0.6125¢ and 0.3125¢, worked out by hand.
@Test func gasCharges() throws {
    let charges = try engine().fuelCharges(in: fuel())
    #expect(charges.map(\.id) == ["co-fuel-tax", "us-fuel-tax", "co-road-usage", "co-environmental-response", "co-fuels-impact", "co-pfas"])
    #expect(charges.map(\.cents) == [275, 230, 75, 12, 8, 4])
}

/// Diesel has its own rates, and the bridge fee.
@Test func dieselCharges() throws {
    let charges = try engine().fuelCharges(in: fuel(.diesel, gallons: 100_000))
    #expect(Dictionary(uniqueKeysWithValues: charges.map { ($0.id, $0.cents) }) == ["co-fuel-tax": 2050, "us-fuel-tax": 2440, "co-road-usage": 600, "co-bridge-tunnel": 700, "co-environmental-response": 94, "co-fuels-impact": 61, "co-pfas": 31])
}

/// Every step on the state's table.
@Test(arguments: [("2023-03-31", 0, 938), ("2023-04-01", 2000, 938), ("2023-07-01", 3000, 625), ("2024-07-01", 4000, 1250), ("2025-07-01", 5000, 1250), ("2026-07-01", 6000, 1250), ("2026-10-01", 6000, 938), ("2027-07-01", 7000, 938)])
func steps(_ date: String, _ road: Int, _ response: Int) throws {
    let c = try engine().fuelCharges(in: fuel(gallons: 1_000_000, on: date))
    #expect((c.first { $0.id == "co-road-usage" }?.cents ?? 0) == road && c.first { $0.id == "co-environmental-response" }?.cents == response)
}

@Test func fuelHasNoSalesTaxAnywhere() throws {
    let engine = try engine()
    for place in engine.rules.places {
        for kind in [ItemCategory.gasoline, .diesel] {
            let b = try engine.breakdown(of: fuel(kind, place: place.id))
            #expect(b.verdict == .matches && b.expectedHighCents == 0 && b.unverifiedItems.isEmpty && b.fees.allSatisfy { $0.expectedCents == 0 }, "\(place.id)")
        }
    }
}

@Test func fuelComparedWithEarlierYears() throws {
    let engine = try engine(), receipt = fuel()
    let year = try engine.compare(receipt, yearsAgo: 1)
    #expect(year.deliveryFeeChanges.map(\.id) == ["co-road-usage", "co-environmental-response"] && year.deliveryFeeChanges.map(\.cents) == [12, -4])
    #expect(year.fuelHeadline(comparedWith: "in 2025") == "You paid 8¢ more in fuel taxes and fees than in 2025." && year.paidIncreases(on: receipt) == ["sb21-260": 12])
    // The surcharge's amounts before 2019 aren't known, so it is left out instead of looking new.
    let old = try engine.compare(receipt, to: TaxDate("2010-10-16")!)
    #expect(Set(old.deliveryFeeChanges.map(\.id)) == ["co-road-usage", "co-fuels-impact", "co-pfas"] && old.deliveryFeeChanges.reduce(0) { $0 + $1.cents } == 87)
    #expect(try engine.compare(Receipt(date: receipt.date, placeID: "greeley", lines: [.init(category: .general, cents: 100)], printedTaxCents: 7), yearsAgo: 1).fuelHeadline(comparedWith: "") == nil)
}

@Test func fuelInReports() throws {
    let engine = try engine(), receipt = fuel(), report = engine.paidByTax(on: [receipt])
    #expect(report.added.map(\.id) == ["co-road-usage", "co-fuels-impact", "co-pfas"] && report.unsortedCents == 0)
    #expect(report.addedCents + report.older.reduce(0) { $0 + $1.cents } == engine.fuelCharges(in: receipt).reduce(0) { $0 + $1.cents })
    #expect(engine.paidByLaw(on: receipt) == ["sb21-260": 75])
}

@Test func onlyOfficialFeesAreCalledFees() throws {
    let rules = try TaxRules.colorado()
    for tax in try #require(rules.fuelTaxes) {
        #expect((tax.kind == .fee) == tax.name.hasSuffix("Fee") && rules.law(behind: tax.id)?.reason.purpose.isEmpty == false)
        #expect(FeeWording.parts(of: tax.name).allSatisfy { !$0.isStruck }, "official name")
    }
}
