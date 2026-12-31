import AppIntents
import SwiftUI
import TaxEngine
import WidgetKit

/// Chosen by touching and holding the widget, then Edit Widget.
/// Saved as text: on iOS 26.5 a choice declared as an AppEnum is saved, but the widget is handed the default instead.
enum WidgetPeriod: String, CaseIterable {
    case all = "All time", month = "This month", year = "This year"

    /// Versions before this one saved the short names.
    init(saved: String?) {
        self = switch saved { case "month": .month; case "year": .year; default: saved.flatMap(Self.init(rawValue:)) ?? .all }
    }

    struct Options: DynamicOptionsProvider {
        func results() async throws -> [String] { WidgetPeriod.allCases.map(\.rawValue) }
        func defaultResult() async -> String? { WidgetPeriod.all.rawValue }
    }
}

enum WidgetReceipts {
    static func use(_ saved: String?) -> ReceiptUse { [.personal, .business].first { $0.title == saved } ?? .all }

    struct Options: DynamicOptionsProvider {
        func results() async throws -> [String] { ["Both", ReceiptUse.personal.title, ReceiptUse.business.title] }
        func defaultResult() async -> String? { "Both" }
    }
}

struct TotalIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Tax total"
    static let description = IntentDescription("Choose which receipts the total covers.")
    // A widget added before there was a choice keeps showing the all-time total.
    @Parameter(title: "Show", optionsProvider: WidgetPeriod.Options()) var period: String?
    @Parameter(title: "Receipts", optionsProvider: WidgetReceipts.Options()) var receipts: String?
}

@main
struct RunningTotalWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "RunningTotal", intent: TotalIntent.self, provider: Provider()) { entry in
            RunningTotalView(total: entry.total, title: entry.title, use: entry.use).containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Tax total")
        .description("The tax on your receipts this month, this year or in all, and who got it.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct Entry: TimelineEntry {
    let date: Date
    /// Nil when the app hasn't saved any totals.
    let total: RunningTotal?
    /// Such as "December". Nil for all time.
    let title: String?
    let use: ReceiptUse

    init(_ saved: WidgetTotals?, _ period: WidgetPeriod, _ use: ReceiptUse = .all, at date: Date) {
        self.date = date
        self.use = use
        let totals = saved?.only(use)
        let keys = WidgetTotals.keys(date)
        switch period {
        case .all: (total, title) = (totals?.all, nil)
        case .month: (total, title) = (totals.map { $0.periods[keys.month] ?? RunningTotal() }, date.formatted(.dateTime.month(.wide)))
        case .year: (total, title) = (totals.map { $0.periods[keys.year] ?? RunningTotal() }, keys.year)
        }
    }
}

struct Provider: AppIntentTimelineProvider {
    /// Made-up numbers for the widget gallery, used only before there are any receipts.
    private static let sample = RunningTotal(receiptCount: 3, totalCents: 1_240, feeCents: 62, shares: [
        TaxShare(jurisdictionID: "co", name: "State of Colorado", kind: .state, cents: 540),
        TaxShare(jurisdictionID: "city", name: "City", kind: .city, cents: 480),
        TaxShare(jurisdictionID: "county", name: "County", kind: .county, cents: 158),
    ])

    func placeholder(in context: Context) -> Entry { Entry(WidgetTotals(all: Self.sample), .all, at: .now) }

    func snapshot(for intent: TotalIntent, in context: Context) async -> Entry {
        let saved = RunningTotalStore.load(), period = WidgetPeriod(saved: intent.period), use = WidgetReceipts.use(intent.receipts)
        let isEmpty = (saved?.all.receiptCount ?? 0) == 0
        return context.isPreview && isEmpty ? placeholder(in: context) : Entry(saved, period, use, at: .now)
    }

    /// The app reloads the widget whenever a receipt changes, so it only has to move on when a new month starts.
    func timeline(for intent: TotalIntent, in context: Context) async -> Timeline<Entry> {
        let saved = RunningTotalStore.load(), now = Date.now
        let period = WidgetPeriod(saved: intent.period), use = WidgetReceipts.use(intent.receipts)
        guard period != .all, let next = Calendar(identifier: .gregorian).dateInterval(of: .month, for: now)?.end else {
            return Timeline(entries: [Entry(saved, period, use, at: now)], policy: .never)
        }
        return Timeline(entries: [Entry(saved, period, use, at: now), Entry(saved, period, use, at: next)], policy: .atEnd)
    }
}

struct RunningTotalView: View {
    let total: RunningTotal?
    let title: String?
    var use = ReceiptUse.all
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let total, total.receiptCount > 0 {
            if family == .systemSmall { summary(total) } else {
                HStack(spacing: 16) {
                    summary(total).frame(maxWidth: 118)
                    recipients(total).frame(maxWidth: .infinity)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "receipt").font(.title2).foregroundStyle(.secondary).accessibilityHidden(true)
                Text(total == nil ? "Open TaxWidget to load your total." : title.map { "No \(use == .all ? "" : use.title.lowercased() + " ")receipts from \($0) yet." } ?? (use == .all ? "Add a receipt to see your running total." : "No \(use.title.lowercased()) receipts yet."))
                    .font(.subheadline)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private func summary(_ total: RunningTotal) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let title { Text(title).font(.caption.bold()) }
            Text(marking: total.label).font(.caption).foregroundStyle(.secondary)
            Text(total.totalCents.dollars).font(.title.bold()).monospacedDigit().minimumScaleFactor(0.5).lineLimit(1).widgetAccentable()
            Spacer(minLength: 0)
            if !total.shares.isEmpty || total.feeCents > 0 { SplitBar(shares: total.shares, feeCents: total.feeCents).frame(height: 10) }
            Text(use.receipts(total.receiptCount)).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// The largest recipients, with any others added together so the rows still cover all the sales tax.
    private func recipients(_ total: RunningTotal) -> some View {
        let shown = total.shares.count > 4 ? 3 : 4
        let rest = total.shares.dropFirst(shown).reduce(0) { $0 + $1.cents }
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(total.shares.prefix(shown), id: \.jurisdictionID) { row(Text($0.name), $0.cents, $0.color) }
            if rest != 0 { row(Text("Others"), rest, .gray) }
            if total.feeCents != 0 { row(Text(marking: "Fees"), total.feeCents, .fees) }
        }
        .font(.caption)
    }

    private func row(_ name: Text, _ cents: Int, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
            name.lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            Text(cents.dollars).monospacedDigit().layoutPriority(1)
        }
        .accessibilityElement(children: .combine)
    }
}
