import Testing
import TaxEngine
@testable import ReceiptReader

private func guess(total: Int?, _ category: ItemCategory = .general, fees: [String: Int] = [:], date: String = "2026-12-20") throws -> TaxGuess? {
    // 6.95% of $22.99 is $1.60.
    try ReceiptReader(rules: .colorado()).taxGuess(Receipt(date: TaxDate(date)!, placeID: "loveland", lines: [.init(category: category, cents: 22_99)], printedTaxCents: 0, printedFeeCents: fees), totalCents: total)
}

@Test func theTotalShowsAMissingTax() throws {
    #expect(try guess(total: 24_59) == .fromTotal(160))
    #expect(try guess(total: 24_69, fees: ["bag": 10]) == .fromTotal(160))
    #expect(try guess(total: 22_99) == .noneCharged)
}

@Test func otherwiseTheTaxIsOnlyEstimated() throws {
    #expect(try guess(total: nil) == .fromRates(160))
    // A tip or a misread total proves nothing.
    #expect(try guess(total: 29_00) == .fromRates(160))
    #expect(try guess(total: 20_00) == .fromRates(160))
    #expect(try guess(total: nil, date: "1990-01-01") == nil)
}
