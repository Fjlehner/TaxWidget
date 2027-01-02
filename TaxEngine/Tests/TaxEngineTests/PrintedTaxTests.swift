import Testing
@testable import TaxEngine

private let a = PrintedTax(letter: "A", ratePer100k: 2250, cents: 33), b = PrintedTax(letter: "B", ratePer100k: 6050, cents: 48)
private func receipt(_ lines: [(ItemCategory, Int)], tax: Int) -> Receipt {
    Receipt(date: TaxDate("2026-11-14")!, placeID: "fort-collins", lines: lines.map { .init(category: $0.0, cents: $0.1) }, printedTaxCents: tax)
}

@Test func beerPaysBothLinesAndFoodOnlyOne() throws {
    let engine = TaxEngine(rules: try .colorado())
    let p = try #require(engine.printedTaxes([a, b], in: receipt([(.alcohol, 800), (.groceries, 649)], tax: 81)))
    #expect(p.lines.map(\.baseCents) == [1449, 800])
    #expect(p.lines[0].detail == "2.25% of $14.49, for everything here. It goes to the City of Fort Collins.")
    #expect(p.lines[1].detail == "6.05% of $8.00, for alcohol. It goes to the State of Colorado (2.9%), Larimer County (1.05%), and City of Fort Collins (2.1%).")
    #expect(p.explanation == "Both apply to alcohol, 8.3% in all. Only Tax A applies to food for home consumption. The state doesn't count alcohol as food, so it gets the full rate.")
}

@Test func fullRatesOnSeparateLines() throws {
    let engine = TaxEngine(rules: try .colorado())
    let p = try #require(engine.printedTaxes([.init(letter: nil, ratePer100k: 2250, cents: 15), .init(letter: nil, ratePer100k: 8300, cents: 66)], in: receipt([(.general, 800), (.groceries, 649)], tax: 81)))
    #expect(p.lines.map(\.baseCents) == [649, 800] && p.explanation == nil && p.lines[0].tax.name == "Tax at 2.25%")
}

@Test func linesThatDoNotFitAreShownWithoutAnExplanation() throws {
    let engine = TaxEngine(rules: try .colorado())
    let wrong = try #require(engine.printedTaxes([a, b], in: receipt([(.general, 1449)], tax: 81)))
    #expect(wrong.lines.map(\.tax) == [a, b] && wrong.lines.allSatisfy { $0.detail == nil } && wrong.explanation == nil)
    // Once the tax is edited, they no longer describe it.
    #expect(engine.printedTaxes([a, b], in: receipt([(.alcohol, 800), (.groceries, 649)], tax: 90)) == nil)
    #expect(engine.printedTaxes(nil, in: receipt([(.general, 800)], tax: 66)) == nil)
}

@Test func liquorTaxIsHiddenInThePrice() throws {
    let engine = TaxEngine(rules: try .colorado())
    let beer = receipt([(.alcohol, 800)], tax: 66), hidden = engine.hiddenTaxes(in: beer)
    #expect(hidden.map(\.tax.name) == ["Liquor Tax"] && hidden[0].tax.mostCents(inPrice: 800, on: beer.date) == nil)
    #expect(hidden[0].tax.rate(on: beer.date)?.perVolume?.hasPrefix("8¢ a gallon for beer") == true && hidden[0].tax.law(on: beer.date).from == nil)
    // The same sales tax as other goods.
    #expect(try engine.breakdown(of: beer).verdict == .matches)
    #expect(try engine.breakdown(of: beer).expectedLowCents == engine.breakdown(of: receipt([(.general, 800)], tax: 66)).expectedLowCents)
    #expect(engine.hiddenTaxes(in: receipt([(.groceries, 800)], tax: 18)).isEmpty)
}
