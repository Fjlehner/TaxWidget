import Testing
@testable import TaxEngine

private func receipt(_ place: String, _ category: ItemCategory, tax: Int, on day: String = "2026-12-20") -> Receipt {
    Receipt(date: TaxDate(day)!, placeID: place, lines: [.init(category: category, cents: 20_00)], printedTaxCents: tax)
}

@Test func theStateNicotineTaxIsHiddenInThePrice() throws {
    let engine = TaxEngine(rules: try .colorado())
    let hidden = engine.hiddenTaxes(in: receipt("loveland", .vape, tax: 141))
    let tax = try #require(hidden.first?.tax)
    #expect(hidden.count == 1 && hidden[0].priceCents == 20_00 && tax.name == "Nicotine Products Tax")
    let rates = ["2020-12-31", "2021-01-01", "2022-06-01", "2024-06-30", "2024-07-01", "2026-12-20", "2027-07-01"].map { tax.rate(on: TaxDate($0)!)?.ratePer100k }
    #expect(rates == [nil, 30_000, 35_000, 50_000, 56_000, 56_000, 62_000])
    // A list price of $12.82 plus 56% is $20.00.
    #expect(tax.mostCents(inPrice: 20_00, on: TaxDate("2026-12-20")!) == 717)
    #expect(engine.hiddenTaxes(in: receipt("loveland", .general, tax: 141)).isEmpty)
    #expect(engine.hiddenTaxes(in: receipt("loveland", .nicotine, tax: 0, on: "2020-12-20")).isEmpty)
    // It never changes the sales tax or shows up as a charge.
    let vape = try engine.breakdown(of: receipt("loveland", .vape, tax: 141)), other = try engine.breakdown(of: receipt("loveland", .general, tax: 141))
    #expect(vape.shares == other.shares && vape.verdict == other.verdict && vape.fees.isEmpty)
}

@Test func boulderTaxesVapesButNotPouches() throws {
    let engine = TaxEngine(rules: try .colorado())
    // 9.195% plus 40%.
    let vape = try engine.breakdown(of: receipt("boulder", .vape, tax: 984))
    #expect(vape.verdict == .matches && vape.expectedLowCents == 984 && vape.shares.first { $0.jurisdictionID == "boulder" }?.cents == 877)
    #expect(try engine.breakdown(of: receipt("boulder", .nicotine, tax: 184)).verdict == .matches)
    let change = try #require(try engine.compare(receipt("boulder", .vape, tax: 984), to: TaxDate("2019-12-20")!).changes.first { $0.reason?.decision == "boulder-2019-2g" })
    #expect(change.cents == 800 && change.effectiveOn == TaxDate("2020-07-01"))
}

@Test func theNicotineTaxHasItsLawAndVotes() throws {
    let rules = try TaxRules.colorado(), reason = try #require(rules.law(behind: FeeCheck.nicotineID)?.reason), law = try #require(rules.decision(for: reason))
    #expect(law.house?.yes == 41 && law.house?.no == 22 && law.senate?.yes == 20 && law.senate?.no == 13 && law.yesHundredths == 6756)
    #expect(law.vote(of: "monica-duran") == .yes(.house) && law.sponsorship(of: "monica-duran") == .later)
    #expect(law.vote(of: "meghan-lukens") == .notInOffice && law.vote(of: "leroy-garcia") == .yes(.senate))
    #expect(law.vote(of: "kevin-priola") == .no(.senate) && law.vote(of: "alex-valdez") == .no(.house) && law.sponsorship(of: "rhonda-fields") == .original)
}

@Test func cigaretteTaxIsPerPack() throws {
    let engine = TaxEngine(rules: try .colorado())
    let tax = try #require(engine.hiddenTaxes(in: receipt("loveland", .cigarettes, tax: 58)).first?.tax)
    #expect(tax.name == "Cigarette Tax" && tax.mostCents(inPrice: 10_00, on: TaxDate("2026-12-20")!) == nil)
    #expect(["2008-01-01", "2020-12-31", "2021-01-01", "2024-07-01", "2027-07-01"].map { tax.rate(on: TaxDate($0)!)?.packCents } == [84, 84, 194, 224, 264])
    #expect(tax.law(on: TaxDate("2020-06-01")!).reason.decision == "amendment-35-2004" && tax.law(on: TaxDate("2020-06-01")!).from == TaxDate("2005-01-01"))
    #expect(tax.law(on: TaxDate("2026-06-01")!).reason.decision == "hb20-1427" && tax.law(on: TaxDate("2026-06-01")!).from == TaxDate("2021-01-01"))
}

/// $20.00 of cigarettes. Only the state, RTD, SCFD, Fort Collins and Lakewood charge sales tax on them.
@Test(arguments: [("denver", "2026-12-20", 80), ("wheat-ridge", "2026-12-20", 80), ("boulder", "2026-12-20", 80), ("longmont", "2026-12-20", 80),
                  ("loveland", "2026-12-20", 58), ("colorado-springs", "2026-12-20", 58), ("fort-collins", "2026-12-20", 145), ("fort-collins", "2022-06-25", 58),
                  ("lakewood", "2021-04-23", 80), ("lakewood", "2021-04-24", 140), ("lakewood", "2027-01-02", 140),
                  ("denver", "2013-12-31", 58), ("denver", "2009-06-30", 0)])
func cigaretteSalesTax(_ place: String, _ day: String, _ cents: Int) throws {
    let result = try TaxEngine(rules: .colorado()).breakdown(of: receipt(place, .cigarettes, tax: cents, on: day))
    #expect(result.expectedLowCents == cents && result.expectedHighCents == cents && result.verdict == .matches)
}

@Test func tobaccoIsTaxedLikeOtherGoods() throws {
    let engine = TaxEngine(rules: try .colorado()), cigars = receipt("denver", .tobacco, tax: 183)
    #expect(try engine.breakdown(of: cigars).verdict == .matches)
    let tax = try #require(engine.hiddenTaxes(in: cigars).first?.tax)
    #expect(tax.name == "Tobacco Products Tax" && ["2008-01-01", "2021-01-01", "2026-12-20", "2027-07-01"].map { tax.rate(on: TaxDate($0)!)?.ratePer100k } == [40_000, 50_000, 56_000, 62_000])
}

@Test func fortCollinsEndedItsCigaretteExemption() throws {
    let c = try TaxEngine(rules: .colorado()).compare(receipt("fort-collins", .cigarettes, tax: 145), to: TaxDate("2021-12-20")!)
    #expect(c.changes.contains { $0.id == "fort-collins" && $0.effectiveOn == TaxDate("2022-06-26") && $0.cents > 70 && $0.reason != nil })
}
