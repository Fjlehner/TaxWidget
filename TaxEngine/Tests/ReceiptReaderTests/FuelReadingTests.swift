import Testing
import TaxEngine
@testable import ReceiptReader

// Layouts are typical of pump receipts. Stores and numbers other than prices are made up.
private func read(_ lines: [String]) throws -> ReceiptDraft {
    ReceiptReader(rules: try .colorado()).read(lines.enumerated().map { TextBox($0.element, x: 0.1, y: Double($0.offset) * 0.03, width: 0.8, height: 0.02) }, today: TaxDate("2026-12-30")!)
}
private let pump = ["EXAMPLE FUEL #11", "Greeley", "CO 80634", "(970) 555-0100 Store", "PUMP# 7", "MID @3.599 /gal", "VOLUME 12.500 gal",
                    "GAS TOTAL 44.99", "TAX 0.00", "****BAL 44,99", "Greeley CO 80634", "VISA Purchase", "REF#: 000000 TOTAL:", "VISA 44.99", "10/16/26 07:15pm",
                    "Oct Points=10", "YOU SAVED $0.20 /GAL", "above Total Amount"]
private let station = ["10/22/202615:10:5", "Order Number: 100001", "Circle K 1000001", "100 W. Example", "Loveland CO 80537", "Term: 102", "B89 [66/34]", "PUMP No. 06",
                       "Gallons 10.250", "PRICE/G $3.879", "TOTAL FUEL $39.76", "TOTAL SALE $39.76", "SALE", "American Express", "USD$ 39.76", "10/22/2026 15:08:30", "above Total Amount"]

@Test func pumpReceiptWithATaxLine() throws {
    let d = try read(pump)
    #expect(d.items == [.init(name: "Gasoline", cents: 4499, category: .gasoline, gallonThousandths: 12500)])
    #expect(d.taxCents == 0 && d.totalCents == 4499 && d.placeID == "greeley" && d.date == TaxDate("2026-10-16") && d.merchant == "EXAMPLE FUEL" && d.doubts.isEmpty, "\(d)")
}

@Test func pumpReceiptWithNoTaxLine() throws {
    let d = try read(station)
    #expect(d.items == [.init(name: "Gasoline", cents: 3976, category: .gasoline, gallonThousandths: 10250)])
    #expect(d.taxCents == 0 && d.totalCents == 3976 && d.placeID == "loveland" && d.date == TaxDate("2026-10-22") && d.merchant == "Circle K" && d.doubts.isEmpty, "\(d)")
    // Only the date that runs into the time.
    #expect(try read(station.filter { !$0.hasSuffix(":30") }).date == TaxDate("2026-10-22"))
}

/// What is lost when one number can't be read.
@Test func unreadablePumpNumbers() throws {
    func without(_ word: String, _ new: String? = nil) throws -> ReceiptDraft { try read(pump.compactMap { $0.contains(word) ? new : $0 }) }
    // The amount was rounded to a cent, so the gallons can be off by a thousandth.
    let noGallons = try without("VOLUME", "VOLUME 12.5b0 gal")
    #expect(noGallons.items.map(\.gallonThousandths) == [12501] && noGallons.doubts == [.gallonsWorkedOut], "\(noGallons)")
    let noPrice = try without("MID")
    #expect(noPrice.items.map(\.gallonThousandths) == [12500] && noPrice.items.map(\.cents) == [4499], "\(noPrice)")
    let neither = try read(pump.filter { !$0.contains("MID") && !$0.contains("VOLUME") })
    #expect(neither.items.allSatisfy { $0.gallonThousandths == nil })
}

/// In a tilted photo every number can land beside the label below its own.
@Test func tiltedPumpReceipt() throws {
    let d = try read(["Circle K 1000001", "Loveland CO 80537", "Term: 102", "PUMP No.", "Gallons", "PRICE/G 10.250", "TOTAL FUEL $3.879", "TOTAL SALE $39.76", "SALE $39.76", "USD$ 39.76", "10/22/ 2026 15:08:30"])
    #expect(d.items == [.init(name: "Gasoline", cents: 3976, category: .gasoline, gallonThousandths: 10250)] && d.taxCents == 0 && d.totalCents == 3976 && d.doubts.isEmpty, "\(d)")
}

@Test func creasedDate() throws {
    let d = try read(pump.map { $0.hasPrefix("10/16") ? "10/1&/26 07:15p\u{131}n" : $0 })
    #expect(d.date == TaxDate("2026-10-16") && d.doubts == [.garbledDate], "\(d)")
}

@Test func dieselAndSnacks() throws {
    let d = try read(["Corner Station", "Loveland CO 80537", "12/05/2026 10:15", "PUMP 3 DIESEL", "20.000 GAL @ 4.199/GAL 83.98", "CANDY 2.00", "SUBTOTAL 85.98", "TAX 0.13", "TOTAL 86.11"])
    #expect(d.items.map(\.category) == [.diesel, .general] && d.items.map(\.cents) == [8398, 200] && d.items[0].gallonThousandths == 20000, "\(d.items)")
    #expect(d.taxCents == 13 && d.totalCents == 8611)
}

/// Weights, fuel points and gallons of milk aren't fuel.
@Test(arguments: [["BANANAS 1.250 lb @ 0.59/lb 0.74", "MILK 1 GALLON 3.99"], ["MILK GAL 3.99", "FUEL POINTS EARNED 120", "BEEF 2.105 lb @ 5.99/lb 12.61"], ["GAS CAN 24.99", "PUMP SPRAYER 19.99"]])
func otherItemsAreNotFuel(_ lines: [String]) throws {
    let d = try read(["Store", "Loveland CO 80537", "12/05/2026"] + lines + ["TAX 1.00"])
    #expect(d.items.count == 2 && d.items.allSatisfy { !$0.category.isFuel && $0.gallonThousandths == nil }, "\(d.items)")
}

@Test func garbledDates() {
    let good = TaxDate("2026-10-16")!
    for text in ["10/1&/26 07:15pm", "10/1b/26 07:15pm", "10/16726 07:15pm", "10/1626 07:15pm", "1O/l6/26 07:15pm", "10/16 /26 07:15pm", "10 / 16 / 26 7:15"] { #expect(ReceiptReader.garbledDate(in: text) == good || ReceiptReader.dates(in: text).first?.0 == good, "\(text)") }
    for text in ["10 133 171 77777133", "(970) 555-0100", "Term: 102 16:54", "10/16/26", "13/40/26 05:48"] { #expect(ReceiptReader.garbledDate(in: text) == nil || text == "10/16/26", "\(text)") }
}
