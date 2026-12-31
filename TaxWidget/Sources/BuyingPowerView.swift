import SwiftUI
import TaxEngine

/// How much of $100 inflation has taken since a year. Kept apart from the tax amounts.
struct BuyingPowerView: View {
    let power: BuyingPower

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Buying power \(power.lostCents < 0 ? "gained" : "lost") on $100").font(.subheadline).foregroundStyle(.secondary)
                Text((power.lostCents < 0 ? "+" : "−") + abs(power.lostCents).dollars).font(.title.bold()).monospacedDigit()
                Text("$100 in \(power.to.monthAndYear) bought what \(power.worthCents.dollars) did in \(power.from.monthAndYear).").font(.subheadline)
                Text("National inflation, separate from the tax changes.").font(.subheadline).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            if let index = taxEngine.rules.priceIndex, let url = URL(string: index.source) {
                Link("Source: \(index.publisher)", destination: url).font(.subheadline).buttonStyle(.borderless)
            }
        }
    }
}

extension TaxDate {
    /// Such as "Nov 2008".
    var monthAndYear: String { asDate.formatted(.dateTime.month(.abbreviated).year()) }
}
