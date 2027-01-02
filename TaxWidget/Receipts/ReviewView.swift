import ReceiptReader
import SwiftUI
import TaxEngine

struct ReviewView: View {
    @State var form: ReceiptForm
    let doubts: [ReceiptDraft.Doubt]
    /// Set where there is no sheet to dismiss.
    var cancel: (() -> Void)? = nil
    let save: (ReceiptForm) -> Void
    @Environment(\.dismiss) private var dismiss
    /// Set when the receipt showed no tax. The tax then has a section of its own near the top.
    @State private var isTaxMissing = false
    @State private var isTaxFromTotal = false
    /// Changes when the app fills in the tax, so the field shows it.
    @State private var taxFills = 0

    /// Checks the tax again as the amounts, city, date and types are edited.
    private let reader = ReceiptReader(rules: taxEngine.rules)

    private var place: Place? { taxEngine.rules.place(form.placeID) }

    private var showsExcise: Bool { form.items.contains { $0.category == .ammunition } || form.feeCents[FeeCheck.exciseID] != nil }
    private var showsBag: Bool { form.items.contains { $0.category == .groceries } || form.feeCents[FeeCheck.bagID] != nil }
    private var chargesTitle: String {
        let hasFees = form.isDelivery || form.isRide || showsBag || !(place?.localFees ?? []).isEmpty || listed.contains { !FeeCheck.otherChargeIDs.contains($0) }
        let hasOther = listed.contains(where: FeeCheck.otherChargeIDs.contains)
        return (showsExcise ? "Taxes" : "Sales tax") + (hasFees ? ", fees" : "") + (hasOther ? ", state charges" : "") + " and total"
    }
    /// Charges on rental cars, tires, paint, bills and registrations that were found or added. One stays at zero while its amount is being typed.
    private var listed: [String] { (taxEngine.rules.listedCharges ?? []).map(\.id).filter { form.feeCents[$0] != nil } }

    private static let cities = taxEngine.rules.places.sorted { $0.name < $1.name }.map { (id: $0.id, name: $0.name) }
    private static let types: [ChoiceButton<ItemCategory>.Group] = [
        .init(choices: ItemCategory.common.map { ($0, $0.letteredTitle) }),
        .init(title: "Other exemptions", choices: ItemCategory.otherExemptions.map { ($0, $0.letteredTitle) }),
    ]

    var body: some View {
        NavigationStack {
            Form {
                // Item types from Apple's model are mentioned beside the items instead.
                let problems = doubts.filter { $0 != .typesFromAI && !isSettled($0) }
                let doubt = form.receipt.flatMap { reader.taxDoubt($0, totalCents: form.totalCents) }
                if !problems.isEmpty || doubt != nil {
                    Section("Please check") {
                        if let doubt, let tax = form.taxCents { Label(message(doubt, tax: tax), systemImage: "exclamationmark.circle").foregroundStyle(.orange) }
                        ForEach(problems.map(message), id: \.self) { Label($0, systemImage: "exclamationmark.circle").foregroundStyle(.orange) }
                    }
                }
                Section {
                    TextField("Store name", text: $form.merchant)
                    ChoiceButton(title: "City", selection: $form.placeID, groups: [.init(choices: Self.cities)])
                    if form.date == nil {
                        Button("Set the date") { form.date = TaxDate(.now) }
                    } else {
                        DatePicker("Date", selection: Binding(get: { form.date?.asDate ?? .now }, set: { form.date = TaxDate($0) }),
                                   in: ...Date.now, displayedComponents: .date)
                    }
                } footer: {
                    if let city = place?.partOf.flatMap(taxEngine.rules.place) ?? place, let note = city.areaNote {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(marking: note)
                            if let source = city.areaSource.flatMap(URL.init) { Link("Source", destination: source).font(.footnote) }
                        }
                    }
                }
                Section {
                    Picker("Tag", selection: Binding { form.isBusiness == true } set: { form.isBusiness = $0 ? true : nil }) {
                        Text(ReceiptUse.personal.title).tag(false)
                        Text(ReceiptUse.business.title).tag(true)
                    }
                    .pickerStyle(.segmented)
                } footer: { Text("Reports and thank-you images can show either kind, or both.") }
                if isTaxMissing { missingTax }
                Section {
                    ForEach($form.items) { $item in
                        VStack(alignment: .leading) {
                            HStack {
                                TextField("Item", text: $item.name)
                                MoneyField("Price", cents: $item.cents)
                            }
                            ChoiceButton(title: "Type", selection: Binding { item.category } set: { if let type = $0 { item.category = type } }, groups: Self.types)
                            .font(.subheadline).foregroundStyle(.secondary)
                            if item.category.isFuel {
                                HStack {
                                    Text("Gallons").font(.subheadline).foregroundStyle(.secondary).accessibilityHidden(true)
                                    Spacer()
                                    GallonsField(thousandths: $item.gallonThousandths)
                                }
                            }
                        }
                    }
                    .onDelete { form.items.remove(atOffsets: $0) }
                    Button("Add item", systemImage: "plus") { form.items.append(.init()) }
                    if !form.items.isEmpty { sum("Subtotal before tax", form.subtotalCents) }
                } header: { Text("Items, before tax") } footer: {
                    if form.needsGallons { Text("Enter the gallons to continue. Gas and diesel are taxed by the gallon.").foregroundStyle(.orange) }
                    else if form.items.contains(where: { $0.category.isFuel }) { Text("Gas and diesel are taxed by the gallon, and those taxes are already in the price.") }
                    else if !form.items.isEmpty { Text("The type matters: groceries, restaurant food, rides and cigarettes can be taxed differently." + (doubts.contains(.typesFromAI) ? " \(message(.typesFromAI))" : "")) }
                }
                Section {
                    if !isTaxMissing { taxField }
                    if let taxes = form.printedTaxes, taxes.reduce(0, { $0 + $1.cents }) == form.taxCents {
                        ForEach(Array(taxes.enumerated()), id: \.offset) { _, tax in
                            LabeledContent(tax.nameAndRate) { Text(tax.cents.dollars).monospacedDigit() }.font(.subheadline).foregroundStyle(.secondary).padding(.leading, 16)
                        }
                    }
                    if form.isDelivery && !form.isRide { fee(FeeCheck.deliveryID) }
                    if form.isRide { fee(FeeCheck.rideID); fee(FeeCheck.driverSupportID) }
                    if showsExcise { fee(FeeCheck.exciseID).id(form.feeCents[FeeCheck.exciseID] == nil) }
                    if showsBag { fee(FeeCheck.bagID) }
                    ForEach(place?.localFees ?? [], id: \.id) { fee($0.id) }
                    ForEach(listed, id: \.self) { fee($0, keepsZero: true) }
                    Menu("Add a state charge", systemImage: "plus") {
                        let addable = taxEngine.addableCharges(on: form.date).filter { form.feeCents[$0.id] == nil }
                        ForEach(addable.map(\.group).reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } }, id: \.self) { group in
                            Menu(group) {
                                ForEach(addable.filter { $0.group == group }, id: \.id) { charge in
                                    Button(charge.name) { form.feeCents[charge.id] = charge.cents }
                                }
                            }
                        }
                    }
                    if let added = form.addedCents, form.hasAmounts { sum("Total with taxes", added) }
                    HStack { Text("Total on the receipt").accessibilityHidden(true); Spacer(); MoneyField("Total on the receipt", cents: $form.totalCents) }
                } header: { Text(marking: chargesTitle) } footer: {
                    if form.taxCents == nil && !isTaxMissing { Text("Enter the sales tax to continue. If none was charged, enter 0.").foregroundStyle(.orange) }
                    else {
                        VStack(alignment: .leading, spacing: 6) {
                            if form.hasAmounts, let note = TaxRules.totalNote(added: form.addedCents, printed: form.totalCents) { Text(note).foregroundStyle(.orange) }
                            if !listed.isEmpty { Text(TaxRules.listedChargeHint) }
                        }
                    }
                }
                if !form.isRide {
                    Section {
                        Toggle("This was delivered", isOn: $form.isDelivery)
                            .onChange(of: form.isDelivery) { if !form.isDelivery { form.feeCents[FeeCheck.deliveryID] = nil } }
                    } footer: {
                        Text(marking: "Colorado charges a small fee on deliveries, so this tells the app to check for it." + (form.isDelivery ? " Use the city it was delivered to." : ""))
                    }
                }
            }
            .navigationTitle("Check the receipt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { if let cancel { cancel() } else { dismiss() } } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { form.feeCents = form.feeCents.filter { $0.value != 0 }; save(form); dismiss() }.disabled(form.receipt == nil || !form.hasAmounts)
                }
            }
        }
        .interactiveDismissDisabled()
        .onChange(of: form.items.map(\.category)) { fillAmmunitionTax() }
        .onAppear {
            guard form.taxCents == nil || form.taxIsEstimated == true else { return }
            isTaxMissing = true
            updateMissingTax()
        }
        .onChange(of: form) { old, new in
            // Typing a tax isn't a reason to work it out again.
            var same = old
            (same.taxCents, same.taxIsEstimated, same.merchant, same.isBusiness) = (new.taxCents, new.taxIsEstimated, new.merchant, new.isBusiness)
            if isTaxMissing && same != new { updateMissingTax() }
        }
    }

    /// Worked out from the fields above it, so it can't be edited.
    private func sum(_ name: String, _ cents: Int) -> some View {
        LabeledContent { Text(cents.dollars).monospacedDigit().foregroundStyle(.primary) } label: { Text(name) }.fontWeight(.semibold)
    }

    private var taxField: some View {
        HStack {
            Text("Sales tax").accessibilityHidden(true)
            Spacer()
            MoneyField("Sales tax", cents: Binding(get: { form.taxCents }, set: { form.taxCents = $0; form.taxIsEstimated = nil; isTaxFromTotal = false })).id(taxFills)
        }
    }

    private var guess: TaxGuess? {
        var untaxed = form
        untaxed.taxCents = 0
        guard form.subtotalCents > 0 else { return nil }
        return untaxed.receipt.flatMap { reader.taxGuess($0, totalCents: form.totalCents) }
    }

    /// Needs one tap at most, once the city and date are known.
    private var missingTax: some View {
        Section {
            taxField
            if form.taxCents == nil, let guess {
                if case .fromRates(let cents) = guess, cents > 0 { Button("Use the estimate, \(cents.dollars)") { fill(cents, isEstimated: true) } }
                Button("No sales tax was charged") { fill(0) }
            }
        } header: { Text("Sales tax") } footer: {
            if form.taxIsEstimated == true {
                Text("Estimated from the rates for this city and date, because the receipt doesn't show the tax. Type over it if you know the amount.")
            } else if isTaxFromTotal {
                Text("Worked out from the total paid, and it fits the rates for this city and date.")
            } else if form.taxCents == nil {
                switch guess {
                case .noneCharged: Text("The items already add up to the total, so it looks like no sales tax was added.")
                case .fromRates, .fromTotal: Text("The receipt doesn't show the sales tax. Use the estimate, or type the amount.")
                case nil: Text(form.placeID == nil || form.date == nil ? "Set the city and date, and the app can work this out." : "Type the sales tax. If none was charged, enter 0.")
                }
            }
        }
    }

    private func fill(_ cents: Int, isEstimated: Bool = false, isFromTotal: Bool = false) {
        guard form.taxCents != cents || form.taxIsEstimated != (isEstimated ? true : nil) || isTaxFromTotal != isFromTotal else { return }
        (form.taxCents, form.taxIsEstimated, isTaxFromTotal) = (cents, isEstimated ? true : nil, isFromTotal)
        taxFills += 1
    }

    /// Fills in a tax the total confirms, and keeps an estimate in step with the city, date and items. A typed tax is left alone.
    private func updateMissingTax() {
        guard form.taxCents == nil || form.taxIsEstimated == true || isTaxFromTotal else { return }
        switch guess {
        case .fromTotal(let cents): fill(cents, isFromTotal: true)
        case .fromRates(let cents) where form.taxIsEstimated == true: fill(cents, isEstimated: true)
        default:
            guard form.taxCents != nil else { return }
            (form.taxCents, form.taxIsEstimated, isTaxFromTotal) = (nil, nil, false)
            taxFills += 1
        }
    }

    /// Whether the missing part has been filled in since.
    private func isSettled(_ doubt: ReceiptDraft.Doubt) -> Bool {
        switch doubt {
        case .noDate: form.date != nil
        case .noPlace: form.placeID != nil
        case .noTax: form.taxCents != nil
        case .noItems: form.hasAmounts
        case .noGallons: !form.needsGallons
        default: false
        }
    }

    /// Picking the ammunition type explains a gap between the items, the tax and the total.
    private func fillAmmunitionTax() {
        guard form.feeCents[FeeCheck.exciseID] == nil, let date = form.date, let excise = taxEngine.exciseTax(on: date),
              let total = form.totalCents, let tax = form.taxCents else { return }
        let amount = form.items.reduce(0) { $0 + ($1.category == .ammunition ? $1.cents : 0) }
        let gap = total - form.subtotalCents - tax - form.feeCents.values.reduce(0, +)
        if amount > 0, gap > 0, abs(gap - excise.cents(on: amount)) <= 1 { form.feeCents[FeeCheck.exciseID] = gap }
    }

    private func fee(_ id: String, keepsZero: Bool = false) -> some View {
        let name = taxEngine.rules.name(of: id)
        return HStack {
            Text(marking: name).accessibilityHidden(true)
            Spacer()
            MoneyField(name, cents: Binding(get: { form.feeCents[id] ?? 0 }, set: { form.feeCents[id] = $0 == 0 && !keepsZero ? nil : $0 }))
        }
    }

    private func message(_ doubt: TaxDoubt, tax: Int) -> String {
        "The sales tax is \(tax.dollars), but the rates for this city and date give \(doubt.expectedCents.dollars). "
            + (doubt.looksMisread ? "A digit may have been misread, so compare it with the receipt." : "Compare the tax, city, prices and item types with the receipt.")
    }

    private func message(_ doubt: ReceiptDraft.Doubt) -> String {
        switch doubt {
        case .noDate: "No date was found."
        case .uncertainDate: "The date may be from the photo, not the receipt."
        case .noPlace: "The city wasn't found."
        case .noTax: "No sales tax line was found."
        case .noItems: "No items were found."
        case .garbledDate: "The date was hard to read, so a digit may be wrong. Compare it with the receipt."
        case .noGallons: "The gallons weren't readable."
        case .gallonsWorkedOut: "The gallons weren't readable, so they were worked out from the amount and the price per gallon."
        case .unsupportedCity(let city): "\(city) isn't covered yet. Results for another city won't be right."
        case .itemsDoNotMatchSubtotal: "The items don't add up to the subtotal."
        case .taxFromTotal: "The tax line wasn't readable. The tax shown is the total minus the subtotal."
        case .taxCorrected(let old): "The sales tax looked like \(old.dollars), but the total and the tax rates point to a misread digit, so it was corrected."
        case .priceCorrected(let name): "The price of \"\(name)\" was corrected so the items add up to the amount paid."
        case .priceFilledIn(let name): "The price of \"\(name)\" wasn't readable, so it was worked out from the tax lines."
        case .placeFromRates: "The city wasn't readable, so it was picked by the tax rates. Check that it's right."
        case .garbledPlace: "The city was hard to read. Check that it's right."
        case .ageRestricted(let names): TaxRules.ageNote(names)
        case .groupedByRate: "Some items weren't readable, so they are grouped by the tax rates on the receipt."
        case .typesFromAI: "Apple Intelligence on your iPhone picked some of these types, so check them."
        case .amountsFromAI: "Apple Intelligence on your iPhone read these items and amounts. They add up to the total, but check the names and prices."
        case .ammunitionTax: "A 6.5% charge looks like the state's Firearms and Ammunition Excise Tax. Check that these items are right."
        }
    }
}

/// Edits gallons, to a thousandth as pumps print them.
struct GallonsField: View {
    @Binding var thousandths: Int?
    @State private var text: String
    @FocusState private var isFocused: Bool

    init(thousandths: Binding<Int?>) {
        _thousandths = thousandths
        _text = State(initialValue: Self.text(thousandths.wrappedValue))
    }

    private static func text(_ n: Int?) -> String { n.map { String(format: "%d.%03d", $0 / 1000, $0 % 1000) } ?? "" }

    var body: some View {
        TextField("Gallons", text: $text, prompt: Text("0.000"))
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .frame(maxWidth: 110)
            .accessibilityLabel("Gallons")
            .focused($isFocused)
            .onChange(of: text) {
                guard isFocused else { return }
                let value = Decimal(string: text.replacingOccurrences(of: ",", with: ".")) ?? 0
                thousandths = value > 0 && value < 1000 ? NSDecimalNumber(decimal: value * 1000).rounding(accordingToBehavior: nil).intValue : nil
            }
            .onChange(of: isFocused) { if !isFocused { text = Self.text(thousandths) } }
    }
}

/// Edits an amount in dollars and stores whole cents. Saves on every keystroke, so Done never drops a value.
struct MoneyField: View {
    let title: String
    @Binding var cents: Int?
    @State private var text: String
    @FocusState private var isFocused: Bool

    init(_ title: String, cents: Binding<Int?>) {
        self.title = title
        _cents = cents
        _text = State(initialValue: cents.wrappedValue?.dollars ?? "")
    }

    /// For amounts where empty means zero.
    init(_ title: String, cents: Binding<Int>) {
        self.init(title, cents: Binding<Int?>(get: { cents.wrappedValue == 0 ? nil : cents.wrappedValue }, set: { cents.wrappedValue = $0 ?? 0 }))
    }

    var body: some View {
        TextField(title, text: $text, prompt: Text("$0.00"))
            .keyboardType(.numbersAndPunctuation)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .frame(maxWidth: 110)
            .focused($isFocused)
            .accessibilityLabel(Text(marking: title))
            // Typing replaces the old amount instead of landing in the middle of it.
            .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { note in
                guard let field = note.object as? UITextField else { return }
                Task { @MainActor in if isFocused { field.selectAll(nil) } }
            }
            .onChange(of: text) { if isFocused { cents = Self.parse(text) } }
            .onChange(of: isFocused) { if !isFocused { text = cents?.dollars ?? "" } }
    }

    private static func parse(_ text: String) -> Int? {
        var text = text.replacingOccurrences(of: "−", with: "-")
        // Some keyboards type a comma as the decimal point.
        if !text.contains("."), text.contains(/,\d{1,2}$/) { text = text.replacingOccurrences(of: ",", with: ".") }
        let number = text.filter { $0.isASCII && ($0.isNumber || $0 == "." || $0 == "-") }
        // "1.901.60" is two amounts run together, not $1.90.
        guard number.filter({ $0 == "." }).count <= 1, let value = Decimal(string: number), abs(value) < 1_000_000 else { return nil }
        return NSDecimalNumber(decimal: value * 100).rounding(accordingToBehavior: nil).intValue
    }
}
