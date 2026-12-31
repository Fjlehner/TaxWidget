import SwiftUI
import TaxEngine

/// The amounts behind the report and its image.
struct TaxReport {
    let total: RunningTotal
    let paid: PaidByTax
    /// Tax that couldn't be tied to a law, and how many receipts it's from.
    let unsorted: Int, unsortedCount: Int

    init(_ forms: [ReceiptForm]) {
        total = RunningTotal(forms)
        paid = taxEngine.paidByTax(on: forms.compactMap(\.receipt))
        // Receipts missing a date, city or tax can't be split at all, but their charges are still in the total.
        let unread = forms.filter { $0.receipt == nil && $0.taxAndFeeCents != 0 }
        unsorted = paid.unsortedCents + unread.reduce(0) { $0 + $1.taxAndFeeCents }
        unsortedCount = paid.unsortedReceipts + unread.count
    }

    static var start: String { String(taxEngine.rules.coverageFrom.year) }

    /// "At least" when older increases can't be separated, or some tax couldn't be sorted.
    var addedText: String {
        let hasGaps = unsorted != 0 || paid.older.contains { $0.from.map { $0 > taxEngine.rules.coverageFrom } ?? false }
        return "\(hasGaps ? "At least " : "")\(paid.addedCents.dollars)"
    }
}

extension PaidByTax.Line {
    var title: String { officialName ?? law?.reason.heading ?? "A change by \(charger ?? "a government")" }
}

extension Int {
    /// Dollars with a minus sign for a change that lowered the tax.
    var signedDollars: String { (self < 0 ? "−" : "") + abs(self).dollars }
}

/// What each tax has cost across receipts, with the law behind it and who voted for it.
struct TaxesView: View {
    let forms: [ReceiptForm]
    @State var period: Period
    @State var use: ReceiptUse
    @State private var isSharing = false

    var body: some View {
        let used = forms.used(for: use), shown = used.filter { period == .all || period.contains($0.date) }
        let report = TaxReport(shown), total = report.total, paid = report.paid, unsorted = report.unsorted, unsortedCount = report.unsortedCount
        let start = TaxReport.start
        List {
            Section {
                PeriodPicker(forms: used, period: $period)
                UsePicker(forms: forms, use: $use)
                VStack(alignment: .leading, spacing: 4) {
                    Text(marking: "\(total.label)\(use.onReceipts)\(period == .all ? "" : " in \(period.title)")").font(.subheadline).foregroundStyle(.secondary)
                    Text(total.totalCents.dollars).font(.largeTitle.bold()).monospacedDigit()
                    if paid.addedCents > 0 { Text("\(report.addedText) of it comes from taxes added since \(start).") }
                }
                .accessibilityElement(children: .combine)
                if total.totalCents > 0 { Button("Share as images", systemImage: "square.and.arrow.up") { isSharing = true } }
            }
            if !paid.added.isEmpty {
                Section { ForEach(paid.added) { TaxLineRow(line: $0) } } header: { Text("Added since \(start)") } footer: {
                    Text("The most expensive first. Sales tax amounts are calculated from the rates on each receipt's date.")
                }
            }
            if !paid.centers.isEmpty {
                Section {
                    ForEach(paid.centers) { line in row(Text(marking: line.officialName ?? line.id), line.cents) }
                } header: { Text("Shopping center charges") } footer: { Text("Added by the shopping center, not by a tax law in this app.") }
            }
            // Records for some places begin later, so their rates are kept apart.
            ForEach(Set(paid.older.compactMap(\.from)).sorted(), id: \.self) { from in
                Section {
                    ForEach(paid.older.filter { $0.from == from }) { line in row(Text(line.charger ?? line.id), line.cents) }
                } header: {
                    Text(from > taxEngine.rules.coverageFrom ? "Rates before \(from.short)" : "Older rates")
                } footer: {
                    Text(from > taxEngine.rules.coverageFrom
                         ? "The app's records for these cities or shopping centers begin \(from.short), so any earlier increases are included here."
                         : "What the tax rates already in place at the start of \(start), when the app's records begin, still cost you.")
                }
            }
            if unsorted != 0 {
                Section {
                    row(Text("Not broken down"), unsorted)
                } footer: {
                    Text("From \(unsortedCount) \(unsortedCount == 1 ? "receipt" : "receipts") with no date or city, or with sales tax that doesn't clearly match the rates.")
                }
            }
        }
        .sheet(isPresented: $isSharing) { ShareTaxesView(report: report, period: period, use: use) }
        .navigationTitle("What each tax cost you").navigationBarTitleDisplayMode(.inline)
        .onChange(of: forms.areBusiness) { _, new in use = use.ifOffered(new) }
        .onChange(of: used) { _, new in if !new.contains(where: { period.contains($0.date) }) { period = .all } }
    }

    private func row(_ name: Text, _ cents: Int) -> some View {
        LabeledContent { Text(cents.dollars).monospacedDigit() } label: { name }
    }
}

/// One tax: what it cost, then the law, its alleged purpose and the votes.
private struct TaxLineRow: View {
    let line: PaidByTax.Line

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(marking: line.title).font(.headline)
                Spacer()
                Text(line.cents.signedDollars).font(.headline).monospacedDigit()
            }
            .accessibilityElement(children: .combine)
            if line.cents < 0 { Text("This change lowered your tax.").font(.subheadline).foregroundStyle(.secondary) }
            if let law = line.law { ChargeLawView(law: law, paidCents: 0) }
            else { Text("\(line.from.map { "Since \($0.short). " } ?? "")Reason not confirmed.").font(.subheadline) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
