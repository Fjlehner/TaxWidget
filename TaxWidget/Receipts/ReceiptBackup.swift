import Foundation
import SwiftData
import TaxEngine

/// Every saved receipt in one file, for moving to another iPhone or another copy of the app. It never includes photos.
struct ReceiptBackup: Codable {
    struct Entry: Codable { let addedAt: Date, form: ReceiptForm }
    private struct Header: Decodable { let app: String, version: Int }

    enum Problem: LocalizedError {
        case notABackup, newer
        var errorDescription: String? {
            switch self {
            case .notABackup: "That file isn't a TaxWidget backup, or it's damaged. Nothing was changed."
            case .newer: "That backup came from a newer version of TaxWidget. Update the app, then try again. Nothing was changed."
            }
        }
    }

    static let currentVersion = 1
    var app = "TaxWidget"
    var version = currentVersion
    var receipts: [Entry]
    /// Choices such as the person's districts, by settings key.
    var choices: [String: String]

    init(_ saved: [SavedReceipt], choices: [String: String]) {
        receipts = saved.map { Entry(addedAt: $0.addedAt, form: $0.form) }
        self.choices = choices
    }

    init(data: Data) throws {
        guard let header = try? JSONDecoder().decode(Header.self, from: data), header.app == "TaxWidget" else { throw Problem.notABackup }
        guard header.version <= Self.currentVersion else { throw Problem.newer }
        do { self = try JSONDecoder().decode(Self.self, from: data) } catch { throw Problem.notABackup }
    }

    func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    /// Adds the receipts that aren't here yet, all or none. A receipt edited since the backup keeps its edits.
    @MainActor func restore(into context: ModelContext) throws -> (added: Int, skipped: Int) {
        let here = try context.fetch(FetchDescriptor<SavedReceipt>())
        var times = Set(here.map(\.addedAt)), added = 0
        for entry in receipts where times.insert(entry.addedAt).inserted {
            let saved = SavedReceipt(form: entry.form)
            saved.addedAt = entry.addedAt
            context.insert(saved)
            added += 1
        }
        do { try context.save() } catch { context.rollback(); throw error }
        return (added, receipts.count - added)
    }
}
