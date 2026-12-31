extension TaxEngine {
    /// What a receipt shows was paid because of each state law, in cents, since the rules begin. Printed charges count in full.
    /// Sales tax counts only when the receipt matches the rules. Fuel charges count when the gallons are known. Other taxes hidden in a price are left out, since their amounts aren't.
    public func paidByLaw(on receipt: Receipt) -> [String: Int] {
        var paid: [String: Int] = [:]
        func add(_ id: String?, _ cents: Int) {
            if let id, rules.decisions?[id]?.kind == .legislature { paid[id, default: 0] += cents }
        }
        for (id, cents) in receipt.printedFeeCents where cents > 0 { add(rules.law(behind: id)?.reason.decision, centsFromLaw(cents, for: id, on: receipt.date)) }
        for charge in fuelCharges(in: receipt) { add(rules.law(behind: charge.id)?.reason.decision, charge.cents) }
        let start = place(receipt.placeID)?.coverageFrom ?? rules.coverageFrom
        if let c = try? compare(receipt, to: start), c.chargedAsExpected {
            for change in c.changes { add(change.reason?.decision, change.cents) }
        }
        return paid.filter { $0.value > 0 }
    }
}

extension TaxRules {
    /// The state laws behind today's charges that this person voted for or sponsored, newest first.
    public func lawsBacked(by id: String) -> [(id: String, law: Decision)] {
        (decisions ?? [:]).filter { $0.value.charge != nil && $0.value.isBacked(by: id) }.map { (id: $0.key, law: $0.value) }
            .sorted { ($0.law.house?.date.description ?? "", $0.id) > ($1.law.house?.date.description ?? "", $1.id) }
    }
}
