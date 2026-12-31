import Testing
@testable import TaxEngine

private let statewide = TaxEngine(rules: try! .colorado())
private func tax(_ place: String, _ day: String, _ category: ItemCategory = .general) throws -> TaxBreakdown {
    try statewide.breakdown(of: Receipt(date: TaxDate(day)!, placeID: place, lines: [.init(category: category, cents: 100_000)], printedTaxCents: 0))
}

/// Totals on $1,000, added up by hand from the state's tables and its list of changes for 2027.
@Test(arguments: [("durango", "2026-12-31", 9400), ("grand-junction", "2026-12-31", 8660), ("vail", "2026-12-31", 9400), ("castle-rock", "2026-12-31", 8100), ("castle-rock", "2022-01-01", 7900),
                  ("steamboat-springs", "2026-12-31", 8400), ("steamboat-springs", "2027-01-01", 8900), ("estes-park", "2027-01-01", 9750), ("sugar-city", "2026-12-31", 4900), ("sugar-city", "2027-01-01", 6900),
                  ("kiowa-county", "2026-12-31", 2900), ("kiowa-county", "2027-01-01", 4400), ("golden", "2026-12-31", 7500), ("pueblo-west", "2022-12-31", 4900), ("pueblo-west", "2023-01-01", 5900)])
func statewideTotals(_ place: String, _ day: String, _ cents: Int) throws { #expect(try tax(place, day).expectedLowCents == cents) }

/// The state taxes none of the lettered goods. Places only leave out the letters they list.
@Test func lettersDecideWhatIsTaxed() throws {
    for category in ItemCategory.otherExemptions { #expect(try tax("jefferson-county", "2027-02-01", category).expectedLowCents > 0 || category == .homeEnergy, "\(category)") }
    let codes = ItemCategory.allCases.compactMap(\.exemptionLetter)
    #expect(Set(codes).count == codes.count && codes.allSatisfy { c in statewide.rules.exemptionLabels?.contains { $0.letter == String(c) } == true })
    // Eagle leaves out groceries only if it lists A. Eagle County's transit tax lists diapers, but the county doesn't.
    #expect(try tax("grover", "2027-02-01", .diapers).expectedLowCents == 1000 && tax("grover", "2027-02-01", .farmEquipment).expectedLowCents == 0)
    // A city that collects its own tax decides for itself.
    #expect(try tax("golden", "2026-12-31", .diapers).unverifiedItems.map(\.jurisdictionID) == ["golden"])
}

@Test func trucksWereTaxedForSevenMonths() throws {
    let days = ["2024-12-31", "2025-01-01", "2025-07-31", "2025-08-01"]
    #expect(try days.map { try tax("grover", $0, .heavyVehicle).expectedLowCents } == [0, 2900 + 1000, 2900 + 1000, 0])
}

@Test func taxesInAPlaceAreListedWithLetters() throws {
    let list = statewide.taxes(in: "fruita", on: TaxDate("2027-01-01")!)
    #expect(list.map(\.name) == ["State of Colorado", "Mesa County", "City of Fruita", "Mesa County Public Safety Improvements"] && list[2].ratePer100k == 3200)
    #expect(list[2].exemptions?.map(\.letter) == ["A", "E"] && list[2].exemptions?.first?.label == "Food for home consumption")
    #expect(statewide.taxes(in: "denver", on: TaxDate("2027-01-01")!)[1].exemptions?.map(\.letter) == ["W"])
}

@Test func everyPlaceIsUsable() throws {
    let rules = statewide.rules
    #expect(Set(rules.places.map(\.name)).count == rules.places.count && rules.places.count > 400)
    for place in rules.places { #expect(!statewide.taxes(in: place.id, on: TaxDate("2027-01-01")!).isEmpty && (place.partOf == nil || rules.places.contains { $0.id == place.partOf }), "\(place.id)") }
}
