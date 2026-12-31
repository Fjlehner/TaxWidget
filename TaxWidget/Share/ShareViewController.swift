import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WidgetKit

/// Shown when someone shares a photo or PDF to TaxWidget from another app.
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        let view = ShareView(files: items.flatMap { $0.attachments ?? [] }.filter { $0.receiptType != nil }) { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: nil)
        }
        let host = UIHostingController(rootView: view)
        addChild(host)
        host.view.frame = self.view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.view.addSubview(host.view)
        host.didMove(toParent: self)
    }
}

/// Reads each shared file as its own receipt, lets the person check it, then hands it to the app.
struct ShareView: View {
    let files: [NSItemProvider]
    let close: () -> Void

    private enum Step { case reading, review(HomeForm), failed(String), done }
    struct HomeForm { let form: ReceiptForm, doubts: [ReceiptDoubt] }

    @State private var index = 0
    @State private var savedCount = 0
    @State private var step = Step.reading

    var body: some View {
        Group {
            switch step {
            case .reading:
                message { ProgressView(files.count > 1 ? "Reading receipt \(index + 1) of \(files.count)…" : "Reading receipt…") }
            case .review(let draft):
                ReviewView(form: draft.form, doubts: draft.doubts, cancel: next) { form in
                    if SharedReceipts.add(form) { addToWidget(form); savedCount += 1; next() } else { step = .failed("The receipt couldn't be saved. Try again, or add it in TaxWidget.") }
                }
                .id(index)
            case .failed(let reason):
                message {
                    ContentUnavailableView {
                        Label("Couldn't add this receipt", systemImage: "exclamationmark.triangle")
                    } description: { Text(reason) } actions: {
                        Button(index + 1 < files.count ? "Next receipt" : "Close", action: next).buttonStyle(.borderedProminent)
                    }
                }
            case .done:
                message {
                    ContentUnavailableView {
                        Label(savedCount == 1 ? "Receipt added" : "\(savedCount) receipts added", systemImage: "checkmark.circle")
                    } description: { Text("Open TaxWidget to see who got the tax and what changed.") } actions: {
                        Button("Close", action: close).buttonStyle(.borderedProminent)
                    }
                }
            }
        }
        .tint(Color("AccentColor"))
        .task(id: index) { await read() }
    }

    private func message(@ViewBuilder _ content: () -> some View) -> some View {
        NavigationStack {
            content().frame(maxWidth: .infinity, maxHeight: .infinity)
                .navigationTitle("TaxWidget").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { if case .reading = step { Button("Cancel", action: close) } } }
        }
    }

    private func read() async {
        guard files.indices.contains(index) else { step = .failed(ScanError.unreadable.localizedDescription); return }
        step = .reading
        do {
            // Share screens get far less memory than apps, so large photos are read at a smaller size.
            let data = try await TextScanner.shrunk(files[index].receiptData(), maxPixels: 3_000_000)
            // If iOS still closes this screen for using too much, the app finds the held copy and reads it.
            let held = SharedFiles.hold(data)
            defer { held.map(SharedFiles.remove) }
            let draft = try await TextScanner.read(data)
            step = .review(HomeForm(form: ReceiptForm(draft), doubts: draft.doubts))
        } catch { step = .failed(error.localizedDescription) }
    }

    private func next() {
        if index + 1 < files.count { step = .reading; index += 1 } else if savedCount > 0 { step = .done } else { close() }
    }

    /// The app works the totals out again when it opens.
    private func addToWidget(_ form: ReceiptForm) {
        if RunningTotalStore.save((RunningTotalStore.load() ?? WidgetTotals()).adding(form)) { WidgetCenter.shared.reloadAllTimelines() }
    }
}

private extension NSItemProvider {
    var receiptType: UTType? { [.pdf, .image].first { hasItemConformingToTypeIdentifier($0.identifier) } }

    func receiptData() async throws -> Data {
        guard let type = receiptType else { throw ScanError.unreadable }
        return try await withCheckedThrowingContinuation { done in
            _ = loadDataRepresentation(for: type) { data, error in
                if let data { done.resume(returning: data) } else { done.resume(throwing: error ?? ScanError.unreadable) }
            }
        }
    }
}
