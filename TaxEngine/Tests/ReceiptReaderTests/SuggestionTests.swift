import Testing
import TaxEngine
@testable import ReceiptReader

// These check what happens to a model's answers. The model itself isn't used.
private func reader() throws -> ReceiptReader { ReceiptReader(rules: try .colorado()) }
private func read(_ lines: [String]) throws -> ReceiptDraft {
    try reader().read(lines.enumerated().map { TextBox($0.element, x: 0.1, y: Double($0.offset) * 0.03, width: 0.8, height: 0.02) }, today: TaxDate("2026-12-27")!)
}
/// Denver doesn't tax groceries, so the tax shows which items they are: 9.15% of $20.00 is $1.83.
private func mixed(tax: String = "1.83", total: String = "26.83") throws -> ReceiptDraft {
    try read(["CORNER MART", "Denver, CO 80200", "12/01/2026", "KS SALMON FLT 5.00", "SCRUB SPNG 20.00", "SUBTOTAL 25.00", "TAX \(tax)", "TOTAL \(total)"])
}

@Test func typesThatFitTheTaxAreUsed() throws {
    let d = try mixed()
    #expect(d.items.map(\.category) == [.general, .general])
    let new = try reader().applying(types: [0: .groceries, 1: .general], to: d)
    #expect(new.items.map(\.category) == [.groceries, .general] && new.doubts.contains(.typesFromAI))
}

/// The model missed the chicken. Only one change explains the tax.
@Test func taxCorrectsOneWrongType() throws {
    let lines = ["Denver, CO 80202", "12/01/2026", "CHIX THIGH 8.99", "SPINACH 3.49", "PODS 13.99", "TAPE 5.01", "YGRT 4.29", "SUBTOTAL 35.77", "TAX 1.74", "TOTAL 37.51"]
    let new = try reader().applying(types: [0: .general, 1: .groceries, 2: .general, 3: .general, 4: .groceries], to: read(lines))
    #expect(new.items.map(\.category) == [.groceries, .groceries, .general, .general, .groceries])
    // Two items at the same price can't be told apart.
    let twins = try read(["Denver, CO 80202", "12/01/2026", "A 5.00", "B 5.00", "C 20.00", "SUBTOTAL 30.00", "TAX 2.29", "TOTAL 32.29"])
    #expect(try reader().applying(types: [0: .general, 1: .general, 2: .general], to: twins).items == twins.items)
}

@Test func foodIsFromOneKindOfPlace() throws {
    let shop = try read(["Fort Collins, CO 80525", "12/01/2026", "BRD 4.00", "TRKY 9.00", "CHDR 6.00", "FOIL 8.00", "SUBTOTAL 27.00", "TAX 1.09", "TOTAL 28.09"])
    #expect(try reader().applying(types: [0: .groceries, 1: .groceries, 2: .preparedFood, 3: .general], to: shop).items.map(\.category) == [.groceries, .groceries, .groceries, .general])
    let cafe = try read(["Fort Collins, CO 80525", "12/01/2026", "CROISSANT 5.50", "CHAI 5.00", "SUBTOTAL 10.50", "TAX 0.87", "TOTAL 11.37"])
    #expect(try reader().applying(types: [0: .groceries, 1: .preparedFood], to: cafe).items.map(\.category) == [.preparedFood, .preparedFood])
}

/// The store charged 4.52 instead of 4.43. The word list took these for food.
@Test func slightlyWrongTaxStillHelps() throws {
    let d = try read(["Longmont, CO 80501", "12/01/2026", "RICE COOKER 30.00", "EGG WHISK 8.00", "GLOVES 12.00", "SUBTOTAL 50.00", "TAX 4.52", "TOTAL 54.52"])
    #expect(d.items.map(\.category) == [.groceries, .groceries, .general])
    #expect(try reader().applying(types: [0: .general, 1: .general, 2: .general], to: d).items.allSatisfy { $0.category == .general })
}

@Test func typesThatContradictTheTaxAreIgnored() throws {
    let d = try mixed()
    for wrong: [Int: ItemCategory] in [[1: .preparedFood], [0: .preparedFood, 1: .preparedFood], [:]] {
        let new = try reader().applying(types: wrong, to: d)
        #expect(new.items == d.items && new.doubts == d.doubts && new.feeCents == d.feeCents, "\(wrong)")
    }
}

@Test func typesTheReceiptSettlesAreKept() throws {
    let d = try read(["Fort Collins, CO 80525", "12/01/2026", "Server: A", "NOODLES 10.00", "SUBTOTAL 10.00", "TAX 0.81", "TOTAL 10.81"])
    #expect(try reader().applying(types: [0: .groceries], to: d).items == d.items)
    #expect(try reader().unsettledItems(d).isEmpty)
}

/// Two boxes of ammunition among other things: neither the sum nor one item explains the 6.5%.
@Test func ammunitionNeedsTheStateTax() throws {
    let lines = ["Fort Collins, CO 80525", "12/05/2026", "9MM 115G 20.00", "HOSE 30.00", "223 REM 40.00", "SUBTOTAL 90.00", "SALES TAX 7.47"]
    let d = try read(lines + ["TOTAL 101.37"])
    let new = try reader().applying(types: [0: .ammunition, 1: .general, 2: .ammunition], to: d)
    #expect(new.items.map(\.category) == [.ammunition, .general, .ammunition] && new.feeCents == [FeeCheck.exciseID: 390], "\(new)")
    let untaxed = try read(lines + ["TOTAL 97.47"])
    #expect(try reader().applying(types: [0: .ammunition, 2: .ammunition], to: untaxed).items == untaxed.items)
}

/// Prices are listed apart from the items, so the rules can't pair them.
private let scattered = ["CORNER MART", "Denver, CO 80200", "12/01/2026", "LAMP", "RUG", "12.00", "8.00", "SUBTOTAL", "20.00", "TAX", "1.83", "TOTAL", "21.83"]

@Test func readingThatAddsUpIsUsed() throws {
    let d = try read(scattered)
    #expect(try reader().needsReading(d))
    let new = try reader().applying(SuggestedReading(items: [("LAMP", "12.00"), ("RUG", "$8.00")], tax: "1.83", total: "$21.83"), to: d)
    #expect(new.items.map(\.name) == ["LAMP", "RUG"] && new.items.map(\.cents) == [1200, 800])
    #expect(new.taxCents == 183 && new.totalCents == 2183 && new.doubts == [.amountsFromAI], "\(new.doubts)")
}

@Test func inventedAmountsAreIgnored() throws {
    let d = try read(scattered)
    let wrong = [
        SuggestedReading(items: [("LAMP", "11.00"), ("RUG", "9.00")], tax: "1.83", total: "21.83"),      // not printed
        SuggestedReading(items: [("LAMP", "12.00")], tax: "1.83", total: "21.83"),                          // doesn't add up
        SuggestedReading(items: [("LAMP", "8.00"), ("RUG", "8.00")], tax: "1.83", total: "21.83"),       // one price used twice
        SuggestedReading(items: [("LAMP", "12.00"), ("RUG", "8.00")], tax: "0.00", total: "20.00"),      // no tax
        SuggestedReading(items: [], tax: "1.83", total: "21.83"), SuggestedReading(items: [("LAMP", "")], tax: "", total: ""),
    ]
    for reading in wrong { #expect(try reader().applying(reading, to: d).items == d.items) }
}

@Test func storeNameMustBePrinted() throws {
    let d = try read(scattered)
    #expect(d.merchant == nil)
    #expect(try reader().applying(store: "Corner Mart", to: d).merchant == "Corner Mart")
    for wrong in ["Walmart", "Denver", "", "12/01/2026"] { #expect(try reader().applying(store: wrong, to: d).merchant == nil) }
}

/// Names and addresses are never kept.
@Test func peopleAndAddressesAreNotStores() throws {
    let shop = try read(["Cashier: Pat Example", "Customer Sam Example", "15 Main St", "Denver, CO 80202", "12/01/2026", "MUG 10.00", "SUBTOTAL 10.00", "TAX 0.92", "TOTAL 10.92"])
    for wrong in ["Pat Example", "Sam Example", "15 Main St", "Main St"] { #expect(try reader().applying(store: wrong, to: shop).merchant == nil, "\(wrong)") }
    let order = try read(["Ship to", "Sam Example", "15 Main St", "Denver, CO 80202", "12/01/2026", "MUG 10.00", "SUBTOTAL 10.00", "TAX 0.92", "TOTAL 10.92"])
    // A street without "St" or "Ave" is still an address.
    let corner = try read(["2500 W. Example", "Loveland CO 80537", "12/01/2026", "Lamp 10.00", "Tax 0.67", "Total 10.67"])
    #expect(try reader().applying(store: "2500 W. Example", to: corner).merchant == nil)
    #expect(try !reader().needsStore(order) && reader().applying(store: "Sam Example", to: order).merchant == nil)
}

/// The tax doesn't fit any rate, but that says nothing against the type.
@Test func vapesAreNotedEvenWhenTheTaxIsWrong() throws {
    let d = try read(["Loveland, CO 80537", "12/01/2026", "LOST MARY 22.99", "HAT 10.00", "SUBTOTAL 32.99", "TAX 4.00", "TOTAL 36.99"])
    let new = try reader().applying(types: [0: .vape, 1: .groceries], to: d)
    #expect(new.items.map(\.category) == [.vape, .general] && new.doubts.filter { $0 == .typesFromAI }.count == 1)
}

@Test func boulderVapeTaxIsNotAMisreading() throws {
    let lines = ["1 Main St, Boulder, CO 80302", "12/01/2026", "VAPE PEN 20.00", "SUBTOTAL 20.00", "SALES TAX 1.84", "ESD TAX 8.00", "TOTAL 29.84"]
    let d = try read(lines)
    #expect(d.taxCents == 984 && d.items.map(\.category) == [.vape] && d.doubts.isEmpty, "\(d.doubts)")
    // Elsewhere, a tax that large is still taken for a misreading.
    #expect(try read(["1 Main St, Denver, CO 80202"] + lines.dropFirst()).taxCents == nil)
}

@Test(arguments: [("NIC SALT 30ML 50MG", ItemCategory.vape), ("VAPE JUICE 0MG", .general), ("VAPE COIL 5PK", .general), ("ZYN MINT 6MG", .nicotine), ("NICOTINE GUM 4MG", .general), ("PICNIC BLANKET", .general), ("MARLBORO RED KS", .cigarettes), ("JUUL PODS VA TOBACCO", .vape), ("CIGAR CUTTER", .general), ("SWISHER SWEETS 2PK", .tobacco)])
func nicotineNames(_ name: String, _ type: ItemCategory) { #expect(ReceiptReader.guessCategory(name) == type) }

@Test func aSparePartIsNotANicotineProduct() throws {
    let lines = ["12/01/2026", "BLU RAZZ 22.99", "COIL 5PK 0.8 10.00", "SUBTOTAL 32.99", "TAX 4.00", "TOTAL 36.99"]
    let types: [Int: ItemCategory] = [0: .vape, 1: .vape]
    #expect(try reader().applying(types: types, to: read(["Loveland, CO 80537"] + lines)).items.map(\.category) == [.vape, .general])
}
