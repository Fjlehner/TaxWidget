/// How the tax on the same items, at the same prices, differs between two dates.
public struct TaxComparison: Sendable {
    public struct Change: Sendable, Equatable {
        /// A jurisdiction ID, or `FeeCheck.deliveryID`.
        public let id: String
        public let name: String
        public let effectiveOn: TaxDate
        /// Positive when the change costs the shopper more.
        public let cents: Int
        /// Nil when no source has been found for why this changed.
        public let reason: Reason?
    }

    public let earlierDate: TaxDate
    public let earlierTaxCents: Int, currentTaxCents: Int
    /// Oldest first. These always add up to `differenceCents`.
    public let changes: [Change]
    /// Charges listed apart from sales tax: delivery and ride fees, the ammunition tax, and the charges in a fuel price.
    public let deliveryFeeChanges: [Change]
    /// Left out of the amounts because their tax treatment is unverified.
    public let unverifiedItems: [TaxBreakdown.UnverifiedItem]
    /// False when the receipt's tax does not match the current rules, so the shopper
    /// may not have paid the difference.
    public let chargedAsExpected: Bool
    /// What each fuel charge on the receipt came to, by its id.
    public let fuelCents: [String: Int]

    public var differenceCents: Int { currentTaxCents - earlierTaxCents }
}

/// The changes behind a whole period of spending.
public struct ComparisonSummary: Sendable {
    public let changes: [TaxComparison.Change]
    public let deliveryFeeChanges: [TaxComparison.Change]
    /// Receipts whose earlier date is before the rules begin, by position.
    public let skipped: [Int]
    public var differenceCents: Int { changes.reduce(0) { $0 + $1.cents } }
}

extension TaxEngine {
    public func compare(_ receipt: Receipt, yearsAgo years: Int) throws -> TaxComparison {
        guard years > 0, let earlier = receipt.date.yearsEarlier(years) else { throw TaxError.comparisonNotEarlier }
        return try compare(receipt, to: earlier)
    }

    public func compare(_ receipt: Receipt, to earlier: TaxDate) throws -> TaxComparison {
        guard earlier < receipt.date else { throw TaxError.comparisonNotEarlier }
        let prepared = try prepare(receipt)
        guard earlier >= prepared.place.coverageFrom ?? rules.coverageFrom else {
            throw TaxError.dateNotCovered(earlier)
        }
        // Local fees stay as they are on the receipt date, so only tax changes are measured.
        let totals = prepared.totals
        var unverified = prepared.unverified
        var states: [(j: Jurisdiction, totals: [ItemCategory: Int])] = []
        for j in prepared.members {
            // Leave out anything unverified at any point, or learning a rule would look like a tax change.
            var usable = totals
            let dates = [earlier] + Self.changeDates(of: j).filter { $0 > earlier && $0 <= receipt.date }
            for date in dates {
                for item in tax(by: j, on: date, totals: totals).unverifiedItems {
                    usable[item.category] = nil
                    if !unverified.contains(item) { unverified.append(item) }
                }
            }
            states.append((j, usable))
        }

        // Sales tax charged on an excise tax only began when that tax did.
        let excise = prepared.taxedExcise
        func without(_ totals: [ItemCategory: Int]) -> [ItemCategory: Int] {
            guard let excise else { return totals }
            return totals.merging([.ammunition: -excise.cents], uniquingKeysWith: +)
        }
        var onExcise = 0

        struct Step { let date: TaxDate, order: Int, delta: Int, reason: Reason? }
        var steps: [Step] = [], running = 0
        for (order, state) in states.enumerated() {
            func known(_ date: TaxDate, withExcise: Bool) -> Int {
                tax(by: state.j, on: date, totals: withExcise ? state.totals : without(state.totals)).known
            }
            func added(_ date: TaxDate) -> Int { tax(by: state.j, on: date, totals: state.totals).added }
            var addedBefore = added(earlier)
            let starts = excise?.tax.from
            var before = known(earlier, withExcise: starts.map { earlier >= $0 } ?? true)
            running += before
            for date in Set(Self.changeDates(of: state.j) + (starts.map { [$0] } ?? [])).sorted() where date > earlier && date <= receipt.date {
                let after = known(date, withExcise: starts.map { date > $0 } ?? true)
                var delta = after - before
                let base = before - addedBefore, addedNow = added(date)
                before = after
                let period = state.j.rates.first { $0.from == date }
                // A tax on one kind of item can start on the day the general rate changes. Each has its own reason.
                if addedNow != addedBefore, period?.reason != nil || period?.parts != nil {
                    steps.append(Step(date: date, order: order, delta: addedNow - addedBefore,
                                      reason: Self.categoryReason(for: state.j, on: date, totals: state.totals)))
                    delta -= addedNow - addedBefore
                }
                addedBefore = addedNow
                if date == starts {
                    before = known(date, withExcise: true)
                    onExcise += before - after
                }
                // One tax can replace another at the same rate, which still needs both reasons.
                if delta == 0, let period, let parts = period.parts, period.ratePer100k > 0,
                   parts.reduce(0, { $0 + $1.ratePer100k }) == 0 {
                    var share = 0, given = 0
                    for part in parts {
                        share += part.ratePer100k
                        let upTo = base * share / period.ratePer100k
                        if upTo != given { steps.append(Step(date: date, order: order, delta: upTo - given, reason: part.reason)) }
                        given = upTo
                    }
                    continue
                }
                // An exemption can end the same day the rate changes. What the old rate adds is because of the exemption.
                if let period, period.from == date, period.reason != nil || period.parts != nil,
                   let oldRate = state.j.rates.first(where: { $0.to?.nextDay == date })?.ratePer100k {
                    for (category, cents) in state.totals.sorted(by: { $0.key.rawValue < $1.key.rawValue }) where cents > 0 {
                        guard let rules = state.j.categories[category.rawValue], let now = rules.first(where: { $0.from == date }), now.treatment == .general, let reason = now.reason,
                              rules.first(where: { $0.to?.nextDay == date })?.treatment == .exempt else { continue }
                        steps.append(Step(date: date, order: order, delta: cents * oldRate, reason: reason))
                        delta -= cents * oldRate
                    }
                }
                if delta == 0 { continue }
                if let parts = period?.parts {
                    let whole = parts.reduce(0) { $0 + $1.ratePer100k }
                    var share = 0, given = 0
                    for part in parts {
                        share += part.ratePer100k
                        let upTo = delta * share / whole
                        steps.append(Step(date: date, order: order, delta: upTo - given, reason: part.reason))
                        given = upTo
                    }
                } else {
                    steps.append(Step(date: date, order: order, delta: delta,
                                      reason: Self.reason(for: state.j, on: date, totals: state.totals)))
                }
            }
        }
        if let excise, onExcise > 0 {
            let reason = excise.tax.reason.map {
                Reason(title: "sales tax charged on top of the state's Firearms and Ammunition Excise Tax", authority: $0.authority,
                       purpose: $0.purpose, source: $0.source, decision: $0.decision)
            }
            steps.append(Step(date: excise.tax.from, order: states.count, delta: onExcise, reason: reason))
        }
        steps = steps.enumerated().sorted {
            ($0.element.date, $0.element.order, $0.offset) < ($1.element.date, $1.element.order, $1.offset)
        }.map(\.element)

        // Round the running total, not each step, so the changes add up exactly.
        let start = Self.roundedCents(running)
        let changes = steps.map { step -> TaxComparison.Change in
            let isExcise = step.order == states.count, old = Self.roundedCents(running)
            let id = isExcise ? excise!.tax.id : prepared.members[step.order].id, name = isExcise ? excise!.tax.name : prepared.members[step.order].name
            running += step.delta
            return .init(id: id, name: name, effectiveOn: step.date,
                         cents: Self.roundedCents(running) - old, reason: step.reason)
        }
        return TaxComparison(
            earlierDate: earlier, earlierTaxCents: start, currentTaxCents: Self.roundedCents(running),
            changes: changes, deliveryFeeChanges: deliveryChanges(receipt, since: earlier) + exciseChanges(receipt, since: earlier) + fuelChanges(receipt, since: earlier) + listedChanges(receipt, since: earlier),
            unverifiedItems: unverified,
            chargedAsExpected: try breakdown(of: receipt).verdict == .matches,
            fuelCents: Dictionary(uniqueKeysWithValues: fuelCharges(in: receipt).map { ($0.id, $0.cents) }))
    }

    /// Adds up the changes across many receipts, each compared with its own date years earlier.
    public func compare(_ receipts: [Receipt], yearsAgo years: Int) throws -> ComparisonSummary {
        func merge(_ change: TaxComparison.Change, into list: inout [TaxComparison.Change]) {
            if let i = list.firstIndex(where: { 
                $0.id == change.id && $0.effectiveOn == change.effectiveOn && $0.reason == change.reason
            }) {
                let c = list[i]
                list[i] = .init(id: c.id, name: c.name, effectiveOn: c.effectiveOn,
                                cents: c.cents + change.cents, reason: c.reason)
            } else { list.append(change) }
        }
        var changes: [TaxComparison.Change] = [], fees: [TaxComparison.Change] = [], skipped: [Int] = []
        for (i, receipt) in receipts.enumerated() {
            do {
                let result = try compare(receipt, yearsAgo: years)
                result.changes.forEach { merge($0, into: &changes) }
                result.deliveryFeeChanges.forEach { merge($0, into: &fees) }
            } catch TaxError.dateNotCovered { skipped.append(i) }
        }
        return ComparisonSummary(changes: changes, deliveryFeeChanges: fees, skipped: skipped)
    }

    private static func changeDates(of j: Jurisdiction) -> [TaxDate] {
        let periods = j.rates.map { ($0.from, $0.to) } + j.categories.values.joined().map { ($0.from, $0.to) }
        return Set(periods.flatMap { [$0.0] + ($0.1.map { [$0.nextDay] } ?? []) } + (j.exemptions ?? []).map(\.from)).sorted()
    }

    private static func reason(for j: Jurisdiction, on date: TaxDate, totals: [ItemCategory: Int]) -> Reason? {
        if let reason = j.rates.first(where: { $0.from == date })?.reason { return reason }
        if let reason = j.rates.first(where: { $0.to?.nextDay == date })?.endReason { return reason }
        return categoryReason(for: j, on: date, totals: totals)
    }

    private static func categoryReason(for j: Jurisdiction, on date: TaxDate, totals: [ItemCategory: Int]) -> Reason? {
        for category in ItemCategory.allCases where (totals[category] ?? 0) > 0 {
            if let reason = j.categories[category.rawValue]?.first(where: { $0.from == date })?.reason { return reason }
        }
        return nil
    }

    /// Counts the amount on the receipt, since a store may pay the tax itself.
    private func exciseChanges(_ receipt: Receipt, since earlier: TaxDate) -> [TaxComparison.Change] {
        guard let tax = exciseTax(on: receipt.date), tax.from > earlier, let cents = receipt.printedFeeCents[tax.id], cents > 0 else { return [] }
        return [.init(id: tax.id, name: tax.name, effectiveOn: tax.from, cents: cents, reason: tax.reason)]
    }

    /// Yearly adjustments share a reason, so they are reported as one net change.
    private func deliveryChanges(_ receipt: Receipt, since earlier: TaxDate) -> [TaxComparison.Change] {
        let ride = receipt.isRide
        guard ride || receipt.isDelivery else { return [] }
        let id = ride ? FeeCheck.rideID : FeeCheck.deliveryID, periods = ride ? rules.rideFees ?? [] : rules.deliveryFees
        func fee(on date: TaxDate) -> DeliveryFee? { periods.first { Self.covers($0.from, $0.to, date) } }
        guard var before = fee(on: earlier).map({ amount(of: $0, on: receipt) }), fee(on: receipt.date) != nil else { return [] }
        var result: [TaxComparison.Change] = []
        for fee in periods where fee.from > earlier && fee.from <= receipt.date {
            let now = amount(of: fee, on: receipt), cents = now - before
            before = now
            if let last = result.last, last.reason == fee.reason {
                result[result.count - 1] = .init(id: last.id, name: last.name, effectiveOn: last.effectiveOn,
                                                 cents: last.cents + cents, reason: last.reason)
            } else {
                result.append(.init(id: id, name: FeeCheck.names[id] ?? id, effectiveOn: fee.from,
                                    cents: cents, reason: fee.reason))
            }
        }
        return result.filter { $0.cents != 0 }
    }
}

// MARK: - Wording

extension TaxComparison {
    /// The overall difference when there are several changes, then one plain sentence for each.
    public func sentences(comparedWith when: String) -> [String] {
        func tax(_ cents: Int) -> String {
            let amount = Self.money(abs(cents)), word = cents > 0 ? "more" : "less"
            return chargedAsExpected ? "ou paid \(amount) \(word) tax than \(when)"
                                     : "he tax due was \(amount) \(word) than \(when)"
        }
        let first = chargedAsExpected ? ("Y", "y") : ("T", "t")
        let shown = changes.filter { $0.cents != 0 }
        var result: [String] = []
        if shown.count > 1 {
            result.append(differenceCents == 0 ? "In all, the tax is the same as \(when)."
                                               : "In all, \(first.1)\(tax(differenceCents)).")
        }
        result += shown.map { first.0 + tax($0.cents) + Self.explanation($0) }
        result += deliveryFeeChanges.map {
            "The \([FeeCheck.rideID: "state ride fee", FeeCheck.exciseID: "Firearms and Ammunition Excise Tax"][$0.id] ?? ($0.id == FeeCheck.deliveryID ? "delivery fee" : $0.name)) was \(Self.money(abs($0.cents))) \($0.cents > 0 ? "more" : "less") than \(when)"
                + Self.explanation($0)
        }
        return result
    }

    /// The overall difference in one sentence.
    public func headline(comparedWith when: String) -> String {
        if differenceCents == 0 { return "The tax is the same as \(when)." }
        let amount = Self.money(abs(differenceCents)), word = differenceCents > 0 ? "more" : "less"
        return chargedAsExpected ? "You paid \(amount) \(word) tax than \(when)." : "The tax due was \(amount) \(word) than \(when)."
    }

    private static func explanation(_ change: Change) -> String {
        guard let reason = change.reason else { return " because of a change by \(change.name) (reason not confirmed)." }
        return " because of \(reason.title), brought about by \(reason.authority)."
    }

    static func money(_ cents: Int) -> String {
        if cents < 100 { return "\(cents)¢" }
        let rest = cents % 100
        return "$\(cents / 100).\(rest < 10 ? "0" : "")\(rest)"
    }
}
