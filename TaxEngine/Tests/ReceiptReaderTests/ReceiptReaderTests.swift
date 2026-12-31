import Testing
import TaxEngine
@testable import ReceiptReader

// Layouts and misreadings are typical of real receipts. Stores, addresses, dates and items are made up.
private func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ text: String) -> TextBox {
    TextBox(text, x: x, y: y, width: w, height: h)
}
private func read(_ boxes: [TextBox]) throws -> ReceiptDraft {
    ReceiptReader(rules: try .colorado()).read(boxes, today: TaxDate("2026-12-27")!)
}
/// Lines of plain text, one per row.
private func read(lines: [String]) throws -> ReceiptDraft {
    try read(lines.enumerated().map { box(0.1, Double($0.offset) * 0.03, 0.8, 0.02, $0.element) })
}

@Test func onlineOrder() throws {
    let d = try read([
        box(0.099, 0.023, 0.180, 0.019, "Order Summary"), box(0.100, 0.045, 0.186, 0.009, "Order placed December 4, 2026"),
        box(0.305, 0.045, 0.179, 0.007, "Order # 000-0000000-0000000"), box(0.117, 0.071, 0.044, 0.009, "Ship to"),
        box(0.117, 0.096, 0.159, 0.009, "1 EXAMPLE ST"), box(0.115, 0.119, 0.162, 0.009, "LOVELAND, CO 80000-0000"),
        box(0.657, 0.070, 0.096, 0.011, "Order Summary"), box(0.655, 0.087, 0.097, 0.009, "Item(s) Subtotal:"),
        box(0.655, 0.097, 0.124, 0.012, "Shipping & Handling:"), box(0.655, 0.110, 0.095, 0.007, "Total before tax:"),
        box(0.655, 0.120, 0.113, 0.009, "Estimated tax to be"), box(0.655, 0.134, 0.058, 0.007, "collected:"),
        box(0.657, 0.144, 0.131, 0.010, "CO Retail Delivery Fees"), box(0.657, 0.167, 0.075, 0.009, "Grand Total:"),
        box(0.841, 0.087, 0.044, 0.010, "$11.99"), box(0.850, 0.099, 0.035, 0.009, "$0.00"), box(0.843, 0.110, 0.042, 0.009, "$11.99"),
        box(0.850, 0.121, 0.035, 0.009, "$0.83"), box(0.847, 0.142, 0.038, 0.012, "$0.31"), box(0.838, 0.166, 0.047, 0.012, "$13.13"),
        box(0.117, 0.203, 0.173, 0.009, "Delivered December 7"), box(0.210, 0.233, 0.407, 0.010, "Toy Animal Set - 11 Plastic Figures of Animals -"),
        box(0.210, 0.257, 0.091, 0.009, "Sold by: Toy Co."), box(0.210, 0.269, 0.279, 0.009, "Return items: Eligible through January 31, 2026"),
        box(0.210, 0.279, 0.038, 0.009, "$11.99"),
    ])
    #expect(d.date == TaxDate("2026-12-04") && d.placeID == "loveland" && d.isDelivery)
    #expect(d.taxCents == 83 && d.feeCents == [FeeCheck.deliveryID: 31])
    #expect(d.items == [.init(name: "Toy Animal Set - 11 Plastic Figures of Animals", cents: 1199, category: .general)])
    #expect(d.doubts.isEmpty)
}

@Test func restaurantInFeeArea() throws {
    let d = try read([
        box(0.331, 0.100, 0.334, 0.012, "15 October 2024 12:30"), box(0.298, 0.135, 0.350, 0.024, "YOUR GUEST NUMBER IS"),
        box(0.420, 0.157, 0.069, 0.016, "45"), box(0.317, 0.194, 0.296, 0.022, "BURGER STOP LOVELAND"),
        box(0.126, 0.312, 0.155, 0.016, "1 Burger"), box(0.173, 0.331, 0.130, 0.016, "+ Onion"), box(0.120, 0.349, 0.213, 0.019, "1 Fries"),
        box(0.120, 0.370, 0.284, 0.016, "1 Med Soft Drink"), box(0.098, 0.411, 0.252, 0.016, "COUNTER-Eat In"),
        box(0.098, 0.432, 0.287, 0.016, "RetailSalesFeel%"), box(0.095, 0.452, 0.363, 0.017, "PublicImpvmtFeel.25%"),
        box(0.098, 0.472, 0.164, 0.019, "TAX 5.45%"), box(0.098, 0.492, 0.180, 0.016, "Amount Due"), box(0.093, 0.555, 0.113, 0.016, "Change"),
        box(0.767, 0.310, 0.082, 0.019, "5.55"), box(0.773, 0.350, 0.073, 0.018, "4.50"), box(0.773, 0.371, 0.076, 0.017, "2.10"),
        box(0.757, 0.411, 0.091, 0.017, "12.15"), box(0.795, 0.431, 0.057, 0.018, ". 12"), box(0.795, 0.452, 0.057, 0.017, ". 15"),
        box(0.795, 0.471, 0.060, 0.020, ".68"), box(0.741, 0.493, 0.110, 0.019, "$13.10"), box(0.779, 0.555, 0.076, 0.017, "$.00"),
    ])
    #expect(d.placeID == "loveland-centerra" && d.merchant == "BURGER STOP")
    #expect(d.items.map(\.cents) == [555, 450, 210] && d.items.allSatisfy { $0.category == .preparedFood })
    #expect(d.taxCents == 68 && d.feeCents == ["centerra-rsf": 12, "centerra-pif": 15])
    #expect(d.date == TaxDate("2024-10-15") && d.doubts == [.uncertainDate])
}

@Test func restaurantUsesPrintedDateNotPhotoDate() throws {
    let d = try read(lines: [
        "20 November 2026 17:05", "Noodle House - Fort Collins", "1 Example Street", "Fort Collins, CO 80000", "Server: A", "Guest Count: 2",
        "Ordered: 2/10/26 6:15 PM", "1/2 Noodles $8.48", "1/2 Noodles $8.48", "ADD Sprouts $0.75", "Subtotal $17.71", "Tax $1.43",
        "Total $19.14", "Credit Card Contactless", "Payment ID 0.00"])
    #expect(d.date == TaxDate("2026-02-10") && d.placeID == "fort-collins" && d.merchant == "Noodle House")
    #expect(d.items.count == 3 && d.taxCents == 143 && d.doubts.isEmpty)
}

@Test func groceriesDiscountsAndSplitTaxes() throws {
    let d = try read(lines: ["Denver, CO 80200", "12/01/2026", "WHOLE MILK 3.99 F", "PAPER TOWELS 12.00 T", "COUPON 2.00-", "SUBTOTAL 13.99",
                             "STATE TAX 0.29", "CITY TAX 0.63", "TOTAL 14.91", "VISA 14.91"])
    #expect(d.items.map(\.cents) == [399, 1200, -200] && d.items.map(\.category) == [.groceries, .general, .general])
    #expect(d.taxCents == 92 && d.doubts.isEmpty)
}

@Test func doubtsAreReported() throws {
    let d = try read(lines: ["Nathrop, CO 81236", "BOOK 10.00", "SUBTOTAL 12.00"])
    #expect(d.placeID == nil)
    #expect(d.doubts == [.itemsDoNotMatchSubtotal, .noTax, .unsupportedCity("Nathrop"), .noDate])
    #expect(try read([]).doubts == [.noItems, .noTax, .noPlace, .noDate])
}

@Test(arguments: [("$1,234.56", 123_456), (". 12", 12), ("5.00-", -500), ("-$5.00", -500), ("$ 3.99 T", 399), (".68", 68), ("12.34 USD", 1234), ("USD 12.34", 1234), ("US$12.34", 1234)])
func amounts(_ text: String, _ cents: Int) { #expect(ReceiptReader.splitAmount(text).1 == cents) }

@Test(arguments: ["TAX 5.45%", "8:07 PM", "303-555-0100", "Fee1.25%", "80000"])
func notAmounts(_ text: String) { #expect(ReceiptReader.splitAmount(text).1 == nil) }

@Test func misreadAccentsAreIgnored() throws {
    let d = try read(lines: ["LOVELAND, CO 80000", "12/01/2025", "1 Burger 10.00", "Subtötal 10.00", "RetailSälesFeel% . 10", "TÄX .55"])
    #expect(d.feeCents == ["centerra-rsf": 10] && d.taxCents == 55 && d.placeID == "loveland-centerra" && d.items.count == 1)
}

/// A two-column restaurant receipt. A tilt lowers or raises the right column, as in a real crooked scan.
private func bill(tilt: Double = 0, page: Double = 0, taxLabel: String = "Tax", tax: String = "$1.43", firstPrice: String = "$8.48") -> [TextBox] {
    let rows: [(String, String)] = [("Guest Count: 2", "Table 1"), ("Ordered:", "2/10/26 6:15 PM"), ("", ""), ("1/2 Noodles", firstPrice), ("1/2 Noodles", "$8.48"),
                                    ("ADD Sprouts", "$0.75"), ("", ""), ("Subtotal", "$17.71"), (taxLabel, tax), ("Total", "$19.14"), ("", ""), ("Credit Card", "Contactless")]
    var boxes = [box(0.3, page + 0.40, 0.3, 0.013, "Fort Collins, CO 80000")]
    for (i, row) in rows.enumerated() where !row.0.isEmpty {
        let y = page + 0.46 + Double(i) * 0.018
        boxes.append(box(0.17, y + tilt * 0.23, 0.12, 0.014, row.0))
        if !row.1.isEmpty { boxes.append(box(0.66, y + tilt * 0.70, 0.08, 0.016, row.1)) }
    }
    return boxes
}

@Test(arguments: [-0.06, -0.04, -0.024, -0.016, -0.008, 0, 0.008, 0.016, 0.024, 0.04, 0.06])
func tiltedScan(_ tilt: Double) throws {
    let d = try read(bill(tilt: tilt))
    #expect(d.items.map(\.cents) == [848, 848, 75] && d.taxCents == 143 && d.doubts.isEmpty, "\(d)")
}

@Test func lookalikeLettersAndDigits() throws {
    // The first letter of this "Tax" is Cyrillic.
    let d = try read(bill(tilt: 0.02, taxLabel: "\u{0422}ax", firstPrice: "$8.40"))
    #expect(d.taxCents == 143 && d.items.map(\.cents) == [848, 848, 75] && d.doubts == [.priceCorrected("1/2 Noodles")])
}

@Test func unreadableTaxComesFromTheTotal() throws {
    let d = try read(bill(taxLabel: "Tx", tax: "$1.4B"))
    #expect(d.taxCents == 143 && d.doubts == [.taxFromTotal])
}

@Test func ambiguousPriceIsNotCorrected() throws {
    let d = try read(lines: ["Denver, CO 80200", "12/01/2026", "A 5.00", "B 7.00", "SUBTOTAL 12.08", "TAX 1.11", "TOTAL 13.19"])
    #expect(d.items.map(\.cents) == [500, 700] && d.doubts == [.itemsDoNotMatchSubtotal])
}

@Test func anotherAmountIsNotTakenForTax() throws {
    let d = try read(lines: ["Denver, CO 80200", "12/01/2026", "BOOK 10.00", "SUBTOTAL 10.00", "TAX 10.92"])
    #expect(d.taxCents == nil && d.doubts == [.noTax])
    // The same without a readable subtotal.
    #expect(try read(lines: ["Denver, CO 80200", "12/01/2026", "BOOK 10.00", "TAX 62.84"]).taxCents == nil)
}

@Test func rideWithTotalFirstAndNoTax() throws {
    let d = try read(lines: [
        "Uber", "Dec 9, 2026", "Total $19.95", "In June 2026 in Colorado, roughly 13% of fares went toward insurance", "Trip fare $12.43",
        "Booking Fee $3.09", "Colorado Prearranged Ride Regulatory Fee \u{00AE} $0.36", "Driver Support Organization Fee \u{00A9} $0.07", "Tip $4.00",
        "Payments", "Visa ••••0000 $19.95", "12/9/26 8:30 PM", "Trip details", "1 Example St, Fort Collins, CO 80000, USA", "You rode with A 5.00"])
    #expect(d.items == [.init(name: "Trip fare", cents: 1243, category: .ride), .init(name: "Booking Fee", cents: 309, category: .ride)])
    #expect(d.feeCents == [FeeCheck.rideID: 36, FeeCheck.driverSupportID: 7] && d.taxCents == 0 && d.totalCents == 1995 && d.doubts.isEmpty)
    #expect(!d.isDelivery && d.merchant == "Uber" && d.placeID == "fort-collins" && d.date == TaxDate("2026-12-09"))
}

@Test(arguments: [("100 Denver Ave Longmont CO 80501", "longmont"), ("20 E Boulder St, Colorado Springs, CO 80903", "colorado-springs"),
                  ("1 Main St, Boulder, CO 80302", "boulder"), ("20 E Boulder St Colorado Springs CO 80903", "colorado-springs")])
func streetsNamedAfterCities(_ address: String, _ place: String) throws {
    let d = try read(lines: [address, "BOULDER COUNTY OPEN SPACE", "12/01/2026", "BOOK 10.00", "SUBTOTAL 10.00", "TAX 0.90", "TOTAL 10.90"])
    #expect(d.placeID == place)
}

/// A grocery receipt with a tax line for each rate.
private func groceryLines(_ items: [String]) throws -> ReceiptDraft {
    try read(lines: ["KING SOOPERS", "1 Main St, Fort Collins, CO 80525"] + items + ["BAG FEE. $0.10", "Tax: $12.97 @ 2.25% $0.29", "Tax: $9.48 @ 8.3% $0.79",
                     "Items in Transaction:6", "Balance to pay $23.63", "AMEX $23.63", "12-05-2026 10:15"])
}

@Test func groceriesAreSortedByTheTaxLines() throws {
    let d = try groceryLines(["BURRITOS CARNE ASADA $6.49", "PASTA SAUCE $3.99", "PASTA GOMITONI $2.49", "T RED WINE $4.99", "T MERLOT $4.49"])
    #expect(d.items.map(\.category) == [.groceries, .groceries, .groceries, .general, .general])
    #expect(d.items[3].name == "RED WINE" && d.merchant == "King Soopers")
    #expect(d.taxCents == 108 && d.feeCents == [FeeCheck.bagID: 10] && d.totalCents == 2363 && d.doubts.isEmpty)
}

/// Names were misread and one price was lost.
@Test func missingGroceryPriceComesFromTheTaxLines() throws {
    let d = try groceryLines(["BURRIIOS CARNE ADAUA $6.49", "PASTA SAUCE", "PASTA GOMITONI $2.49", "1 RED WINE $4. ,99", "1 MERLOT $4.49"])
    #expect(d.items.map(\.cents) == [649, 249, 499, 449, 399])
    #expect(d.items.map(\.category) == [.groceries, .groceries, .general, .general, .groceries])
    #expect(d.items.last?.name == "PASTA SAUCE" && d.doubts == [.priceFilledIn("PASTA SAUCE")])
}

@Test func unreadableGroceriesAreGroupedByRate() throws {
    let d = try groceryLines(["BURRITOS $6.49", "SOMETHING ELSE $1.23"])
    #expect(d.items.map(\.cents) == [1297, 948] && d.items.map(\.category) == [.groceries, .general])
    #expect(d.doubts == [.groupedByRate])
}

@Test(arguments: [["AMMO EXCISE TAX 5.20", "SALES TAX 7.07"], ["TAX 6.5% 5.20", "SALES TAX 7.07"], ["CO 6.5 5.20", "SALES TAX 7.07"], ["SALES TAX 7.07"]])
func ammunitionTaxIsFound(_ lines: [String]) throws {
    let d = try read(lines: ["Walmart", "1 Main St, Fort Collins, CO 80525", "12/05/2026", "9MM 79.98", "SUBTOTAL 79.98"] + lines + ["TOTAL 92.25"])
    #expect(d.taxCents == 707 && d.feeCents == [FeeCheck.exciseID: 520], "\(lines)")
    #expect(d.items.map(\.category) == [.ammunition] && d.merchant == "Walmart")
}

@Test func gapsAreFilledFromTheRestOfTheReceipt() throws {
    let d = try read(lines: ["KING SOOPERS", "BURRITOS $6.49", "PASTA $6.48", "RED WINE $4.99", "MERLOT $4 49", "BAG FEE. $60.10",
                             "Tax: $12.97 @ 2.25% $0.29", "Tax: $9.48 @ 8.3% $0.79", "Balance to pay $23.63", "12-05-2026 10:15"])
    #expect(d.placeID == "fort-collins" && d.feeCents == [FeeCheck.bagID: 10] && d.totalCents == 2363)
    #expect(d.items.last == .init(name: "MERLOT", cents: 449, category: .general))
    #expect(d.doubts.contains(.placeFromRates) && !d.doubts.contains(.noPlace))
}

/// The name is on the line after the price, and the price is repeated.
@Test func itemNamedOnTheNextLine() throws {
    let d = try read(lines: ["Walmart", "1 Main St", "Fort Collins CO 80525", "12/05/2026 10:30 AM", "Item Description Qty UOM Price Total",
                             "1000001 2 EA $39.99 $79.98", "FEDERAL 9MM 115G FMJ 50RD", "Net Price: $79.98", "Subtotal: $79.98", "COExcise $5.20",
                             "Tax: $7.07", "Total: $92.25", "CASH $100.00", "Cash ($7.75)", "Rewards Points Earned: 79.98"])
    #expect(d.items == [.init(name: "FEDERAL 9MM 115G FMJ 50RD", cents: 7998, category: .ammunition)])
    #expect(d.taxCents == 707 && d.feeCents == [FeeCheck.exciseID: 520] && d.totalCents == 9225 && d.doubts.isEmpty)
}

/// The receipt names the ammunition tax, but the date or a price was misread, or dollar signs came out as an S.
@Test(arguments: [("12/05/2026", "$39.99 $79.98", "$79.98"), ("12/05/2026", "S39.99 S79.98", "$79.98"), ("12/O5/2O26", "$39.99 $79.98", "$79.98"),
                  ("12/05/2026", "$39.99 $19.98", "$19.98")])
func ammunitionIsRecognizedFromItsTax(_ date: String, _ price: String, _ subtotal: String) throws {
    let d = try read(lines: ["Walmart", "1 Main St", "Fort Collins CO 80525", date, "1000001 2 EA " + price, "RANGE 7.62x39 123G FMJ 50RD",
                             "Net Price: " + subtotal, "Subtotal: " + subtotal, "COExcise $5.20", "Tax: $7.07", "Total: S92.25"])
    #expect(d.items.map(\.name) == ["RANGE 7.62x39 123G FMJ 50RD"] && d.items.map(\.category) == [.ammunition], "\(d.items)")
    #expect(d.feeCents == [FeeCheck.exciseID: 520] && d.totalCents == 9225)
}

/// With several items and no match, the app can't tell which one was taxed.
@Test func ammunitionIsNotGuessedAmongSeveralItems() throws {
    let d = try read(lines: ["Walmart", "Fort Collins CO 80525", "12/05/2026", "SOCKS 12.00", "9MM 49.98", "HAT 20.00", "SUBTOTAL 81.98", "COEXCISE 5.20", "TAX 7.25", "TOTAL 94.43"])
    #expect(d.items.map(\.category) == [.general, .general, .general])
}

@Test func anSBeforeAPriceIsADollarSign() {
    #expect(ReceiptReader.dollarSigns("2 EA S39.99 S79.98 (S7.75)") == "2 EA $39.99 $79.98 ($7.75)")
    for text in ["SIZE S 12.00", "PS5.00", "S12 BOLT", "GLASS4.00", "S1.2345"] { #expect(ReceiptReader.dollarSigns(text) == text) }
}

@Test func curlyApostropheInAStoreName() throws {
    let d = try read(lines: ["Murdoch’s", "1 Main St, Denver, CO 80202", "12/01/2026", "BOOK 10.00", "SUBTOTAL 10.00", "TAX 0.92", "TOTAL 10.92"])
    #expect(d.merchant == "Murdoch's")
}
