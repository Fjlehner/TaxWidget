import Foundation
import TaxEngine

/// A receipt and when it was added, in seconds since 2001, as the iPhone app stores it. That time tells receipts apart.
struct Saved: Codable { let addedAt: Double, form: Form }

/// The same file the iPhone app makes (ReceiptBackup.swift), so either app can restore the other's.
struct BackupFile: Encodable {
    private struct Header: Decodable { let app: String, version: Int }
    private struct Contents: Decodable { let receipts: [Saved], choices: [String: String] }
    /// The iPhone app also needs an id on every item.
    private struct Receipt: Encodable {
        struct Item: Encodable { let id: UUID, name: String, cents: Int, category: ItemCategory, gallonThousandths: Int? }
        struct Contents: Encodable {
            let merchant: String, date: TaxDate?, placeID: String?, items: [Item], taxCents: Int?, taxIsEstimated: Bool?, feeCents: [String: Int], printedTaxes: [PrintedTax]?, isDelivery: Bool, totalCents: Int?, isBusiness: Bool?
        }
        let addedAt: Double, form: Contents
        init(_ s: Saved) {
            let f = s.form
            addedAt = s.addedAt
            form = Contents(merchant: f.merchant, date: f.date, placeID: f.placeID, items: f.items.map { .init(id: UUID(), name: $0.name, cents: $0.cents, category: $0.category, gallonThousandths: $0.gallonThousandths) },
                            taxCents: f.taxCents, taxIsEstimated: f.taxIsEstimated, feeCents: f.feeCents, printedTaxes: f.printedTaxes, isDelivery: f.isDelivery, totalCents: f.totalCents, isBusiness: f.isBusiness)
        }
    }
    private static let currentVersion = 1
    static let choiceKeys: Set = ["senator", "representative", "changesCity"]

    private let app = "TaxWidget", version = currentVersion
    private let receipts: [Receipt], choices: [String: String]

    struct Text: Encodable { let text: String }
    static func text(_ saved: [Saved], settings: [String: String]) throws -> Text {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let file = BackupFile(receipts: saved.map(Receipt.init), choices: settings.filter { choiceKeys.contains($0.key) && !$0.value.isEmpty })
        return Text(text: String(decoding: try encoder.encode(file), as: UTF8.self))
    }

    struct Restored: Encodable { var title: String, message: String, added: [Saved] = [], choices: [String: String] = [:] }
    /// The receipts that aren't here yet, all or none. A receipt edited since the backup keeps its edits.
    static func restore(_ text: String, here: [Double]) -> Restored {
        let data = Data(text.utf8), failed = "The backup wasn't restored"
        guard let header = try? JSONDecoder().decode(Header.self, from: data), header.app == "TaxWidget" else { return .init(title: failed, message: "That file isn't a TaxWidget backup, or it's damaged. Nothing was changed.") }
        guard header.version <= currentVersion else { return .init(title: failed, message: "That backup came from a newer version of TaxWidget. Update the app, then try again. Nothing was changed.") }
        guard let file = try? JSONDecoder().decode(Contents.self, from: data) else { return .init(title: failed, message: "That file isn't a TaxWidget backup, or it's damaged. Nothing was changed.") }
        var times = Set(here)
        let added = file.receipts.filter { times.insert($0.addedAt).inserted }, skipped = file.receipts.count - added.count
        return .init(title: "Backup restored", message: "\(count(added.count, "receipt")) added." + (skipped > 0 ? " \(count(skipped, "receipt")) already here." : ""), added: added, choices: file.choices.filter { choiceKeys.contains($0.key) })
    }
}
