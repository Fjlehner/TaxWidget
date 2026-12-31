import Testing
import TaxEngine
@testable import ReceiptReader

// Every receipt here is made up.
private func read(_ lines: [String]) throws -> ReceiptDraft {
    try ReceiptReader(rules: .colorado()).read(lines.enumerated().map { TextBox($0.element, x: 0.1, y: Double($0.offset) * 0.03, width: 0.8, height: 0.02) }, today: TaxDate("2026-12-30")!)
}
private func sale(_ address: String, _ tax: String, _ total: String) -> [String] { ["HARDWARE", address, "12/20/2026", "LAMP 100.00", "SUBTOTAL 100.00", "TAX \(tax)", "TOTAL \(total)"] }

@Test(arguments: [("Greeley, CO 80631", "7.01", "107.01", "greeley"), ("Centennial, CO 80112", "6.75", "106.75", "centennial"), ("Thornton, CO 80229", "8.50", "108.50", "thornton"),
                  ("Pueblo, CO 81008", "7.60", "107.60", "pueblo"),
                  ("Windsor, CO 80550", "6.55", "106.55", "windsor"), ("Windsor, CO 80550", "7.60", "107.60", "windsor-larimer"),
                  ("Aurora, CO 80012", "8.00", "108.00", "aurora"), ("Aurora, CO 80011", "8.50", "108.50", "aurora-adams"), ("Aurora, CO 80016", "8.75", "108.75", "aurora-douglas"),
                  ("Arvada, CO 80002", "7.96", "107.96", "arvada"), ("Arvada, CO 80003", "8.21", "108.21", "arvada-adams"),
                  ("Westminster, CO 80031", "9.00", "109.00", "westminster"), ("Westminster, CO 80021", "8.75", "108.75", "westminster-jefferson")])
func theTaxShowsTheCounty(_ address: String, _ tax: String, _ total: String, _ place: String) throws {
    let d = try read(sale("1 Main St, " + address, tax, total))
    #expect(d.placeID == place && d.taxCents == Int(tax.filter { $0 != "." }), "\(d.placeID ?? "") \(d.taxCents ?? -1) \(d.doubts)")
}

@Test(arguments: [("100 Centennial Blvd, Colorado Springs, CO 80907", "colorado-springs"), ("100 Aurora Ave, Fort Collins, CO 80521", "fort-collins"), ("100 Windsor St", nil),
                  ("PUEBLO VIEJO GRILL", nil), ("Westminster Kennels", nil)] as [(String, String?)])
func streetsAndStoresAreNotCities(_ line: String, _ place: String?) throws { #expect(try read(sale(line, "8.20", "108.20")).placeID == place) }

@Test(arguments: [("Thornton, CO 80023", "PREMIUM OUTLETS", "2.40", "7.27", "109.67", "thornton-outlets"), ("Pueblo, CO 81008", "PUEBLO CROSSING", "0.50", "7.64", "108.14", "pueblo-crossing")])
func aPrintedFeeShowsTheCenter(_ city: String, _ center: String, _ fee: String, _ tax: String, _ total: String, _ place: String) throws {
    let d = try read(["HARDWARE", center, "1 Main St, " + city, "12/20/2026", "LAMP 100.00", "SUBTOTAL 100.00", "PIF \(fee)", "TAX \(tax)", "TOTAL \(total)"])
    #expect(d.placeID == place && d.feeCents["\(place)-pif"] == Int(fee.filter { $0 != "." }), "\(d.placeID ?? "") \(d.feeCents)")
}
