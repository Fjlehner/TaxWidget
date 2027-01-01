import Testing
@testable import TaxEngine

private func receipt(_ fees: [String: Int], _ date: String, lines: [ReceiptLine] = []) -> Receipt {
    Receipt(date: TaxDate(date)!, placeID: "fort-collins", lines: lines, printedTaxCents: 0, printedFeeCents: fees)
}
private func fee(_ id: String, _ cents: Int, _ date: String) throws -> FeeCheck {
    try #require(TaxEngine(rules: .colorado()).breakdown(of: receipt([id: cents], date)).fees.first { $0.id == id })
}

@Test(arguments: [
    (FeeCheck.line911ID, 48, "2026-12-20", "3 lines at 16¢ each"), (FeeCheck.line911ID, 10, "2021-06-01", "1 line at 10¢"), (FeeCheck.line988ID, 7, "2025-06-01", "1 line at 7¢"),
    (FeeCheck.line988ID, 60, "2027-03-01", "2 lines at 30¢ each"), (FeeCheck.lineTDAID, 8, "2025-07-01", "1 line at 8¢"),
    (FeeCheck.energyAssistanceID, 86, "2026-10-01", "1 service at 86¢"), (FeeCheck.energyAssistanceID, 166, "2026-09-30", "2 services at 83¢ each"), (FeeCheck.energyAssistanceID, 100, "2021-10-01", "2 services at 50¢ each"),
    (FeeCheck.roadSafetyID, 1930, "2026-12-20", "2,001 to 5,000 lbs"), (FeeCheck.roadSafetyID, 2300, "2024-12-20", "2,001 to 5,000 lbs"), (FeeCheck.roadSafetyID, 3900, "2027-09-01", "16,001 lbs or more"),
    (FeeCheck.bridgeSafetyID, 1800, "2018-05-01", "2,001 to 5,000 lbs"), (FeeCheck.electricRoadID, 2600, "2026-12-20", "battery electric"), (FeeCheck.electricRoadID, 1300, "2026-12-20", "plug-in hybrid"),
])
func billChargesMatch(_ id: String, _ cents: Int, _ date: String, _ basis: String) throws {
    let f = try fee(id, cents, date)
    #expect(f.status == .matches && f.basis == basis)
}

@Test func registrationAmountsThatDoNotFit() throws {
    // A registration paid in August can start in September, and one paid late can have started before the change.
    #expect(try fee(FeeCheck.roadSafetyID, 1930, "2025-08-10").status == .matches && fee(FeeCheck.roadSafetyID, 2300, "2025-10-15").status == .matches)
    #expect(try fee(FeeCheck.roadSafetyID, 2300, "2026-12-20").status == .notChecked && fee(FeeCheck.roadSafetyID, 1930, "2025-03-01").status == .notChecked)
    // Two weights added together aren't a weight of their own.
    #expect(try fee(FeeCheck.bridgeSafetyID, 1300 + 1800, "2026-12-20").status == .notChecked)
    #expect(try fee(FeeCheck.electricID, 6305, "2026-12-20").status == .matches && fee(FeeCheck.electricID, 5000, "2026-12-20").status == .lower)
    // Amounts nobody confirmed, and ones that can't be checked at all.
    #expect(try fee(FeeCheck.electricID, 6000, "2025-01-15").status == .notChecked && fee(FeeCheck.line911ID, 12, "2024-05-01").status == .notChecked)
    #expect(try fee(FeeCheck.ownershipTaxID, 210_00, "2026-12-20").status == .notChecked && fee(FeeCheck.local911ID, 170, "2026-12-20").status == .notChecked)
}

@Test func billsAreComparedWithEarlierYears() throws {
    let engine = TaxEngine(rules: try .colorado())
    func change(_ id: String, _ cents: Int, _ date: String, since: String) throws -> TaxComparison.Change? {
        try engine.compare(receipt([id: cents], date), to: TaxDate(since)!).deliveryFeeChanges.first { $0.id == id }
    }
    #expect(try change(FeeCheck.line911ID, 32, "2026-12-20", since: "2018-12-20")?.cents == 32)
    #expect(try change(FeeCheck.line911ID, 32, "2026-12-20", since: "2021-12-20")?.cents == 12)
    #expect(try change(FeeCheck.line911ID, 32, "2026-12-20", since: "2024-12-20") == nil)
    #expect(try change(FeeCheck.line988ID, 30, "2026-12-20", since: "2025-12-20")?.cents == 23)
    #expect(try change(FeeCheck.energyAssistanceID, 172, "2026-12-20", since: "2022-06-20")?.cents == 72)
    // The cut and its end each have their own reason.
    let cut = try #require(try change(FeeCheck.roadSafetyID, 1930, "2026-12-20", since: "2024-12-20")), end = try #require(try change(FeeCheck.roadSafetyID, 2300, "2027-09-15", since: "2026-09-15"))
    #expect(cut.cents == -370 && cut.reason?.authority.contains("25-258") == true && end.cents == 370 && end.reason?.title.contains("end of") == true)
    let whole = try #require(try change(FeeCheck.bridgeSafetyID, 1800, "2026-12-20", since: "2008-12-20"))
    #expect(whole.cents == 1800 && whole.effectiveOn == TaxDate("2009-07-01") && whole.reason?.decision == "sb09-108")
    #expect(try change(FeeCheck.bridgeSafetyID, 1800, "2026-12-20", since: "2010-12-20") == nil)
    #expect(try change(FeeCheck.electricRoadID, 2600, "2026-12-20", since: "2025-12-20")?.cents == 1000)
    #expect(try change(FeeCheck.electricID, 6305, "2026-12-20", since: "2018-12-20")?.cents == 1305)
}

/// A registration is all charges, with no items and no sales tax.
@Test func aRegistrationGoesToItsLaws() throws {
    let engine = TaxEngine(rules: try .colorado())
    let fees = [FeeCheck.ownershipTaxID: 210_00, FeeCheck.roadSafetyID: 1930, FeeCheck.bridgeSafetyID: 1800, FeeCheck.electricID: 6305, FeeCheck.electricRoadID: 2600, FeeCheck.wildPassID: 2900, FeeCheck.otherRegistrationID: 4178]
    let r = receipt(fees, "2026-12-20"), b = try engine.breakdown(of: r)
    #expect(FeeCheck.isRegistration(fees) && b.verdict == .matches && b.shares.isEmpty && b.fees.count == 7)
    #expect(engine.paidByLaw(on: r) == ["sb09-108": 3730, "hb13-1110": 6305, "sb21-260": 2600, "sb21-249": 2900])
    let report = engine.paidByTax(on: [r])
    #expect(report.addedCents == 3730 + 6305 + 2600 + 2900 && report.older.map(\.cents) == [210_00, 4178] && report.centers.isEmpty && report.unsortedCents == 0)
    for id in fees.keys { #expect(engine.rules.law(behind: id, on: r.date) != nil) }
}

@Test func billLawsHaveVotes() throws {
    let rules = try TaxRules.colorado(), energy = try #require(rules.decisions?["hb21-1105"]), pass = try #require(rules.decisions?["sb21-249"])
    #expect(energy.house?.yes == 41 && energy.house?.no == 23 && energy.senate?.yes == 21 && energy.senate?.no == 14 && energy.sponsors?.original.count == 2)
    #expect(pass.house?.yes == 46 && pass.house?.no == 17 && pass.senate?.yes == 29 && pass.senate?.no == 5 && pass.sponsors?.original.count == 7)
}

@Test func upcomingRegistrationChanges() throws {
    let list = try TaxEngine(rules: .colorado()).changes(in: "fort-collins", after: TaxDate("2026-12-31")!, through: TaxDate("2027-12-31")!)
    let road = try #require(list.first { $0.id == FeeCheck.roadSafetyID }), electric = try #require(list.first { $0.id == FeeCheck.electricRoadID })
    #expect(road.from == TaxDate("2027-09-01") && road.amount == .each(was: 1930, now: 2300, unit: "2,001 to 5,000 lb vehicle") && road.reason?.title.contains("end of") == true)
    #expect(electric.from == TaxDate("2027-07-01") && electric.amount == .each(was: 2600, now: 3600, unit: "battery electric vehicle"))
    // The phone surcharges stay the same in 2027.
    #expect(!list.contains { [FeeCheck.line911ID, FeeCheck.line988ID].contains($0.id) })
}
