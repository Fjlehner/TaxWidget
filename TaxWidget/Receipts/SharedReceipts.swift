import Foundation
import OSLog
import ReceiptReader
import Security
import TaxEngine

typealias ReceiptDoubt = ReceiptDraft.Doubt

/// The Colorado rules ship inside the app, so failing to load them is a build mistake.
let taxEngine: TaxEngine = {
    do { return TaxEngine(rules: try .colorado()) } catch { fatalError("Tax rules did not load: \(error)") }
}()

/// Receipts checked in the share sheet, waiting for the app to save them.
/// They pass through the same keychain group as the widget's totals, and never include the photo or PDF.
enum SharedReceipts {
    struct Waiting: Codable { let id: UUID, addedAt: Date, form: ReceiptForm }
    private static let store = SharedStore(service: "shared-receipts")

    /// Returns false if the receipt could not be kept.
    static func add(_ form: ReceiptForm) -> Bool {
        let waiting = Waiting(id: UUID(), addedAt: .now, form: form)
        guard let data = try? JSONEncoder().encode(waiting) else { return false }
        return store.add(data, id: waiting.id)
    }
    /// Oldest first.
    static func all() -> [Waiting] {
        store.all().compactMap { try? JSONDecoder().decode(Waiting.self, from: $0.data) }.sorted { $0.addedAt < $1.addedAt }
    }
    static func remove(_ waiting: Waiting) { store.remove(waiting.id) }
}

/// A copy of a shared photo or PDF, held only while the share sheet reads it.
enum SharedFiles {
    private static let store = SharedStore(service: "shared-files")

    /// Nil if it's too large to hold.
    static func hold(_ data: Data) -> UUID? {
        let id = UUID()
        guard data.count <= 8_000_000, store.add(data, id: id) else { return nil }
        SharedStore.log.notice("Holding a shared file while it is read")
        return id
    }
    /// Copies whose share screen never finished. Reading takes seconds, so newer ones may still be in use.
    static func abandoned() -> [(id: UUID, data: Data)] { store.all().filter { $0.added < .now - 15 }.map { ($0.id, $0.data) } }
    static var hasAny: Bool { !store.all().isEmpty }
    static func remove(_ id: UUID) { store.remove(id) }
}

private struct SharedStore {
    let service: String
    static let log = Logger(subsystem: "com.flehnerz.COtaxwidget", category: "shared-receipts")
    private var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecUseDataProtectionKeychain: true]
    }

    func add(_ data: Data, id: UUID) -> Bool {
        let status = SecItemAdd(query.merging([kSecAttrAccount: id.uuidString, kSecValueData: data,
                                               kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]) { $1 } as CFDictionary, nil)
        if status != errSecSuccess { Self.log.error("Could not keep a shared receipt: \(status)") }
        return status == errSecSuccess
    }

    func all() -> [(id: UUID, added: Date, data: Data)] {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query.merging([kSecMatchLimit: kSecMatchLimitAll, kSecReturnAttributes: true, kSecReturnData: true]) { $1 } as CFDictionary, &result)
        if status != errSecSuccess && status != errSecItemNotFound { Self.log.error("Could not read shared receipts: \(status)") }
        return ((result as? [[String: Any]]) ?? []).compactMap { item in
            guard let id = (item[kSecAttrAccount as String] as? String).flatMap(UUID.init), let data = item[kSecValueData as String] as? Data else { return nil }
            return (id, item[kSecAttrCreationDate as String] as? Date ?? .distantPast, data)
        }
    }

    func remove(_ id: UUID) { SecItemDelete(query.merging([kSecAttrAccount: id.uuidString]) { $1 } as CFDictionary) }
}

extension RunningTotal {
    init(_ forms: [ReceiptForm]) {
        self = forms.reduce(RunningTotal()) { total, form in
            var shares = form.receipt.flatMap { try? taxEngine.breakdown(of: $0).shares } ?? []
            if form.exciseCents > 0 { shares.append(TaxShare(jurisdictionID: FeeCheck.exciseID, name: taxEngine.rules.name(of: FeeCheck.exciseID), kind: .state, cents: form.exciseCents)) }
            if form.driverSupportCents > 0 { shares.append(TaxShare(jurisdictionID: FeeCheck.driverSupportID, name: taxEngine.rules.name(of: FeeCheck.driverSupportID), kind: .state, cents: form.driverSupportCents)) }
            for id in FeeCheck.otherChargeIDs { if let cents = form.feeCents[id], cents > 0 { shares.append(TaxShare(jurisdictionID: id, name: taxEngine.rules.name(of: id), kind: .state, cents: cents)) } }
            let fuel = form.fuelCharges, fuelFees = fuel.reduce(0) { $0 + ($1.kind == .fee ? $1.cents : 0) }
            shares += fuel.filter { $0.kind != .fee && $0.cents > 0 }.map { TaxShare(jurisdictionID: $0.id, name: $0.name, kind: .state, cents: $0.cents) }
            return total.adding(RunningTotal(receiptCount: 1, totalCents: form.taxAndFeeCents, feeCents: form.allFeeCents + fuelFees, shares: shares))
        }
    }

    func adding(_ other: RunningTotal) -> RunningTotal {
        var all = shares
        for s in other.shares {
            if let i = all.firstIndex(where: { $0.jurisdictionID == s.jurisdictionID }) {
                all[i] = TaxShare(jurisdictionID: s.jurisdictionID, name: s.name, kind: s.kind, cents: all[i].cents + s.cents)
            } else { all.append(s) }
        }
        return RunningTotal(receiptCount: receiptCount + other.receiptCount, totalCents: totalCents + other.totalCents,
                            feeCents: feeCents + other.feeCents, shares: all.sorted { $0.cents > $1.cents })
    }
}

extension WidgetTotals {
    init(_ forms: [ReceiptForm]) { self = forms.reduce(WidgetTotals()) { $0.adding($1) } }

    func adding(_ form: ReceiptForm) -> WidgetTotals {
        var result = counting(form)
        // Totals saved before there were tags can't be sorted. The app replaces them when it opens.
        guard byUse != nil || all.receiptCount == 0 else { return result }
        let use: ReceiptUse = form.isBusiness == true ? .business : .personal
        result.byUse = (byUse ?? [:]).merging([use.rawValue: (byUse?[use.rawValue] ?? WidgetTotals()).counting(form)]) { $1 }
        return result
    }

    private func counting(_ form: ReceiptForm) -> WidgetTotals {
        let one = RunningTotal([form]), now = Self.keys(.now)
        var result = self
        result.all = all.adding(one)
        if let date = form.date {
            let year = String(format: "%04d", date.year), month = String(format: "%04d-%02d", date.year, date.month)
            if year >= now.year { result.periods[year] = (periods[year] ?? RunningTotal()).adding(one) }
            if month >= now.month { result.periods[month] = (periods[month] ?? RunningTotal()).adding(one) }
        }
        return result
    }
}
