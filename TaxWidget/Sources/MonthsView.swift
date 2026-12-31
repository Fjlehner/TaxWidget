import Charts
import SwiftUI
import TaxEngine

/// Which receipts a total covers, by the date on the receipt.
enum Period: Hashable {
    case all, year(Int), month(Int, Int)

    func contains(_ date: TaxDate?) -> Bool {
        switch self {
        case .all: true
        case .year(let y): date?.year == y
        case .month(let y, let m): date?.year == y && date?.month == m
        }
    }

    var title: String {
        switch self {
        case .all: "All time"
        case .year(let y): String(y)
        case .month(let y, let m): Self.firstDay(y, m).formatted(.dateTime.month(.wide).year())
        }
    }

    static func firstDay(_ year: Int, _ month: Int) -> Date { TaxDate(String(format: "%04d-%02d-01", year, month))!.asDate }

    /// The months and years that have receipts, newest first.
    static func months(_ forms: [ReceiptForm]) -> [Period] {
        Set(forms.compactMap(\.date).map { $0.year * 12 + $0.month - 1 }).sorted(by: >).map { .month($0 / 12, $0 % 12 + 1) }
    }
    static func years(_ forms: [ReceiptForm]) -> [Int] { Set(forms.compactMap { $0.date?.year }).sorted(by: >) }
}

extension [SavedReceipt] {
    func during(_ period: Period) -> [SavedReceipt] { period == .all ? self : filter { period.contains($0.form.date) } }
}

/// Picks the period for the total at the top of the home screen.
struct PeriodPicker: View {
    let forms: [ReceiptForm]
    @Binding var period: Period

    var body: some View {
        Picker("Show", selection: $period) {
            Text(Period.all.title).tag(Period.all)
            Section("Months") { ForEach(Period.months(forms), id: \.self) { Text($0.title).tag($0) } }
            Section("Years") { ForEach(Period.years(forms), id: \.self) { Text(String($0)).tag(Period.year($0)) } }
        }
        .pickerStyle(.menu)
    }
}

/// Picks personal receipts, small business ones or both. It only shows once a receipt is tagged small business.
struct UsePicker: View {
    /// Every receipt, not only the ones now shown.
    let forms: [ReceiptForm]
    @Binding var use: ReceiptUse

    var body: some View {
        let choices = ReceiptUse.choices(forms.areBusiness)
        if !choices.isEmpty {
            Picker("Receipts", selection: $use) { ForEach(choices, id: \.self) { Text($0 == .all ? "Both" : $0.title).tag($0) } }
                .pickerStyle(.menu)
        }
    }
}

/// Tax paid in each month of a year.
struct MonthsView: View {
    let receipts: [SavedReceipt]
    @State var use: ReceiptUse
    @State private var chosenYear: Int?
    @State private var touched: Date?

    private struct Month: Identifiable {
        let number: Int, start: Date, total: RunningTotal
        var id: Int { number }
    }

    var body: some View {
        let all = receipts.map(\.form), forms = all.used(for: use), years = Period.years(forms)
        let year = chosenYear.flatMap { years.contains($0) ? $0 : nil } ?? years.first ?? TaxDate(.now).year
        let months = (1...12).map { m in Month(number: m, start: Period.firstDay(year, m), total: RunningTotal(forms.filter { Period.month(year, m).contains($0.date) })) }
        let paid = months.filter { $0.total.receiptCount > 0 }, undated = forms.filter { $0.date == nil }.count
        List {
            Section {
                UsePicker(forms: all, use: $use)
                if years.count > 1 {
                    Picker("Year", selection: Binding { year } set: { chosenYear = $0; touched = nil }) { ForEach(years, id: \.self) { Text(String($0)).tag($0) } }
                }
                let total = RunningTotal(forms.filter { $0.date?.year == year })
                VStack(alignment: .leading, spacing: 4) {
                    Text(marking: "\(total.label)\(use.onReceipts) in \(String(year))").font(.subheadline).foregroundStyle(.secondary)
                    Text(total.totalCents.dollars).font(.largeTitle.bold()).monospacedDigit()
                }
                .accessibilityElement(children: .combine)
                chart(months).padding(.vertical, 8)
            } footer: {
                Text("By the date on each receipt." + (undated > 0 ? " \(undated == 1 ? "1 receipt has" : "\(undated) receipts have") no date, so \(undated == 1 ? "it's" : "they're") only in the all-time total." : ""))
            }
            Section("Months") {
                ForEach(paid.reversed()) { month in
                    NavigationLink(value: Route.period(.month(year, month.number), use)) {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(month.start.formatted(.dateTime.month(.wide)))
                                Text(use.receipts(month.total.receiptCount)).font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(month.total.totalCents.dollars).monospacedDigit()
                        }
                    }
                }
            }
        }
        .navigationTitle("Month by month").navigationBarTitleDisplayMode(.inline)
        .onChange(of: all.areBusiness) { _, new in use = use.ifOffered(new) }
    }

    /// One bar a month. Only the touched bar, or else the highest, is labeled. The list below has every amount.
    private func chart(_ months: [Month]) -> some View {
        let touchedMonth = touched.map { Calendar(identifier: .gregorian).component(.month, from: $0) }
        let labeled = touchedMonth.flatMap { m in months.first { $0.number == m && $0.total.totalCents > 0 }?.number }
            ?? months.max { $0.total.totalCents < $1.total.totalCents }?.number
        return Chart(months) { month in
            BarMark(x: .value("Month", month.start, unit: .month), y: .value("Paid", Double(month.total.totalCents) / 100), width: .ratio(0.6))
                .clipShape(.rect(topLeadingRadius: 4, topTrailingRadius: 4))
                .foregroundStyle(Color.accentColor.opacity(touchedMonth == nil || labeled == month.number ? 1 : 0.45))
                .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                    if labeled == month.number && month.total.totalCents > 0 { Text(month.total.totalCents.dollars).font(.caption.weight(.semibold)).monospacedDigit() }
                }
                .accessibilityLabel(month.start.formatted(.dateTime.month(.wide))).accessibilityValue(month.total.totalCents.dollars)
        }
        .chartXSelection(value: $touched)
        .chartXAxis { AxisMarks(values: .stride(by: .month)) { AxisValueLabel(format: .dateTime.month(.narrow), centered: true) } }
        .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) { AxisGridLine().foregroundStyle(Color(.separator)); AxisValueLabel(format: .currency(code: "USD").precision(.fractionLength(0...2))) } }
        .frame(height: 180)
    }
}

/// The total and receipts for one month.
struct PeriodView: View {
    let receipts: [SavedReceipt]
    let period: Period
    let use: ReceiptUse

    var body: some View {
        let shown = receipts.used(for: use).during(period)
        List {
            Section {
                TotalsView(total: RunningTotal(shown.map(\.form)), period: period, use: use)
                NavigationLink("What each tax cost you", value: Route.taxes(period, use))
            }
            Section("Receipts") { ForEach(shown) { ReceiptRow(saved: $0) } }
        }
        .navigationTitle(period.title).navigationBarTitleDisplayMode(.inline)
    }
}
