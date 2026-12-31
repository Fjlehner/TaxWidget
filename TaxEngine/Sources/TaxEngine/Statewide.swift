import Foundation

/// The letters the state gives a city, county or district for what its sales tax leaves out.
public struct ExemptionPeriod: Codable, Sendable, Equatable {
    public let from: TaxDate
    public let letters: String
}

public struct ExemptionLabel: Codable, Sendable, Equatable {
    public let letter: String, label: String
}

extension Jurisdiction {
    /// Nil before the state's lists begin, or when a city collects its own tax.
    public func exemptions(on date: TaxDate) -> String? { exemptions?.last { $0.from <= date }?.letters }
}

/// Every place in the state's rate tables that colorado.json doesn't cover. Tools/build_statewide.py makes it.
struct Statewide: Decodable {
    struct Step: Decodable {
        let from: TaxDate, rate: Int
        init(from decoder: Decoder) throws {
            var row = try decoder.unkeyedContainer()
            (from, rate) = (try row.decode(TaxDate.self), try row.decode(Int.self))
        }
    }
    struct Letters: Decodable {
        let from: TaxDate, letters: String
        init(from decoder: Decoder) throws {
            var row = try decoder.unkeyedContainer()
            (from, letters) = (try row.decode(TaxDate.self), try row.decode(String.self))
        }
    }
    struct Tax: Decodable {
        let id: String, name: String
        let kind: Jurisdiction.Kind
        let rates: [Step]
        let collectsOwn: Bool?
        /// The state's list of changes only covers cities that reported one.
        let unconfirmedFrom: TaxDate?
        let foodRatePer100k: Int?
        let mealsUnconfirmed: Bool?
    }
    struct Area: Decodable {
        let id: String, name: String
        let jurisdictions: [String]
        let partOf: String?, areaNote: String?, areaSource: String?
        let rateOverrides: [String: Int]?
        let rateStarts: [String: TaxDate]?
    }
    let coverageFrom: TaxDate, updated: TaxDate
    let sources: [String: String]
    let exemptionLabels: [ExemptionLabel]
    let exemptions: [String: [Letters]]
    let areaNotes: [String: String]
    let taxes: [Tax]
    let places: [Area]
}

extension TaxRules {
    mutating func add(_ s: Statewide) {
        let tables = s.sources["tables"] ?? "", changes = s.sources["changes"] ?? ""
        let start = coverageFrom
        func rate(_ from: TaxDate, _ to: TaxDate?, _ rate: Int, _ confidence: Confidence = .official, note: String? = nil) -> RatePeriod {
            RatePeriod(from: from, to: to, ratePer100k: rate, confidence: confidence, source: from.year > 2026 ? changes : tables, note: note, reason: nil, parts: nil, endReason: nil)
        }
        func rule(_ treatment: CategoryRule.Treatment, _ source: String, rate: Int? = nil) -> [CategoryRule] {
            [CategoryRule(from: start, to: nil, treatment: treatment, ratePer100k: rate, addedRatePer100k: nil, name: nil, source: source, reason: nil)]
        }
        exemptionLabels = s.exemptionLabels
        for t in s.taxes {
            var rates: [RatePeriod] = []
            for (i, step) in t.rates.enumerated() {
                let next = i + 1 < t.rates.count ? t.rates[i + 1].from : nil
                if next == nil, let unsure = t.unconfirmedFrom, step.from < unsure {
                    rates.append(rate(step.from, unsure.dayBefore, step.rate))
                    rates.append(rate(unsure, nil, step.rate, .unconfirmed, note: "No change was found, but the city hasn't confirmed it."))
                } else { rates.append(rate(step.from, next?.dayBefore, step.rate)) }
            }
            var categories: [String: [CategoryRule]] = [:]
            if t.mealsUnconfirmed != true { categories["preparedFood"] = rule(.general, tables) }
            if let food = t.foodRatePer100k { categories["groceries"] = rule(.rate, tables, rate: food) }
            if t.collectsOwn != true {
                categories["cigarettes"] = rule(.exempt, "https://tax.colorado.gov/cigarette-retailers")
                categories["ride"] = rule(.exempt, "https://tax.colorado.gov/sites/default/files/documents/Sales_Tax_Guide_May_2026.pdf")
            }
            // Many cities have a marijuana tax of their own, which the state's tables leave out.
            if t.kind == .city { categories["retailMarijuana"] = [] }
            jurisdictions.append(Jurisdiction(id: t.id, name: t.name, kind: t.kind, rates: rates, categories: categories, exemptions: nil, collectsOwnTax: t.collectsOwn))
        }
        for i in jurisdictions.indices {
            jurisdictions[i].exemptions = s.exemptions[jurisdictions[i].id]?.map { ExemptionPeriod(from: $0.from, letters: $0.letters) }
            if jurisdictions[i].kind == .city, jurisdictions[i].exemptions == nil { jurisdictions[i].collectsOwnTax = true }
            // The state's list of changes covers everyone it collects for, so a rate that isn't on it stays.
            if jurisdictions[i].exemptions != nil, let last = jurisdictions[i].rates.last, last.from.year == 2027, last.confidence != .official {
                jurisdictions[i].rates[jurisdictions[i].rates.count - 1] = rate(last.from, last.to, last.ratePer100k)
            }
        }
        for i in places.indices {
            guard let note = s.areaNotes[places[i].id] else { continue }
            (places[i].areaNote, places[i].areaSource) = (note, tables)
        }
        places += s.places.map { p in
            var overrides = p.rateOverrides?.mapValues { [rate(s.coverageFrom, nil, $0)] } ?? [:]
            for (id, from) in p.rateStarts ?? [:] {
                if let usual = jurisdictions.first(where: { $0.id == id })?.rates.last { overrides[id] = [rate(from, nil, usual.ratePer100k)] }
            }
            return Place(id: p.id, name: p.name, jurisdictions: p.jurisdictions, coverageFrom: s.coverageFrom, rateOverrides: overrides.isEmpty ? nil : overrides, localFees: nil,
                         nicknames: nil, partOf: p.partOf, areaNote: p.areaNote, areaSource: p.areaSource, isFromStateTables: true)
        }
    }
}

extension TaxRules {
    /// The state's software rules also cover every local tax it collects. A city that collects its own decides for itself.
    mutating func followStateOnSoftware() {
        let software = ItemCategory.downloadedSoftware.rawValue
        // The state's guide describes the rules since its exemption came back, and what replaces it.
        guard let state = jurisdictions.first(where: { $0.kind == .state })?.categories[software]?.suffix(2), state.first?.treatment == .exempt else { return }
        for i in jurisdictions.indices where jurisdictions[i].kind != .state && jurisdictions[i].categories[software] == nil {
            guard jurisdictions[i].kind != .city || jurisdictions[i].exemptions != nil && jurisdictions[i].collectsOwnTax != true else { continue }
            jurisdictions[i].categories[software] = state.map {
                CategoryRule(from: $0.from, to: $0.to, treatment: $0.treatment, ratePer100k: nil, addedRatePer100k: nil, name: nil,
                             source: "https://tax.colorado.gov/sites/default/files/2026-10/SUTT_Computer_Software_Oct_2026.pdf", reason: $0.reason)
            }
        }
    }
}

extension TaxDate {
    var dayBefore: TaxDate {
        for day in stride(from: 31, through: 28, by: -1) where self.day == 1 {
            let (y, m) = month == 1 ? (year - 1, 12) : (year, month - 1)
            if let date = TaxDate("\(y)-\(m < 10 ? "0" : "")\(m)-\(day)") { return date }
        }
        return TaxDate("\(year)-\(month < 10 ? "0" : "")\(month)-\(day - 1 < 10 ? "0" : "")\(day - 1)") ?? self
    }
}

// MARK: - The Department of Revenue's names

extension ItemCategory {
    /// The state's letter for this exemption.
    public var exemptionLetter: Character? {
        switch self {
        case .groceries: "A"
        case .machinery: "B"
        case .homeEnergy: "C"
        case .charitySale: "D"
        case .farmEquipment: "E"
        case .vendingFood: "G"
        case .heavyVehicle: "H"
        case .renewableEnergy: "K"
        case .beetleWood: "L"
        case .schoolSale: "M"
        case .recyclingMachinery: "P"
        case .retailMarijuana: "Q"
        case .factoryBuiltHome: "R"
        case .diapers: "S"
        case .periodProducts: "T"
        case .energyStorage: "V"
        case .lowCarbonMaterials: "X"
        default: nil
        }
    }

    /// The Colorado Department of Revenue's name for it, shortened where it's very long.
    public var title: String {
        switch self {
        case .general: "Tangible personal property (general goods)"
        case .groceries: "Food for home consumption"
        case .preparedFood: "Food for immediate consumption"
        case .downloadedSoftware: "Computer software"
        case .ride: "Prearranged ride"
        case .ammunition: "Firearms and ammunition"
        case .vape: "Nicotine products (vapes and e-liquid)"
        case .nicotine: "Nicotine products (pouches and similar)"
        case .cigarettes: "Cigarettes"
        case .tobacco: "Tobacco products"
        case .retailMarijuana: "Retail marijuana and retail marijuana products"
        case .medicalMarijuana: "Medical marijuana"
        case .gasoline: "Gasoline"
        case .diesel: "Special fuel (diesel)"
        case .machinery: "Machinery and machine tools"
        case .homeEnergy: "Gas, electricity, etc., for residential use"
        case .charitySale: "Occasional sales for charitable organizations"
        case .farmEquipment: "Farm equipment"
        case .vendingFood: "Food sold through vending machines"
        case .heavyVehicle: "Certain medium and heavy duty vehicles, engines, motors and conversion parts"
        case .renewableEnergy: "Renewable energy components"
        case .beetleWood: "Beetle wood products"
        case .schoolSale: "School-related sales"
        case .recyclingMachinery: "Machinery used for processing recovered materials"
        case .factoryBuiltHome: "Manufactured, modular and tiny homes"
        case .diapers: "Diapers and incontinence products"
        case .periodProducts: "Period products"
        case .energyStorage: "Residential energy storage systems"
        case .lowCarbonMaterials: "Decarbonizing building materials"
        }
    }

    /// With the state's exemption letter first, when it has one.
    public var letteredTitle: String { exemptionLetter.map { "\($0) – \(title)" } ?? title }

    /// The item types most receipts need, then the rest of the state's exemption letters in order.
    public static var common: [ItemCategory] { allCases.filter { !$0.isLesserExemption } }
    public static var otherExemptions: [ItemCategory] { allCases.filter(\.isLesserExemption) }
    private var isLesserExemption: Bool { exemptionLetter != nil && ![.groceries, .retailMarijuana].contains(self) }
}

// MARK: - The taxes in a place

/// One government's sales tax, and what the state says it leaves out.
public struct LocalTax: Sendable {
    public let id: String, name: String
    public let kind: Jurisdiction.Kind
    public let ratePer100k: Int
    public let isUnconfirmed: Bool
    /// Empty when nothing is left out. "W" alone when a city collects its own tax, so only the city can say. Nil when the state doesn't list any.
    public let exemptions: [ExemptionLabel]?
}

extension TaxEngine {
    public func taxes(in placeID: String, on date: TaxDate) -> [LocalTax] {
        guard let place = place(placeID) else { return [] }
        return place.jurisdictions.compactMap { id in
            guard let j = jurisdiction(id),
                  let period = (place.rateOverrides?[id] ?? j.rates).first(where: { Self.covers($0.from, $0.to, date) }), period.ratePer100k > 0 else { return nil }
            let letters = j.collectsOwnTax == true && j.exemptions == nil ? "W" : j.exemptions(on: date)
            return LocalTax(id: id, name: j.name, kind: j.kind, ratePer100k: period.ratePer100k, isUnconfirmed: period.confidence == .unconfirmed,
                            exemptions: letters.map { letters in (rules.exemptionLabels ?? []).filter { letters.contains($0.letter) } })
        }
    }
}

/// The wording both apps show.
extension LocalTax {
    /// "2.9%"
    public var rateText: String {
        let digits = String(ratePer100k % 1000 + 1000).dropFirst(), end = digits.lastIndex { $0 != "0" }
        return "\(ratePer100k / 1000)" + (end.map { "." + digits[...$0] } ?? "") + "%"
    }
    public var exemptionText: String {
        guard let exemptions else { return "The state doesn't list its exemptions." }
        if exemptions.map(\.letter) == ["W"] { return "Collects its own sales tax. Contact for exemptions (W)." }
        return exemptions.isEmpty ? "No exemptions listed." : "Exempt: " + exemptions.map(\.letter).joined(separator: ", ")
    }
}

extension TaxRules {
    public static let exemptionNote = "The letters and their meanings are the Colorado Department of Revenue's."
    public static let exemptionSource = "https://tax.colorado.gov/sales-tax-rate-changes"
}
