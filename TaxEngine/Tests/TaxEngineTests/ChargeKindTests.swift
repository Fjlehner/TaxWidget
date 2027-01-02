import Testing
@testable import TaxEngine

@Test func everyChargeGoesByTheStatesOwnWord() throws {
    let rules = try TaxRules.colorado()
    for (id, name) in FeeCheck.names {
        let kind = ChargeKind(id: id)
        #expect(ChargeKind.others.contains(kind) == FeeCheck.otherChargeIDs.contains(id), "\(name)")
        for (word, expected) in [("Surcharge", ChargeKind.surcharge), ("Assessment", .assessment), ("Excise Tax", .excise), ("Ownership Tax", .ownershipTax), (" Fee", .fee)] where name.hasSuffix(word) {
            #expect(kind == expected, "\(name)")
        }
    }
    for tax in rules.fuelTaxes ?? [] { #expect(ChargeKind(id: tax.id) == (tax.kind == .tax ? .excise : tax.kind == .surcharge ? .surcharge : .fee)) }
}

@Test func labelsNameOnlyWhatWasPaid() {
    #expect(ChargeKind.label([]) == "sales tax" && ChargeKind.label([], hasSalesTax: false) == "sales tax")
    #expect(ChargeKind.label([FeeCheck.deliveryID, FeeCheck.line911ID]) == "sales tax, fees and surcharges")
    #expect(ChargeKind.label([FeeCheck.ownershipTaxID, FeeCheck.wildPassID], hasSalesTax: false) == "Specific Ownership Tax and fees")
    #expect(ChargeKind.shortLabel([FeeCheck.exciseID, FeeCheck.paintID, FeeCheck.prepaid911ID], then: "total") == "taxes, other charges and total")
}
