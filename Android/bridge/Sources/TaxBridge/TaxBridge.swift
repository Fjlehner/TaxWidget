import Foundation
import ReceiptReader
import TaxEngine

// The Kotlin side sends one JSON request and gets one JSON answer. It does no tax math and writes none of the tax wording.
// The wording follows the iPhone app's screens, which are named beside each part. Change both together.

struct Request: Decodable {
    struct Box: Decodable { let text: String, x, y, w, h: Double }
    let op: String
    var boxes: [Box]?
    var form: Form?
    var forms: [Form]?
    var doubts: [Doubt]?
    /// For "page": which screen, what is chosen on it, and the saved settings.
    var route: String?, params: [String: String]?, settings: [String: String]?
    /// For backups.
    var saved: [Saved]?, times: [Double]?, text: String?
    /// The review screen's state. See `review`.
    var isTaxMissing: Bool?, isTaxFromTotal: Bool?, isTaxTyped: Bool?, areTypesChanged: Bool?
}

/// The parts of a receipt a person can edit. The photo and its text are never kept.
struct Form: Codable, Equatable {
    struct Item: Codable, Equatable { var name = "", cents = 0, category = ItemCategory.general, gallonThousandths: Int? }
    var merchant = ""
    var date: TaxDate?
    var placeID: String?
    var items: [Item] = []
    /// Missing until the tax is read or typed, so a missed tax line is never treated as no tax.
    var taxCents: Int?
    var taxIsEstimated: Bool?
    var feeCents: [String: Int] = [:]
    /// The sales tax by rate, when the receipt lists it that way.
    var printedTaxes: [PrintedTax]?
    var isDelivery = false
    var totalCents: Int?
    /// True when tagged small business. Missing on personal receipts and on ones saved before this was added.
    var isBusiness: Bool?

    /// A vehicle registration is all charges, so it has no items.
    var hasAmounts: Bool { subtotalCents != 0 || FeeCheck.isRegistration(feeCents) }
    /// Items, sales tax and charges together, to compare with the receipt's own total. Nil until the sales tax is known.
    var addedCents: Int? { taxCents.map { subtotalCents + $0 + feeCents.values.reduce(0, +) } }
    var subtotalCents: Int { items.reduce(0) { $0 + $1.cents } }
    var exciseCents: Int { feeCents[FeeCheck.exciseID] ?? 0 }
    var driverSupportCents: Int { feeCents[FeeCheck.driverSupportID] ?? 0 }
    /// Charges, surcharges and other taxes that state law doesn't call fees, such as the ones on paint, phone bills and registrations.
    var otherChargeCents: Int { FeeCheck.otherChargeIDs.reduce(0) { $0 + (feeCents[$1] ?? 0) } }
    /// What was paid in charges of one kind. Nil when there were none.
    func cents(of kind: ChargeKind) -> Int? {
        let cents = feeCents.reduce(0) { $0 + (ChargeKind(id: $1.key) == kind ? $1.value : 0) }
        return cents == 0 ? nil : cents
    }
    /// Only charges the government calls fees.
    var allFeeCents: Int { feeCents.values.reduce(0, +) - exciseCents - driverSupportCents - otherChargeCents }
    /// Without the charges in a fuel price. See `Bridge.paid`.
    var listedCents: Int { (taxCents ?? 0) + feeCents.values.reduce(0, +) }
    /// Fuel is taxed by the gallon, so without the gallons the total would leave out what was paid.
    var needsGallons: Bool { items.contains { $0.category.isFuel && ($0.gallonThousandths ?? 0) <= 0 } }
    var isRide: Bool { items.contains { $0.category == .ride } }
    var receipt: Receipt? {
        guard let date, let placeID, let taxCents, !items.isEmpty || FeeCheck.isRegistration(feeCents), !needsGallons else { return nil }
        return Receipt(date: date, placeID: placeID, lines: items.map { ReceiptLine(category: $0.category, cents: $0.cents, gallonThousandths: $0.category.isFuel ? $0.gallonThousandths : nil) },
                       printedTaxCents: taxCents, isDelivery: isDelivery && !isRide, printedFeeCents: feeCents)
    }
}

/// A warning from the scan, with the kind so it can be dropped once settled.
struct Doubt: Codable { let kind: String, text: String }

/// Text split so the word "fee" can be struck out, unless it is part of an official name.
struct Marked: Encodable {
    struct Part: Encodable { let text: String, struck: Bool }
    let parts: [Part]
    init(_ text: String) { parts = FeeWording.parts(of: text).map { Part(text: $0.text, struck: $0.isStruck) } }
    func encode(to encoder: Encoder) throws { try parts.encode(to: encoder) }
}

struct Failure: Encodable { let error: String }

func money(_ cents: Int) -> String {
    let whole = String(abs(cents) / 100), part = abs(cents) % 100
    let grouped = String(whole.reversed().enumerated().flatMap { $0 > 0 && $0 % 3 == 0 ? [",", $1] : [$1] }.reversed())
    return (cents < 0 ? "-$" : "$") + grouped + (part < 10 ? ".0" : ".") + String(part)
}

func percent(_ value: Double, digits: Int) -> String {
    var text = String(format: "%.\(digits)f", value)
    if text.contains(".") { while text.hasSuffix("0") { text.removeLast() }; if text.hasSuffix(".") { text.removeLast() } }
    return text + "%"
}

func list(_ words: [String]) -> String {
    switch words.count {
    case 0, 1: words.first ?? ""
    case 2: words[0] + " and " + words[1]
    default: words.dropLast().joined(separator: ", ") + ", and " + words[words.count - 1]
    }
}

extension TaxDate {
    var short: String { "\(["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][month - 1]) \(day), \(year)" }
}

extension TaxRules {
    func place(_ id: String?) -> Place? { places.first { $0.id == id } }
    func name(of id: String) -> String {
        jurisdictions.first { $0.id == id }?.name
            ?? places.lazy.compactMap { $0.localFees?.first { $0.id == id } }.first?.name
            ?? hiddenTaxes?.first { $0.id == id }?.name ?? fuelTaxes?.first { $0.id == id }?.name ?? FeeCheck.names[id] ?? id
    }
}

struct Bridge {
    let rules: TaxRules, engine: TaxEngine, reader: ReceiptReader

    init(rules: TaxRules) { (self.rules, engine, reader) = (rules, TaxEngine(rules: rules), ReceiptReader(rules: rules)) }

    func fuel(_ form: Form) -> [FuelCharge] { form.receipt.map(engine.fuelCharges) ?? [] }
    /// Everything the shopper paid because of a government.
    func paid(_ form: Form) -> Int { form.listedCents + fuel(form).reduce(0) { $0 + $1.cents } }

    func answer(_ request: Request, today: TaxDate) -> any Encodable {
        switch request.op {
        case "choices": return Choices(rules)
        case "scan": return scan(request.boxes ?? [], today: today)
        case "review": return review(request)
        case "page": return screen(request, today).page(request.route ?? "") ?? Failure(error: "Nothing to show")
        case "widget": return screen(request, today).widget()
        case "reminders": return screen(request, today).reminders()
        case "backup": return (try? BackupFile.text(request.saved ?? [], settings: request.settings ?? [:])) ?? Failure(error: "The receipts could not be written")
        case "restore": return BackupFile.restore(request.text ?? "", here: request.times ?? [])
        default: return Failure(error: "Unknown request")
        }
    }

    private func screen(_ r: Request, _ today: TaxDate) -> Screen { Screen(bridge: self, forms: r.forms ?? [], params: r.params ?? [:], settings: r.settings ?? [:], today: today) }
}

struct Choices: Encodable {
    struct Choice: Encodable { let id: String, name: Marked; var group: String? }
    let places: [Choice], categories: [Choice]
    /// Charges that can be added by hand.
    let stateCharges: [String]
    init(_ rules: TaxRules) {
        places = rules.places.sorted { $0.name < $1.name }.map { Choice(id: $0.id, name: Marked($0.name)) }
        stateCharges = (rules.listedCharges ?? []).map(\.id)
        categories = ItemCategory.common.map { Choice(id: $0.rawValue, name: Marked($0.letteredTitle)) }
            + ItemCategory.otherExemptions.map { Choice(id: $0.rawValue, name: Marked($0.letteredTitle), group: "Other exemptions") }
    }
}

// MARK: - Called from C. Android makes these calls one at a time, from a single thread.

nonisolated(unsafe) private var bridge: Bridge?

/// Both rule files, one after the other with a zero byte between them.
@_cdecl("tax_load") public func taxLoad(_ json: UnsafePointer<UInt8>, _ count: Int32) -> Int32 {
    let files = Data(bytes: json, count: Int(count)).split(separator: 0)
    guard files.count == 2, let rules = try? TaxRules(json: Data(files[0]), statewide: Data(files[1])) else { return 0 }
    bridge = Bridge(rules: rules)
    return 1
}

/// The caller frees the result.
@_cdecl("tax_call") public func taxCall(_ json: UnsafePointer<UInt8>, _ count: Int32, _ outCount: UnsafeMutablePointer<Int32>) -> UnsafeMutablePointer<UInt8>? {
    var result: any Encodable
    let now = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: .now)
    do {
        guard let bridge, let today = TaxDate(String(format: "%04d-%02d-%02d", now.year!, now.month!, now.day!)) else { throw TaxError.invalidRules("not loaded") }
        result = bridge.answer(try JSONDecoder().decode(Request.self, from: Data(bytes: json, count: Int(count))), today: today)
    } catch { result = Failure(error: "\(error)") }
    let data = (try? JSONEncoder().encode(result)) ?? Data(#"{"error":"The answer could not be sent"}"#.utf8)
    guard let raw = malloc(max(data.count, 1)) else { outCount.pointee = 0; return nil }
    let bytes = raw.assumingMemoryBound(to: UInt8.self)
    data.copyBytes(to: bytes, count: data.count)
    outCount.pointee = Int32(data.count)
    return bytes
}
