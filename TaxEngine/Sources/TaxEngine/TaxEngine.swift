public struct ReceiptLine: Sendable {
    public let category: ItemCategory
    /// Pre-tax amount. Discounts are negative.
    public let cents: Int
    /// Only for fuel, which is taxed by the gallon.
    public let gallonThousandths: Int?
    public init(category: ItemCategory, cents: Int, gallonThousandths: Int? = nil) {
        self.category = category
        self.cents = cents
        self.gallonThousandths = gallonThousandths
    }
}

public struct Receipt: Sendable {
    public let date: TaxDate
    public let placeID: String
    public let lines: [ReceiptLine]
    /// Sales tax printed on the receipt, without the delivery fee.
    public let printedTaxCents: Int
    public let isDelivery: Bool
    /// Fees printed on their own lines, keyed by fee ID.
    public let printedFeeCents: [String: Int]
    public init(date: TaxDate, placeID: String, lines: [ReceiptLine], printedTaxCents: Int,
                isDelivery: Bool = false, printedFeeCents: [String: Int] = [:]) {
        self.isDelivery = isDelivery
        self.printedFeeCents = printedFeeCents
        self.date = date
        self.placeID = placeID
        self.lines = lines
        self.printedTaxCents = printedTaxCents
    }
}

extension Receipt {
    public var isRide: Bool { lines.contains { $0.category == .ride } }
}

public struct TaxShare: Codable, Sendable, Equatable {
    public let jurisdictionID: String
    public let name: String
    public let kind: Jurisdiction.Kind
    /// Calculated by the engine, never read from the receipt.
    public let cents: Int

    public init(jurisdictionID: String, name: String, kind: Jurisdiction.Kind, cents: Int) {
        (self.jurisdictionID, self.name, self.kind, self.cents) = (jurisdictionID, name, kind, cents)
    }
}

public enum Verdict: String, Sendable {
    case matches, higher, lower
    /// The printed tax fits, but only because some rule is unverified.
    case uncertain
    /// The date is past the point where the rates have been checked.
    case notChecked
}

/// A fee charged alongside the tax. Fees are never counted as tax.
public struct FeeCheck: Sendable, Equatable {
    public enum Status: String, Sendable {
        case matches, higher, lower
        /// Expected but not on the receipt. A store may pay the delivery fee itself.
        case notShown
        /// No fee amount is known for this date or place.
        case notChecked
    }
    public static let deliveryID = "co-retail-delivery"
    public static let rideID = "co-prearranged-ride"
    /// Senate Bill 24-075 makes ride companies pay this. The state calls it "DSO Funding", neither a fee nor a tax.
    public static let driverSupportID = "co-driver-support"
    public static let exciseID = "co-firearms-excise"
    public static let bagID = "store-bag"
    public static let vehicleRentalID = "co-vehicle-rental", congestionID = "co-congestion-impact", wasteTireID = "co-waste-tire", paintID = "co-paint-stewardship"
    public static let prepaid911ID = "co-prepaid-911", prepaid988ID = "co-prepaid-988", prepaidTDAID = "co-prepaid-tda"
    /// On monthly phone bills. The last is set by each local 911 authority.
    public static let line911ID = "co-911-surcharge", line988ID = "co-988-surcharge", lineTDAID = "co-tda-surcharge", local911ID = "local-911"
    public static let energyAssistanceID = "co-energy-assistance"
    public static let ownershipTaxID = "co-ownership-tax", roadSafetyID = "co-road-safety", bridgeSafetyID = "co-bridge-safety", electricID = "co-ev-fee",
                      electricRoadID = "co-ev-road-usage", wildPassID = "co-wild-pass", otherRegistrationID = "co-registration-other"
    /// State law calls these taxes, charges, surcharges or an assessment, not fees.
    public static let otherChargeIDs = [paintID, prepaid911ID, prepaid988ID, prepaidTDAID, line911ID, line988ID, lineTDAID, local911ID, energyAssistanceID, ownershipTaxID, roadSafetyID, bridgeSafetyID]
    /// On a vehicle registration, which has no items or sales tax of its own.
    public static let registrationIDs: Set = [ownershipTaxID, roadSafetyID, bridgeSafetyID, electricID, electricRoadID, wildPassID, otherRegistrationID]
    public static func isRegistration(_ cents: [String: Int]) -> Bool { cents.contains { $0.value > 0 && registrationIDs.contains($0.key) } }
    /// Part of the price, so it never has an amount on a receipt.
    public static let nicotineID = "co-nicotine"
    public static let names = [exciseID: "Firearms and Ammunition Excise Tax", bagID: "Store bag fee", deliveryID: "Retail Delivery Fee", rideID: "Prearranged Ride Fee",
                               driverSupportID: "Driver Support Organization (DSO) Funding", vehicleRentalID: "Daily Vehicle Rental Fee", congestionID: "Congestion Impact Fee",
                               wasteTireID: "Waste Tire Fee", paintID: "Paint Stewardship Assessment", prepaid911ID: "Prepaid Wireless 911 Charge",
                               prepaid988ID: "Prepaid Wireless 988 Charge", prepaidTDAID: "Prepaid Wireless Telephone Disability Access (TDA) Charge",
                               line911ID: "Statewide 911 Surcharge", line988ID: "988 Surcharge", lineTDAID: "Telephone Disability Access Surcharge", local911ID: "Emergency Telephone Charge (local 911)",
                               energyAssistanceID: "Energy Assistance System Benefit Charge", ownershipTaxID: "Specific Ownership Tax", roadSafetyID: "Road Safety Surcharge",
                               bridgeSafetyID: "Bridge Safety Surcharge", electricID: "Plug-In Electric Motor Vehicle Fee", electricRoadID: "Electric Motor Vehicle Road Usage Equalization Fee",
                               wildPassID: "Keep Colorado Wild Pass Fee", otherRegistrationID: "Other Vehicle Registration Fees"]
    public let id: String, name: String
    public let expectedCents: Int?, printedCents: Int?
    public let status: Status
    /// How a matching amount adds up, such as "3 days at $2.44 each".
    public var basis: String? = nil
}

public struct TaxBreakdown: Sendable {
    public let printedTaxCents: Int
    /// `low` treats unverified items as untaxed; `high` taxes them at the general rate.
    public let expectedLowCents: Int, expectedHighCents: Int
    /// The largest gap that rounding alone could explain.
    public let toleranceCents: Int
    public let verdict: Verdict
    public let shares: [TaxShare]
    /// The part of the expected tax that is on groceries, and who charged it.
    public let groceryShares: [TaxShare]
    /// Printed tax the shares do not explain. Negative when less was charged.
    public let unattributedCents: Int
    /// Set when the extra tax matches a rate that starts after the receipt date.
    public let chargedEarly: EarlyCharge?
    /// Set when the missing tax matches a rate that ended before the receipt date.
    public let outdatedRate: OutdatedRate?
    public let fees: [FeeCheck]
    public let unverifiedItems: [UnverifiedItem]
    /// Rates used that did not come from an official, current source.
    public let weakRates: [WeakRate]

    public struct EarlyCharge: Sendable, Equatable {
        public let jurisdictionID: String
        public let startsOn: TaxDate
    }
    public struct OutdatedRate: Sendable, Equatable {
        public let jurisdictionID: String
        public let endedOn: TaxDate
    }
    public struct UnverifiedItem: Sendable, Equatable {
        public let jurisdictionID: String
        public let category: ItemCategory
    }
    public struct WeakRate: Sendable, Equatable {
        public let jurisdictionID: String
        public let confidence: Confidence
    }
}

public struct TaxEngine: Sendable {
    public let rules: TaxRules
    private let jurisdictions: [String: Jurisdiction], places: [String: Place]
    private static let scale = 100_000

    public init(rules: TaxRules) {
        self.rules = rules
        jurisdictions = Dictionary(uniqueKeysWithValues: rules.jurisdictions.map { ($0.id, $0) })
        places = Dictionary(uniqueKeysWithValues: rules.places.map { ($0.id, $0) })
    }

    /// Looking one up in the list is slow, and there are hundreds.
    func place(_ id: String) -> Place? { places[id] }
    func jurisdiction(_ id: String) -> Jurisdiction? { jurisdictions[id] }

    public func deliveryFee(on date: TaxDate) -> DeliveryFee? {
        rules.deliveryFees.first { Self.covers($0.from, $0.to, date) }
    }

    public func breakdown(of receipt: Receipt) throws -> TaxBreakdown {
        let prepared = try prepare(receipt)
        let (members, totals, localFees, feeCents) =
            (prepared.members, prepared.totals, prepared.localFees, prepared.feeCents)
        var unverified = prepared.unverified

        let taxes = members.map { ($0, tax(by: $0, on: receipt.date, totals: totals)) }
        let known = taxes.reduce(0) { $0 + $1.1.known }
        let possible = known + taxes.reduce(0) { $0 + $1.1.unverified }
        let low = Self.roundedCents(known), high = Self.roundedCents(possible)

        // A store may round per line or per jurisdiction, up to half a cent each time.
        let active = taxes.filter { $0.1.period != nil }.count
        let tolerance = (max(receipt.lines.count, active) + 1) / 2
        let printed = receipt.printedTaxCents
        unverified += taxes.flatMap(\.1.unverifiedItems)

        let verdict: Verdict
        if receipt.date > rules.verifiedThrough { verdict = .notChecked }
        else if printed > high + tolerance { verdict = .higher }
        else if printed < low - tolerance { verdict = .lower }
        else if !unverified.isEmpty { verdict = .uncertain }
        else { verdict = .matches }

        // Absorb rounding only when the rules fully explain the tax; never force a fit.
        let explained = unverified.isEmpty && abs(printed - low) <= tolerance && low > 0
        let toShare = explained ? printed : low
        let amounts = Self.split(toShare, by: taxes.map(\.1.known))
        let shares = zip(members, amounts).compactMap { j, cents in
            cents > 0 ? TaxShare(jurisdictionID: j.id, name: j.name, kind: j.kind, cents: cents) : nil
        }

        let groceries = totals[.groceries].map { [ItemCategory.groceries: $0] } ?? [:]
        let onGroceries = members.map { tax(by: $0, on: receipt.date, totals: groceries).known }
        let groceryShares = zip(members, Self.split(Self.roundedCents(onGroceries.reduce(0, +)), by: onGroceries)).compactMap { j, cents in
            cents > 0 ? TaxShare(jurisdictionID: j.id, name: j.name, kind: j.kind, cents: cents) : nil
        }

        var early: TaxBreakdown.EarlyCharge?
        if verdict == .higher {
            early = earlyCharge(gap: printed - high, tolerance: tolerance, taxes: taxes,
                                date: receipt.date, totals: totals)
        }
        var outdated: TaxBreakdown.OutdatedRate?
        if verdict == .lower {
            outdated = outdatedRate(gap: low - printed, tolerance: tolerance, taxes: taxes,
                                    date: receipt.date, totals: totals)
        }
        return TaxBreakdown(
            printedTaxCents: printed, expectedLowCents: low, expectedHighCents: high,
            toleranceCents: tolerance, verdict: verdict, shares: shares, groceryShares: groceryShares,
            unattributedCents: printed - toShare, chargedEarly: early,
            outdatedRate: outdated,
            fees: checkFees(on: receipt, localFees: localFees, expected: feeCents),
            unverifiedItems: unverified,
            weakRates: taxes.compactMap { j, tax in
                guard let c = tax.period?.confidence, c != .official else { return nil }
                return .init(jurisdictionID: j.id, confidence: c)
            })
    }

    // MARK: - Calculation

    /// The jurisdictions for a receipt and its taxable totals, with local fees added.
    struct Prepared {
        let place: Place
        let members: [Jurisdiction]
        let totals: [ItemCategory: Int]
        let localFees: [LocalFee]
        let feeCents: [String: Int]
        let unverified: [TaxBreakdown.UnverifiedItem]
        /// An excise tax that sales tax was charged on top of, and its amount.
        let taxedExcise: (tax: ExciseTax, cents: Int)?
    }

    public func exciseTax(on date: TaxDate) -> ExciseTax? {
        (rules.exciseTaxes ?? []).first { Self.covers($0.from, $0.to, date) }
    }

    /// Taxes already inside the prices on this receipt, with the price of the items they apply to.
    public func hiddenTaxes(in receipt: Receipt) -> [(tax: HiddenTax, priceCents: Int)] {
        let here = places[receipt.placeID]?.jurisdictions ?? []
        return (rules.hiddenTaxes ?? []).filter { $0.jurisdiction.map(here.contains) ?? true }.compactMap { tax in
            let price = receipt.lines.reduce(0) { $0 + (tax.appliesTo.contains($1.category) ? $1.cents : 0) }
            return price > 0 && tax.rate(on: receipt.date) != nil ? (tax, price) : nil
        }
    }

    /// A government's own tax on one kind of item, printed as part of the sales tax.
    public struct NamedTax: Sendable {
        public let jurisdictionID: String, name: String
        public let ratePer100k: Int
        /// What it is charged on, and what it comes to.
        public let priceCents: Int, cents: Int
        /// The laws behind it so far, oldest first.
        public let laws: [ChargeLaw]
    }

    /// Taxes with their own name on this receipt, calculated from the rates on its date.
    public func namedTaxes(in receipt: Receipt) -> [NamedTax] {
        guard let place = places[receipt.placeID] else { return [] }
        return place.jurisdictions.compactMap { jurisdictions[$0] }.flatMap { j in
            ItemCategory.allCases.compactMap { category -> NamedTax? in
                let price = receipt.lines.reduce(0) { $0 + ($1.category == category ? $1.cents : 0) }
                guard price > 0, let periods = j.categories[category.rawValue], let now = periods.first(where: { Self.covers($0.from, $0.to, receipt.date) }),
                      let name = now.name, let rate = now.ownRatePer100k else { return nil }
                let laws = periods.filter { $0.name == name && $0.from <= receipt.date }.compactMap { p in p.reason.map { ChargeLaw(from: p.from, reason: $0, note: nil, explainedBy: nil) } }
                return NamedTax(jurisdictionID: j.id, name: name, ratePer100k: rate, priceCents: price, cents: Self.roundedCents(price * rate), laws: laws)
            }
        }
    }

    func prepare(_ receipt: Receipt) throws -> Prepared {
        guard let place = places[receipt.placeID] else {
            throw TaxError.unknownPlace(receipt.placeID)
        }
        guard receipt.date >= place.coverageFrom ?? rules.coverageFrom else { throw TaxError.dateNotCovered(receipt.date) }

        var totals = Dictionary(grouping: receipt.lines, by: \.category)
            .mapValues { $0.reduce(0) { $0 + $1.cents } }
        for category in ItemCategory.allCases where (totals[category] ?? 0) < 0 {
            throw TaxError.negativeCategoryTotal(category)
        }

        // Local fees are part of the taxed amount, so add them before working out the tax.
        let localFees = (place.localFees ?? []).filter { Self.covers($0.from, $0.to, receipt.date) }
        let items = totals
        var feeCents: [String: Int] = [:]
        var unverified: [TaxBreakdown.UnverifiedItem] = []
        for fee in localFees {
            for category in ItemCategory.allCases {
                guard let cents = items[category], cents > 0, !category.isFuel else { continue }
                if fee.appliesTo.contains(category.isGeneralGoods ? .general : category) {
                    let amount = Self.roundedCents(cents * fee.ratePer100k)
                    feeCents[fee.id, default: 0] += amount
                    totals[category, default: 0] += amount
                } else {
                    unverified.append(.init(jurisdictionID: fee.id, category: category))
                }
            }
        }

        let members = place.jurisdictions.compactMap { id -> Jurisdiction? in
            var j = jurisdictions[id]
            if let rates = place.rateOverrides?[id] { j?.rates = rates }
            return j
        }
        // The Department of Revenue says the paint assessment is part of the taxed price (GIL-16-021).
        if let cents = receipt.printedFeeCents[FeeCheck.paintID], cents > 0, totals[.general] ?? 0 > 0 { totals[.general, default: 0] += cents }
        // The state doesn't say whether sales tax applies on top of its excise tax, so go by which the receipt fits.
        var taxedExcise: (tax: ExciseTax, cents: Int)?
        if let excise = exciseTax(on: receipt.date), let cents = receipt.printedFeeCents[excise.id], cents > 0, totals[.ammunition] ?? 0 > 0 {
            func total(_ totals: [ItemCategory: Int]) -> Int {
                Self.roundedCents(members.reduce(0) { $0 + tax(by: $1, on: receipt.date, totals: totals).known })
            }
            let raised = totals.merging([.ammunition: cents], uniquingKeysWith: +)
            if abs(receipt.printedTaxCents - total(raised)) < abs(receipt.printedTaxCents - total(totals)) {
                totals = raised
                taxedExcise = (excise, cents)
            }
        }
        return Prepared(place: place, members: members, totals: totals, localFees: localFees,
                        feeCents: feeCents, unverified: unverified, taxedExcise: taxedExcise)
    }

    /// Tax amounts are in cents × 100,000 until the final rounding.
    struct JurisdictionTax {
        var period: RatePeriod?
        var known = 0
        /// The part of `known` from taxes on one category alone.
        var added = 0
        var unverified = 0
        var unverifiedItems: [TaxBreakdown.UnverifiedItem] = []
    }

    func tax(by j: Jurisdiction, on date: TaxDate, totals: [ItemCategory: Int]) -> JurisdictionTax {
        var result = JurisdictionTax()
        guard let period = j.rates.first(where: { Self.covers($0.from, $0.to, date) }) else { return result }
        result.period = period
        for category in ItemCategory.allCases {
            guard let cents = totals[category], cents > 0, !category.isFuel else { continue }
            let rules = j.categories[category.rawValue]
            let general = cents * period.ratePer100k
            if rules == nil, let letter = category.exemptionLetter, let letters = j.exemptions(on: date) {
                if !letters.contains(letter) { result.known += general }
                continue
            }
            if category.isGeneralGoods, rules == nil {
                result.known += general
                continue
            }
            let rule = rules?.first { Self.covers($0.from, $0.to, date) }
            switch rule?.treatment {
            case .exempt: break
            case .general:
                let added = cents * (rule?.addedRatePer100k ?? 0)
                result.known += general + added
                result.added += added
            case .rate: result.known += cents * (rule?.ratePer100k ?? 0)
            case nil:
                result.unverified += general
                result.unverifiedItems.append(.init(jurisdictionID: j.id, category: category))
            }
        }
        return result
    }

    private func earlyCharge(gap: Int, tolerance: Int, taxes: [(Jurisdiction, JurisdictionTax)],
                             date: TaxDate, totals: [ItemCategory: Int]) -> TaxBreakdown.EarlyCharge? {
        let matches = taxes.compactMap { j, now -> (Int, TaxBreakdown.EarlyCharge)? in
            guard let next = j.rates.first(where: { $0.from > date }) else { return nil }
            let extra = Self.roundedCents(max(0, tax(by: j, on: next.from, totals: totals).known - now.known))
            let miss = abs(gap - extra)
            guard extra > 0, miss <= tolerance else { return nil }
            return (miss, .init(jurisdictionID: j.id, startsOn: next.from))
        }
        return matches.min { $0.0 < $1.0 }?.1
    }

    private func outdatedRate(gap: Int, tolerance: Int, taxes: [(Jurisdiction, JurisdictionTax)],
                              date: TaxDate, totals: [ItemCategory: Int]) -> TaxBreakdown.OutdatedRate? {
        let matches = taxes.compactMap { j, now -> (Int, TaxBreakdown.OutdatedRate)? in
            guard let endedOn = j.rates.last(where: { $0.to.map { $0 < date } ?? false })?.to else { return nil }
            let missing = Self.roundedCents(max(0, now.known - tax(by: j, on: endedOn, totals: totals).known))
            let miss = abs(gap - missing)
            guard missing > 0, miss <= tolerance else { return nil }
            return (miss, .init(jurisdictionID: j.id, endedOn: endedOn))
        }
        return matches.min { $0.0 < $1.0 }?.1
    }

    private func checkFees(on receipt: Receipt, localFees: [LocalFee], expected: [String: Int]) -> [FeeCheck] {
        func check(_ id: String, _ name: String, _ expected: Int?) -> FeeCheck {
            let printed = receipt.printedFeeCents[id]
            let status: FeeCheck.Status
            if let expected {
                if let printed {
                    status = abs(printed - expected) <= 1 ? .matches : printed > expected ? .higher : .lower
                } else { status = expected == 0 ? .matches : .notShown }
            } else { status = .notChecked }
            return FeeCheck(id: id, name: name, expectedCents: expected, printedCents: printed, status: status)
        }
        var result = localFees.map { check($0.id, $0.name, expected[$0.id] ?? 0) }
        if receipt.isDelivery || receipt.printedFeeCents[FeeCheck.deliveryID] != nil {
            result.append(check(FeeCheck.deliveryID, "Retail Delivery Fee", deliveryFee(on: receipt.date)?.totalCents))
        }
        if receipt.isRide || receipt.printedFeeCents[FeeCheck.rideID] != nil {
            let fee = (rules.rideFees ?? []).first { Self.covers($0.from, $0.to, receipt.date) }
            result.append(check(FeeCheck.rideID, "Prearranged Ride Fee", fee.map { amount(of: $0, on: receipt) }))
        }
        if let excise = exciseTax(on: receipt.date) {
            let amount = receipt.lines.reduce(0) { $0 + (excise.appliesTo.contains($1.category) ? $1.cents : 0) }
            if amount > 0 || receipt.printedFeeCents[excise.id] != nil { result.append(check(excise.id, excise.name, excise.cents(on: amount))) }
        }
        // The number of bags isn't known, so check for a multiple of the statewide amount.
        if let printed = receipt.printedFeeCents[FeeCheck.bagID], let bag = rules.stateCharges?.first(where: { $0.id == "bag" }),
           case let each = rules.cents(for: bag, on: receipt.date), each > 0, printed > 0, printed.isMultiple(of: each) {
            result.append(check(FeeCheck.bagID, FeeCheck.names[FeeCheck.bagID]!, printed))
        }
        result += (rules.listedCharges ?? []).compactMap { self.check($0, on: receipt) }
        let seen = Set(result.map(\.id))
        for id in receipt.printedFeeCents.keys.sorted() where !seen.contains(id) { result.append(check(id, FeeCheck.names[id] ?? id, nil)) }
        return result
    }

    /// The standard ride fee, or the lower one when that is what the receipt shows.
    func amount(of fee: DeliveryFee, on receipt: Receipt) -> Int {
        let current = (rules.rideFees ?? []).first { Self.covers($0.from, $0.to, receipt.date) }
        if receipt.isRide, let printed = receipt.printedFeeCents[FeeCheck.rideID], let reduced = current?.reducedCents,
           abs(printed - reduced) <= 1 { return fee.reducedCents ?? fee.totalCents }
        return fee.totalCents
    }

    static func covers(_ from: TaxDate, _ to: TaxDate?, _ date: TaxDate) -> Bool {
        date >= from && (to.map { date <= $0 } ?? true)
    }

    static func roundedCents(_ scaled: Int) -> Int { (scaled + scale / 2) / scale }

    /// Splits whole cents in proportion to `weights`, giving spare cents to the largest remainders.
    static func split(_ cents: Int, by weights: [Int]) -> [Int] {
        let total = weights.reduce(0, +)
        guard total > 0, cents > 0 else { return weights.map { _ in 0 } }
        var result = weights.map { cents * $0 / total }
        let spare = cents - result.reduce(0, +)
        let order = weights.indices.sorted {
            let (a, b) = (cents * weights[$0] % total, cents * weights[$1] % total)
            return a == b ? $0 < $1 : a > b
        }
        for i in order.prefix(spare) { result[i] += 1 }
        return result
    }
}
