import Foundation

/// A charge the state legislature added to an everyday purchase.
public struct StateCharge: Codable, Sendable, Identifiable {
    public struct Step: Codable, Sendable {
        public let from: TaxDate
        public let cents: Int
    }

    public let id: String, name: String
    /// What it is charged on, such as "gallon".
    public let unit: String
    /// The law that created it.
    public let decision: String
    public let source: String
    public let note: String
    /// Nil when the amounts are in `deliveryFees` or `rideFees`.
    public let steps: [Step]?
}

extension TaxRules {
    /// Every amount this charge has had, oldest first.
    public func steps(of charge: StateCharge) -> [StateCharge.Step] {
        if let steps = charge.steps { return steps }
        let periods = charge.id == "delivery" ? deliveryFees : charge.id == "ride" ? rideFees ?? [] : []
        // The state rounds the sum of the parts to a whole cent.
        return periods.map { .init(from: $0.from, cents: ($0.components.reduce(0) { $0 + $1.hundredthsOfCent } + 50) / 100) }.filter { $0.cents > 0 }
    }

    /// Cents per unit on a date. Zero before the charge existed.
    public func cents(for charge: StateCharge, on date: TaxDate) -> Int { steps(of: charge).last { $0.from <= date }?.cents ?? 0 }

    /// What a year costs at the amounts in effect on a date, given how many units are bought each month.
    public func yearlyCents(perMonth: [String: Int], on date: TaxDate, where include: (StateCharge) -> Bool = { _ in true }) -> Int {
        (stateCharges ?? []).filter(include).reduce(0) { $0 + cents(for: $1, on: date) * max(0, perMonth[$1.id] ?? 0) * 12 }
    }

    func validateStateCharges() throws {
        for c in stateCharges ?? [] {
            let steps = steps(of: c)
            guard !steps.isEmpty, zip(steps, steps.dropFirst()).allSatisfy({ $0.from < $1.from }), decisions?[c.decision]?.kind == .legislature
            else { throw TaxError.invalidRules("\(c.id): bad state charge") }
        }
    }
}

extension TaxComparison {
    /// What the shopper really paid because of each law, in cents. Leaves out fees the receipt doesn't show, since the
    /// seller may have covered them, and sales tax when the receipt doesn't match the rules.
    public func paidIncreases(on receipt: Receipt) -> [String: Int] {
        var paid: [String: Int] = [:]
        if chargedAsExpected {
            for c in changes { if let id = c.reason?.decision { paid[id, default: 0] += c.cents } }
        }
        for (id, list) in Dictionary(grouping: deliveryFeeChanges, by: \.id) {
            let printed = receipt.printedFeeCents[id] ?? fuelCents[id] ?? 0, sum = list.reduce(0) { $0 + $1.cents }
            if printed > 0, let law = list.first?.reason?.decision { paid[law, default: 0] += min(printed, sum) }
        }
        return paid.filter { $0.value > 0 }
    }
}
