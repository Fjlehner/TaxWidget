import Foundation

/// A calendar date with no time zone, written "YYYY-MM-DD".
public struct TaxDate: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public let year: Int, month: Int, day: Int

    public init?(_ text: String) {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.map(\.count) == [4, 2, 2],
              text.utf8.allSatisfy({ $0 == 45 || (48...57).contains($0) }),
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              (1...12).contains(m) else { return nil }
        let leap = (y % 4 == 0 && y % 100 != 0) || y % 400 == 0
        let days = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        guard (1...days[m - 1]).contains(d) else { return nil }
        (year, month, day) = (y, m, d)
    }

    public init(from decoder: Decoder) throws {
        let box = try decoder.singleValueContainer()
        let text = try box.decode(String.self)
        guard let date = TaxDate(text) else {
            throw DecodingError.dataCorruptedError(in: box, debugDescription: "Bad date: \(text)")
        }
        self = date
    }

    public func encode(to encoder: Encoder) throws {
        var box = encoder.singleValueContainer()
        try box.encode(description)
    }

    public var description: String {
        func pad(_ n: Int, _ width: Int) -> String {
            let s = String(n)
            return String(repeating: "0", count: max(0, width - s.count)) + s
        }
        return "\(pad(year, 4))-\(pad(month, 2))-\(pad(day, 2))"
    }

    var nextDay: TaxDate {
        TaxDate(year, month, day + 1) ?? TaxDate(year, month + 1, 1) ?? TaxDate(year + 1, 1, 1)!
    }

    /// True for a date up to this many days before the other, or the same day.
    func isWithin(days: Int, before other: TaxDate) -> Bool {
        var day = self
        for _ in 0...days { if day == other { return true }; day = day.nextDay }
        return false
    }

    /// The same day in an earlier year. February 29 becomes February 28 when needed.
    public func yearsEarlier(_ years: Int) -> TaxDate? {
        TaxDate(year - years, month, day) ?? TaxDate(year - years, month, day - 1)
    }

    private init?(_ y: Int, _ m: Int, _ d: Int) {
        func pad(_ n: Int, _ width: Int) -> String {
            let s = String(n)
            return String(repeating: "0", count: max(0, width - s.count)) + s
        }
        self.init("\(pad(y, 4))-\(pad(m, 2))-\(pad(d, 2))")
    }

    public static func < (a: TaxDate, b: TaxDate) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }
}

public enum ItemCategory: String, Codable, Sendable, CaseIterable {
    case general, groceries, preparedFood, downloadedSoftware
    /// A trip booked through an app such as Uber or Lyft.
    case ride
    /// Guns, gun parts and ammunition. Taxed like general goods, plus the state's own tax on them.
    case ammunition
    /// Vapes, e-liquid and their parts. Taxed like general goods, except where a city taxes them separately.
    case vape
    /// Other products with nicotine but no tobacco, such as pouches. Taxed like general goods.
    case nicotine
    /// Most cities and counties don't charge sales tax on these, so they need rules of their own.
    case cigarettes
    /// Cigars, chewing tobacco, snuff and pipe tobacco. Taxed like general goods.
    case tobacco
    /// Beer, wine and spirits. The state doesn't count them as food, so they are taxed like general goods.
    case alcohol
    /// Recreational marijuana, which has the state's own sales tax and often a city's too.
    case retailMarijuana
    /// Marijuana bought with a medical card. Taxed like general goods.
    case medicalMarijuana
    /// Taxed by the gallon instead of by the price.
    case gasoline, diesel
    /// Goods the state doesn't tax. A city, county or district only leaves them out if the state lists that letter for it.
    case machinery, homeEnergy, charitySale, farmEquipment, vendingFood, heavyVehicle, renewableEnergy, beetleWood, schoolSale
    case recyclingMachinery, factoryBuiltHome, diapers, periodProducts, energyStorage, lowCarbonMaterials

    /// Taxed at the general rate unless a jurisdiction says otherwise.
    var isGeneralGoods: Bool { [.general, .ammunition, .vape, .nicotine, .tobacco, .alcohol, .retailMarijuana, .medicalMarijuana].contains(self) }
}

/// How well a rate is backed up. Anything but `official` is reported with the result.
public enum Confidence: String, Codable, Sendable { case official, secondary, unconfirmed }

/// Why a rate or rule changed. Leave it out when no source has been found.
public struct Reason: Codable, Sendable, Equatable {
    /// Reads naturally after "because of".
    public let title: String
    /// What authorized the change. Reads naturally after "brought about by".
    public let authority: String
    public let purpose: String
    public let source: String
    /// Links to the vote that approved it.
    public let decision: String?
}

/// Rates are whole numbers per 100,000, so 2.9% is 2900 and 0.333% is 333.
public struct RatePeriod: Codable, Sendable {
    public let from: TaxDate, to: TaxDate?
    public let ratePer100k: Int
    public let confidence: Confidence
    public let source: String
    public let note: String?
    public let reason: Reason?
    /// Used in place of `reason` when several measures took effect together.
    /// The parts add up to the change from the previous rate, and can include decreases.
    /// They add up to zero when one tax replaces another.
    public let parts: [Part]?
    /// Why the tax ended, when no other rate follows it.
    public let endReason: Reason?

    public struct Part: Codable, Sendable {
        public let ratePer100k: Int
        public let reason: Reason
    }
}

/// The law that created a state charge, shown beside it whatever year a receipt is compared with.
public struct ChargeLaw: Codable, Sendable {
    /// Nil when it isn't known when shoppers were first charged.
    public let from: TaxDate?
    public let reason: Reason
    public let note: String?
    /// A company's own page about the charge.
    public let explainedBy: String?

    public init(from: TaxDate?, reason: Reason, note: String?, explainedBy: String?) { (self.from, self.reason, self.note, self.explainedBy) = (from, reason, note, explainedBy) }
}

public struct CategoryRule: Codable, Sendable {
    public enum Treatment: String, Codable, Sendable { case exempt, general, rate }
    public let from: TaxDate, to: TaxDate?
    public let treatment: Treatment
    public let ratePer100k: Int?
    /// A tax on this category alone, on top of the general rate. Only with `general`.
    public let addedRatePer100k: Int?
    /// What the government calls its tax on this category, when it has one of its own.
    public let name: String?
    public let source: String
    public let reason: Reason?

    /// The rate of the named tax.
    public var ownRatePer100k: Int? { name == nil ? nil : addedRatePer100k ?? ratePer100k }
}

public struct Jurisdiction: Codable, Sendable {
    public enum Kind: String, Codable, Sendable { case state, county, city, specialDistrict }
    public let id: String, name: String
    public let kind: Kind
    public internal(set) var rates: [RatePeriod]
    /// Categories missing here, other than `general`, are treated as unverified.
    public internal(set) var categories: [String: [CategoryRule]]
    /// What the state's list of exemptions says, by date. Nil when a city collects its own tax, so it has its own rules.
    public internal(set) var exemptions: [ExemptionPeriod]?
    /// The city collects its own sales tax instead of the state.
    public internal(set) var collectsOwnTax: Bool?
}

public struct Place: Codable, Sendable {
    public let id: String, name: String
    public let jurisdictions: [String]
    /// Set when this place's history is shorter than the rest of the file.
    public let coverageFrom: TaxDate?
    /// Rates that replace a jurisdiction's usual ones here, such as a reduced city rate.
    public let rateOverrides: [String: [RatePeriod]]?
    public let localFees: [LocalFee]?
    /// Names a shopping center goes by on receipts.
    public let nicknames: [String]?
    /// The city this is a part of, when a special district covers only some of its addresses.
    public let partOf: String?
    /// How to tell the parts of a city apart, and where that comes from.
    public internal(set) var areaNote: String?, areaSource: String?
    /// Set when it comes only from the state's rate tables, so nothing is known about its votes or its own special taxes.
    public internal(set) var isFromStateTables: Bool?
}

/// A percentage fee that is not a tax, but is itself taxed, such as a shopping center's
/// public improvement fee.
public struct LocalFee: Codable, Sendable {
    public let id: String, name: String
    public let from: TaxDate, to: TaxDate?
    public let ratePer100k: Int
    public let appliesTo: [ItemCategory]
    public let source: String
}

/// A percentage tax on certain goods, charged alongside sales tax.
public struct ExciseTax: Codable, Sendable {
    public let id: String, name: String
    public let from: TaxDate, to: TaxDate?
    public let ratePer100k: Int
    public let appliesTo: [ItemCategory]
    public let source: String
    public let reason: Reason?

    public func cents(on amount: Int) -> Int { TaxEngine.roundedCents(max(0, amount) * ratePer100k) }
}

/// A tax the seller's supplier pays, so it is part of the price and no receipt shows it.
public struct HiddenTax: Codable, Sendable {
    public struct Rate: Codable, Sendable {
        public let from: TaxDate
        /// A share of the manufacturer's list price, not of the store's price. Only one of the three amounts is set.
        public let ratePer100k: Int?
        /// A fixed amount for each pack of 20 cigarettes.
        public let packCents: Int?
        /// Amounts by volume, in words, such as "8¢ a gallon for beer".
        public let perVolume: String?
        /// Where the rate comes from, when more than one law adds to it.
        public let note: String?
        /// Set when an earlier law than the tax's own `reason` was behind this rate.
        public let reason: Reason?
    }
    public let id: String, name: String
    /// Set when a city charges it. The state charges the others.
    public let jurisdiction: String?
    public let appliesTo: [ItemCategory]
    /// What a percentage is charged on, and who pays it, when it isn't a distributor paying on the manufacturer's list price.
    public let basis: String?, payer: String?
    /// Oldest first. Each lasts until the next.
    public let rates: [Rate]
    public let source: String
    /// The latest law.
    public let reason: Reason
    public let footnote: String

    /// The law behind the rate on a date, and since when.
    public func law(on date: TaxDate) -> ChargeLaw {
        let reason = rate(on: date)?.reason ?? reason
        return ChargeLaw(from: rate(on: date)?.perVolume != nil ? nil : rates.first { ($0.reason ?? self.reason) == reason }?.from, reason: reason, note: nil, explainedBy: nil)
    }

    /// Nil before the tax began.
    public func rate(on date: TaxDate) -> Rate? { rates.last { $0.from <= date } }
    public func nextRate(after date: TaxDate) -> Rate? { rates.first { $0.from > date } }

    /// The usual limit on what is in a price. It could be more if the supplier gave a discount, since the tax is on the full
    /// list price, or if the store sold at a loss.
    /// Nil when the tax isn't a share of the price.
    public func mostCents(inPrice cents: Int, on date: TaxDate) -> Int? {
        guard basis == nil, let rate = rate(on: date)?.ratePer100k else { return nil }
        return max(0, cents) * rate / (100_000 + rate)
    }
}

public struct DeliveryFee: Codable, Sendable {
    public struct Component: Codable, Sendable, Equatable {
        public let name: String
        public let hundredthsOfCent: Int
    }
    public let from: TaxDate, to: TaxDate?
    public let source: String
    public let components: [Component]
    /// The lower amount for shared and zero-emission rides.
    public let reducedHundredthsOfCent: Int?
    public let reason: Reason?
    public var totalCents: Int { (components.reduce(0) { $0 + $1.hundredthsOfCent } + 50) / 100 }
    public var reducedCents: Int? { reducedHundredthsOfCent.map { ($0 + 50) / 100 } }
}

public struct TaxRules: Codable, Sendable {
    public let schemaVersion: Int
    public let region: String
    public let coverageFrom: TaxDate
    /// Rates after this date may be missing changes, so receipts are not judged.
    public let verifiedThrough: TaxDate
    public let updated: TaxDate
    public internal(set) var jurisdictions: [Jurisdiction]
    public internal(set) var places: [Place]
    /// What each of the state's exemption letters stands for.
    public internal(set) var exemptionLabels: [ExemptionLabel]?
    public let deliveryFees: [DeliveryFee]
    /// The state's flat fee per app-based ride, which works like the delivery fee.
    public let rideFees: [DeliveryFee]?
    public let exciseTaxes: [ExciseTax]?
    public let hiddenTaxes: [HiddenTax]?
    public let fuelTaxes: [FuelTax]?
    /// The law behind each state charge other than the excise, by charge id.
    public let chargeLaws: [String: ChargeLaw]?
    public let decisions: [String: Decision]?
    public let legislature: Legislature?
    public let seatHistory: SeatHistory?
    public let seatRecords: SeatRecords?
    public let stateCharges: [StateCharge]?
    public let listedCharges: [ListedCharge]?
    /// Laws the legislature passed since 2008 that added or raised a tax or fee on what people buy, drive or pay each month.
    public let stateLaws: [StateLaw]?
    public let priceIndex: PriceIndex?

    public init(json: Data, statewide: Data? = nil) throws {
        self = try JSONDecoder().decode(TaxRules.self, from: json)
        if let statewide { add(try JSONDecoder().decode(Statewide.self, from: statewide)) }
        followStateOnSoftware()
        try validate()
        try validateDecisions()
        try validateSeatHistory()
        try validateSeatRecords()
        try validateStateCharges()
        try validateListedCharges()
        try validateFuelTaxes()
        try validateStateLaws()
        try validatePriceIndex()
    }

    public static func colorado() throws -> TaxRules {
        func file(_ name: String) throws -> Data {
            guard let url = Bundle.module.url(forResource: name, withExtension: "json") else { throw TaxError.invalidRules("\(name).json is missing") }
            return try Data(contentsOf: url)
        }
        return try TaxRules(json: file("colorado"), statewide: file("statewide"))
    }

    private func validate() throws {
        func check(_ ok: Bool, _ message: String) throws {
            if !ok { throw TaxError.invalidRules(message) }
        }
        func checkPeriods(_ periods: [(TaxDate, TaxDate?)], _ label: String) throws {
            for (from, to) in periods { try check(to.map { $0 >= from } ?? true, "\(label): ends before it starts") }
            for (a, b) in zip(periods, periods.dropFirst()) {
                try check(a.1.map { $0 < b.0 } ?? false, "\(label): periods overlap or are out of order")
            }
        }
        try check(schemaVersion == 1, "unsupported schema version \(schemaVersion)")
        let ids = Set(jurisdictions.map(\.id))
        try check(ids.count == jurisdictions.count, "duplicate jurisdiction")
        try check(Set(places.map(\.id)).count == places.count, "duplicate place")
        for place in places {
            try check(place.partOf.map { id in id != place.id && places.contains { $0.id == id && $0.partOf == nil && $0.areaNote != nil } } ?? true, "\(place.id): part of an unknown city")
            try check(Set(place.jurisdictions).count == place.jurisdictions.count, "\(place.id): repeated jurisdiction")
            for id in place.jurisdictions { try check(ids.contains(id), "\(place.id): unknown jurisdiction \(id)") }
            for (id, rates) in place.rateOverrides ?? [:] {
                try check(place.jurisdictions.contains(id), "\(place.id): override for unknown jurisdiction \(id)")
                try check(!rates.isEmpty, "\(place.id): empty override")
                try checkPeriods(rates.map { ($0.from, $0.to) }, "\(place.id) \(id)")
                try check(rates.allSatisfy { (0...100_000).contains($0.ratePer100k) }, "\(place.id): rate out of range")
            }
            for fee in place.localFees ?? [] {
                try checkPeriods([(fee.from, fee.to)], fee.id)
                try check((0...100_000).contains(fee.ratePer100k), "\(fee.id): rate out of range")
            }
        }
        for tax in exciseTaxes ?? [] {
            try checkPeriods([(tax.from, tax.to)], tax.id)
            try check((1...100_000).contains(tax.ratePer100k) && !tax.appliesTo.isEmpty, "\(tax.id): bad excise tax")
        }
        for tax in hiddenTaxes ?? [] {
            try check(tax.jurisdiction.map { id in jurisdictions.contains { $0.id == id } } ?? true, "\(tax.id): unknown jurisdiction")
            try check(!tax.appliesTo.isEmpty && !tax.rates.isEmpty && zip(tax.rates, tax.rates.dropFirst()).allSatisfy { $0.from < $1.from }
                      && tax.rates.allSatisfy { [$0.ratePer100k != nil, $0.packCents != nil, $0.perVolume != nil].count { $0 } == 1 && (1...100_000).contains($0.ratePer100k ?? $0.packCents ?? 1) }, "\(tax.id): bad hidden tax")
        }
        for j in jurisdictions {
            try check(!j.rates.isEmpty, "\(j.id): no rates")
            try checkPeriods(j.rates.map { ($0.from, $0.to) }, j.id)
            try check(j.rates.allSatisfy { (0...100_000).contains($0.ratePer100k) }, "\(j.id): rate out of range")
            for (i, period) in j.rates.enumerated() {
                guard let parts = period.parts else { continue }
                let change = period.ratePer100k - (i == 0 ? 0 : j.rates[i - 1].ratePer100k)
                try check(parts.count > 1 && parts.allSatisfy { $0.ratePer100k != 0 }
                          && parts.reduce(0) { $0 + $1.ratePer100k } == change,
                          "\(j.id): parts do not add up to the rate change")
            }
            for (key, rules) in j.categories {
                try check(ItemCategory(rawValue: key) != nil, "\(j.id): unknown category \(key)")
                try checkPeriods(rules.map { ($0.from, $0.to) }, "\(j.id) \(key)")
                for rule in rules where rule.treatment == .rate {
                    try check(rule.ratePer100k.map { (0...100_000).contains($0) } ?? false, "\(j.id) \(key): bad rate")
                }
                for rule in rules {
                    try check(rule.addedRatePer100k.map { (1...100_000).contains($0) && rule.treatment == .general } ?? true, "\(j.id) \(key): bad added rate")
                    try check(rule.name == nil || (rule.ownRatePer100k != nil && rule.reason != nil), "\(j.id) \(key): named tax without a rate or reason")
                }
            }
        }
        try checkPeriods(deliveryFees.map { ($0.from, $0.to) }, "delivery fee")
        try checkPeriods((rideFees ?? []).map { ($0.from, $0.to) }, "ride fee")
    }
}

public enum TaxError: Error, Equatable {
    case invalidRules(String)
    case unknownPlace(String)
    case dateNotCovered(TaxDate)
    case negativeCategoryTotal(ItemCategory)
    case comparisonNotEarlier
}
