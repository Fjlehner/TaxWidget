import ReceiptReader
import TaxEngine

struct Scan: Encodable { let form: Form, doubts: [Doubt] }

struct Review: Encodable {
    /// One of the sales tax lines on the receipt, to compare.
    struct Printed: Encodable { let name: String, cents: Int }
    struct Fee: Encodable { let id: String, name: Marked }
    /// A state charge that can be added by hand, with the amount for one.
    struct Charge: Encodable { let id: String, name: Marked, cents: Int, group: String }
    /// The form again, with any tax the app filled in.
    var form: Form
    var isTaxFromTotal: Bool
    var problems: [Marked] = []
    var placeName: Marked?, dateText: String?, areaNote: Marked?, areaSource: String?
    var itemsNote: Marked?, needsGallons = false
    /// The items that need a gallons field, by position.
    var fuelItems: [Int] = []
    var chargesTitle: Marked
    var fees: [Fee] = []
    var addableCharges: [Charge] = [], chargesNote: Marked?
    var taxNote: Marked?
    /// Worked out from the fields, to compare with the receipt.
    var printedTaxes: [Printed] = []
    var subtotalCents: Int?, addedCents: Int?, totalNote: Marked?
    /// Set while the tax is missing and can be estimated.
    var estimateCents: Int?, estimateLabel: String?
    var offersNoTax = false
    var deliveryNote: Marked?
    var canSave: Bool
}

extension Bridge {
    func scan(_ boxes: [Request.Box], today: TaxDate) -> Scan {
        let draft = reader.read(boxes.map { TextBox($0.text, x: $0.x, y: $0.y, width: $0.w, height: $0.h) }, today: today)
        var form = Form()
        form.merchant = draft.merchant ?? ""
        (form.date, form.placeID, form.taxCents, form.feeCents) = (draft.date, draft.placeID, draft.taxCents, draft.feeCents)
        form.items = draft.items.map { .init(name: $0.name, cents: $0.cents, category: $0.category, gallonThousandths: $0.gallonThousandths) }
        form.printedTaxes = draft.printedTaxes
        (form.isDelivery, form.totalCents) = (draft.isDelivery, draft.totalCents)
        return Scan(form: form, doubts: draft.doubts.map(describe))
    }

    func review(_ request: Request) -> Review {
        var form = request.form ?? Form(), isFromTotal = request.isTaxFromTotal ?? false
        let isMissing = request.isTaxMissing ?? false
        if request.areTypesChanged == true { fillAmmunitionTax(&form) }
        let guess = guess(form)
        // Fills in a tax the total confirms, and keeps an estimate in step with the rest. A typed tax is left alone.
        if isMissing, request.isTaxTyped != true, form.taxCents == nil || form.taxIsEstimated == true || isFromTotal {
            switch guess {
            case .fromTotal(let cents): (form.taxCents, form.taxIsEstimated, isFromTotal) = (cents, nil, true)
            case .fromRates(let cents) where form.taxIsEstimated == true: form.taxCents = cents
            default: (form.taxCents, form.taxIsEstimated, isFromTotal) = (nil, nil, false)
            }
        }

        let place = rules.place(form.placeID), hasLocal = !(place?.localFees ?? []).isEmpty
        let showsExcise = form.items.contains { $0.category == .ammunition } || form.feeCents[FeeCheck.exciseID] != nil
        let showsBag = form.items.contains { $0.category == .groceries } || form.feeCents[FeeCheck.bagID] != nil
        // One stays at zero while its amount is being typed.
        let listed = (rules.listedCharges ?? []).map(\.id).filter { form.feeCents[$0] != nil }
        let hasFees = form.isDelivery || form.isRide || showsBag || hasLocal || listed.contains { !FeeCheck.otherChargeIDs.contains($0) }
        let hasOther = listed.contains(where: FeeCheck.otherChargeIDs.contains)
        var r = Review(form: form, isTaxFromTotal: isFromTotal,
                       chargesTitle: Marked((showsExcise ? "Taxes" : "Sales tax") + (hasFees ? ", fees" : "") + (hasOther ? ", state charges" : "") + " and total"),
                       canSave: form.receipt != nil && form.hasAmounts)
        if let tax = form.taxCents, let doubt = form.receipt.flatMap({ reader.taxDoubt($0, totalCents: form.totalCents) }) {
            r.problems.append(Marked("The sales tax is \(money(tax)), but the rates for this city and date give \(money(doubt.expectedCents)). "
                + (doubt.looksMisread ? "A digit may have been misread, so compare it with the receipt." : "Compare the tax, city, prices and item types with the receipt.")))
        }
        r.problems += (request.doubts ?? []).filter { !isSettled($0.kind, form) }.map { Marked($0.text) }
        (r.placeName, r.dateText) = (place.map { Marked($0.name) }, form.date?.short)
        let city = place?.partOf.flatMap(rules.place) ?? place
        (r.areaNote, r.areaSource) = (city?.areaNote.map(Marked.init), city?.areaNote == nil ? nil : city?.areaSource)
        r.fuelItems = form.items.indices.filter { form.items[$0].category.isFuel }
        r.needsGallons = form.needsGallons
        if form.needsGallons { r.itemsNote = Marked("Enter the gallons to continue. Gas and diesel are taxed by the gallon.") }
        else if !r.fuelItems.isEmpty { r.itemsNote = Marked("Gas and diesel are taxed by the gallon, and those taxes are already in the price.") }
        else if !form.items.isEmpty {
            r.itemsNote = Marked("The type matters: groceries, restaurant food, rides and cigarettes can be taxed differently.")
        }
        var ids: [String] = []
        if form.isDelivery && !form.isRide { ids.append(FeeCheck.deliveryID) }
        if form.isRide { ids += [FeeCheck.rideID, FeeCheck.driverSupportID] }
        if showsExcise { ids.append(FeeCheck.exciseID) }
        if showsBag { ids.append(FeeCheck.bagID) }
        ids += (place?.localFees ?? []).map(\.id)
        ids += listed
        r.addableCharges = engine.addableCharges(on: form.date).filter { form.feeCents[$0.id] == nil }.map { .init(id: $0.id, name: Marked($0.name), cents: $0.cents, group: $0.group) }
        if let taxes = form.printedTaxes, taxes.reduce(0, { $0 + $1.cents }) == form.taxCents { r.printedTaxes = taxes.map { .init(name: $0.nameAndRate, cents: $0.cents) } }
        if !form.items.isEmpty { r.subtotalCents = form.subtotalCents }
        if form.hasAmounts { (r.addedCents, r.totalNote) = (form.addedCents, TaxRules.totalNote(added: form.addedCents, printed: form.totalCents).map(Marked.init)) }
        if !listed.isEmpty { r.chargesNote = Marked(TaxRules.listedChargeHint) }
        r.fees = ids.map { .init(id: $0, name: Marked(rules.name(of: $0))) }

        if isMissing {
            if form.taxIsEstimated == true {
                r.taxNote = Marked("Estimated from the rates for this city and date, because the receipt doesn't show the tax. Type over it if you know the amount.")
            } else if isFromTotal {
                r.taxNote = Marked("Worked out from the total paid, and it fits the rates for this city and date.")
            } else if form.taxCents == nil {
                switch guess {
                case .noneCharged: r.taxNote = Marked("The items already add up to the total, so it looks like no sales tax was added.")
                case .fromRates, .fromTotal: r.taxNote = Marked("The receipt doesn't show the sales tax. Use the estimate, or type the amount.")
                case nil: r.taxNote = Marked(form.placeID == nil || form.date == nil ? "Set the city and date, and the app can work this out." : "Type the sales tax. If none was charged, enter 0.")
                }
                r.offersNoTax = guess != nil
                if case .fromRates(let cents) = guess, cents > 0 { (r.estimateCents, r.estimateLabel) = (cents, "Use the estimate, \(money(cents))") }
            }
        } else if form.taxCents == nil { r.taxNote = Marked("Enter the sales tax to continue. If none was charged, enter 0.") }
        if !form.isRide {
            r.deliveryNote = Marked("Colorado charges a small fee on deliveries, so this tells the app to check for it." + (form.isDelivery ? " Use the city it was delivered to." : ""))
        }
        return r
    }

    private func guess(_ form: Form) -> TaxGuess? {
        var untaxed = form
        untaxed.taxCents = 0
        guard form.subtotalCents > 0 else { return nil }
        return untaxed.receipt.flatMap { reader.taxGuess($0, totalCents: form.totalCents) }
    }

    /// Picking the ammunition type explains a gap between the items, the tax and the total.
    private func fillAmmunitionTax(_ form: inout Form) {
        guard form.feeCents[FeeCheck.exciseID] == nil, let excise = form.date.flatMap(engine.exciseTax), let total = form.totalCents, let tax = form.taxCents else { return }
        let amount = form.items.reduce(0) { $0 + ($1.category == .ammunition ? $1.cents : 0) }
        let gap = total - form.subtotalCents - tax - form.feeCents.values.reduce(0, +)
        if amount > 0, gap > 0, abs(gap - excise.cents(on: amount)) <= 1 { form.feeCents[FeeCheck.exciseID] = gap }
    }

    /// Whether the missing part has been filled in since.
    private func isSettled(_ kind: String, _ form: Form) -> Bool {
        switch kind {
        case "noDate": form.date != nil
        case "noPlace": form.placeID != nil
        case "noTax": form.taxCents != nil
        case "noItems": form.hasAmounts
        case "noGallons": !form.needsGallons
        default: false
        }
    }

    private func describe(_ doubt: ReceiptDraft.Doubt) -> Doubt {
        let (kind, text): (String, String) = switch doubt {
        case .noDate: ("noDate", "No date was found.")
        case .uncertainDate: ("", "The date may be from the photo, not the receipt.")
        case .noPlace: ("noPlace", "The city wasn't found.")
        case .noTax: ("noTax", "No sales tax line was found.")
        case .noItems: ("noItems", "No items were found.")
        case .garbledDate: ("", "The date was hard to read, so a digit may be wrong. Compare it with the receipt.")
        case .noGallons: ("noGallons", "The gallons weren't readable.")
        case .gallonsWorkedOut: ("", "The gallons weren't readable, so they were worked out from the amount and the price per gallon.")
        case .unsupportedCity(let city): ("", "\(city) isn't covered yet. Results for another city won't be right.")
        case .itemsDoNotMatchSubtotal: ("", "The items don't add up to the subtotal.")
        case .taxFromTotal: ("", "The tax line wasn't readable. The tax shown is the total minus the subtotal.")
        case .taxCorrected(let old): ("", "The sales tax looked like \(money(old)), but the total and the tax rates point to a misread digit, so it was corrected.")
        case .priceCorrected(let name): ("", "The price of \"\(name)\" was corrected so the items add up to the amount paid.")
        case .priceFilledIn(let name): ("", "The price of \"\(name)\" wasn't readable, so it was worked out from the tax lines.")
        case .placeFromRates: ("", "The city wasn't readable, so it was picked by the tax rates. Check that it's right.")
        case .garbledPlace: ("", "The city was hard to read. Check that it's right.")
        case .ageRestricted(let names): ("", TaxRules.ageNote(names))
        case .groupedByRate: ("", "Some items weren't readable, so they are grouped by the tax rates on the receipt.")
        case .ammunitionTax: ("", "A 6.5% charge looks like the state's Firearms and Ammunition Excise Tax. Check that these items are right.")
        // Apple's model isn't on Android.
        case .typesFromAI, .amountsFromAI: ("", "Check the items and amounts.")
        }
        return Doubt(kind: kind, text: text)
    }
}
