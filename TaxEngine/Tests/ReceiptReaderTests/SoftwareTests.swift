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

/// A downloaded game in a city that taxed software while the state didn't.
private func game(_ price: String, tax: String, total: String, date: String = "Mar 20, 2026", extra: [String] = ["Account name: someone", "Billing address:"], city: String = "Fort Collins, CO 80521") throws -> ReceiptDraft {
    try read(["SPACE GAME + SPACE GAME II", price, "Date issued: \(date) @ 9:11pm PDT"] + extra + ["Subtotal: \(price)", "Tax: \(tax)", "Total: \(total)", city, "United States"])
}

@Test func downloadedGameIsKnownByItsTax() throws {
    let d = try game("$3.99", tax: "$0.17", total: "$4.16")
    #expect(d.items.map(\.category) == [.downloadedSoftware] && d.taxCents == 17 && d.placeID == "fort-collins")
    let rules = try TaxRules.colorado()
    let r = try TaxEngine(rules: rules).breakdown(of: Receipt(date: d.date!, placeID: "fort-collins", lines: [.init(category: .downloadedSoftware, cents: 399)], printedTaxCents: 17))
    #expect(r.verdict == .matches && r.shares.map(\.jurisdictionID) == ["fort-collins"] && r.shares.map(\.cents) == [17])
    #expect(try game("$59.99", tax: "$2.61", total: "$62.60").items.map(\.category) == [.downloadedSoftware])
}

@Test func otherTaxedGoodsAreNotSoftware() throws {
    // The full rate, so something shipped or picked up.
    #expect(try game("$59.99", tax: "$4.92", total: "$64.91").items.map(\.category) == [.general])
    // Nothing says it was a download.
    #expect(try game("$59.99", tax: "$2.61", total: "$62.60", extra: []).items.map(\.category) == [.general])
    #expect(try game("$59.99", tax: "$2.61", total: "$62.60", extra: ["Billing address:", "Ship to:"]).items.map(\.category) == [.general])
    // Loveland's rule isn't confirmed, so nothing is guessed there.
    #expect(try game("$59.99", tax: "$1.80", total: "$61.79", city: "Loveland, CO 80537").items.map(\.category) == [.general])
}
