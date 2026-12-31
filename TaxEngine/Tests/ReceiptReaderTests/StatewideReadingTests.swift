import Testing
import TaxEngine
@testable import ReceiptReader

private let reader = ReceiptReader(rules: try! .colorado())
private func place(_ lines: [String]) -> String? {
    reader.read((lines + ["12/17/2026", "MUG 10.00", "SUBTOTAL 10.00", "TAX 0.90", "TOTAL 10.90"]).enumerated().map { TextBox($0.element, x: 0.1, y: Double($0.offset) * 0.03, width: 0.8, height: 0.02) }, today: TaxDate("2026-12-30")!).placeID
}

// Every receipt here is made up.
@Test(arguments: [("100 Main St, Durango, CO 81301", "durango"), ("CANON CITY CO 81212", "canon-city"), ("1 Main St Eagle CO 81631", "eagle"), ("Mt. Crested Butte, CO 81225", "mt-crested-butte"),
                  ("Crested Butte, CO 81224", "crested-butte"), ("Pueblo West, CO 81007", "pueblo-west"), ("Golden, Colorado", "golden"), ("Center, CO 81125", "center"),
                  ("GOLDEN EAGLE DINER", nil), ("SHOPPING CENTER CO 80202", nil), ("DELTA FAUCET", nil), ("100 Golden St, Denver, CO 80202", "denver")] as [(String, String?)])
func townsAreRecognized(_ line: String, _ id: String?) { #expect(place(["SHOP", line]) == id) }
