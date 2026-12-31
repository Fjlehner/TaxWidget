import Testing
import TaxEngine
@testable import ReceiptReader

// Every receipt here is made up.
private func read(_ lines: [String]) throws -> ReceiptDraft {
    try ReceiptReader(rules: .colorado()).read(lines.enumerated().map { TextBox($0.element, x: 0.1, y: Double($0.offset) * 0.03, width: 0.8, height: 0.02) }, today: TaxDate("2026-12-30")!)
}
private let sale = ["12/17/2026", "MUG 10.00", "SUBTOTAL 10.00", "TAX 0.90", "TOTAL 10.90"]

@Test(arguments: ["100 Main St, Aspen, CO 81611", "ASPEN CO 81611", "Aspen, Colorado", "MOUNTAIN MARKET ASPEN", "Aspen"])
func aspenIsRecognized(_ line: String) throws { #expect(try read(["SHOP", line] + sale).placeID == "aspen") }

@Test(arguments: [("100 Aspen Way Vail CO 81657", "vail"), ("100 Aspen St, Denver, CO 80202", "denver"), ("ASPEN GROVE CAFE", nil), ("Aspen Park, CO 80433", nil)] as [(String, String?)])
func otherAspensAreNotTheCity(_ line: String, _ place: String?) throws { #expect(try read(["SHOP", line] + sale).placeID == place) }

@Test func aStoreNamedAspenDoesNotHideItsCity() throws { #expect(try read(["ASPEN THREADS", "Fort Collins"] + sale).placeID == "fort-collins") }

@Test func aspenTobaccoTaxIsNotAMisreading() throws {
    let top = ["HIGH CAMP SMOKE", "1 Main St, Aspen, CO 81611", "12/17/2026"]
    let d = try read(top + ["DISPOSABLE VAPE 20.00", "SUBTOTAL 20.00", "TAX 10.07", "TOTAL 30.07"])
    #expect(d.taxCents == 1007 && d.placeID == "aspen", "\(d.doubts)")
    #expect(try read(top + ["MUG 20.00", "SUBTOTAL 20.00", "TAX 10.07", "TOTAL 30.07"]).taxCents == nil)
}
