import Testing
import TaxEngine
@testable import ReceiptReader

// Every receipt here is made up.
private func read(_ lines: [String]) throws -> ReceiptDraft {
    try ReceiptReader(rules: .colorado()).read(lines.enumerated().map { TextBox($0.element, x: 0.1, y: Double($0.offset) * 0.03, width: 0.8, height: 0.02) }, today: TaxDate("2026-12-30")!)
}
private let denver = ["SUMMIT CANNABIS", "16 Main St, Denver, CO 80202", "12/17/2026"]

@Test func marijuanaTaxIsNotAMisreading() throws {
    let one = try read(denver + ["BLUE DREAM 3.5G 25.00", "BERRY GUMMIES 100MG 15.00", "SUBTOTAL 40.00", "TAX 10.70", "TOTAL 50.70"])
    #expect(one.taxCents == 1070 && one.items.map(\.category) == [.retailMarijuana, .retailMarijuana] && one.doubts.isEmpty, "\(one.doubts)")
    // Separate lines for each tax.
    let split = try read(denver + ["HOUSE PRE-ROLL 1G 40.00", "SUBTOTAL 40.00", "STATE RETAIL MJ TAX 15% 6.00", "CITY TAX 10.65% 4.26", "RTD TAX 0.44", "TOTAL 50.70"])
    #expect(split.taxCents == 1070 && split.items.map(\.category) == [.retailMarijuana])
    // The same tax at another store is still misread.
    #expect(try read(["CORNER SHOP"] + denver.dropFirst() + ["MUG 40.00", "SUBTOTAL 40.00", "TAX 10.70", "TOTAL 50.70"]).taxCents == nil)
}

@Test func lovelandsExciseTaxIsNotTheAmmunitionTax() throws {
    let d = try read(["VALLEY DISPENSARY", "1 Main St, Loveland, CO 80537", "12/17/2026", "SOUR DIESEL 7G 40.00", "SUBTOTAL 40.00", "SALES TAX 7.62", "CITY EXCISE TAX 2.00", "TOTAL 49.62"])
    #expect(d.taxCents == 962 && d.feeCents.isEmpty && d.items.map(\.category) == [.retailMarijuana], "\(d.feeCents)")
}

@Test func accessoriesAndMedicalSalesKeepTheirOwnTax() throws {
    // $30 at 26.75% and $10 of papers at 9.15%.
    let mixed = try read(denver + ["BLUE DREAM 3.5G 30.00", "ROLLING PAPERS 10.00", "SUBTOTAL 40.00", "TAX 8.94", "TOTAL 48.94"])
    #expect(mixed.items.map(\.category) == [.retailMarijuana, .general] && mixed.doubts.isEmpty)
    // A lamp has no telltale name, but only leaving it out fits the tax.
    let lamp = try read(denver + ["BLUE DREAM 3.5G 30.00", "OG KUSH 1G 12.00", "LAVA LAMP 25.00", "SUBTOTAL 67.00", "TAX 13.53", "TOTAL 80.53"])
    #expect(lamp.items.map(\.category) == [.retailMarijuana, .retailMarijuana, .general])
    let medical = try read(denver + ["MEDICAL SALE", "THC TINCTURE 40.00", "SUBTOTAL 40.00", "TAX 3.66", "TOTAL 43.66"])
    #expect(medical.items.first?.category == .medicalMarijuana && medical.taxCents == 366)
    // Hemp drinks are sold like other goods.
    #expect(try read(["CORNER LIQUOR"] + denver.dropFirst() + ["THC SELTZER 4PK 20.00", "SUBTOTAL 20.00", "TAX 1.83", "TOTAL 21.83"]).items.map(\.category) == [.general])
}

@Test(arguments: [("CANNABIS FLOWER 3.5G", ItemCategory.retailMarijuana), ("INDICA PREROLL", .retailMarijuana), ("LIVE RESIN CART THC VAPE", .retailMarijuana), ("CBD DOG TREATS", .general),
                  ("THC FREE BALM", .general), ("CANNABIS TEE SHIRT", .general), ("SILK FLOWER BUNCH", .general), ("GUMMIES BEARS", .general)])
func marijuanaNames(_ name: String, _ type: ItemCategory) { #expect(ReceiptReader.guessCategory(name) == type) }
