import Testing
import TaxEngine
@testable import ReceiptReader

private func reader() throws -> ReceiptReader { ReceiptReader(rules: try .colorado()) }
private func read(_ lines: [String]) throws -> ReceiptDraft {
    try reader().read((["Loveland, CO 80537", "12/09/2026"] + lines).enumerated().map { TextBox($0.element, x: 0.1, y: Double($0.offset) * 0.03, width: 0.8, height: 0.02) }, today: TaxDate("2026-12-27")!)
}
private func doubt(_ tax: Int, total: Int?, price: Int = 22_99) throws -> TaxDoubt? {
    try reader().taxDoubt(Receipt(date: TaxDate("2026-12-09")!, placeID: "loveland", lines: [.init(category: .general, cents: price)], printedTaxCents: tax), totalCents: total)
}

/// 6.95% of $22.99 is $1.60, which the total confirms.
@Test(arguments: [["VAPE POD 22.99", "SUBTOTAL 22.99", "TAX 1.90", "TOTAL 24.59"], ["VAPE POD 22.99", "TAX 1.90", "TOTAL 24.59"]])
func aMisreadTaxIsCorrected(_ lines: [String]) throws {
    let d = try read(lines)
    #expect(d.taxCents == 160 && d.totalCents == 24_59 && d.doubts == [.taxCorrected(from: 190)], "\(d.doubts)")
}

@Test func aTaxTheStoreReallyChargedIsKept() throws {
    let d = try read(["VAPE POD 22.99", "SUBTOTAL 22.99", "TAX 1.90", "TOTAL 24.89"])
    #expect(d.taxCents == 190 && d.totalCents == 24_89 && d.doubts.isEmpty)
    #expect(try doubt(190, total: 24_89) == nil)
    // The right tax with a misread total is left alone too.
    #expect(try read(["VAPE POD 22.99", "SUBTOTAL 22.99", "TAX 1.60", "TOTAL 24.29"]).taxCents == 160)
    // Without the rates agreeing, a small total proves nothing.
    #expect(try read(["VAPE POD 22.99", "SUBTOTAL 22.99", "TAX 1.90", "TOTAL 24.39"]).taxCents == 190)
}

@Test func anUnconfirmedTaxIsQuestioned() throws {
    let d = try read(["VAPE POD 22.99", "TAX 1.90"])
    #expect(d.taxCents == 190 && d.totalCents == nil)
    #expect(try doubt(190, total: nil) == TaxDoubt(expectedCents: 160, looksMisread: true))
    #expect(try doubt(190, total: 30_00) == TaxDoubt(expectedCents: 160, looksMisread: true))
    #expect(try doubt(215, total: nil) == TaxDoubt(expectedCents: 160, looksMisread: false))
    #expect(try doubt(160, total: nil) == nil)
}
