import TaxEngine
import Testing
@testable import ReceiptReader

private func read(_ lines: [String]) throws -> ReceiptDraft {
    ReceiptReader(rules: try .colorado()).read(lines.enumerated().map { TextBox($0.element, x: 0.1, y: 0.05 * Double($0.offset + 1), width: 0.8, height: 0.02) }, today: TaxDate("2026-12-31")!)
}

@Test(arguments: ["December 5, 2026", "December 5,2026", "Dec5, 2026", "Dec. 5th, 2026", "DEC 05 2026", "5 December 2026", "05-Dec-2026", "5th Dec, 2026", "2026-12-05T10:20:31Z", "2026/12/05", "12.05.2026", "12/05/2026"])
func datesOnOnlineReceipts(_ text: String) {
    #expect(ReceiptReader.dates(in: text).first?.0 == TaxDate("2026-12-05"), "\(text)")
}

@Test(arguments: ["Decor 12 2026", "Market 5, 2026", "Dec 2026", "Marshall 10 2026", "1.234.2026", "Order 120520261"])
func notDates(_ text: String) { #expect(ReceiptReader.dates(in: text).isEmpty, "\(text)") }

@Test func subscriptionReceipt() throws {
    let d = try read(["Receipt", "Date paid December 5,2026", "Next renewal January 5, 2027", "Pro plan subscription $20.00", "Subtotal $20.00", "Total $20.00"])
    #expect(d.date == TaxDate("2026-12-05") && !d.doubts.contains(.uncertainDate))
    #expect(d.items.map(\.category) == [.downloadedSoftware] && d.items.map(\.cents) == [20_00])
}

@Test func whichNamesAreSoftware() throws {
    for name in ["ChatGPT Plus", "Software license", "Annual subscription", "Microsoft 365 Family"] { #expect(ReceiptReader.isSoftware(name), "\(name)") }
    for name in ["Magazine subscription", "Fishing license", "Meal box subscription", "Notebook", "Music subscription"] { #expect(!ReceiptReader.isSoftware(name), "\(name)") }
    // A taxed box from a store in 2026 is other goods.
    #expect(try read(["TurboTax $50.00", "Subtotal $50.00", "Tax $3.63", "Total $53.63"]).items.map(\.category) == [.general])
}

@Test func theAppleModelLeavesSoftwareAlone() throws {
    let reader = ReceiptReader(rules: try .colorado()), d = try read(["December 5, 2026", "Pro plan subscription $20.00", "Total $20.00"])
    #expect(d.items.map(\.category) == [.downloadedSoftware] && reader.applying(types: [0: .general], to: d).items.map(\.category) == [.downloadedSoftware])
}
