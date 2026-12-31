import SwiftUI
import TaxEngine

/// Previews images of the report, and lets any tax be left unnamed.
struct ShareTaxesView: View {
    let report: TaxReport
    let period: Period
    let use: ReceiptUse
    /// Taxes switched on or off by hand. The rest follow the default: the most expensive few.
    @State private var chosen: [String: Bool] = [:]
    @Environment(\.dismiss) private var dismiss

    private static let usual = 6

    var body: some View {
        let added = report.paid.added, usual = Set(added.prefix(Self.usual).map(\.id))
        let named = added.filter { chosen[$0.id] ?? usual.contains($0.id) }
        NavigationStack {
            List {
                Section {
                    ShareableCards(title: "What taxes cost \(use.payer)", lines: [], note: "The names of cities and counties hint at where you live or shop. The images never show stores, dates or items.") { _ in
                        TaxesCard.set(report: report, named: named, period: period, use: use)
                    }
                    .frame(maxWidth: .infinity)
                }
                .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                if !added.isEmpty {
                    Section {
                        ForEach(added) { line in
                            Toggle(isOn: Binding { chosen[line.id] ?? usual.contains(line.id) } set: { chosen[line.id] = $0 }) {
                                Text(marking: line.title)
                                Text(line.cents.signedDollars).monospacedDigit()
                            }
                        }
                    } header: { Text("Named on the images") } footer: {
                        Text("Anything you turn off is counted under other changes, so the images still add up.")
                    }
                }
            }
            .navigationTitle("Share the report").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

struct TaxesCard: View {
    let report: TaxReport
    let named: [PaidByTax.Line]
    let period: Period
    let use: ReceiptUse
    /// 0 is the total, which adds up by itself. The rest name the taxes added since the start year.
    let page: Int

    private static let taxesPerPage = 3

    private let gold = Color.thanksGold

    /// How long the receipts cover, without giving a date.
    private var span: String {
        switch period {
        case .all: ""
        case .year: " in one year"
        case .month: " in one month"
        }
    }

    static func set(report: TaxReport, named: [PaidByTax.Line], period: Period, use: ReceiptUse) -> [TaxesCard] {
        (0...named.pages(ofAtMost: taxesPerPage).count).map { TaxesCard(report: report, named: named, period: period, use: use, page: $0) }
    }

    var body: some View {
        let pages = named.pages(ofAtMost: Self.taxesPerPage), number = pages.isEmpty ? nil : "\(page + 1) of \(pages.count + 1)"
        VStack(alignment: .leading, spacing: 0) {
            if page == 0 { total } else { taxes(pages[page - 1], isLast: page == pages.count) }
            Spacer(minLength: 8)
            Text("Sales tax amounts are calculated from published rates.").font(.system(size: 11)).foregroundStyle(.white.opacity(0.75))
            Rectangle().fill(.white.opacity(0.35)).frame(height: 1).padding(.vertical, 9)
            CardSignature(page: number)
        }
        .modifier(CardFrame())
    }

    @ViewBuilder private var total: some View {
        let paid = report.paid
        let centers = paid.centers.reduce(0) { $0 + $1.cents }, older = paid.older.reduce(0) { $0 + $1.cents }
        HStack(alignment: .top) {
            Text("What Colorado taxes cost \(use.payer)").font(.system(size: 29, weight: .bold)).fixedSize(horizontal: false, vertical: true)
            Spacer()
            CardLogo()
        }
        Text(report.total.totalCents.dollars).font(.system(size: 60, weight: .heavy)).foregroundStyle(gold).minimumScaleFactor(0.5).lineLimit(1).padding(.top, 6)
        Text("on \(use.receipts(report.total.receiptCount))\(span)").font(.system(size: 17, weight: .semibold))
        Spacer(minLength: 8)
        VStack(alignment: .leading, spacing: 10) {
            if paid.addedCents != 0 { row("Taxes added since \(TaxReport.start)", paid.addedCents, isBold: true) }
            if centers != 0 { row("Shopping center charges", centers) }
            if older != 0 { row("Older sales tax rates", older) }
            if report.unsorted != 0 { row("Not broken down", report.unsorted) }
        }
    }

    @ViewBuilder private func taxes(_ lines: [PaidByTax.Line], isLast: Bool) -> some View {
        let others = report.paid.addedCents - named.reduce(0) { $0 + $1.cents }, hidden = report.paid.added.count - named.count
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Colorado taxes added since \(TaxReport.start)").font(.system(size: 22, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                Text("What they cost \(use.payer)\(span)").font(.system(size: 15))
            }
            Spacer()
            CardLogo()
        }
        Spacer(minLength: 8)
        VStack(alignment: .leading, spacing: 12) {
            ForEach(lines) { line in
                row(line.title, line.cents, detail: line.law.flatMap { taxEngine.rules.decision(for: $0.reason) }.map(decided), isBold: true)
            }
            if isLast && hidden > 0 { row("\(hidden) other \(hidden == 1 ? "change" : "changes") since \(TaxReport.start)", others) }
        }
    }

    private func row(_ name: String, _ cents: Int, detail: String? = nil, isBold: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(marking: name).font(.system(size: 17, weight: isBold ? .bold : .regular))
                if let detail { Text(detail).font(.system(size: 13)).foregroundStyle(.white.opacity(0.8)) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Text(cents.signedDollars).font(.system(size: 17, weight: isBold ? .bold : .regular)).monospacedDigit().foregroundStyle(isBold ? gold : .white)
        }
    }

    /// Who decided on it, in a few words.
    private func decided(_ decision: Decision) -> String {
        guard decision.kind == .legislature else { return "Approved by voters" }
        return "\(decision.name), passed by the legislature" + (decision.yesHundredths == nil ? "" : ", then approved by voters")
    }
}
