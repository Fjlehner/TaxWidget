import TaxEngine
import Testing
@testable import ReceiptReader

private func read(_ lines: [String]) throws -> ReceiptDraft {
    ReceiptReader(rules: try .colorado()).read(lines.enumerated().map { TextBox($0.element, x: 0.1, y: 0.04 * Double($0.offset + 1), width: 0.8, height: 0.02) }, today: TaxDate("2026-12-31")!)
}

private let place = ["Fort Collins, CO 80521", "12/20/2026"]

@Test func rentalCarReceipt() throws {
    let d = try read(place + ["3 days compact car $120.00", "Colorado Road Safety Program Fee $7.32", "Congestion Impact Fee $9.39", "Subtotal $120.00", "Sales tax $9.96", "Total $146.67"])
    #expect(d.feeCents == [FeeCheck.vehicleRentalID: 732, FeeCheck.congestionID: 939] && d.items.map(\.cents) == [120_00] && d.taxCents == 996 && d.totalCents == 146_67)
    // One line for both, in the state's own example wording.
    let both = try read(place + ["3 days compact car $120.00", "Colo. Rd. Safety Program & Congestion Impact Fees $16.71", "Sales tax $9.96", "Total $146.67"])
    #expect(both.feeCents == d.feeCents && both.items.map(\.cents) == [120_00])
}

@Test func tireReceipt() throws {
    let d = try read(place + ["4 all season tires $400.00", "CO Waste Tire Fee $8.00", "Tire disposal $20.00", "Subtotal $428.00", "Sales tax $34.86", "Total $462.86"])
    #expect(d.feeCents == [FeeCheck.wasteTireID: 800] && d.items.map(\.cents) == [400_00, 20_00] && !d.doubts.contains(.itemsDoNotMatchSubtotal))
}

@Test func paintReceipt() throws {
    let d = try read(place + ["Interior paint 1 gal $40.00", "PaintCare fee $1.15", "Subtotal $41.15", "Sales tax $3.42", "Total $44.57"])
    #expect(d.feeCents == [FeeCheck.paintID: 115] && d.items.map(\.cents) == [40_00] && d.taxCents == 342 && d.doubts.isEmpty)
    #expect(try read(place + ["Paint roller $5.00", "Subtotal $5.00", "Sales tax $0.41", "Total $5.41"]).feeCents.isEmpty)
}

@Test(arguments: ["Prepaid 911 fee $2.23|988 charge $0.30|TDA charge $0.08", "E911 $2.23|988 Fee $0.30|Telephone Disability Access $0.08", "Prepaid wireless 911/988 charge $2.53|TDA $0.08", "911/988/TDA charges $2.61"])
func prepaidPhoneReceipt(_ lines: String) throws {
    let d = try read(place + ["Prepaid phone card $25.00"] + lines.split(separator: "|").map(String.init) + ["Sales tax $2.08", "Total $29.69"])
    #expect(d.feeCents == [FeeCheck.prepaid911ID: 223, FeeCheck.prepaid988ID: 30, FeeCheck.prepaidTDAID: 8] && d.items.map(\.cents) == [25_00])
}

@Test func otherNumbersAreNotPhoneCharges() throws {
    let d = try read(place + ["911 model toy car $12.00", "Rule 988 board game $8.00", "Subtotal $20.00", "Sales tax $1.64", "Total $21.64"])
    #expect(d.feeCents.isEmpty && d.items.map(\.cents) == [12_00, 8_00])
    // The monthly surcharge on a phone bill is a different charge.
    #expect(try read(place + ["Phone plan $50.00", "911 surcharge $0.16", "Total $50.16"]).feeCents == [FeeCheck.line911ID: 16])
}
