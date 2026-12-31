import PhotosUI
import SwiftData
import SwiftUI
import TaxEngine
import ReceiptReader
import VisionKit
import WidgetKit

/// Where the home screen's links lead.
enum Route: Hashable { case receipt(SavedReceipt), months(ReceiptUse), period(Period, ReceiptUse), taxes(Period, ReceiptUse), changes, thanks(ReceiptUse), backup }

struct HomeView: View {
    /// A receipt being reviewed before it is saved.
    struct Pending: Identifiable {
        let id = UUID()
        var form: ReceiptForm
        var doubts: [ReceiptDraft.Doubt]
    }

    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \SavedReceipt.addedAt, order: .reverse) private var receipts: [SavedReceipt]
    @State private var path: [Route] = []
    @State private var period = Period.all
    @State private var use = ReceiptUse.all
    @AppStorage(YearOfChanges.cityKey) private var city = ""
    @State private var pending: Pending?
    @State private var showCamera = false
    @State private var showPhotos = false
    @State private var showFiles = false
    @State private var showLegislators = false
    @State private var showGuide = false
    @AppStorage(GuideView.seenKey) private var guideSeen = false
    @State private var photo: PhotosPickerItem?
    @State private var isReading = false
    @State private var problem: String?
    @State private var notSaved = false

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if receipts.isEmpty { empty } else { list }
            }
            .navigationTitle("TaxWidget")
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .receipt(let saved): ResultView(saved: saved)
                case .months(let use): MonthsView(receipts: receipts, use: use)
                case .period(let period, let use): PeriodView(receipts: receipts, period: period, use: use)
                case .taxes(let period, let use): TaxesView(forms: receipts.map(\.form), period: period, use: use)
                case .thanks(let use): ThankAllView(forms: receipts.map(\.form), use: use)
                case .changes: ChangesView(forms: receipts.map(\.form))
                case .backup: BackupView()
                }
            }
            .toolbar {
                Button("Your legislators", systemImage: "person.2") { showLegislators = true }
                if !receipts.isEmpty {
                    Menu { addButtons } label: { Label("Add receipt", systemImage: "plus") }
                }
            }
            .overlay {
                if isReading {
                    ProgressView("Reading receipt…").padding(24)
                        .background(.regularMaterial, in: .rect(cornerRadius: 16))
                }
            }
        }
        .onChange(of: scenePhase, initial: true) {
            guard scenePhase == .active else { return }
            addShared()
            ChangeAlerts.refresh(cityID: cityID)
        }
        .onChange(of: receipts.map(\.form), initial: true) { _, forms in
            if RunningTotalStore.save(WidgetTotals(forms)) { WidgetCenter.shared.reloadAllTimelines() }
        }
        .sheet(item: $pending) { pending in
            ReviewView(form: pending.form, doubts: pending.doubts) { form in
                let saved = SavedReceipt(form: form)
                context.insert(saved)
                path = [.receipt(saved)]
                (period, use) = (.all, .all)
                do { try context.save() } catch { notSaved = true }
            }
        }
        .alert("Your changes couldn't be saved", isPresented: $notSaved) { Button("OK") {} } message: { Text("They may be lost when the app closes.") }
        .sheet(isPresented: $showLegislators) { LegislatorsView(forms: receipts.map(\.form)) }
        .fullScreenCover(isPresented: $showGuide) { GuideView() }
        .onAppear {
            #if DEBUG
            if let draft = SampleReceipts.review { pending = Pending(form: ReceiptForm(draft), doubts: draft.doubts); return }
            #endif
            if !guideSeen && receipts.isEmpty { showGuide = true }
        }
        .fullScreenCover(isPresented: $showCamera) {
            DocumentCamera { images in
                showCamera = false
                if !images.isEmpty { read { try await TextScanner.read(images) } }
            }
            .ignoresSafeArea()
        }
        .photosPicker(isPresented: $showPhotos, selection: $photo, matching: .images)
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            read {
                guard let data = try await item.loadTransferable(type: Data.self) else { throw ScanError.unreadable }
                return try await TextScanner.read(data)
            }
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.pdf, .image]) { result in
            read {
                let url = try result.get()
                let allowed = url.startAccessingSecurityScopedResource()
                defer { if allowed { url.stopAccessingSecurityScopedResource() } }
                return try await TextScanner.read(Data(contentsOf: url))
            }
        }
        .alert("Couldn't read the receipt", isPresented: .init(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") {}
        } message: { Text(problem ?? "") }
    }

    private func read(_ load: @escaping () async throws -> ReceiptDraft) {
        isReading = true
        Task {
            defer { isReading = false }
            do {
                let draft = try await load()
                pending = Pending(form: ReceiptForm(draft), doubts: draft.doubts)
            } catch { problem = error.localizedDescription }
        }
    }

    /// Saves receipts that were checked in another app's share sheet.
    private func addShared() {
        #if DEBUG
        if SampleReceipts.isOn { return }
        #endif
        var added: [SavedReceipt] = []
        for waiting in SharedReceipts.all() {
            let saved = SavedReceipt(form: waiting.form)
            context.insert(saved)
            // Keep it waiting unless it was really saved.
            do { try context.save() } catch { context.delete(saved); problem = "A shared receipt couldn't be saved. It will be tried again next time."; return }
            SharedReceipts.remove(waiting)
            added.append(saved)
        }
        if added.count == 1, path.isEmpty, !isBusy { path = added.map(Route.receipt) }
        finishSharing()
    }

    /// Reads a shared file whose share screen was closed before it finished.
    private func finishSharing() {
        Task {
            while SharedFiles.hasAny, SharedFiles.abandoned().isEmpty { try? await Task.sleep(for: .seconds(3)) }
            guard scenePhase == .active, !isBusy, let file = SharedFiles.abandoned().first else { return }
            SharedFiles.remove(file.id)
            read { try await TextScanner.read(file.data) }
        }
    }

    private var isBusy: Bool {
        pending != nil || showCamera || showPhotos || showFiles || showLegislators || showGuide || isReading
    }

    @ViewBuilder private var addButtons: some View {
        if VNDocumentCameraViewController.isSupported {
            Button("Scan receipt", systemImage: "doc.viewfinder") { showCamera = true }
        }
        Button("Choose photo", systemImage: "photo") { showPhotos = true }
        Button("Import file", systemImage: "folder") { showFiles = true }
        Button("Enter by hand", systemImage: "square.and.pencil") { pending = Pending(form: ReceiptForm(), doubts: []) }
    }

    private static let pages = "https://github.com/Fjlehner/TaxWidget-privacy/blob/main/"

    @ViewBuilder private var aboutLinks: some View {
        Link("Troubleshooting", destination: URL(string: Self.pages + "TROUBLESHOOTING.md")!)
        Link("Contact the developer", destination: URL(string: Self.pages + "PRIVACY-iOS.md#contacting-the-developer")!)
        Link("Privacy policy", destination: URL(string: Self.pages + "PRIVACY-iOS.md")!)
    }

    /// Written the way TestFlight shows it, such as 0.1 (2). It can be copied into the feedback form.
    private var version: some View {
        let info = Bundle.main.infoDictionary ?? [:]
        return Text("TaxWidget version \(info["CFBundleShortVersionString"] as? String ?? "?") (\(info["CFBundleVersion"] as? String ?? "?"))")
            .font(.footnote).foregroundStyle(Color(.secondaryLabel)).textSelection(.enabled)
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("See where your tax goes", systemImage: "receipt")
        } description: {
            Text("Add a Colorado receipt to see who got the tax, whether it looks right, and what changed since 2008. You can also share a photo or PDF to TaxWidget from another app. Receipts stay on this iPhone.")
        } actions: {
            VStack(spacing: 12) {
                addButtons
                Button("See upcoming tax changes", systemImage: "calendar") { path = [.changes] }
                Button("Restore a backup", systemImage: "arrow.counterclockwise") { path = [.backup] }
                Group { aboutLinks }.buttonStyle(.borderless).padding(.top, 8)
                version
            }
            .buttonStyle(.bordered)
        }
    }

    private var list: some View {
        let all = receipts.map(\.form), forms = all.used(for: use), shown = receipts.used(for: use).during(period)
        return List {
            if let changes = YearOfChanges(placeID: cityID), !changes.list.isEmpty {
                Section { NavigationLink(value: Route.changes) { NextChangeRow(changes: changes) } }
            }
            Section {
                PeriodPicker(forms: forms, period: $period)
                UsePicker(forms: all, use: $use)
                TotalsView(total: RunningTotal(shown.map(\.form)), period: period, use: use)
                NavigationLink("What each tax cost you", value: Route.taxes(period, use))
                NavigationLink("Month by month", value: Route.months(use))
                NavigationLink("Thank your politicians", value: Route.thanks(use))
            }
            Section("Receipts") {
                ForEach(shown) { ReceiptRow(saved: $0) }
                .onDelete {
                    $0.map { shown[$0] }.forEach(context.delete)
                    do { try context.save() } catch { notSaved = true }
                }
            }
            Section {
                NavigationLink("Back up and restore", value: Route.backup)
                aboutLinks
            } footer: {
                version
            }
        }
        // The last receipt of a month may have been deleted or given another date.
        .onChange(of: all.areBusiness) { _, new in use = use.ifOffered(new) }
        .onChange(of: forms) { _, new in if !new.contains(where: { period.contains($0.date) }) { period = .all } }
    }

    private var cityID: String { YearOfChanges.cityID(chosen: city, forms: receipts.map(\.form)) }
}

struct ReceiptRow: View {
    let saved: SavedReceipt

    var body: some View {
        NavigationLink(value: Route.receipt(saved)) { label(saved.form) }
    }

    private func label(_ form: ReceiptForm) -> some View {
        let result = form.receipt.flatMap { try? taxEngine.breakdown(of: $0) }
        return HStack {
            VStack(alignment: .leading) {
                Text(form.merchant.isEmpty ? "Receipt" : form.merchant)
                Text(marking: form.summary)
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            if result?.verdict == .higher || result?.verdict == .lower {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityLabel("Tax looks off")
            }
            VStack(alignment: .trailing) {
                Text(form.taxAndFeeCents.dollars).monospacedDigit()
                if form.taxIsEstimated == true { Text("Estimated").font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}

/// Tax and fees paid across all receipts, and who received the tax.
struct TotalsView: View {
    let total: RunningTotal
    var period = Period.all
    var use = ReceiptUse.all

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(marking: "\(total.label) on \(use.receipts(total.receiptCount))\(period == .all ? "" : " in \(period.title)")")
                .font(.subheadline).foregroundStyle(.secondary)
            Text(total.totalCents.dollars).font(.largeTitle.bold()).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
        if !total.shares.isEmpty || total.feeCents != 0 { SplitView(shares: total.shares, feeCents: total.feeCents) }
    }
}
