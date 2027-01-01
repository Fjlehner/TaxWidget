/// A tax or charge that changes on a known date.
public struct UpcomingChange: Sendable, Equatable {
    public enum Amount: Sendable, Equatable {
        /// The difference on a $100 purchase. `isPartial` when some local rules for these items aren't confirmed.
        case salesTax(cents: Int, on: ItemCategory, isPartial: Bool)
        /// Cents for each gallon or pack.
        case each(was: Int, now: Int, unit: String)
        /// A share of the manufacturer's list price, per 100,000.
        case share(was: Int, now: Int)
        /// It is reset on this date, but the new amount isn't published yet.
        case notAnnounced(currentCents: Int, unit: String)
    }
    /// The jurisdiction or charge.
    public let id: String
    public let name: String
    public let from: TaxDate
    public let amount: Amount
    public let reason: Reason?
}

extension TaxEngine {
    /// Everything known to change for a shopper in a place, oldest first: local sales tax, then the state's own charges.
    public func changes(in placeID: String, after start: TaxDate, through end: TaxDate) throws -> [UpcomingChange] {
        guard start < end else { return [] }
        func compared(_ category: ItemCategory) throws -> TaxComparison {
            try compare(Receipt(date: end, placeID: placeID, lines: [.init(category: category, cents: 100_00)], printedTaxCents: 0), to: start)
        }
        let general = try compared(.general).changes.filter { $0.cents != 0 }
        var list = general.map { UpcomingChange(id: $0.id, name: $0.name, from: $0.effectiveOn, amount: .salesTax(cents: $0.cents, on: .general, isPartial: false), reason: $0.reason) }
        // A change to one kind of item. The general changes reach most items too, so they aren't repeated.
        for category in ItemCategory.allCases where category != .general {
            let result = try compared(category)
            let isPartial = !result.unverifiedItems.isEmpty
            for c in result.changes where c.cents != 0 && c.reason != nil && !list.contains(where: { $0.id == c.id && $0.from == c.effectiveOn && $0.reason == c.reason }) {
                // One law can start several taxes at once, such as the state's and a county's. They're shown as one change.
                if let i = list.firstIndex(where: { $0.from == c.effectiveOn && $0.reason == c.reason }), case .salesTax(let cents, category, _) = list[i].amount {
                    list[i] = .init(id: list[i].id, name: list[i].name, from: c.effectiveOn, amount: .salesTax(cents: cents + c.cents, on: category, isPartial: isPartial), reason: c.reason)
                    continue
                }
                list.append(.init(id: c.id, name: c.name, from: c.effectiveOn,
                                  amount: .salesTax(cents: c.cents, on: category, isPartial: isPartial), reason: c.reason))
            }
        }
        func isInWindow(_ date: TaxDate) -> Bool { date > start && date <= end }
        for charge in rules.stateCharges ?? [] {
            if let steps = charge.steps {
                for (old, new) in zip(steps, steps.dropFirst()) where isInWindow(new.from) {
                    list.append(.init(id: charge.chargeID, name: rules.officialName(of: charge), from: new.from, amount: .each(was: old.cents, now: new.cents, unit: charge.unit),
                                      reason: rules.law(behind: charge.chargeID)?.reason))
                }
            } else if let last = (charge.id == "ride" ? rules.rideFees : rules.deliveryFees)?.last, let next = last.to?.nextDay, isInWindow(next) {
                list.append(.init(id: charge.chargeID, name: rules.officialName(of: charge), from: next, amount: .notAnnounced(currentCents: last.totalCents, unit: charge.unit), reason: last.reason))
            }
        }
        for charge in rules.listedCharges ?? [] where !charge.steps.isEmpty && (charge.steps[0].cents.count == 1 || charge.labels != nil) {
            // Only one size is shown when there are several.
            let i = charge.usual ?? 0, unit = charge.labels.map { "\($0[i].replacing("lbs", with: "lb")) \(charge.unit)" } ?? charge.unit
            let name = FeeCheck.names[charge.id] ?? charge.id, reason = rules.law(behind: charge.id)?.reason
            for (old, new) in zip(charge.steps, charge.steps.dropFirst()) where isInWindow(new.from) {
                list.append(.init(id: charge.id, name: name, from: new.from, amount: .each(was: old.cents[i], now: new.cents[i], unit: unit), reason: new.reason ?? reason))
            }
            // The rental car amounts are published every April for July.
            if charge.unit == "day", let next = charge.announcedThrough?.nextDay, isInWindow(next) {
                list.append(.init(id: charge.id, name: name, from: next, amount: .notAnnounced(currentCents: charge.steps.last!.cents[0], unit: charge.unit), reason: reason))
            }
        }
        let members = place(placeID)?.jurisdictions ?? []
        for tax in rules.hiddenTaxes ?? [] where tax.jurisdiction.map(members.contains) ?? true {
            for (old, new) in zip(tax.rates, tax.rates.dropFirst()) where isInWindow(new.from) {
                let amount: UpcomingChange.Amount
                if let was = old.packCents, let now = new.packCents, was != now { amount = .each(was: was, now: now, unit: "pack") }
                else if let was = old.ratePer100k, let now = new.ratePer100k, was != now { amount = .share(was: was, now: now) }
                else { continue }
                list.append(.init(id: tax.id, name: tax.name, from: new.from, amount: amount, reason: tax.law(on: new.from).reason))
            }
        }
        return list.enumerated().sorted { ($0.element.from, $0.offset) < ($1.element.from, $1.offset) }.map(\.element)
    }

    /// The sales tax on the same purchases at two dates' rates. Receipts from places without rates for the earlier date are left out.
    public func reprice(_ receipts: [Receipt], from start: TaxDate, to end: TaxDate) -> (before: Int, after: Int, count: Int) {
        receipts.reduce(into: (0, 0, 0)) { sum, r in
            let moved = Receipt(date: end, placeID: r.placeID, lines: r.lines, printedTaxCents: 0)
            guard let c = try? compare(moved, to: start) else { return }
            sum = (sum.0 + c.earlierTaxCents, sum.1 + c.currentTaxCents, sum.2 + 1)
        }
    }
}

extension StateCharge {
    /// The ID used on receipts and for the law behind it.
    var chargeID: String { ["gas": "co-road-usage", "delivery": FeeCheck.deliveryID, "ride": FeeCheck.rideID, "bag": FeeCheck.bagID][id] ?? id }
}

extension TaxRules {
    /// What the state calls it.
    func officialName(of charge: StateCharge) -> String { charge.id == "gas" ? "Road Usage Fee" : FeeCheck.names[charge.chargeID] ?? charge.name }
}
