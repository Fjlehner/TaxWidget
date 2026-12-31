import SwiftUI
import TaxEngine

/// Who charges sales tax in a place, how much, and what the state says each one leaves out.
struct LocalTaxesView: View {
    let place: Place
    let date: TaxDate

    var body: some View {
        let taxes = taxEngine.taxes(in: place.id, on: date)
        let used = Set(taxes.flatMap { $0.exemptions ?? [] }.map(\.letter))
        List {
            Section {
                ForEach(taxes, id: \.id) { tax in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(tax.name).fontWeight(.medium)
                            Spacer()
                            Text(tax.rateText).monospacedDigit()
                        }
                        Text(tax.exemptionText).font(.subheadline).foregroundStyle(.secondary)
                        if tax.isUnconfirmed { Text("The rate isn't confirmed for this date.").font(.subheadline).foregroundStyle(.secondary) }
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: { Text("On \(date.short)") } footer: { if let note = place.areaNote { Text(marking: note) } }
            Section {
                ForEach((taxEngine.rules.exemptionLabels ?? []).filter { used.contains($0.letter) }, id: \.letter) { label in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(label.letter).font(.headline).frame(minWidth: 20)
                        Text(label.label)
                    }
                    .accessibilityElement(children: .combine)
                }
                if let url = URL(string: TaxRules.exemptionSource) { Link("Source", destination: url).font(.footnote) }
            } header: { Text("Exemption letters") } footer: { Text(TaxRules.exemptionNote) }
        }
        .navigationTitle("Taxes in \(place.name)").navigationBarTitleDisplayMode(.inline)
    }
}
