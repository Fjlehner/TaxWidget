import Foundation
import ReceiptReader
import SwiftData
import TaxEngine

/// The parts of a receipt a person can edit. Photos, names and card numbers are never kept.
struct ReceiptForm: Codable, Equatable {
    struct Item: Codable, Equatable, Identifiable {
        var id = UUID()
        var name = ""
        var cents = 0
        var category = ItemCategory.general
        /// Only for fuel. Missing on receipts saved before this was added.
        var gallonThousandths: Int?
    }
    var merchant = ""
    var date: TaxDate?
    var placeID: String?
    var items: [Item] = []
    /// Empty until the tax is read or typed, so a missed tax line is never treated as no tax.
    var taxCents: Int?
    /// True when the receipt didn't show the tax, so it comes from the rates. Missing on receipts saved before this was added.
    var taxIsEstimated: Bool?
    var feeCents: [String: Int] = [:]
    /// The sales tax by rate, when the receipt lists it that way. Missing on receipts saved before this was added.
    var printedTaxes: [PrintedTax]?
    var isDelivery = false
    /// Everything paid, including any tip. Missing on receipts saved before this was added.
    var totalCents: Int?
    /// True when tagged small business. Missing on personal receipts and on ones saved before this was added.
    var isBusiness: Bool?

    init() {}

    init(_ draft: ReceiptDraft) {
        merchant = draft.merchant ?? ""
        date = draft.date
        placeID = draft.placeID
        items = draft.items.map { Item(name: $0.name, cents: $0.cents, category: $0.category, gallonThousandths: $0.gallonThousandths) }
        taxCents = draft.taxCents
        feeCents = draft.feeCents
        printedTaxes = draft.printedTaxes
        isDelivery = draft.isDelivery
        totalCents = draft.totalCents
    }

    /// A vehicle registration is all charges, so it has no items.
    var hasAmounts: Bool { subtotalCents != 0 || FeeCheck.isRegistration(feeCents) }
    /// Items, sales tax and charges together, to compare with the receipt's own total. Nil until the sales tax is known.
    var addedCents: Int? { taxCents.map { subtotalCents + $0 + feeCents.values.reduce(0, +) } }
    var subtotalCents: Int { items.reduce(0) { $0 + $1.cents } }

    /// The state's ammunition tax. It is stored with the fees, but it is a tax by name, so it is never shown as one.
    var exciseCents: Int { feeCents[FeeCheck.exciseID] ?? 0 }
    /// The per-trip amount for the driver support organization. State law calls it neither a fee nor a tax.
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
    /// Everything the shopper paid because of a government.
    var taxAndFeeCents: Int { (taxCents ?? 0) + feeCents.values.reduce(0, +) + fuelCharges.reduce(0) { $0 + $1.cents } }
    /// The charges in the price of any fuel, worked out from the gallons. They are kept apart from `feeCents`, which only has what the receipt lists.
    var fuelCharges: [FuelCharge] { items.contains { $0.category.isFuel } ? receipt.map(taxEngine.fuelCharges) ?? [] : [] }
    /// Fuel is taxed by the gallon, so without the gallons the total would leave out what was paid.
    var needsGallons: Bool { items.contains { $0.category.isFuel && ($0.gallonThousandths ?? 0) <= 0 } }
    var isRide: Bool { items.contains { $0.category == .ride } }

    var receipt: Receipt? {
        guard let date, let placeID, let taxCents, !items.isEmpty || FeeCheck.isRegistration(feeCents), !needsGallons else { return nil }
        return Receipt(date: date, placeID: placeID,
                       lines: items.map { ReceiptLine(category: $0.category, cents: $0.cents, gallonThousandths: $0.category.isFuel ? $0.gallonThousandths : nil) },
                       printedTaxCents: taxCents, isDelivery: isDelivery && !isRide, printedFeeCents: feeCents)
    }
}

@Model
final class SavedReceipt {
    /// Stored as JSON. SwiftData splits nested structs into columns and can't read the engine's dates back.
    private var json: Data
    var addedAt: Date

    init(form: ReceiptForm) {
        json = Self.encode(form)
        addedAt = .now
    }

    var form: ReceiptForm {
        get { (try? JSONDecoder().decode(ReceiptForm.self, from: json)) ?? ReceiptForm() }
        set { json = Self.encode(newValue) }
    }

    private static func encode(_ form: ReceiptForm) -> Data {
        do { return try JSONEncoder().encode(form) } catch { preconditionFailure("A receipt could not be encoded: \(error)") }
    }
}

// MARK: - Personal and small business

extension [ReceiptForm] {
    /// One for each receipt, for working out which choices to offer.
    var areBusiness: [Bool] { map { $0.isBusiness == true } }
    func used(for use: ReceiptUse) -> [ReceiptForm] { use == .all ? self : filter { use.includes(isBusiness: $0.isBusiness == true) } }
}

extension [SavedReceipt] {
    func used(for use: ReceiptUse) -> [SavedReceipt] { use == .all ? self : filter { use.includes(isBusiness: $0.form.isBusiness == true) } }
}

// MARK: - Display helpers

extension ReceiptForm {
    /// The city, the date, and the tag if it's small business.
    var summary: String { [taxEngine.rules.place(placeID)?.name, date?.short, isBusiness == true ? ReceiptUse.business.title : nil].compactMap { $0 }.joined(separator: " · ") }
}

extension TaxDate {
    private static let calendar = Calendar(identifier: .gregorian)

    init(_ date: Date) {
        let c = Self.calendar.dateComponents([.year, .month, .day], from: date)
        self = TaxDate(String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!))!
    }
    var asDate: Date { Self.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))! }
    var short: String { asDate.formatted(date: .abbreviated, time: .omitted) }
}

extension TaxRules {
    func place(_ id: String?) -> Place? { places.first { $0.id == id } }
    func name(of id: String) -> String {
        jurisdictions.first { $0.id == id }?.name
            ?? places.lazy.compactMap { $0.localFees?.first { $0.id == id } }.first?.name
            ?? hiddenTaxes?.first { $0.id == id }?.name ?? fuelTaxes?.first { $0.id == id }?.name ?? FeeCheck.names[id] ?? id
    }
}
