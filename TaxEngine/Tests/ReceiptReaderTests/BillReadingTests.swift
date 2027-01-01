import TaxEngine
import Testing
@testable import ReceiptReader

private func read(_ lines: [String]) throws -> ReceiptDraft {
    ReceiptReader(rules: try .colorado()).read(lines.enumerated().map { TextBox($0.element, x: 0.1, y: 0.03 * Double($0.offset + 1), width: 0.8, height: 0.015) }, today: TaxDate("2026-12-31")!)
}
private let place = ["Fort Collins, CO 80521", "12/20/2026"]

@Test func phoneBill() throws {
    let d = try read(place + ["Account number 1234", "Unlimited plan, 2 lines $80.00", "State 911 Surcharge $0.32", "County 911 Surcharge $3.40", "988 Surcharge $0.60", "Telephone Disability Access Surcharge $0.16", "Sales tax $2.32", "Total $86.80"])
    #expect(d.feeCents == [FeeCheck.line911ID: 32, FeeCheck.local911ID: 340, FeeCheck.line988ID: 60, FeeCheck.lineTDAID: 16])
    #expect(d.items.map(\.cents) == [80_00] && d.taxCents == 232 && d.totalCents == 86_80)
}

@Test(arguments: [
    // Without a name for who charges it, the amount tells the two apart.
    (["911 Fee $0.16", "911 Fee $1.70"], [FeeCheck.line911ID: 16, FeeCheck.local911ID: 170]),
    (["911/988 Surcharge $0.46"], [FeeCheck.line911ID: 16, FeeCheck.line988ID: 30]),
    (["Emergency Telephone Charge $2.17"], [FeeCheck.local911ID: 217]),
    (["CO 911/988/TDA surcharges $1.08"], [FeeCheck.line911ID: 32, FeeCheck.line988ID: 60, FeeCheck.lineTDAID: 16]),
])
func phoneBillWording(_ lines: [String], _ expected: [String: Int]) throws {
    #expect(try read(place + ["Billing period Dec 1 - Dec 31", "Wireless plan $50.00"] + lines + ["Total $60.00"]).feeCents == expected)
}

@Test func utilityBill() throws {
    let d = try read(place + ["Electric service 620 kWh $95.00", "Natural gas service 48 therms $55.00", "Energy Assistance System Benefit Charge $0.86", "Energy Assistance System Benefit Charge $0.86", "Sales tax $0.00", "Total $151.72"])
    #expect(d.feeCents == [FeeCheck.energyAssistanceID: 172] && d.items.map(\.cents) == [95_00, 55_00] && d.items.allSatisfy { $0.category == .homeEnergy } && d.totalCents == 151_72)
    // The utility's own program isn't the state's charge.
    #expect(try read(place + ["Electric service 620 kWh $95.00", "Energy Assistance Program $1.20", "Total $96.20"]).feeCents.isEmpty)
}

@Test func vehicleRegistration() throws {
    let d = try read(place + ["Larimer County Vehicle Licensing", "Specific Ownership Tax $210.00", "License Fee $22.60", "Age of Vehicle $12.00", "Clerk Hire $4.00", "Emissions - Statewide Air Account $0.50", "Road Safety Surcharge $19.30",
                              "Bridge Safety Surcharge $18.00", "Electric Vehicle Fee $63.05", "EV Road Usage Equalization $26.00", "Keep Colorado Wild Pass $29.00", "Total $404.45", "Visa $404.45"])
    #expect(d.feeCents == [FeeCheck.ownershipTaxID: 210_00, FeeCheck.otherRegistrationID: 39_10, FeeCheck.roadSafetyID: 1930, FeeCheck.bridgeSafetyID: 1800, FeeCheck.electricID: 6305, FeeCheck.electricRoadID: 2600, FeeCheck.wildPassID: 2900])
    #expect(d.items.isEmpty && d.taxCents == 0 && d.totalCents == 404_45 && d.doubts.isEmpty && d.placeID == "fort-collins")
}
