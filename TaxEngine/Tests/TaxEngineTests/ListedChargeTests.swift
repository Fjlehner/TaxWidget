import Testing
@testable import TaxEngine

private func receipt(_ fees: [String: Int], _ date: String, cents: Int = 100_00, tax: Int = 0) -> Receipt {
    Receipt(date: TaxDate(date)!, placeID: "fort-collins", lines: [.init(category: .general, cents: cents)], printedTaxCents: tax, printedFeeCents: fees)
}

private func fee(_ id: String, _ cents: Int, _ date: String) throws -> FeeCheck {
    try #require(TaxEngine(rules: .colorado()).breakdown(of: receipt([id: cents], date)).fees.first { $0.id == id })
}

@Test(arguments: [
    (FeeCheck.vehicleRentalID, 732, "2026-12-20", "3 days at $2.44 each"), (FeeCheck.vehicleRentalID, 234, "2026-06-30", "1 day at $2.34"),
    (FeeCheck.vehicleRentalID, 400, "2015-03-01", "2 days at $2.00 each"), (FeeCheck.vehicleRentalID, 410, "2022-07-05", "2 days at $2.05 each"),
    (FeeCheck.congestionID, 939, "2027-06-30", "3 days at $3.13 each"), (FeeCheck.congestionID, 300, "2025-01-01", "1 day at $3.00"),
    (FeeCheck.wasteTireID, 800, "2026-05-01", "4 new tires at $2.00 each"), (FeeCheck.wasteTireID, 200, "2025-12-31", "4 new tires at 50¢ each"),
    (FeeCheck.prepaid911ID, 243, "2027-01-01", "1 prepaid phone purchase at $2.43"), (FeeCheck.prepaid988ID, 30, "2026-01-01", "1 prepaid phone purchase at 30¢"),
])
func chargesMatch(_ id: String, _ cents: Int, _ date: String, _ basis: String) throws {
    let f = try fee(id, cents, date)
    #expect(f.status == .matches && f.basis == basis && f.expectedCents == cents)
}

@Test func chargesThatDoNotMatch() throws {
    #expect(try fee(FeeCheck.vehicleRentalID, 900, "2026-12-20").status == .lower)
    #expect(try fee(FeeCheck.vehicleRentalID, 900, "2026-12-20").expectedCents == 976)
    // Three days before July 1 and two after.
    #expect(try fee(FeeCheck.vehicleRentalID, 3 * 234 + 2 * 244, "2026-07-02").status == .matches)
    #expect(try fee(FeeCheck.vehicleRentalID, 3 * 234 + 2 * 244, "2026-10-02").status != .matches)
    // Amounts nobody has published yet, or that aren't confirmed.
    #expect(TaxEngine(rules: try .colorado()).rules.listedCharge(FeeCheck.vehicleRentalID)?.amounts(on: TaxDate("2027-07-01")!) == nil)
    #expect(try fee(FeeCheck.wasteTireID, 200, "2025-03-01").status == .notChecked && fee(FeeCheck.prepaid911ID, 147, "2022-05-01").status == .notChecked)
}

@Test func paintComesInThreeSizes() throws {
    #expect(try fee(FeeCheck.paintID, 115 * 2 + 50, "2026-04-01").status == .matches)
    #expect(try fee(FeeCheck.paintID, 75 * 2 + 35, "2026-03-31").status == .matches)
    #expect(try fee(FeeCheck.paintID, 75, "2026-04-01").status == .notChecked)
    #expect(ListedCharge.counts(of: [50, 115, 225], in: 280) == [1, 2, 0] && ListedCharge.counts(of: [50, 115, 225], in: 60) == nil)
    // Sales tax applies on top of it: 8.3% of $41.15 in Fort Collins.
    let engine = TaxEngine(rules: try .colorado())
    let r = try engine.breakdown(of: receipt([FeeCheck.paintID: 115], "2026-06-01", cents: 40_00, tax: 0))
    let plain = try engine.breakdown(of: receipt([:], "2026-06-01", cents: 41_15, tax: 0))
    #expect(r.expectedLowCents == plain.expectedLowCents && r.expectedLowCents > 0)
}

@Test func chargesAreComparedWithEarlierYears() throws {
    let engine = TaxEngine(rules: try .colorado())
    func change(_ id: String, _ cents: Int, _ date: String, since: String) throws -> Int? {
        try engine.compare(receipt([id: cents], date), to: TaxDate(since)!).deliveryFeeChanges.first { $0.id == id }?.cents
    }
    #expect(try change(FeeCheck.vehicleRentalID, 732, "2026-12-20", since: "2025-12-20") == 30)
    #expect(try change(FeeCheck.vehicleRentalID, 732, "2026-12-20", since: "2018-12-20") == 132)
    #expect(try change(FeeCheck.vehicleRentalID, 732, "2026-12-20", since: "2008-12-20") == 732)
    #expect(try change(FeeCheck.congestionID, 939, "2026-12-20", since: "2024-12-20") == 939)
    #expect(try change(FeeCheck.wasteTireID, 800, "2026-12-20", since: "2025-12-20") == 600)
    #expect(try change(FeeCheck.wasteTireID, 800, "2026-12-20", since: "2024-12-20") == nil)
    #expect(engine.unconfirmedCharges(on: receipt([FeeCheck.wasteTireID: 800], "2026-12-20"), since: TaxDate("2024-12-20")!) == ["Waste Tire Fee"])
    #expect(engine.unconfirmedCharges(on: receipt([FeeCheck.vehicleRentalID: 244], "2026-12-20"), since: TaxDate("2008-12-20")!).isEmpty)
    #expect(try change(FeeCheck.paintID, 230, "2026-12-20", since: "2025-12-20") == 80)
    #expect(try change(FeeCheck.prepaidTDAID, 8, "2026-12-20", since: "2025-12-20") == nil)
}

@Test func chargesGoToTheirLaws() throws {
    let engine = TaxEngine(rules: try .colorado())
    let fees = [FeeCheck.vehicleRentalID: 244, FeeCheck.congestionID: 313, FeeCheck.wasteTireID: 200, FeeCheck.paintID: 115, FeeCheck.prepaid911ID: 223, FeeCheck.prepaid988ID: 30, FeeCheck.prepaidTDAID: 8]
    #expect(engine.paidByLaw(on: receipt(fees, "2026-12-20")) == ["sb09-108": 244, "sb24-184": 313, "sb24-123": 150, "sb14-029": 115, "hb20-1293": 223, "sb21-154": 30, "hb25-1154": 8])
    for id in fees.keys { #expect(engine.rules.law(behind: id) != nil) }
    #expect(engine.split(557 * 3, between: [FeeCheck.vehicleRentalID, FeeCheck.congestionID], on: TaxDate("2026-12-20")!) == [FeeCheck.vehicleRentalID: 732, FeeCheck.congestionID: 939])
    #expect(engine.split(500, between: [FeeCheck.vehicleRentalID, FeeCheck.congestionID], on: TaxDate("2026-12-20")!) == nil)
    #expect(engine.addableCharges(on: TaxDate("2026-12-20")).map(\.cents) == [244, 313, 200, 115, 223, 30, 8, 16, 30, 8, 0, 86, 0, 1930, 1800, 6305, 2600, 2900, 0])
}

/// An older law already charged 50¢ a tire, so the 2024 law gets the rest.
@Test func onlyTheIncreaseOnTiresIsTheNewLaws() throws {
    let engine = TaxEngine(rules: try .colorado()), now = receipt([FeeCheck.wasteTireID: 800], "2026-12-20"), before = receipt([FeeCheck.wasteTireID: 200], "2025-12-20")
    #expect(engine.paidByLaw(on: now) == ["sb24-123": 600] && engine.paidByLaw(on: before).isEmpty)
    #expect(engine.rules.law(behind: FeeCheck.wasteTireID, on: before.date) == nil)
    let report = engine.paidByTax(on: [now, before])
    #expect(report.added.map(\.cents) == [600] && report.older.map(\.cents) == [400] && report.centers.isEmpty && report.unsortedCents == 0)
}

@Test func comingChanges() throws {
    let all = try TaxEngine(rules: .colorado()).changes(in: "fort-collins", after: TaxDate("2026-12-31")!, through: TaxDate("2027-12-31")!)
    #expect(all.first { $0.id == FeeCheck.prepaid911ID }?.amount == .each(was: 223, now: 243, unit: "prepaid phone purchase"))
    #expect(!all.contains { $0.id == FeeCheck.prepaid988ID || $0.id == FeeCheck.paintID || $0.id == FeeCheck.wasteTireID })
    #expect(all.first { $0.id == FeeCheck.congestionID }?.amount == .notAnnounced(currentCents: 313, unit: "day"))
}
