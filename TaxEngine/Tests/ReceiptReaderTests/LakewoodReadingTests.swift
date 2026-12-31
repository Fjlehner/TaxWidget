import Testing
import TaxEngine
@testable import ReceiptReader

// Every receipt here is made up.
private func read(_ lines: [String]) throws -> ReceiptDraft {
    try ReceiptReader(rules: .colorado()).read(lines.enumerated().map { TextBox($0.element, x: 0.1, y: Double($0.offset) * 0.03, width: 0.8, height: 0.02) }, today: TaxDate("2026-12-30")!)
}
private let top = ["1 Main St", "Lakewood, CO 80226", "12/17/2026"]

@Test(arguments: [("2.50", "5.64", "lakewood-belmar"), ("1.40", "7.61", "lakewood-mills"), ("0.40", "7.53", "lakewood-cafarelli"),
                  ("1.50", "7.61", "lakewood-creekside"), ("1.00", "7.58", "lakewood-lamar")])
func theFeeShowsTheShoppingCenter(_ fee: String, _ tax: String, _ place: String) throws {
    let d = try read(["SHOE STORE"] + top + ["SHOES 100.00", "SUBTOTAL 100.00", "PUBLIC IMPROVEMENT FEE \(fee)", "SALES TAX \(tax)"])
    #expect(d.placeID == place && d.feeCents == [place + "-pif": Int(fee.filter { $0 != "." })!] && d.items.count == 1, "\(d.placeID ?? "") \(d.feeCents)")
}

@Test func aNameSettlesASmallFee() throws {
    let d = try read(["COLORADO MILLS KIOSK"] + top + ["PRETZEL 5.00", "SUBTOTAL 5.00", "PIF 1.4% 0.07", "TAX 0.38", "TOTAL 5.45"])
    #expect(d.placeID == "lakewood-mills" && d.feeCents == ["lakewood-mills-pif": 7] && d.taxCents == 38)
}

@Test func aStreetNameIsNotAShoppingCenter() throws {
    let d = try read(["SHOE STORE", "1 Belmar Ave", "Lakewood, CO 80226", "12/17/2026", "SHOES 100.00", "SUBTOTAL 100.00", "TAX 7.50", "TOTAL 107.50"])
    #expect(d.placeID == "lakewood" && d.feeCents.isEmpty && d.taxCents == 750)
}
