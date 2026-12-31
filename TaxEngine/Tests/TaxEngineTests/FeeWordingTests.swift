import Testing
@testable import TaxEngine

private func marked(_ text: String) -> String {
    FeeWording.parts(of: text).map { $0.isStruck ? "~\($0.text)~" : $0.text }.joined()
}

@Test(arguments: [
    ("Store bag fee", "Store bag ~fee~ tax"),
    ("Driver Support Organization (DSO) Funding", "Driver Support Organization (DSO) Funding"),
    ("Loveland (Centerra fee area)", "Loveland (Centerra ~fee~ tax area)"),
    ("Fees", "~Fees~ Taxes"),
    ("Sales tax and fees on 3 receipts", "Sales tax and ~fees~ taxes on 3 receipts"),
    ("Colorado's new retail delivery fee", "Colorado's new retail delivery ~fee~ tax"),
    ("The Retail Delivery Fee is a fee.", "The Retail Delivery Fee is a ~fee~ tax."),
    ("Coffee and feed", "Coffee and feed"), ("", ""),
])
func feeIsStruckOut(_ text: String, _ expected: String) { #expect(marked(text) == expected) }

@Test func officialNamesAreLeftAlone() throws {
    for name in FeeWording.officialNames { #expect(marked(name) == name) }
    // Every official name is one the rules or fee checks really use.
    let rules = try TaxRules.colorado()
    let used = Set(rules.places.flatMap { ($0.localFees ?? []).map(\.name) } + FeeCheck.names.values + (rules.stateCharges ?? []).map(rules.officialName) + (rules.fuelTaxes ?? []).map(\.name))
    #expect(Set(FeeWording.officialNames).isSubset(of: used))
}
