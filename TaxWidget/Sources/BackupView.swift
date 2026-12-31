import SwiftData
import SwiftUI
import TaxEngine
import UniformTypeIdentifiers

/// Saves every receipt to a file, and adds them back from one.
struct BackupView: View {
    private struct File: FileDocument {
        static let readableContentTypes = [UTType.json]
        let data: Data
        init(data: Data) { self.data = data }
        init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
        func fileWrapper(configuration: WriteConfiguration) -> FileWrapper { FileWrapper(regularFileWithContents: data) }
    }

    private static let choiceKeys = [MyLegislators.senatorKey, MyLegislators.representativeKey, YearOfChanges.cityKey]

    @Environment(\.modelContext) private var context
    @Query(sort: \SavedReceipt.addedAt) private var receipts: [SavedReceipt]
    @State private var file: File?
    @State private var isSaving = false
    @State private var isOpening = false
    @State private var title = ""
    @State private var message: String?

    var body: some View {
        Form {
            if !receipts.isEmpty {
                Section {
                    Button("Save a backup", systemImage: "square.and.arrow.down") { save() }
                } footer: {
                    Text("Puts \(count(receipts.count)) in a file, where you choose. The file lists stores, dates and items, plus your city and districts, and isn't locked with a password. It has no photos.")
                }
            }
            Section {
                Button("Restore a backup", systemImage: "arrow.counterclockwise") { isOpening = true }
            } footer: {
                Text("Adds the receipts in a backup to the ones already here. Receipts you already have aren't added twice.")
            }
        }
        .navigationTitle("Back up and restore").navigationBarTitleDisplayMode(.inline)
        .fileExporter(isPresented: $isSaving, document: file, contentType: .json, defaultFilename: "TaxWidget backup \(TaxDate(.now).description)") { result in
            switch result {
            case .success: show("Backup saved", "It has \(count(receipts.count)).")
            case .failure(let error): show("The backup wasn't saved", error.localizedDescription)
            }
        }
        .fileImporter(isPresented: $isOpening, allowedContentTypes: [.json]) { result in
            do { try restore(result.get()) } catch { show("The backup wasn't restored", error.localizedDescription) }
        }
        .alert(title, isPresented: .init(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("OK") {} } message: { Text(message ?? "") }
    }

    private func save() {
        let choices = Self.choiceKeys.reduce(into: [:]) { $0[$1] = UserDefaults.standard.string(forKey: $1) }
        do { file = File(data: try ReceiptBackup(receipts, choices: choices).data()); isSaving = true } catch { show("The backup wasn't saved", error.localizedDescription) }
    }

    private func restore(_ url: URL) throws {
        let allowed = url.startAccessingSecurityScopedResource()
        defer { if allowed { url.stopAccessingSecurityScopedResource() } }
        let backup = try ReceiptBackup(data: Data(contentsOf: url)), result = try backup.restore(into: context)
        // Choices already made here are kept.
        for key in Self.choiceKeys where (UserDefaults.standard.string(forKey: key) ?? "").isEmpty {
            if let value = backup.choices[key] { UserDefaults.standard.set(value, forKey: key) }
        }
        show("Backup restored", "\(count(result.added)) added." + (result.skipped > 0 ? " \(count(result.skipped)) already here." : ""))
    }

    private func show(_ title: String, _ message: String) { (self.title, self.message) = (title, message) }
    private func count(_ n: Int) -> String { n == 1 ? "1 receipt" : "\(n) receipts" }
}
