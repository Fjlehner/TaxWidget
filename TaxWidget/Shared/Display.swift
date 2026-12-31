import SwiftUI
import TaxEngine

// Used by both the app and the Home Screen widget.

extension Text {
    /// Strikes out the word "fee" and adds "tax", unless it is part of an official name.
    init(marking text: String) {
        self.init(FeeWording.parts(of: text).reduce(into: AttributedString()) { result, part in
            var piece = AttributedString(part.text)
            if part.isStruck { piece.strikethroughStyle = .single }
            result += piece
        })
    }
}

extension Int {
    /// Cents as dollars, such as "$1,234.56".
    var dollars: String { (Decimal(self) / 100).formatted(.currency(code: "USD").locale(Locale(identifier: "en_US"))) }
}

/// A bar showing each recipient's part, with a list underneath.
struct SplitView: View {
    let shares: [TaxShare]
    var feeCents = 0

    var body: some View {
        let total = shares.reduce(feeCents) { $0 + $1.cents }
        if total > 0 {
            SplitBar(shares: shares, feeCents: feeCents).frame(height: 16)
        }
        ForEach(shares, id: \.jurisdictionID) { share in
            HStack {
                Circle().fill(share.color).frame(width: 10, height: 10).accessibilityHidden(true)
                Text(share.name)
                Spacer()
                Text(share.cents.dollars).monospacedDigit()
            }
            .accessibilityElement(children: .combine)
        }
        if feeCents != 0 {
            HStack {
                Circle().fill(Color.fees).frame(width: 10, height: 10).accessibilityHidden(true)
                Text(marking: "Fees")
                Spacer()
                Text(feeCents.dollars).monospacedDigit()
            }
            .accessibilityElement(children: .combine)
        }
        if shares.isEmpty && feeCents == 0 { Text("No tax to split.").foregroundStyle(.secondary) }
    }
}

struct SplitBar: View {
    let shares: [TaxShare]
    var feeCents = 0

    var body: some View {
        let parts = shares.map { ($0.color, $0.cents) } + (feeCents > 0 ? [(Color.fees, feeCents)] : [])
        let total = parts.reduce(0) { $0 + $1.1 }
        GeometryReader { space in
            HStack(spacing: 2) {
                ForEach(parts.indices, id: \.self) { i in
                    Rectangle().fill(parts[i].0)
                        .frame(width: max(2, (space.size.width - 2 * CGFloat(parts.count - 1)) * CGFloat(parts[i].1) / CGFloat(max(total, 1))))
                }
            }
        }
        .clipShape(.capsule).accessibilityHidden(true)
    }
}

extension Color {
    static let fees = Color.yellow
}

/// Names what a total covers. "Fees" appears only when there are some.
func chargesLabel(hasExcise: Bool, hasFees: Bool, hasDriverSupport: Bool, hasOther: Bool) -> String {
    let parts = [hasExcise ? "taxes" : "sales tax"] + (hasFees ? ["fees"] : []) + (hasDriverSupport ? ["DSO funding"] : []) + (hasOther ? ["state charges"] : [])
    return parts.count > 1 ? parts.dropLast().joined(separator: ", ") + " and " + parts[parts.count - 1] : parts[0]
}

extension RunningTotal {
    var label: String {
        let text = chargesLabel(hasExcise: shares.contains { $0.jurisdictionID == FeeCheck.exciseID || FuelTax.shareIDs.contains($0.jurisdictionID) }, hasFees: feeCents != 0,
                                hasDriverSupport: shares.contains { $0.jurisdictionID == FeeCheck.driverSupportID },
                                hasOther: shares.contains { FeeCheck.otherChargeIDs.contains($0.jurisdictionID) })
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

extension TaxShare {
    var color: Color {
        switch kind {
        case .state where jurisdictionID == FeeCheck.exciseID: .red
        case .state where jurisdictionID == FeeCheck.driverSupportID || FeeCheck.otherChargeIDs.contains(jurisdictionID): .brown
        case .state where FuelTax.shareIDs.contains(jurisdictionID): jurisdictionID == "co-fuel-tax" ? .blue : jurisdictionID == "us-fuel-tax" ? .gray : .green
        case .state: .indigo
        case .county: .orange
        case .city: .teal
        case .specialDistrict: ["rtd": .pink, "pprta": .pink, "scfd": .purple, "football-stadium": .brown, "rfta-aspen": .pink, "aspen-fire": .green, "west-metro-fire": .green, "early-childhood": .purple][jurisdictionID] ?? .gray
        }
    }
}
