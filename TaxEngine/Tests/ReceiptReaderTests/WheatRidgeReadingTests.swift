import Testing
import TaxEngine
@testable import ReceiptReader

// Every receipt here is made up.
private func read(_ lines: [String], today: String = "2027-08-01") throws -> ReceiptDraft {
    try ReceiptReader(rules: .colorado()).read(lines.enumerated().map { TextBox($0.element, x: 0.1, y: Double($0.offset) * 0.03, width: 0.8, height: 0.02) }, today: TaxDate(today)!)
}
private func sale(_ date: String, _ tax: String, _ total: String) -> [String] {
    ["HARDWARE", "1 Main St, Wheat Ridge, CO 80033", date, "LAMP 100.00", "SUBTOTAL 100.00", "TAX \(tax)", "TOTAL \(total)"]
}

@Test(arguments: [("01/02/2027", "9.75", "109.75", "wheat-ridge"), ("01/02/2027", "9.00", "109.00", "wheat-ridge-north"),
                  ("06/30/2027", "9.00", "109.00", "wheat-ridge-north"),
                  // Rates are only checked through June 2027, so a later tax can't show the part yet.
                  ("07/02/2027", "9.33", "109.33", "wheat-ridge"),
                  // Before the fire tax both parts are the same.
                  ("12/20/2026", "8.00", "108.00", "wheat-ridge"),
                  // A tax that fits neither says nothing about the address.
                  ("01/02/2027", "7.00", "107.00", "wheat-ridge")])
func printedTaxShowsThePartOfWheatRidge(_ date: String, _ tax: String, _ total: String, _ place: String) throws {
    let d = try read(sale(date, tax, total))
    #expect(d.placeID == place && d.taxCents == Int(tax.filter { $0 != "." }), "\(d.placeID ?? "") \(d.taxCents ?? -1) \(d.doubts)")
}

@Test func aCleanFitBeatsACorrectedTax() throws {
    let d = try read(sale("01/02/2027", "9.00", "109.00"))
    #expect(!d.doubts.contains { if case .taxCorrected = $0 { true } else { false } })
}

@Test func groceriesAloneStayInTheMainPart() throws {
    let d = try read(["MARKET", "Wheat Ridge, CO 80033", "01/02/2027", "BANANAS 10.00", "MILK 10.00", "SUBTOTAL 20.00", "TAX 1.00", "TOTAL 21.00"])
    #expect(d.placeID == "wheat-ridge")
}

@Test func otherCitiesHaveNoParts() throws {
    let d = try read(["SHOP", "Loveland, CO 80538", "01/02/2027", "MUG 10.00", "SUBTOTAL 10.00", "TAX 0.10", "TOTAL 10.10"])
    #expect(d.placeID == "loveland")
}

@Test func newItemTypesCanShowThePart() throws {
    let reader = try ReceiptReader(rules: .colorado())
    // $50 of groceries at 5% and $50 of other goods at 9%, all first read as other goods.
    var d = try read(["MARKET", "Wheat Ridge, CO 80033", "01/02/2027", "ZORB 50.00", "QUIX 50.00", "SUBTOTAL 100.00", "TAX 7.00", "TOTAL 107.00"])
    d.placeID = "wheat-ridge"
    let new = reader.applying(types: [0: .groceries], to: d)
    #expect(new.placeID == "wheat-ridge-north" && new.items.map(\.category) == [.groceries, .general])
}
