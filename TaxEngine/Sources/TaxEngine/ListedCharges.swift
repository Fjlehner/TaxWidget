/// A flat state charge that a store lists on the receipt, such as the one on each rental car day.
/// Its name is in `FeeCheck.names`, and the law behind it is in `TaxRules.chargeLaws`, under the same id.
public struct ListedCharge: Codable, Sendable, Identifiable {
    public struct Step: Codable, Sendable {
        public let from: TaxDate
        /// One amount, or one for each container size, smallest first.
        public let cents: [Int]
    }

    public let id: String
    /// What it is charged on, such as "day".
    public let unit: String
    public let source: String
    public let steps: [Step]
    /// The last day the newest amounts are known for. Nil when no end is set.
    public let announcedThrough: TaxDate?
    /// True when nothing was charged before the first step. Otherwise earlier amounts aren't confirmed.
    public let startsWithFirstStep: Bool?

    /// The part of today's amount an older law already charged, which the newer law isn't credited with.
    public let earlierLawCents: Int?

    /// Nil when the amounts for that date aren't known.
    public func amounts(on date: TaxDate) -> [Int]? {
        guard announcedThrough.map({ date <= $0 }) ?? true else { return nil }
        return steps.last { $0.from <= date }?.cents ?? (startsWithFirstStep == true ? steps[0].cents.map { _ in 0 } : nil)
    }

    /// How many of each amount add up to the total, using the fewest. Nil when nothing does.
    static func counts(of amounts: [Int], in total: Int) -> [Int]? {
        guard total > 0, total <= 100_000, amounts.allSatisfy({ $0 > 0 }) else { return nil }
        if amounts.count == 1 { return total.isMultiple(of: amounts[0]) ? [total / amounts[0]] : nil }
        // The last amount used to reach each sum.
        var used = [Int?](repeating: nil, count: total + 1), fewest = [Int](repeating: .max, count: total + 1)
        fewest[0] = 0
        for sum in 1...total {
            for (i, cents) in amounts.enumerated() where cents <= sum && fewest[sum - cents] < .max && fewest[sum - cents] + 1 < fewest[sum] {
                (fewest[sum], used[sum]) = (fewest[sum - cents] + 1, i)
            }
        }
        var result = amounts.map { _ in 0 }, rest = total
        while rest > 0 {
            guard let i = used[rest] else { return nil }
            result[i] += 1
            rest -= amounts[i]
        }
        return result
    }
}

extension TaxRules {
    /// Shown beside charges that can be added by hand.
    public static let listedChargeHint = "State charges are for each day, tire, can or purchase. Check that the amounts match your receipt."
    public func listedCharge(_ id: String) -> ListedCharge? { listedCharges?.first { $0.id == id } }

    func validateListedCharges() throws {
        for c in listedCharges ?? [] {
            guard !c.steps.isEmpty, zip(c.steps, c.steps.dropFirst()).allSatisfy({ $0.from < $1.from && $0.cents.count == $1.cents.count }),
                  c.steps.allSatisfy({ !$0.cents.isEmpty && $0.cents.allSatisfy { $0 > 0 } }), FeeCheck.names[c.id] != nil, chargeLaws?[c.id]?.reason.decision != nil
            else { throw TaxError.invalidRules("\(c.id): bad listed charge") }
        }
    }
}

extension TaxEngine {
    /// Checks a printed amount against whole days, tires or cans. A rental can also run past a July 1 change, so either amount may apply to each day.
    func check(_ charge: ListedCharge, on receipt: Receipt) -> FeeCheck? {
        guard let printed = receipt.printedFeeCents[charge.id], printed > 0 else { return nil }
        func result(_ expected: Int?, _ status: FeeCheck.Status, _ basis: String? = nil) -> FeeCheck {
            FeeCheck(id: charge.id, name: FeeCheck.names[charge.id] ?? charge.id, expectedCents: expected, printedCents: printed, status: status, basis: basis)
        }
        guard let now = charge.amounts(on: receipt.date) else { return result(nil, .notChecked) }
        if let counts = ListedCharge.counts(of: now, in: printed) {
            guard now.count == 1 else { return result(printed, .matches) }
            return result(printed, .matches, "\(counts[0]) \(charge.unit)\(counts[0] == 1 ? "" : "s") at \(TaxComparison.money(now[0]))\(counts[0] == 1 ? "" : " each")")
        }
        if charge.unit == "day", now.count == 1, let i = charge.steps.lastIndex(where: { $0.from <= receipt.date }), i > 0,
           charge.steps[i].from.isWithin(days: 30, before: receipt.date), ListedCharge.counts(of: [charge.steps[i - 1].cents[0], now[0]], in: printed) != nil {
            return result(printed, .matches)
        }
        guard now.count == 1, now[0] > 0 else { return result(nil, .notChecked) }
        let nearest = max(1, (printed + now[0] / 2) / now[0]) * now[0]
        return result(nearest, abs(printed - nearest) <= 1 ? .matches : printed > nearest ? .higher : .lower)
    }

    /// What each charge on the receipt would have been on an earlier date, for the same days, tires or cans.
    func listedChanges(_ receipt: Receipt, since earlier: TaxDate) -> [TaxComparison.Change] {
        (rules.listedCharges ?? []).flatMap { charge -> [TaxComparison.Change] in
            guard let printed = receipt.printedFeeCents[charge.id], let now = charge.amounts(on: receipt.date), var before = charge.amounts(on: earlier),
                  let counts = ListedCharge.counts(of: now, in: printed) else { return [] }
            var cents = 0, first: TaxDate?
            for step in charge.steps where step.from > earlier && step.from <= receipt.date {
                cents += zip(counts, zip(before, step.cents)).reduce(0) { $0 + $1.0 * ($1.1.1 - $1.1.0) }
                before = step.cents
                first = first ?? step.from
            }
            guard cents != 0, let first else { return [] }
            return [.init(id: charge.id, name: FeeCheck.names[charge.id] ?? charge.id, effectiveOn: first, cents: cents, reason: rules.law(behind: charge.id)?.reason)]
        }
    }

    /// The part of a printed charge its law is behind, leaving out what an older law already charged.
    public func centsFromLaw(_ cents: Int, for id: String, on date: TaxDate) -> Int {
        guard let charge = rules.listedCharge(id), let old = charge.earlierLawCents, let now = charge.amounts(on: date)?.first, now > 0 else { return cents }
        guard rules.law(behind: id, on: date) != nil else { return 0 }
        return cents - cents * old / now
    }

    /// Charges on the receipt whose earlier amount isn't confirmed, so they can't be compared with that date.
    public func unconfirmedCharges(on receipt: Receipt, since earlier: TaxDate) -> [String] {
        (rules.listedCharges ?? []).filter { receipt.printedFeeCents[$0.id] ?? 0 > 0 && $0.amounts(on: earlier) == nil }.compactMap { FeeCheck.names[$0.id] }
    }

    /// Splits one line that covers two charges, such as "911/988 charge". Nil when it doesn't fit both.
    public func split(_ cents: Int, between ids: [String], on date: TaxDate) -> [String: Int]? {
        let rates = ids.compactMap { rules.listedCharge($0)?.amounts(on: date) }.filter { $0.count == 1 }.map { $0[0] }, sum = rates.reduce(0, +)
        guard rates.count == ids.count, rates.allSatisfy({ $0 > 0 }), cents > 0, cents.isMultiple(of: sum) else { return nil }
        return Dictionary(uniqueKeysWithValues: zip(ids, rates.map { $0 * (cents / sum) }))
    }

    /// The charges someone can add by hand, each with the amount for one on that date.
    public func addableCharges(on date: TaxDate?) -> [(id: String, name: String, cents: Int)] {
        (rules.listedCharges ?? []).compactMap { c in
            // The middle size of paint is the gallon can.
            let amounts = date.map { c.amounts(on: $0) ?? [] } ?? c.steps.last!.cents
            guard let name = FeeCheck.names[c.id] else { return nil }
            return (c.id, name, amounts.isEmpty ? 0 : amounts[amounts.count / 2])
        }
    }
}
