import Testing
@testable import TaxEngine

private func paid(_ category: ItemCategory, day: String = "2026-12-20", place: String = "denver", fees: [String: Int] = [:], tax: Int? = nil) throws -> [String: Int] {
    let engine = TaxEngine(rules: try .colorado())
    func receipt(_ tax: Int) -> Receipt { Receipt(date: TaxDate(day)!, placeID: place, lines: [.init(category: category, cents: 100_00)], printedTaxCents: tax, printedFeeCents: fees) }
    return engine.paidByLaw(on: receipt(try tax ?? engine.breakdown(of: receipt(0)).expectedLowCents))
}

@Test func printedChargesCountInFull() throws {
    #expect(try paid(.general, fees: [FeeCheck.deliveryID: 31, FeeCheck.bagID: 20]) == ["sb21-260": 31, "hb21-1162": 20])
    #expect(try paid(.ride, fees: [FeeCheck.rideID: 36, FeeCheck.driverSupportID: 7]) == ["sb21-260": 36, "sb24-075": 7])
    #expect(try paid(.general).isEmpty)
    // A shopping center's charge comes from no state law.
    #expect(try paid(.general, place: "lakewood-belmar", fees: ["lakewood-belmar-pif": 250]).isEmpty)
}

@Test func salesTaxFromStateLawsCounts() throws {
    // The tax itself, plus any sales tax the store charged on top of it: 9.15% of $6.50.
    #expect(try paid(.ammunition, fees: [FeeCheck.exciseID: 650]) == ["hb24-1349": 650])
    #expect(try paid(.ammunition, fees: [FeeCheck.exciseID: 650], tax: 974) == ["hb24-1349": 709])
    // 5% more marijuana tax, less the 2.9% it replaced and the district taxes it stopped, which a later law brought back.
    #expect(try paid(.retailMarijuana) == ["sb17-267": 100, "sb18-088": 110])
    #expect(try paid(.retailMarijuana, tax: 1).isEmpty)
}

@Test func onlyBackedLawsAreListed() throws {
    let rules = try TaxRules.colorado()
    let charged = (rules.decisions ?? [:]).filter { $0.value.charge != nil }
    // Every law with a known vote and a charge today has a short name for the image.
    #expect(Set(charged.keys) == Set((rules.decisions ?? [:]).filter { $0.value.kind == .legislature && $0.value.house != nil }.keys))
    for member in rules.legislature?.members ?? [] {
        let laws = rules.lawsBacked(by: member.id)
        #expect(laws.allSatisfy { $0.law.isBacked(by: member.id) } && laws.count == charged.values.filter { $0.isBacked(by: member.id) }.count)
    }
    #expect(!rules.lawsBacked(by: "barbara-kirkmeyer").contains { $0.id == "sb21-260" })
}
