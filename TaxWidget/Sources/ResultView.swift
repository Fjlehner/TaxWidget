import SwiftUI
import TaxEngine

struct ResultView: View {
    @Bindable var saved: SavedReceipt
    @Environment(\.modelContext) private var context
    @State private var isEditing = false
    @State private var couldNotSave = false
    @State private var year: Int?

    var body: some View {
        List {
            if let receipt = saved.form.receipt {
                switch Result(catching: { try taxEngine.breakdown(of: receipt) }) {
                case .success(let result):
                    summary(result)
                    ForEach(taxEngine.stateTaxStarting(after: receipt), id: \.category) { taxStart($0) }
                    whoGotIt(result)
                    if let printed = taxEngine.printedTaxes(saved.form.printedTaxes, in: receipt) { printedTaxes(printed) }
                    let excise = result.fees.filter { $0.id == FeeCheck.exciseID }, support = result.fees.filter { $0.id == FeeCheck.driverSupportID }
                    let other = result.fees.filter { FeeCheck.otherChargeIDs.contains($0.id) }
                    let official = result.fees.filter { ![FeeCheck.exciseID, FeeCheck.driverSupportID].contains($0.id) && !FeeCheck.otherChargeIDs.contains($0.id) }
                    if !excise.isEmpty { charges(excise, "Excise tax", "This tax is charged separately from sales tax.", on: receipt) }
                    let hidden = taxEngine.hiddenTaxes(in: receipt)
                    let fuel = saved.form.fuelCharges
                    if !fuel.isEmpty { fuelSection(fuel, gallons: receipt.lines.reduce(0) { $0 + ($1.gallonThousandths ?? 0) }) }
                    ForEach(hidden, id: \.tax.id) { HiddenTaxSection(tax: $0.tax, priceCents: $0.priceCents, date: receipt.date) }
                    let named = taxEngine.namedTaxes(in: receipt)
                    if !named.isEmpty { namedTaxes(named) }
                    if !official.isEmpty { charges(official, "Fees", "Fees are charged separately from sales tax.", on: receipt) }
                    if !support.isEmpty { charges(support, "DSO funding", "The state calls this \"DSO Funding\", paid by ride companies as \"TNC Contributions\". It is charged separately from sales tax.", on: receipt) }
                    if !other.isEmpty { charges(other, "State charges", "State law calls these a charge, surcharge, assessment or tax. They are charged separately from sales tax.", on: receipt) }
                    HistorySection(receipt: receipt, year: $year, votesShown: Set((result.fees.map(\.id) + hidden.map(\.tax.id) + fuel.map(\.id)).compactMap { taxEngine.rules.law(behind: $0, on: receipt.date)?.reason.decision } + named.flatMap(\.laws).compactMap(\.reason.decision)))
                    notes(result)
                case .failure(let error):
                    ContentUnavailableView("Can't work this one out", systemImage: "questionmark.circle", description: Text(explain(error)))
                }
            }
        }
        .environment(\.isBusinessReceipt, saved.form.isBusiness == true)
        .navigationTitle(saved.form.merchant.isEmpty ? "Receipt" : saved.form.merchant)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Edit") { isEditing = true } }
        .sheet(isPresented: $isEditing) { ReviewView(form: saved.form, doubts: []) { form in
                saved.form = form
                // The automatic save comes later, and is lost if the app closes first.
                do { try context.save() } catch { couldNotSave = true }
            }
        }
        .alert("Your changes couldn't be saved", isPresented: $couldNotSave) { Button("OK") {} } message: { Text("They may be lost when the app closes. Try editing the receipt again.") }
    }

    private var isEstimated: Bool { saved.form.taxIsEstimated == true }

    private var charges: String { chargesLabel(hasExcise: saved.form.exciseCents != 0 || saved.form.fuelCharges.contains { $0.kind != .fee }, hasFees: saved.form.allFeeCents != 0 || saved.form.fuelCharges.contains { $0.kind == .fee },
                                              hasDriverSupport: saved.form.driverSupportCents != 0, hasOther: saved.form.otherChargeCents != 0) }

    private func summary(_ r: TaxBreakdown) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(marking: saved.form.summary)
                    .font(.subheadline).foregroundStyle(.secondary)
                Text(saved.form.taxAndFeeCents.dollars).font(.largeTitle.bold()).monospacedDigit()
                Text(marking: charges + (saved.form.totalCents.map { ", out of \($0.dollars) paid" } ?? (saved.form.subtotalCents == 0 ? "" : " on \(saved.form.subtotalCents.dollars)")))
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            LabeledContent(isEstimated ? "Sales tax, estimated" : "Sales tax") { Text(r.printedTaxCents.dollars).monospacedDigit() }
            let fuel = saved.form.fuelCharges.reduce(0) { $0 + $1.cents }
            if fuel != 0 { LabeledContent { Text(fuel.dollars).monospacedDigit() } label: { Text(marking: "Taxes and fees in the fuel price") } }
            if saved.form.exciseCents != 0 { LabeledContent(taxEngine.rules.name(of: FeeCheck.exciseID)) { Text(saved.form.exciseCents.dollars).monospacedDigit() } }
            if saved.form.allFeeCents != 0 { LabeledContent { Text(saved.form.allFeeCents.dollars).monospacedDigit() } label: { Text(marking: "Fees") } }
            if saved.form.driverSupportCents != 0 { LabeledContent(taxEngine.rules.name(of: FeeCheck.driverSupportID)) { Text(saved.form.driverSupportCents.dollars).monospacedDigit() } }
            if saved.form.otherChargeCents != 0 { LabeledContent("State charges") { Text(saved.form.otherChargeCents.dollars).monospacedDigit() } }
            if let receipt = saved.form.receipt {
                ForEach(taxEngine.hiddenTaxes(in: receipt), id: \.tax.id) { LabeledContent($0.tax.name, value: $0.tax.jurisdiction == nil ? "Hidden in the price" : "Not counted") }
            }
            let isOff = r.verdict == .higher || r.verdict == .lower
            let (symbol, color): (String, Color) = isEstimated ? ("questionmark.circle.fill", .secondary)
                : r.verdict == .matches ? ("checkmark.circle.fill", .green) : isOff ? ("exclamationmark.triangle.fill", .orange) : ("questionmark.circle.fill", .secondary)
            Label { Text(verdict(r)) } icon: { Image(systemName: symbol).foregroundStyle(color) }
        }
    }

    /// A tax that isn't on this receipt but will be on the next one.
    private func taxStart(_ start: TaxStart) -> some View {
        Section {
            LabeledContent {
                Text("+" + start.cents.dollars).monospacedDigit().foregroundStyle(.orange)
            } label: {
                Text("The same purchase from \(start.from.short)")
                Text(start.detail(price: start.priceCents.dollars))
            }
            Text(start.explanation).font(.subheadline)
            if let url = URL(string: start.source) { Link("The state's guide", destination: url).font(.subheadline) }
            ChargeLawView(law: .init(from: nil, reason: start.reason, note: nil, explainedBy: nil), paidCents: 0)
        } header: { Text(start.title) } footer: { Text(TaxStart.footer) }
    }

    private func whoGotIt(_ r: TaxBreakdown) -> some View {
        Section {
            if r.printedTaxCents == 0 && r.shares.isEmpty { Text(saved.form.receipt?.isOnlyFuel == true ? "None was charged. Fuel is taxed by the gallon instead." : "No sales tax was charged.").foregroundStyle(.secondary) } else { SplitView(shares: r.shares) }
            if r.unattributedCents != 0 {
                LabeledContent(r.unattributedCents > 0 ? "Not explained" : "Less than expected") {
                    Text(r.unattributedCents.dollars).monospacedDigit()
                }
                .foregroundStyle(.orange)
            }
            let food = r.groceryShares.reduce(0) { $0 + $1.cents }
            if food > 0 {
                LabeledContent {
                    Text(food.dollars).monospacedDigit()
                } label: {
                    Text("Tax on groceries")
                    Text("Included above. Charged by \(r.groceryShares.map(\.name).formatted(.list(type: .and))).")
                }
            }
        } header: { Text("Who got the sales tax") } footer: {
            if r.printedTaxCents != 0 { Text("\(isEstimated ? "The receipt doesn't show the sales tax, so it is estimated." : "The sales tax comes from the receipt.") The split is calculated from the rates on that date.") }
        }
    }

    /// The receipt's own tax lines, such as Tax A and Tax B.
    private func printedTaxes(_ printed: PrintedTaxes) -> some View {
        Section {
            ForEach(Array(printed.lines.enumerated()), id: \.offset) { _, line in
                LabeledContent {
                    Text(line.tax.cents.dollars).monospacedDigit()
                } label: {
                    Text(line.tax.nameAndRate)
                    if let detail = line.detail { Text(detail) }
                }
            }
            if let why = printed.explanation { Text(why).font(.subheadline) }
        } header: { Text("The sales tax lines on the receipt") } footer: { Text(PrintedTaxes.footer) }
    }

    /// Each charge in the pump price, with the law behind it.
    private func fuelSection(_ charges: [FuelCharge], gallons: Int) -> some View {
        Section {
            ForEach(charges, id: \.id) { charge in
                LabeledContent {
                    Text(charge.cents.dollars).monospacedDigit()
                } label: {
                    Text(marking: charge.name)
                    Text("\(charge.perGallon.map(FuelCharge.rate).formatted(.list(type: .and))) a gallon")
                }
                if let law = taxEngine.rules.law(behind: charge.id) { ChargeLawView(law: law, paidCents: charge.cents) }
            }
        } header: { Text("Hidden in the fuel price") } footer: {
            Text("Worked out from \(FuelCharge.gallons(gallons)) gallons and the rates on that date. Fuel suppliers pay these, and the pump price covers them.")
        }
    }

    private func charges(_ fees: [FeeCheck], _ title: String, _ footer: String, on receipt: Receipt) -> some View {
        Section {
            ForEach(fees, id: \.id) { fee in
                LabeledContent {
                    Text((fee.printedCents ?? 0).dollars).monospacedDigit()
                } label: {
                    Text(marking: fee.name)
                    switch fee.status {
                    case .matches: Text("Matches the expected amount" + (fee.basis.map { ": \($0)" } ?? ""))
                    case .higher, .lower: Text("Expected \((fee.expectedCents ?? 0).dollars)")
                    case .notShown: Text("Not on the receipt. The seller may have paid it.")
                    case .notChecked: Text("No amount to check against")
                    }
                }
                if let law = taxEngine.rules.law(behind: fee.id, on: receipt.date) { ChargeLawView(law: law, paidCents: paid(fee, on: receipt)) }
            }
        } header: { Text(marking: title) } footer: { Text(marking: footer) }
    }

    private func namedTaxes(_ taxes: [TaxEngine.NamedTax]) -> some View {
        Section {
            ForEach(Array(taxes.enumerated()), id: \.offset) { _, tax in
                let rate = (Double(tax.ratePer100k) / 100_000).formatted(.percent.precision(.fractionLength(0...2)))
                LabeledContent {
                    Text(tax.cents.dollars).monospacedDigit()
                } label: {
                    Text(tax.name)
                    Text("\(rate) of \(tax.priceCents.dollars), charged by \(taxEngine.rules.name(of: tax.jurisdictionID))")
                }
                ForEach(Array(tax.laws.enumerated()), id: \.offset) { _, law in ChargeLawView(law: law, paidCents: 0) }
            }
        } header: { Text("Special taxes in the sales tax") } footer: {
            Text("Already counted in the sales tax above. Calculated from the rates on that date.")
        }
    }

    /// What the shopper paid because of the charge, with any sales tax added on top of the ammunition tax.
    private func paid(_ fee: FeeCheck, on receipt: Receipt) -> Int {
        guard fee.id == FeeCheck.exciseID, let start = taxEngine.exciseTax(on: receipt.date)?.from.yearsEarlier(1), let before = try? taxEngine.compare(receipt, to: start),
              let law = taxEngine.rules.law(behind: fee.id)?.reason.decision else { return taxEngine.centsFromLaw(fee.printedCents ?? 0, for: fee.id, on: receipt.date) }
        return before.paidIncreases(on: receipt)[law] ?? fee.printedCents ?? 0
    }

    @ViewBuilder private func notes(_ r: TaxBreakdown) -> some View {
        if !r.unverifiedItems.isEmpty || !r.weakRates.isEmpty {
            Section("Less certain") {
                ForEach(Array(r.unverifiedItems.enumerated()), id: \.offset) { _, item in
                    Text("How \(taxEngine.rules.name(of: item.jurisdictionID)) treats \(item.category == .ride ? "rides" : item.category.title.lowercased()) isn't confirmed.")
                }
                ForEach(r.weakRates, id: \.jurisdictionID) { rate in
                    Text("The rate for \(taxEngine.rules.name(of: rate.jurisdictionID)) \(rate.confidence == .secondary ? "comes from a secondary source" : "isn't confirmed for this date").")
                }
            }
            .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private func verdict(_ r: TaxBreakdown) -> String {
        let rules = taxEngine.rules
        if isEstimated { return "The receipt doesn't show the sales tax, so this is an estimate from that day's rates." }
        switch r.verdict {
        case .matches: return "The sales tax matches the expected amount."
        case .higher:
            let start = "The sales tax looks \((r.printedTaxCents - r.expectedHighCents).dollars) higher than expected."
            guard let early = r.chargedEarly else { return start }
            return start + " It fits a rate for \(rules.name(of: early.jurisdictionID)) that doesn't start until \(early.startsOn.short)."
        case .lower:
            let start = "The sales tax looks \((r.expectedLowCents - r.printedTaxCents).dollars) lower than expected."
            guard let old = r.outdatedRate else { return start }
            return start + " It fits a rate for \(rules.name(of: old.jurisdictionID)) that ended \(old.endedOn.short), so the store may not have updated its register."
        case .uncertain: return (r.printedTaxCents == 0 ? "No sales tax was charged. That" : "The sales tax") + " could be right, but some of the rules aren't confirmed."
        case .notChecked: return "Rates for this date haven't been checked yet, so this is an estimate."
        }
    }

    private func explain(_ error: Error) -> String {
        switch error as? TaxError {
        case .dateNotCovered: "Rates for this place don't go back to that date yet."
        case .negativeCategoryTotal: "The discounts add up to more than the items. Tap Edit to check the amounts."
        default: "Something about this receipt couldn't be calculated. Tap Edit to check it."
        }
    }
}

/// A tax the store's supplier paid, which no receipt shows.
struct HiddenTaxSection: View {
    let tax: HiddenTax
    let priceCents: Int
    let date: TaxDate

    /// "The City of Aspen charges", or the state and who pays it.
    private var whoCharges: String {
        guard let city = taxEngine.rules.jurisdictions.first(where: { $0.id == tax.jurisdiction }) else { return "The state charges the wholesaler" }
        return "The \(city.name) charges"
    }

    var body: some View {
        if let rate = tax.rate(on: date) {
            let next = tax.nextRate(after: date).map { ", going to \($0.amount) on \($0.from.short)" } ?? ""
            Section {
                LabeledContent(tax.name, value: rate.packCents == nil ? "Amount not shown" : "\(rate.amount) a pack")
                VStack(alignment: .leading, spacing: 4) {
                    if let pack = rate.packCents {
                        Text("\(whoCharges) \(rate.amount) for each pack of 20 cigarettes\(next). A carton of 10 packs is \((pack * 10).dollars).")
                    } else if let volume = rate.perVolume {
                        Text("The state charges the \(tax.payer ?? "distributor") \(volume).")
                    } else {
                        Text("The state charges the \(tax.payer ?? "distributor") \(rate.amount) of \(tax.basis ?? "the manufacturer's list price")\(next).")
                    }
                    if let most = tax.mostCents(inPrice: priceCents, on: date) {
                        Text("Usually no more than about \(most.dollars) of the \(priceCents.dollars) price. It could be more if the supplier gave a discount or the store sold at a loss.")
                    }
                    if let note = rate.note { Text(note) }
                }
                .font(.subheadline)
                ChargeLawView(law: tax.law(on: date), paidCents: 0)
            } header: { Text(tax.jurisdiction == nil ? "Hidden in the price" : "City tax") } footer: {
                Text((rate.packCents == nil ? "Receipts don't show \(rate.perVolume != nil ? "the volume" : tax.basis == nil ? "the list price" : "that amount"), so the exact amount isn't known and isn't in the total above. "
                      : "The app doesn't count packs, so this isn't in the total above. ") + tax.footnote)
            }
        }
    }
}

extension HiddenTax.Rate {
    /// "56%", or "$2.24" for a pack.
    var amount: String { perVolume ?? packCents?.dollars ?? (Double(ratePer100k ?? 0) / 100_000).formatted(.percent.precision(.fractionLength(0...1))) }
    func basis(_ tax: HiddenTax) -> String { packCents == nil ? "of \(tax.basis ?? "the manufacturer's list price")" : "a pack" }
}

/// "You paid X more than in Y because of Z, brought about by…"
struct HistorySection: View {
    let receipt: Receipt
    @Binding var year: Int?
    /// Laws whose votes are already beside a charge, higher up.
    let votesShown: Set<String>

    private var years: [Int] {
        guard let place = taxEngine.rules.place(receipt.placeID) else { return [] }
        let start = place.coverageFrom ?? taxEngine.rules.coverageFrom
        return Array((start.year..<max(start.year, receipt.date.year))).filter {
            receipt.date.yearsEarlier(receipt.date.year - $0).map { $0 >= start } ?? false
        }
    }

    var body: some View {
        Section {
            if let selected = year ?? years.last,
               let result = try? taxEngine.compare(receipt, yearsAgo: receipt.date.year - selected) {
                Picker("Compare with", selection: Binding(get: { selected }, set: { year = $0 })) {
                    ForEach(years.reversed(), id: \.self) { Text(String($0)).tag($0) }
                }
                if let power = taxEngine.rules.buyingPower(since: selected, on: receipt.date) { BuyingPowerView(power: power) }
                if result.changes.isEmpty && !result.unverifiedItems.isEmpty {
                    Text("Sales tax can't be compared, because some of the rules for these items aren't confirmed.").foregroundStyle(.secondary)
                } else {
                    let when = "in \(String(selected))"
                    if let fuel = result.fuelHeadline(comparedWith: when) { Text(marking: fuel).font(.headline) }
                    if !receipt.isOnlyFuel { Text(result.headline(comparedWith: when)).font(.headline) }
                }
                if let then = receipt.date.yearsEarlier(receipt.date.year - selected), then < TaxDate("2014-01-01")!, receipt.lines.contains(where: { $0.category == .retailMarijuana }) {
                    Text("Stores couldn't legally sell recreational marijuana until January 2014, so this compares with the regular sales tax in \(String(selected)).").foregroundStyle(.secondary)
                }
                ForEach(taxEngine.hiddenTaxes(in: receipt), id: \.tax.id) { tax, _ in
                    if let now = tax.rate(on: receipt.date), let then = receipt.date.yearsEarlier(receipt.date.year - selected), tax.rate(on: then)?.amount != now.amount {
                        Text("The \(tax.name) is \(now.amount) \(now.basis(tax)). " + (tax.rate(on: then).map { "It was \($0.amount) in \(String(selected))." } ?? "It didn't exist in \(String(selected))."))
                            .font(.headline)
                    }
                }
                let paid = result.paidIncreases(on: receipt)
                rows(result.changes, paid)
                ForEach(Set(result.deliveryFeeChanges.map(\.id)).sorted(), id: \.self) { id in
                    let changes = result.deliveryFeeChanges.filter { $0.id == id }, feeCents = changes.reduce(0) { $0 + $1.cents }
                    Text(marking: "The \(changes[0].name) is \(abs(feeCents).dollars) \(feeCents > 0 ? "higher" : "lower") than in \(String(selected)).").font(.headline)
                    rows(changes, paid, salesTax: result.changes)
                }
                if let then = receipt.date.yearsEarlier(receipt.date.year - selected) {
                    ForEach(taxEngine.unconfirmedCharges(on: receipt, since: then), id: \.self) { Text("The \($0) amount for \(String(selected)) isn't confirmed, so it isn't compared.").foregroundStyle(.secondary) }
                }
            } else {
                Text("There are no earlier rates for this place yet.").foregroundStyle(.secondary)
            }
        } header: { Text("What changed") } footer: {
            Text("Tax amounts compare the same items at the same prices, so inflation isn't counted in them.")
        }
    }

    private func rows(_ changes: [TaxComparison.Change], _ paid: [String: Int], salesTax: [TaxComparison.Change] = []) -> some View {
        let shown = changes.filter { $0.cents != 0 }
        return ForEach(Array(shown.enumerated()), id: \.offset) { i, change in
            // A law can appear more than once, so offer its image with the first.
            let law = change.reason?.decision
            let isFirst = shown.firstIndex { $0.reason?.decision == law } == i && !salesTax.contains { $0.cents != 0 && $0.reason?.decision == law }
            ChangeRow(change: change, paidCents: isFirst ? law.flatMap { paid[$0] } ?? 0 : 0,
                      showsVotes: !(law.map(votesShown.contains) ?? false))
        }
    }
}

/// The law behind a charge, what it is for, and the votes on it.
struct ChargeLawView: View {
    let law: ChargeLaw
    let paidCents: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(marking: (law.from.map { "Since \($0.short). " } ?? "") + "Brought about by \(law.reason.authority)." + (law.note.map { " " + $0 } ?? ""))
            Text(marking: "Alleged Purpose: \(law.reason.purpose)")
            HStack(spacing: 16) {
                if let url = URL(string: law.reason.source) { Link("Source", destination: url) }
                if let url = law.explainedBy.flatMap(URL.init) { Link("Uber's explanation", destination: url) }
            }
            .buttonStyle(.borderless)
            if let decision = taxEngine.rules.decision(for: law.reason) { DecisionView(decision: decision, thanksFor: law.reason.heading, paidCents: paidCents) }
        }
        .font(.subheadline)
    }
}

struct ChangeRow: View {
    let change: TaxComparison.Change
    var paidCents = 0
    var showsVotes = true

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(marking: change.heading).fontWeight(.medium)
                Spacer()
                Text(change.signedAmount).monospacedDigit()
            }
            if let reason = change.reason {
                Text(marking: "Since \(change.effectiveOn.short). Brought about by \(reason.authority).")
                Text(marking: "Alleged Purpose: \(reason.purpose)")
                if let url = URL(string: reason.source) { Link("Source", destination: url).buttonStyle(.borderless) }
                if showsVotes, let decision = taxEngine.rules.decision(for: reason) { DecisionView(decision: decision, thanksFor: change.heading, paidCents: paidCents) }
            } else {
                Text("Since \(change.effectiveOn.short). Reason not confirmed.")
            }
        }
        .font(.subheadline)
    }
}
