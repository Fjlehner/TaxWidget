import Testing
@testable import TaxEngine

@Test func chargesMatchTheLaw() throws {
    let rules = try TaxRules.colorado(), charges = try #require(rules.stateCharges)
    func cents(_ id: String, _ day: String) throws -> Int { rules.cents(for: try #require(charges.first { $0.id == id }), on: TaxDate(day)!) }
    #expect(charges.map(\.id) == ["gas", "delivery", "ride", "bag"])
    // None of them existed when the laws were passed.
    for c in charges { #expect(rules.cents(for: c, on: TaxDate("2022-06-30")!) == 0) }
    #expect(try [cents("gas", "2023-03-31"), cents("gas", "2023-04-01"), cents("gas", "2026-12-28"), cents("gas", "2027-07-01")] == [0, 2, 6, 7])
    #expect(try [cents("delivery", "2026-12-28"), cents("ride", "2026-12-28"), cents("bag", "2026-12-28"), cents("bag", "2022-12-31")] == [31, 36, 10, 0])
}

@Test func aYearAddsUp() throws {
    let rules = try TaxRules.colorado(), day = TaxDate("2026-12-28")!
    let use = ["gas": 40, "delivery": 4, "ride": 2, "bag": 10]
    #expect(rules.yearlyCents(perMonth: use, on: day) == 12 * (40 * 6 + 4 * 31 + 2 * 36 + 10 * 10))
    #expect(rules.yearlyCents(perMonth: use, on: day) { $0.decision == "hb21-1162" } == 1_200)
    #expect(rules.yearlyCents(perMonth: [:], on: day) == 0 && rules.yearlyCents(perMonth: ["gas": -5], on: day) == 0)
}

@Test func onlySupportersAreThanked() throws {
    let d = try #require(try TaxRules.colorado().decisions)
    let law = try #require(d["sb21-260"]), bags = try #require(d["hb21-1162"]), software = try #require(d["hb26-1223"])
    #expect(law.isBacked(by: "jennifer-bacon") && !law.isBacked(by: "barbara-kirkmeyer") && !law.isBacked(by: "jamie-jackson"))
    // Put her name on the bill, then voted against the final version.
    #expect(software.isBacked(by: "jennifer-bacon") && software.vote(of: "jennifer-bacon") == .no(.house))
    #expect(bags.vote(of: "ray-scott") == .excused(.senate) && !bags.isBacked(by: "ray-scott"))
    // Voted to accept the Senate's changes, but against the bill itself.
    #expect(bags.vote(of: "mary-bradfield") == .no(.house) && bags.vote(of: "kevin-priola") == .no(.senate))
    #expect(bags.sponsorship(of: "alex-valdez") == .original && bags.sponsorship(of: "leroy-garcia") == .later)
    #expect(bags.sponsorship(of: "lisa-cutter") == .original && bags.sponsors?.original.count == bags.sponsors?.originalNames.count)
    // Laws without a known roll call never thank anyone.
    #expect(d["hb10-1192"]?.isBacked(by: "monica-duran") == false)
}

@Test func onlyMoneyReallyPaidCounts() throws {
    let engine = TaxEngine(rules: try .colorado()), day = TaxDate("2026-12-05")!
    func paid(fees: [String: Int], tax: Int? = nil, category: ItemCategory = .general) throws -> [String: Int] {
        func receipt(_ tax: Int) -> Receipt {
            Receipt(date: day, placeID: "denver", lines: [.init(category: category, cents: 100_00)], printedTaxCents: tax, isDelivery: true, printedFeeCents: fees)
        }
        let r = receipt(try tax ?? engine.breakdown(of: receipt(0)).expectedLowCents)
        return try engine.compare(r, to: TaxDate("2020-12-05")!).paidIncreases(on: r)
    }
    #expect(try paid(fees: [FeeCheck.deliveryID: 31])["sb21-260"] == 31)
    // The seller covered it, or charged less than the full amount.
    #expect(try paid(fees: [:])["sb21-260"] == nil)
    #expect(try paid(fees: [FeeCheck.deliveryID: 20])["sb21-260"] == 20)
    // A receipt with the wrong tax can't show what a law cost.
    #expect(try paid(fees: [:], tax: 1) == [:] && !paid(fees: [:]).isEmpty)
}
