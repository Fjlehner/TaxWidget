import TaxEngine
import Testing
@testable import ReceiptReader

/// Made-up grocery receipts with no subtotal line, where the tax is listed by rate and each price has a letter.
private func read(_ rows: [(String, String)], tilt: Double = 0) throws -> ReceiptDraft {
    let boxes = rows.enumerated().flatMap { i, row -> [TextBox] in
        let y = 0.05 + 0.017 * Double(i)
        func box(_ text: String, x: Double, width: Double) -> TextBox { TextBox(text, x: x, y: y + tilt * (x + width / 2), width: width, height: 0.02) }
        return [box(row.0, x: 0.25, width: 0.25)] + (row.1.isEmpty ? [] : [box(row.1, x: 0.7, width: 0.08)])
    }
    return ReceiptReader(rules: try .colorado()).read(boxes, today: TaxDate("2027-01-01")!)
}
private let end = [("TAX", "0.81"), ("**** BALANCE", "15.30"), ("FT. COLLINS CO 80524", ""), ("CREDIT Purchase", ""), ("CREDIT", "15.30"), ("CHANGE", "0.00"), ("2.250% Tax A", "0.33"), ("6.050% Tax B", "0.48"),
                   ("TOTAL TAX", "0.81"), ("TOTAL NUMBER OF ITEMS SOLD =", "3"), ("Card Coupon Savings", "$2.50"), ("Total Coupon Savings", "$2.50"), ("11/14/26 02:15pm", ""), ("Annual Card Savings $88.10", "")]
private let items = [("PEAK CANS 6PK-$", "4.00 T"), ("Age Restricted: 21", ""), ("SC CARD SAVINGS", "1.25"), ("DISH SOAP-$", "4.00 T"), ("SC CARD SAVINGS", "1.25"), ("CRUNCHY SNACK", "6.49 B"), ("Valued Customer", "*******1234")]

@Test(arguments: [0, 0.01, -0.01, 0.02, -0.02, 0.035, -0.035])
func tiltedWithoutASubtotal(_ tilt: Double) throws {
    let d = try read(items + end, tilt: tilt)
    #expect(d.items.map(\.name) == ["PEAK CANS 6PK", "DISH SOAP", "CRUNCHY SNACK"] && d.items.map(\.cents) == [400, 400, 649])
    // The letters and the two rates show which one is food.
    #expect(d.items.map(\.category) == [.alcohol, .general, .groceries])
    #expect(d.printedTaxes == [.init(letter: "A", ratePer100k: 2250, cents: 33), .init(letter: "B", ratePer100k: 6050, cents: 48)])
    #expect(d.taxCents == 81 && d.totalCents == 1530 && d.placeID == "fort-collins" && d.date == TaxDate("2026-11-14") && d.doubts == [.ageRestricted(["PEAK CANS 6PK"])])
}

@Test func missingDollarsAreWorkedOut() throws {
    var rows = items
    rows[5].1 = ".49 B"
    let d = try read(rows + end)
    #expect(d.items.map(\.cents) == [400, 400, 649] && d.items[2].category == .groceries && d.doubts.contains(.priceCorrected("CRUNCHY SNACK")))
    // A price that really is under a dollar stays as it is.
    rows[5].1 = "0.49 B"
    #expect(try read(rows + end).items.map(\.cents) == [400, 400, 49])
}

@Test func savingsThatStillComeOff() throws {
    let rows = [("LAMP", "31.00"), ("CARD SAVINGS", "1.00"), ("TAX", "2.49"), ("BALANCE", "32.49"), ("Fort Collins, CO 80524", ""), ("11/14/2026", "")]
    let d = try read(rows)
    #expect(d.items.map(\.cents) == [3100, -100] && d.taxCents == 249 && d.totalCents == 3249)
}

@Test func typesFromRatesAlone() throws {
    // No letters: only one way of sorting the items fits both tax amounts.
    let rows = [("THING ONE", "10.00"), ("THING TWO", "4.00"), ("TAX", "0.92"), ("BALANCE", "14.92"), ("2.250% Tax A", "0.32"), ("6.050% Tax B", "0.60"), ("FT COLLINS CO 80524", ""), ("11/14/2026", "")]
    #expect(try read(rows).items.map(\.category) == [.general, .groceries])
    // Two items at one price can't be told apart, so nothing is decided for them.
    let same = [("THING ONE", "5.00"), ("THING TWO", "5.00"), ("TAX", "0.53"), ("BALANCE", "10.53"), ("2.250% Tax A", "0.23"), ("6.050% Tax B", "0.30"), ("FT COLLINS CO 80524", ""), ("11/14/2026", "")]
    #expect(try !read(same).typesAreSettled)
}

@Test(arguments: [("FT. COLLINS CO 80524", "fort-collins"), ("FT COLLINS, CO 80524", "fort-collins"), ("COLLINS CO 80524", "fort-collins"), ("F1. COLLINS CO 80524", "fort-collins"), (". COLLINS CO 80524", "fort-collins"), ("Fort Collins, CO 80524", "fort-collins")])
func shortenedFort(_ line: String, _ place: String) throws { #expect(try read([("LAMP", "30.00"), (line, "")]).placeID == place) }

@Test func otherFortsAreFound() throws {
    for name in ["Lupton", "Morgan"] {
        let d = try ReceiptReader(rules: .colorado()).read([TextBox("FT. \(name.uppercased()) CO 80621", x: 0.2, y: 0.1, width: 0.4, height: 0.02)], today: TaxDate("2027-01-01")!)
        #expect(d.placeID?.contains(name.lowercased()) == true, "\(d.placeID ?? "none")")
    }
}

@Test func aMisreadCityIsMatchedOnlyWhenClose() throws {
    let close = try read([("LAMP", "30.00"), ("FIl Coll ins CO 80524", "")])
    #expect(close.placeID == "fort-collins" && close.doubts.contains(.garbledPlace))
    for line in ["Fort Carson CO 80913", "Springfeld Mills CO 80000", "Lovland CO 80537"] {
        let d = try read([("LAMP", "30.00"), (line, "")])
        #expect(!d.doubts.contains(.garbledPlace) && d.placeID == nil, "\(line): \(d.placeID ?? "")")
    }
}

@Test func alcoholByName() {
    for name in ["AMBER ALE 12OZ", "LAGER 6PK", "RED WINE 750ML", "VODKA"] { #expect(ReceiptReader.guessCategory(name) == .alcohol, "\(name)") }
    for name in ["ROOT BEER", "GINGER ALE", "WINE GLASSES", "RED WINE VINEGAR", "BEER BRATS", "SALE SHIRT"] { #expect(ReceiptReader.guessCategory(name) != .alcohol, "\(name)") }
}
