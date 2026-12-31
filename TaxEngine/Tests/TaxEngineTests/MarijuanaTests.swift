import Testing
@testable import TaxEngine

private func receipt(_ place: String, tax: Int, on day: String = "2026-12-20", _ category: ItemCategory = .retailMarijuana) -> Receipt {
    Receipt(date: TaxDate(day)!, placeID: place, lines: [.init(category: category, cents: 20_00)], printedTaxCents: tax)
}

/// $20.00 of recreational marijuana. Every amount is worked out by hand from the published rates.
@Test(arguments: [("denver", "2026-12-20", 535), ("boulder", "2026-12-20", 496), ("longmont", "2026-12-20", 479), ("colorado-springs", "2026-12-20", 506),
                  ("loveland", "2026-12-20", 481), ("fort-collins", "2026-12-20", 408), ("wheat-ridge", "2026-12-20", 402),
                  // 2.9% + 10%, then 15% alone without RTD and SCFD, then with them, then Denver's increase.
                  ("denver", "2016-12-20", 423), ("denver", "2017-12-20", 443), ("denver", "2018-08-20", 465), ("denver", "2018-11-20", 505)])
func recreationalMarijuana(_ place: String, _ day: String, _ cents: Int) throws {
    let result = try TaxEngine(rules: .colorado()).breakdown(of: receipt(place, tax: cents, on: day))
    #expect(result.expectedLowCents == cents && result.expectedHighCents == cents && result.verdict == .matches)
}

@Test func medicalMarijuanaIsTaxedLikeOtherGoods() throws {
    let engine = TaxEngine(rules: try .colorado())
    for place in engine.rules.places.map(\.id) {
        let medical = try engine.breakdown(of: receipt(place, tax: 183, .medicalMarijuana)), other = try engine.breakdown(of: receipt(place, tax: 183, .general))
        #expect(engine.rules.places.first { $0.id == place }?.localFees != nil || (medical.expectedLowCents == other.expectedLowCents + (place == "thornton" ? 100 : 0) && medical.unverifiedItems.isEmpty), "\(place)")
    }
    #expect(engine.namedTaxes(in: receipt("denver", tax: 183, .medicalMarijuana)).isEmpty && engine.hiddenTaxes(in: receipt("denver", tax: 183, .medicalMarijuana)).isEmpty)
}

@Test func namedTaxesShowTheirLaws() throws {
    let engine = TaxEngine(rules: try .colorado()), taxes = engine.namedTaxes(in: receipt("denver", tax: 535))
    #expect(taxes.map(\.name) == ["Retail Marijuana Sales Tax", "Retail Marijuana Special Sales Tax"] && taxes.map(\.cents) == [300, 110])
    #expect(taxes[0].laws.map(\.reason.decision) == ["prop-aa-2013", "sb17-267"] && taxes[1].laws.count == 2)
    #expect(engine.namedTaxes(in: receipt("denver", tax: 423, on: "2016-12-20")).first?.laws.map(\.reason.decision) == ["prop-aa-2013"])
    #expect(engine.namedTaxes(in: receipt("fort-collins", tax: 408)).map(\.jurisdictionID) == ["co"])
    #expect(engine.namedTaxes(in: receipt("boulder", tax: 984, .vape)).map(\.cents) == [800])
    #expect(engine.namedTaxes(in: receipt("denver", tax: 183, .general)).isEmpty)
}

@Test func theGrowersTaxIsHiddenWithNoGuess() throws {
    let engine = TaxEngine(rules: try .colorado()), hidden = engine.hiddenTaxes(in: receipt("loveland", tax: 481))
    let tax = try #require(hidden.first?.tax)
    #expect(hidden.count == 1 && tax.name == "Retail Marijuana Excise Tax" && tax.rate(on: TaxDate("2026-12-20")!)?.ratePer100k == 15_000)
    #expect(tax.mostCents(inPrice: 20_00, on: TaxDate("2026-12-20")!) == nil && tax.rate(on: TaxDate("2013-12-31")!) == nil)
}

/// Boulder and Longmont each raised their general rate on the day their marijuana tax began.
@Test func taxesStartingTogetherKeepTheirOwnReasons() throws {
    let engine = TaxEngine(rules: try .colorado())
    let boulder = try engine.compare(receipt("boulder", tax: 0, on: "2014-06-20"), to: TaxDate("2013-06-20")!)
    func cents(_ c: TaxComparison, _ decision: String) -> Int? { c.changes.first { $0.reason?.decision == decision }?.cents }
    #expect(cents(boulder, "boulder-2013-2a") == 70 && cents(boulder, "prop-aa-2013") == 200)
    #expect(boulder.changes.filter { $0.id == "boulder" }.map(\.cents) .sorted() == [3, 70] && boulder.changes.reduce(0) { $0 + $1.cents } == boulder.differenceCents)
    let longmont = try engine.compare(receipt("longmont", tax: 0, on: "2018-12-20"), to: TaxDate("2017-12-20")!)
    #expect(cents(longmont, "longmont-2017-2l") == 60 && longmont.changes.filter { $0.id == "longmont" }.count == 2)
    // One tax replacing another at the same rate counts only the general rate, not the marijuana tax.
    let county = try engine.compare(receipt("boulder", tax: 0, on: "2020-06-20"), to: TaxDate("2019-06-20")!).changes.filter { $0.id == "boulder-county" }
    #expect(county.reduce(0) { $0 + $1.cents } == 0)
}

@Test func the2017IncreaseIsNetOfTheTaxItReplaced() throws {
    let result = try TaxEngine(rules: .colorado()).compare(receipt("fort-collins", tax: 408), to: TaxDate("2016-12-20")!)
    let change = try #require(result.changes.first { $0.id == "co" })
    #expect(change.cents == 42 && change.effectiveOn == TaxDate("2017-07-01") && change.reason?.decision == "sb17-267" && result.unverifiedItems.isEmpty)
}

@Test func the2017LawNamesItsVoters() throws {
    let rules = try TaxRules.colorado(), law = try #require(rules.decisions?["sb17-267"])
    #expect(law.house?.yes == 49 && law.house?.no == 16 && law.senate?.yes == 25 && law.senate?.no == 10)
    #expect(law.vote(of: "jessie-danielson") == .yes(.house) && law.sponsorship(of: "jessie-danielson") == .later)
    #expect(law.vote(of: "paul-lundeen") == .no(.house) && law.vote(of: "terri-carver") == .no(.house) && law.sponsorship(of: "jerry-sonnenberg") == .original)
    // Crisanta Duran and Dave Young voted, not Monica Duran or Mary Young.
    #expect(law.vote(of: "monica-duran") == .notInOffice && law.vote(of: "mary-young") == .notInOffice && law.vote(of: "alex-valdez") == .notInOffice)
    #expect(law.vote(of: "matthew-martinez") == .notInOffice && law.vote(of: "ty-winter") == .notInOffice)
}
