import Foundation
import OSLog
import Security
import TaxEngine

/// Everything the widget shows. It holds totals only, with no stores, dates or items.
struct RunningTotal: Codable, Equatable {
    var receiptCount = 0
    /// Sales tax and fees together.
    var totalCents = 0
    var feeCents = 0
    var shares: [TaxShare] = []
}

/// The totals the widget can show. Only this month and year onward are kept, since the widget never looks back.
struct WidgetTotals: Codable, Equatable {
    var all = RunningTotal()
    /// By "2026" and "2026-12".
    var periods: [String: RunningTotal] = [:]
    /// The same for "personal" and "business" receipts alone. Missing in totals saved before there were tags.
    var byUse: [String: WidgetTotals]?

    /// Nil when these receipts haven't been counted.
    func only(_ use: ReceiptUse) -> WidgetTotals? { use == .all ? self : byUse.map { $0[use.rawValue] ?? WidgetTotals() } }

    static func keys(_ date: Date) -> (year: String, month: String) {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: date)
        return (String(format: "%04d", c.year!), String(format: "%04d-%02d", c.year!, c.month!))
    }
}

/// Passes the totals from the app to the widget through a keychain group they share.
/// An app group would be more usual, but it has to be registered with Apple first.
enum RunningTotalStore {
    private static let log = Logger(subsystem: "com.flehnerz.COtaxwidget", category: "running-total")
    // With no access group named, items go in the first group in the entitlements, which is the shared one.
    private static let item: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword, kSecAttrService: "running-total", kSecAttrAccount: "all-receipts",
        kSecUseDataProtectionKeychain: true,
    ]

    /// Returns false if the totals could not be saved.
    @discardableResult static func save(_ total: WidgetTotals) -> Bool {
        guard let data = try? JSONEncoder().encode(total) else { return false }
        // The widget can refresh while the phone is locked.
        let values: [CFString: Any] = [kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status = SecItemUpdate(item as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(item.merging(values) { $1 } as CFDictionary, nil) }
        if status != errSecSuccess { log.error("Could not save the totals: \(status)") }
        return status == errSecSuccess
    }

    /// Returns nil if the app has not saved any totals yet, or they can't be read.
    static func load() -> WidgetTotals? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(item.merging([kSecReturnData: true]) { $1 } as CFDictionary, &result)
        if status != errSecSuccess && status != errSecItemNotFound { log.error("Could not read the totals: \(status)") }
        guard let data = result as? Data else { return nil }
        // Earlier versions saved only the all-time total.
        return (try? JSONDecoder().decode(WidgetTotals.self, from: data)) ?? (try? JSONDecoder().decode(RunningTotal.self, from: data)).map { WidgetTotals(all: $0) }
    }
}
