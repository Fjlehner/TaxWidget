/// A charge on each gallon of gas or diesel. It is already in the pump price, so receipts don't list it.
/// The law behind it is in `TaxRules.chargeLaws`, under the same id.
public struct FuelTax: Codable, Sendable, Identifiable {
    /// What the government calls it.
    public enum Kind: String, Codable, Sendable { case tax, surcharge, fee }
    public struct Step: Codable, Sendable {
        public let from: TaxDate
        /// Millionths of a dollar for each gallon, so 0.6125¢ is 6125.
        public let perGallon: Int
    }
    public let id: String, name: String
    public let kind: Kind
    public let source: String
    /// Oldest first. Each lasts until the next. Nil when that fuel isn't charged.
    public let gasoline: [Step]?, diesel: [Step]?

    /// Shares of a total that are taxes or surcharges by name. Used where only the ids are known.
    public static let shareIDs: Set = ["co-fuel-tax", "us-fuel-tax", "co-environmental-response"]

    func steps(for fuel: ItemCategory) -> [Step] { (fuel == .gasoline ? gasoline : fuel == .diesel ? diesel : nil) ?? [] }
}

/// What one fuel charge came to on a receipt.
public struct FuelCharge: Sendable, Equatable {
    public let id: String, name: String
    public let kind: FuelTax.Kind
    public let cents: Int
    /// The rate for each fuel bought, in millionths of a dollar.
    public let perGallon: [Int]

    /// "22¢" or "0.6125¢".
    public static func rate(_ millionths: Int) -> String { decimal(millionths, places: 4) + "¢" }
    /// "12.5"
    public static func gallons(_ thousandths: Int) -> String { decimal(thousandths, places: 3) }

    private static func decimal(_ value: Int, places: Int) -> String {
        let scale = (0..<places).reduce(1) { n, _ in n * 10 }, rest = String(value % scale)
        var part = String(repeating: "0", count: places - rest.count) + rest
        while part.hasSuffix("0") { part.removeLast() }
        return String(value / scale) + (part.isEmpty ? "" : "." + part)
    }
}

extension ItemCategory {
    /// Taxed by the gallon. Fuel that has had the state's excise tax is exempt from sales tax.
    public var isFuel: Bool { self == .gasoline || self == .diesel }
}

extension Receipt {
    public var hasFuel: Bool { lines.contains { $0.category.isFuel } }
    public var isOnlyFuel: Bool { !lines.isEmpty && lines.allSatisfy(\.category.isFuel) }
}

extension TaxEngine {
    /// The charges inside the price of the fuel on a receipt, worked out from the gallons. Largest first.
    public func fuelCharges(in receipt: Receipt) -> [FuelCharge] { fuelCharges(in: receipt, at: receipt.date) }

    func fuelCharges(in receipt: Receipt, at date: TaxDate) -> [FuelCharge] {
        (rules.fuelTaxes ?? []).compactMap { tax -> FuelCharge? in
            var total = 0, rates: [Int] = []
            for line in receipt.lines where line.category.isFuel {
                guard let rate = tax.steps(for: line.category).last(where: { $0.from <= date })?.perGallon else { continue }
                total += rate * max(0, line.gallonThousandths ?? 0)
                if !rates.contains(rate) { rates.append(rate) }
            }
            return total > 0 ? FuelCharge(id: tax.id, name: tax.name, kind: tax.kind, cents: (total + 5_000_000) / 10_000_000, perGallon: rates) : nil
        }.sorted { ($1.cents, $0.id) < ($0.cents, $1.id) }
    }

    /// How each fuel charge differs from an earlier date, for the same gallons.
    func fuelChanges(_ receipt: Receipt, since earlier: TaxDate) -> [TaxComparison.Change] {
        guard receipt.hasFuel else { return [] }
        let before = Dictionary(uniqueKeysWithValues: fuelCharges(in: receipt, at: earlier).map { ($0.id, $0.cents) })
        return fuelCharges(in: receipt).compactMap { now in
            guard let tax = rules.fuelTaxes?.first(where: { $0.id == now.id }) else { return nil }
            let law = rules.chargeLaws?[now.id], fuels = Set(receipt.lines.map(\.category))
            let steps = fuels.flatMap(tax.steps).map(\.from).sorted()
            // Without a start date, amounts before the first known one aren't known either.
            if before[now.id] == nil, law?.from == nil { return nil }
            let cents = now.cents - (before[now.id] ?? 0)
            guard cents != 0, let start = steps.first(where: { $0 > earlier && $0 <= receipt.date }) else { return nil }
            return .init(id: now.id, name: now.name, effectiveOn: start, cents: cents, reason: law?.reason)
        }
    }
}

extension TaxRules {
    func validateFuelTaxes() throws {
        for tax in fuelTaxes ?? [] {
            for steps in [tax.gasoline, tax.diesel].compactMap({ $0 }) {
                guard !steps.isEmpty, zip(steps, steps.dropFirst()).allSatisfy({ $0.from < $1.from }), steps.allSatisfy({ (1..<1_000_000).contains($0.perGallon) })
                else { throw TaxError.invalidRules("\(tax.id): bad fuel tax") }
            }
            guard tax.gasoline ?? tax.diesel != nil, chargeLaws?[tax.id] != nil, (tax.kind == .fee) != FuelTax.shareIDs.contains(tax.id)
            else { throw TaxError.invalidRules("\(tax.id): incomplete fuel tax") }
        }
    }
}

extension TaxComparison {
    /// The overall difference in fuel charges. Nil when none changed.
    public func fuelHeadline(comparedWith when: String) -> String? {
        let ids = Set(fuelCents.keys), cents = deliveryFeeChanges.reduce(0) { $0 + (ids.contains($1.id) ? $1.cents : 0) }
        guard !ids.isEmpty else { return nil }
        return cents == 0 ? "The taxes and fees in the fuel price are the same as \(when)."
            : "You paid \(Self.money(abs(cents))) \(cents > 0 ? "more" : "less") in fuel taxes and fees than \(when)."
    }
}
