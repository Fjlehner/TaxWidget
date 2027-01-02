/// What the state itself calls each tax or charge, so the apps never use a label of their own for them.
public enum ChargeKind: CaseIterable, Sendable {
    case excise, ownershipTax, fee, driverSupport, surcharge, charge, assessment

    /// Anything not listed is a fee by name.
    public init(id: String) {
        self = switch id {
        case FeeCheck.exciseID, "co-fuel-tax", "us-fuel-tax": .excise
        case FeeCheck.ownershipTaxID: .ownershipTax
        case FeeCheck.driverSupportID: .driverSupport
        case FeeCheck.line911ID, FeeCheck.line988ID, FeeCheck.lineTDAID, FeeCheck.roadSafetyID, FeeCheck.bridgeSafetyID, "co-environmental-response": .surcharge
        case FeeCheck.prepaid911ID, FeeCheck.prepaid988ID, FeeCheck.prepaidTDAID, FeeCheck.local911ID, FeeCheck.energyAssistanceID: .charge
        case FeeCheck.paintID: .assessment
        default: .fee
        }
    }

    /// The kinds shown in their own sections, after the fees.
    public static let others: [ChargeKind] = [.ownershipTax, .surcharge, .charge, .assessment]

    /// The heading above charges of this kind.
    public var title: String {
        switch self {
        case .excise: "Excise tax"
        case .ownershipTax: "Specific Ownership Tax"
        case .fee: "Fees"
        case .driverSupport: "DSO funding"
        case .surcharge: "Surcharges"
        case .charge: "Charges"
        case .assessment: "Assessments"
        }
    }

    public var footer: String {
        switch self {
        case .excise: "This tax is charged separately from sales tax."
        case .ownershipTax: "The state's name for the yearly tax on a vehicle, paid with its registration."
        case .fee: "Fees are charged separately from sales tax."
        case .driverSupport: "The state calls this \"DSO Funding\", paid by ride companies as \"TNC Contributions\". It is charged separately from sales tax."
        case .surcharge: "Surcharge is the state's word for these. They are charged separately from sales tax."
        case .charge: "Charge is the state's word for these. They are charged separately from sales tax."
        case .assessment: "Assessment is the state's word for this. It is charged separately from sales tax."
        }
    }

    private var words: String {
        switch self {
        case .excise: "excise tax"
        case .ownershipTax, .driverSupport: title
        default: title.lowercased()
        }
    }

    /// What one receipt's amount covers, such as "sales tax, fees and surcharges".
    public static func label(_ ids: some Sequence<String>, hasSalesTax: Bool = true) -> String {
        let kinds = Set(ids.map(ChargeKind.init)), parts = allCases.filter(kinds.contains).map(\.words)
        return joined(hasSalesTax || parts.isEmpty ? ["sales tax"] + parts : parts)
    }

    /// The same for many receipts or a heading, where naming every kind would be too long.
    public static func shortLabel(_ ids: some Sequence<String>, then last: String? = nil) -> String {
        let kinds = Set(ids.map(ChargeKind.init))
        return joined([kinds.contains(.excise) || kinds.contains(.ownershipTax) ? "taxes" : "sales tax"] + (kinds.contains(.fee) ? ["fees"] : []) + (kinds.contains(.surcharge) ? ["surcharges"] : [])
            + (kinds.isDisjoint(with: [.driverSupport, .charge, .assessment]) ? [] : ["other charges"]) + (last.map { [$0] } ?? []))
    }

    private static func joined(_ parts: [String]) -> String { parts.count > 1 ? parts.dropLast().joined(separator: ", ") + " and " + parts[parts.count - 1] : parts[0] }
}
