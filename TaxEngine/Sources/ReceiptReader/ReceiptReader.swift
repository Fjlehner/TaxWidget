import Foundation
import TaxEngine

/// One piece of recognized text. Positions run from 0 to 1, measured from the top left.
public struct TextBox: Sendable {
    public let text: String
    public let x: Double, y: Double, width: Double, height: Double
    public init(_ text: String, x: Double, y: Double, width: Double, height: Double) {
        (self.text, self.x, self.y, self.width, self.height) = (text, x, y, width, height)
    }
}

/// What could be read from a receipt. Everything here is a starting point for the review screen.
public struct ReceiptDraft: Sendable {
    public init() {}
    public struct Item: Sendable, Equatable {
        public var name: String
        public var cents: Int
        public var category: ItemCategory
        /// Only for fuel.
        public var gallonThousandths: Int?
        /// The letter after the price, which many stores use to show which taxes apply.
        var taxLetter: String?
        /// The price starts with a point, so its dollars may not have been read.
        var isCutOff = false
        /// The receipt says the buyer has to be 21. That number is often cut off.
        var isAgeRestricted = false
        public init(name: String, cents: Int, category: ItemCategory, gallonThousandths: Int? = nil) {
            (self.name, self.cents, self.category, self.gallonThousandths) = (name, cents, category, gallonThousandths)
        }
    }
    public enum Doubt: Sendable, Equatable {
        case noDate, uncertainDate, noPlace, noTax, noItems
        case unsupportedCity(String)
        case itemsDoNotMatchSubtotal
        /// The tax line was unreadable, so the tax is the total minus the subtotal.
        case taxFromTotal
        /// One misread digit was corrected, because the total and the official rates agree on another amount.
        case taxCorrected(from: Int)
        /// One misread digit was corrected so the items add up to the subtotal.
        case priceCorrected(String)
        /// An unreadable price was worked out from the amounts on the tax lines.
        case priceFilledIn(String)
        /// The items couldn't be told apart, so they are grouped by the rates on the tax lines.
        case groupedByRate
        /// An unlabeled charge matches the state's gun and ammunition tax.
        case ammunitionTax
        /// The city wasn't readable, but only one place has the printed rates.
        case placeFromRates
        /// The city was misread by a letter or two, and only one place has a name that close.
        case garbledPlace
        /// The receipt says these need an age check, so they are listed as alcohol.
        case ageRestricted([String])
        /// The date is damaged, so a digit may be wrong.
        case garbledDate
        /// The gallons weren't readable at all, or were worked out from the amount and the price.
        case noGallons, gallonsWorkedOut
        /// Apple's on-device model picked some of the item types.
        case typesFromAI
        /// Apple's on-device model read the amounts, and they add up.
        case amountsFromAI
    }

    /// A tax line that says what it was charged on, such as "$12.97 @ 2.25%". Rates are per 100,000.
    struct TaxGroup: Sendable, Equatable { var cents: Int, rate: Int }
    var taxGroups: [TaxGroup] = []
    /// A tax line with its rate but not what it was charged on, such as "2.250% Tax A 0.33".
    struct TaxRate: Sendable, Equatable { var rate: Int, cents: Int, letter: String? }
    var taxRates: [TaxRate] = []
    var taxLines: [Int] = []
    var tipCents = 0
    /// The total as read, even when it is too small for the other amounts.
    var printedTotal: Int?
    /// Item names whose price could not be read.
    var unpriced: [String] = []
    /// Each 911 line on a phone bill, with its lowercase label.
    var bill911: [(cents: Int, label: String)] = []
    /// The text of each line, top to bottom. Never saved.
    var lines: [String] = []
    /// The receipt itself shows what kind of items these are, so their names don't matter.
    var typesAreSettled = false
    /// The largest sales tax that could be real here.
    var highestTaxPercent = 15
    /// The receipt has words only a marijuana store would print.
    var isFromMarijuanaStore = false
    var saysMedical = false
    public var merchant: String?
    public var date: TaxDate?
    public var placeID: String?
    public var items: [Item] = []
    public var taxCents: Int?
    public var feeCents: [String: Int] = [:]
    /// The sales tax by rate, when the receipt lists it that way and it adds up.
    public var printedTaxes: [PrintedTax]? {
        taxRates.count > 1 && taxRates.reduce(0) { $0 + $1.cents } == taxCents ? taxRates.map { .init(letter: $0.letter, ratePer100k: $0.rate, cents: $0.cents) } : nil
    }
    /// Everything paid, including any tip.
    public var totalCents: Int?
    public var isDelivery = false
    public var doubts: [Doubt] = []
}

public struct ReceiptReader: Sendable {
    let places: [Place]
    let engine: TaxEngine
    public init(rules: TaxRules) { places = rules.places; engine = TaxEngine(rules: rules) }

    struct Row {
        var boxes: [TextBox]
        var text: String { boxes.map(\.text).joined(separator: " ") }
        var label = ""
        var cents: Int?
        /// Plain lowercase letters only, so spacing, punctuation and misread accents ("Säles") do not matter.
        var key: String { String(label.folding(options: .diacriticInsensitive, locale: nil).lowercased().unicodeScalars.filter { ("a"..."z").contains($0) }) }
    }

    public func read(_ boxes: [TextBox], today: TaxDate) -> ReceiptDraft {
        let boxes = boxes.map { TextBox(Self.dollarSigns(Self.latin($0.text)), x: $0.x, y: $0.y, width: $0.width, height: $0.height) }
        var (rows, draft) = readStraightened(boxes)
        readPlace(rows, into: &draft)
        readDate(rows, today: today, into: &draft)
        splitSharedLines(&draft, today: today)
        findAmmunitionTax(&draft, today: today)
        draft.lines = rows.map(\.text)
        func finish(_ draft: ReceiptDraft) -> ReceiptDraft {
            var draft = draft
            useTaxGroups(&draft)
            useTaxRates(&draft)
            sortMarijuana(&draft)
            sortSoftware(&draft)
            return correctTax(draft)
        }
        // Try each part of the city, and prefer one that fits without changing the tax.
        let choices = [finish(draft)] + otherParts(of: draft.placeID).map { var other = draft; other.placeID = $0; return finish(other) }
        let fitting = choices.filter { taxGap($0)?.fits == true }
        return fitting.first { $0.taxCents == draft.taxCents } ?? fitting.first ?? choices[0]
    }

    func otherParts(of place: String?) -> [String] {
        guard let place else { return [] }
        let city = places.first { $0.id == place }?.partOf ?? place
        return places.filter { $0.id != place && ($0.id == city || $0.partOf == city) }.map(\.id)
    }

    /// A district can cover only part of a city. The receipt doesn't say which part it's from, but its tax does.
    func fitPart(_ draft: ReceiptDraft) -> ReceiptDraft {
        guard taxGap(draft)?.fits == false else { return draft }
        return otherParts(of: draft.placeID).lazy.map { var new = draft; new.placeID = $0; return new }.first { taxGap($0)?.fits == true } ?? draft
    }

    private static var marijuanaStore: Regex<(Substring, Substring, Substring?)> { /\b(marijuana|cannabis|dispensary|metrc|pre-?rolls?|thc|indica|sativa|kief|live (resin|rosin))\b/ }

    /// Strain names say little, but no other goods have a tax this high, so the printed tax shows what is marijuana.
    private func sortMarijuana(_ draft: inout ReceiptDraft) {
        guard draft.isFromMarijuanaStore, !draft.typesAreSettled, let tax = draft.taxCents, tax > 0 else { return }
        let named = draft.items.indices.filter { draft.items[$0].category == .retailMarijuana }
        func with(_ marijuana: [Int]) -> ReceiptDraft {
            var new = draft
            for i in new.items.indices where new.items[i].cents > 0 { new.items[i].category = marijuana.contains(i) ? .retailMarijuana : named.contains(i) ? .general : new.items[i].category }
            return new
        }
        func fits(_ d: ReceiptDraft) -> Bool { taxGap(d)?.fits == true }
        let open = draft.items.indices.filter { [.general, .groceries, .retailMarijuana, .vape].contains(draft.items[$0].category) && draft.items[$0].cents > 0 && !Self.isMarijuanaAccessory(draft.items[$0].name) }
        if !named.isEmpty, fits(draft) { draft.typesAreSettled = true; return }
        if !open.isEmpty, fits(with(open)) { draft = with(open); draft.typesAreSettled = true; return }
        // One item that isn't marijuana, if only one could be.
        let others = open.count < 3 ? [] : open.map { left in with(open.filter { $0 != left }) }.filter(fits)
        if others.count == 1 { draft = others[0]; draft.typesAreSettled = true; return }
        // The state's tax alone is 15%, so a lower tax means a medical sale, or hemp products sold like other goods.
        let price = named.reduce(0) { $0 + draft.items[$1].cents }
        guard !named.isEmpty, tax * 100 < price * 14 else { return }
        for i in named { draft.items[i].category = draft.saysMedical ? .medicalMarijuana : .general }
    }

    /// Some cities tax a downloaded game or app that the state didn't tax before 2027, so the printed tax shows what it is.
    private func sortSoftware(_ draft: inout ReceiptDraft) {
        guard !draft.typesAreSettled, !draft.isDelivery, let tax = draft.taxCents, tax > 0, draft.feeCents.isEmpty, taxGap(draft)?.fits == false,
              draft.items.contains(where: { $0.cents > 0 }), draft.items.allSatisfy({ $0.category == .general }),
              draft.items.allSatisfy({ Self.isSoftware($0.name) }) || draft.lines.contains(where: Self.isDigitalSale) else { return }
        var new = draft
        for i in new.items.indices { new.items[i].category = .downloadedSoftware }
        // Only when every rule is known. Otherwise almost any small tax would seem to fit.
        guard let result = breakdown(of: new), result.verdict == .matches else { return }
        new.typesAreSettled = true
        draft = new
    }

    /// Words from game and app stores, and from online receipts for something that wasn't shipped.
    static func isDigitalSale(_ line: String) -> Bool {
        line.lowercased().contains(/\b(steam|account name|billing address|app store|google play|playstation|xbox|nintendo|epic games|digital (code|download|purchase)|download(s|ed|able)?)\b/)
    }

    static func isMarijuanaAccessory(_ name: String) -> Bool {
        name.lowercased().contains(/\b(papers?|cones?|grinders?|lighters?|pipes?|bongs?|trays?|batter(y|ies)|shirts?|tees?|hats?|hoodies?|bags?|glass|torch|book)\b/)
    }

    /// Text recognition sometimes returns Cyrillic or Greek letters that look exactly like Latin ones.
    static func latin(_ text: String) -> String {
        guard text.unicodeScalars.contains(where: { (0x370...0x4FF).contains($0.value) }) else { return text }
        return String(text.map { lookalikes[$0] ?? $0 })
    }
    private static let lookalikes = Dictionary(uniqueKeysWithValues: zip(
        "АВЕЅІЈКМНОРСТУХаеѕіјорсухтΑΒΕΖΗΙΚΜΝΟΡΤΥΧοντ",
        "ABESIJKMHOPCTYXaesijopcyxtABEZHIKMNOPTYXovt"))

    /// Faded print can turn a dollar sign into an S: "S39.99".
    static func dollarSigns(_ text: String) -> String {
        text.replacing(/(^|[\s(])S(\d{1,4}\.\d{2})(?!\d)/) { "\($0.1)$\($0.2)" }
    }

    /// A slightly tilted scan puts prices on the wrong rows. This tries small tilts on each page, least first,
    /// and keeps the one where the receipt's own arithmetic works out.
    private func readStraightened(_ boxes: [TextBox]) -> ([Row], ReceiptDraft) {
        func attempt(_ tilts: [Int: Double]) -> (rows: [Row], draft: ReceiptDraft, score: Double) {
            let rows = Self.rows(from: boxes.map {
                TextBox($0.text, x: $0.x, y: $0.y + (tilts[Int($0.y)] ?? 0) * ($0.x + $0.width / 2), width: $0.width, height: $0.height)
            })
            var draft = ReceiptDraft()
            let score = readAmounts(rows, into: &draft)
            return (rows, draft, score)
        }
        var tilts: [Int: Double] = [:], best = attempt([:])
        for page in Set(boxes.map { Int($0.y) }).sorted() {
            for step in 1...40 where best.score < Self.fullScore {
                for tilt in [Double(step) * 0.002, Double(step) * -0.002] {
                    var trial = tilts
                    trial[page] = tilt
                    let result = attempt(trial)
                    if result.score > best.score + 0.3 { (best, tilts) = (result, trial) }
                }
            }
        }
        return (best.rows, best.draft)
    }

    // MARK: - Rows

    static func rows(from boxes: [TextBox]) -> [Row] {
        var rows: [Row] = []
        for box in boxes.sorted(by: { $0.y + $0.height / 2 < $1.y + $1.height / 2 }) {
            let middle = box.y + box.height / 2
            func distance(_ i: Int) -> Double { abs(rows[i].boxes[0].y + rows[i].boxes[0].height / 2 - middle) }
            let match = rows.indices.suffix(4).filter { i in
                distance(i) < min(rows[i].boxes[0].height, box.height) * 0.5
                    && !rows[i].boxes.contains { $0.x < box.x + box.width && box.x < $0.x + $0.width }
            }.min { distance($0) < distance($1) }
            if let match { rows[match].boxes.append(box) } else { rows.append(Row(boxes: [box])) }
        }
        return rows.map { row in
            var row = row
            row.boxes.sort { $0.x < $1.x }
            (row.label, row.cents) = splitAmount(row.text)
            return row
        }
    }

    /// Takes a trailing amount such as "$1,234.56", ". 12", "5.00-" or "3.99 T" off the end of a line.
    static func splitAmount(_ text: String) -> (String, Int?) {
        let pattern = /(?:^|\s)(-?)\s?(?:USD|US)?\s?\$?\s?(-?)(\d{1,3}(?:,\d{3})+|\d*)\s?\.\s?(\d{2})(-?)(?:\s?USD|\s[A-Z]{1,2})?$/
        guard let m = text.firstMatch(of: pattern) else {
            // A blurred point can be read as a comma, or as both: "$4,99" or "$4. ,99".
            guard let c = text.firstMatch(of: /(?:^|\s)\$\s?(\d{1,3})(?:\s?,|\s?\.\s?,)\s?(\d{2})$/),
                  let dollars = Int(c.1), let cents = Int(c.2) else { return (text, nil) }
            return (text[..<c.range.lowerBound].trimmingCharacters(in: .whitespaces), dollars * 100 + cents)
        }
        let dollars = Int(m.3.filter(\.isNumber)) ?? 0
        guard dollars < 1_000_000, let cents = Int(m.4) else { return (text, nil) }
        let negative = !m.1.isEmpty || !m.2.isEmpty || !m.5.isEmpty
        let label = text[..<m.range.lowerBound].trimmingCharacters(in: .whitespaces)
        return (label, (dollars * 100 + cents) * (negative ? -1 : 1))
    }

    // MARK: - Amounts

    /// Any Public Improvement Fee, until the shopping center is known.
    private static let improvementFeeID = "centerra-pif"

    private enum Kind { case item, subtotal, tax, totalTax, total, fee(String), tip, payment, ignored }

    private func kind(of row: Row, inMarijuanaStore: Bool = false, onPhoneBill: Bool = false) -> Kind {
        let key = row.key
        func has(_ words: String...) -> Bool { words.contains { key.contains($0) } }
        if let id = Self.listedCharge(row, onPhoneBill: onPhoneBill) { return .fee(id) }
        if Self.isSavings(row) || has("agerestricted", "valuedcustomer") { return .ignored }
        if has("retaildeliveryfe", "deliveryfeesco") { return .fee(FeeCheck.deliveryID) }
        if has("publicimp") || key.hasPrefix("pif") { return .fee(Self.improvementFeeID) }
        if has("retailsalesfe") || key.hasPrefix("rsf") { return .fee("centerra-rsf") }
        if has("rideregulatoryfe", "prearrangedride") { return .fee(FeeCheck.rideID) }
        if has("driversupportorg") { return .fee(FeeCheck.driverSupportID) }
        if has("bagfe", "bagcharge", "bagtax", "carryoutbag") { return .fee(FeeCheck.bagID) }
        // Some cities call their marijuana sales tax an excise tax.
        if inMarijuanaStore, has("excise") { return .tax }
        if has("excise") || has("tax") && has("firearm", "ammo", "ammunition") { return .fee(FeeCheck.exciseID) }
        if has("subtotal", "totalbeforetax") { return .subtotal }
        if has("taxable", "taxexempt", "taxid", "nontax") { return .ignored }
        if has("totaltax") { return .totalTax }
        if has("tax") || key == "esd" { return .tax }
        if has("total", "amountdue", "balancedue", "balancetopay") || key == "balance" { return .total }
        if key == "tip" || has("gratuity") { return .tip }
        if has("tender", "creditcard", "debit", "visa", "mastercard", "amex", "discover", "payment") { return .payment }
        if has("change", "cashback", "shipping", "yousaved", "giftcard", "authoriz") || ["cash", "credit"].contains(key) { return .ignored }
        return .item
    }

    /// What a store card or coupon saved. Most stores print it beside a price that is already lower, so it isn't an item.
    private static func isSavings(_ row: Row) -> Bool { (row.key.contains("savings") || row.key.contains("yousaved")) && (row.cents ?? 0) >= 0 }

    /// One line can cover two charges. They are split once the date is known.
    private static let sharedLines = ["bill-both": [FeeCheck.line911ID, FeeCheck.line988ID], "bill-all": [FeeCheck.line911ID, FeeCheck.line988ID, FeeCheck.lineTDAID],
                                      "rental-both": [FeeCheck.vehicleRentalID, FeeCheck.congestionID], "phone-both": [FeeCheck.prepaid911ID, FeeCheck.prepaid988ID],
                                      "phone-all": [FeeCheck.prepaid911ID, FeeCheck.prepaid988ID, FeeCheck.prepaidTDAID]]
    private static let listedIDs = Set([FeeCheck.vehicleRentalID, FeeCheck.congestionID, FeeCheck.wasteTireID, bill911] + FeeCheck.otherChargeIDs + sharedLines.keys)

    /// A 911 line on a phone bill, which can be the state's or a local one. They are told apart once the date is known.
    private static let bill911 = "bill-911"

    /// The state's charges on rental cars, tires, paint, and phone and utility bills. A shop's own tire disposal charge isn't one.
    private static func listedCharge(_ row: Row, onPhoneBill: Bool) -> String? {
        let key = row.key, words = row.label.lowercased()
        func has(_ words: String...) -> Bool { words.contains { key.contains($0) } }
        let isRental = has("roadsafety", "rdsafety", "dailyvehiclerental", "vehicledailyrental"), isCongestion = has("congestion")
        if isRental || isCongestion { return isRental && isCongestion ? "rental-both" : isRental ? FeeCheck.vehicleRentalID : FeeCheck.congestionID }
        if has("wastetire", "statetirefe", "coloradotirefe", "cotirefe", "tirerecyclingfe") { return FeeCheck.wasteTireID }
        if has("paintcare", "paintstewardship", "paintrecyclingfe", "paintassessment") { return FeeCheck.paintID }
        // A utility's own assistance program is a different charge.
        if has("easbc", "systembenefit") || has("energyassistance") && !has("program") { return FeeCheck.energyAssistanceID }
        if has("emergencytelephone") { return bill911 }
        // Monthly phone bills have surcharges of their own.
        let isMonthly = onPhoneBill || words.contains("surcharge") || has("monthly")
        let is911 = words.contains(/\be?-?911\b/), is988 = words.contains(/\b988\b/), isTDA = has("disabilityaccess", "relayserv") || words.contains(/\btda\b/)
        guard is911 || is988 || isTDA, isTDA || has("fee", "charge", "chg", "tax", "prepaid", "wireless") || ["e", "state", "county", "local"].contains(key) || key.isEmpty else { return nil }
        if isMonthly {
            if is911 && is988 { return isTDA ? "bill-all" : "bill-both" }
            return is911 ? bill911 : is988 ? FeeCheck.line988ID : FeeCheck.lineTDAID
        }
        if is911 && is988 { return isTDA ? "phone-all" : "phone-both" }
        return is911 ? FeeCheck.prepaid911ID : is988 ? FeeCheck.prepaid988ID : FeeCheck.prepaidTDAID
    }

    private static func isPhoneBill(_ lines: [String]) -> Bool {
        lines.contains { $0.contains(/\b(billing (period|date|cycle)|bill (date|period|cycle)|service period|statement date|account (number|no|#)|monthly (charges?|service|plan)|autopay|per line|\d+ lines?)\b/) }
            && !lines.contains { $0.contains(/\b(prepaid|refill|top-?up|airtime)\b/) }
    }

    /// The state's surcharge is a few cents a line. A local 911 charge is usually over a dollar.
    private func sortBill911(_ draft: inout ReceiptDraft, today: TaxDate) {
        draft.feeCents[Self.bill911] = nil
        let state = engine.rules.listedCharge(FeeCheck.line911ID)?.amounts(on: draft.date ?? today)?.first
        for (cents, label) in draft.bill911 {
            let isLocal = label.contains(/county|local|authority|emergency telephone|\betc\b/)
            let fits = state.map { $0 > 0 && cents.isMultiple(of: $0) && cents <= 10 * $0 } ?? (cents <= 50)
            draft.feeCents[!isLocal && (fits || label.contains(/\bstate(wide)?\b/)) ? FeeCheck.line911ID : FeeCheck.local911ID, default: 0] += cents
        }
    }

    // MARK: - Vehicle registrations

    /// Only a registration lists these. Rental receipts mention road safety too.
    private static func isRegistration(_ rows: [Row]) -> Bool {
        rows.contains { $0.key.contains("ownershiptax") || $0.key.contains("bridgesafety") } && !rows.contains { $0.key.contains("congestion") || $0.key.contains("rental") }
    }

    /// Everything on a registration is a government charge, so there are no items.
    private func readRegistration(_ rows: [Row], into draft: inout ReceiptDraft) -> Double {
        var total: Int?, tax = 0, score = 0.0
        for row in rows {
            guard let cents = row.cents, cents > 0 else { continue }
            let key = row.key, words = row.label.lowercased()
            func has(_ words: String...) -> Bool { words.contains { key.contains($0) } }
            func add(_ id: String) { draft.feeCents[id, default: 0] += cents; score += 0.2 }
            if has("ownershiptax") || words.contains(/\bsot\b/) { add(FeeCheck.ownershipTaxID) }
            else if has("roadsafety") { add(FeeCheck.roadSafetyID) }
            else if has("bridgesafety") { add(FeeCheck.bridgeSafetyID) }
            else if has("equalization", "roadusage") { add(FeeCheck.electricRoadID) }
            else if has("electric", "plugin") || words.contains(/\bev\b/) { add(FeeCheck.electricID) }
            else if has("coloradowild", "wildpass") { add(FeeCheck.wildPassID) }
            else if has("msrp", "taxablevalue", "purchaseprice", "vehicleprice", "listprice", "subtotal", "weight") || key.isEmpty { continue }
            else {
                switch kind(of: row) {
                case .total, .totalTax: total = total ?? cents
                case .tax: tax += cents
                case .payment, .ignored, .subtotal, .tip: continue
                case .item, .fee: if total == nil { add(FeeCheck.otherRegistrationID) }
                }
            }
        }
        draft.taxCents = tax
        draft.taxLines = tax > 0 ? [tax] : []
        draft.typesAreSettled = true
        draft.printedTotal = total
        let sum = draft.feeCents.values.reduce(tax, +)
        if let total, total >= sum { draft.totalCents = total }
        return total == sum ? Self.fullScore : score
    }

    private func splitSharedLines(_ draft: inout ReceiptDraft, today: TaxDate) {
        if !draft.bill911.isEmpty { sortBill911(&draft, today: today) }
        for (line, ids) in Self.sharedLines {
            guard let cents = draft.feeCents.removeValue(forKey: line) else { continue }
            let parts = engine.split(cents, between: ids, on: draft.date ?? today) ?? [ids[0]: cents]
            draft.feeCents.merge(parts, uniquingKeysWith: +)
        }
    }

    /// The score when both the items and the totals add up.
    private static let fullScore = 10.0

    /// Returns a score for how well the amounts fit together.
    private func readAmounts(_ rows: [Row], into draft: inout ReceiptDraft) -> Double {
        var subtotal: Int?, total: Int?, taxes: [Int] = [], totalTax: Int?, reachedTotals = false, score = 0.0, tips = 0
        var nameless: Int?, savings = 0, isNextRestricted = false
        if Self.isRegistration(rows) { return readRegistration(rows, into: &draft) }
        let words = rows.map { $0.text.lowercased() }
        let isUtilityBill = words.contains { $0.contains(/\b(kwh|therms?)\b/) } || rows.contains { Self.listedCharge($0, onPhoneBill: false) == FeeCheck.energyAssistanceID }
        let fuel = isUtilityBill ? nil : Self.fuelSale(rows), isPhoneBill = Self.isPhoneBill(words)
        draft.isFromMarijuanaStore = words.contains { $0.contains(Self.marijuanaStore) }
        draft.saysMedical = words.contains { $0.contains(/\bmed(ical)?\b/) }
        let atMarijuanaStore = draft.isFromMarijuanaStore
        func kind(of row: Row) -> Kind {
            // "TOTAL FUEL" and "GAS TOTAL" are the fuel itself.
            if let fuel, row.cents == fuel.cents, row.label.lowercased().contains(/fuel|\bgas\b/) { return .item }
            return self.kind(of: row, inMarijuanaStore: atMarijuanaStore, onPhoneBill: isPhoneBill)
        }
        for row in rows {
            // Some receipts print the total at the top, so it only ends the items once there are some.
            let hasAmounts = !draft.items.isEmpty || subtotal != nil
            if case .payment = kind(of: row), hasAmounts { reachedTotals = true }
            if row.key.contains("agerestricted"), !row.text.contains(/\b1[68]\b/), !reachedTotals {
                // A tilted photo can put the first one above its item.
                if draft.items.isEmpty { isNextRestricted = true } else { draft.items[draft.items.count - 1].isAgeRestricted = true }
            }
            guard let cents = row.cents else {
                if case .item = kind(of: row), !reachedTotals, !draft.items.isEmpty, row.key.count > 3 {
                    if let i = nameless { draft.items[i].name = Self.itemName(row.label); nameless = nil; continue } 
                    // Leave off what remains of the price, such as ",99".
                    draft.unpriced.append(Self.itemName(row.label.replacing(/\s+[^A-Za-z\s]{0,4}[.,\s]\d{2}$/, with: "")))
                }
                continue
            }
            score += row.key.isEmpty ? -0.2 : 0.2
            if let rate = Self.taxRate(row.text, tax: cents) { draft.taxRates.append(rate) }
            if Self.isSavings(row), !reachedTotals { savings += cents }
            switch kind(of: row) {
            case .fee(let id):
                draft.feeCents[id, default: 0] += cents
                if id == Self.bill911 { draft.bill911.append((cents, row.label.lowercased())) }
                if ![FeeCheck.rideID, FeeCheck.driverSupportID, FeeCheck.bagID].contains(id), !Self.listedIDs.contains(id) { reachedTotals = true }
            case .tip: tips += cents
            case .subtotal: subtotal = subtotal ?? cents; reachedTotals = true
            case .tax:
                taxes.append(cents)
                reachedTotals = true
                if let group = Self.taxGroup(row.text, tax: cents) { draft.taxGroups.append(group) }
            case .totalTax: totalTax = cents
            case .total: total = total ?? cents; if hasAmounts { reachedTotals = true }
            case .payment, .ignored: break
            case .item:
                guard !reachedTotals, !row.key.isEmpty, cents != 0 else { continue }
                // Repeats the price of the item above it.
                if row.key.hasPrefix("netprice"), !draft.items.isEmpty { continue }
                // Some stores print the subtotal under another name, such as "Eat In".
                if draft.items.count > 1, draft.items.reduce(0, { $0 + $1.cents }) == cents {
                    subtotal = cents
                    reachedTotals = true
                } else {
                    draft.items.append(.init(name: Self.itemName(row.label), cents: cents, category: .general))
                    draft.items[draft.items.count - 1].taxLetter = row.text.firstMatch(of: /\d\s([A-Z])$/).map { String($0.1) }
                    (draft.items[draft.items.count - 1].isAgeRestricted, isNextRestricted) = (isNextRestricted, false)
                    draft.items[draft.items.count - 1].isCutOff = row.text.contains(/(^|\s)\$?\.\d{2}(\s[A-Z])?$/)
                    // Some stores print a code, quantity and unit price, with the name on the next line.
                    nameless = row.key.count <= 3 && row.label.contains(/\d{5}|\$\s?\d/) ? draft.items.count - 1 : nil
                }
            }
        }
        if let fuel {
            Self.apply(fuel, rows: rows, total: total, to: &draft.items)
            if fuel.gallonThousandths == nil { draft.doubts.append(.noGallons) } else if fuel.isWorkedOut { draft.doubts.append(.gallonsWorkedOut) } else { score += 3 }
            // The amount on the card line is the total when no other line says so.
            let paid = draft.items.reduce(taxes.reduce(0, +)) { $0 + $1.cents }
            if total == nil, rows.contains(where: { $0.cents == paid }) { total = paid }
            // Fuel has no sales tax, so a pump receipt often doesn't mention any.
            if taxes.isEmpty, totalTax == nil, draft.items.count == 1, total == fuel.cents { taxes = [0] }
        }
        // One line can have the whole tax, with its parts listed by rate further down.
        let byRate = draft.taxRates.reduce(0) { $0 + $1.cents }
        if draft.taxRates.count > 1, taxes.contains(byRate) { taxes = [byRate] }
        draft.taxCents = totalTax ?? (taxes.isEmpty ? nil : taxes.reduce(0, +))
        var fees = draft.feeCents.values.reduce(0, +)
        draft.taxLines = taxes
        draft.tipCents = tips
        // Only useful if every tax line says what it was charged on.
        if draft.taxGroups.count != taxes.count { draft.taxGroups = [] }
        let grouped = draft.taxGroups.reduce(0) { $0 + $1.cents }
        // No one buys $5 of bags, so a larger amount was misread. The rest of the receipt gives the real one.
        if let bag = draft.feeCents[FeeCheck.bagID], bag > 500 {
            let rest = total.map { $0 - (draft.taxCents ?? 0) - (fees - bag) - tips - (subtotal ?? grouped) } ?? 0
            draft.feeCents[FeeCheck.bagID] = grouped > 0 && (1...500).contains(rest) ? rest : nil
        }
        fees = draft.feeCents.values.reduce(0, +)
        if subtotal == nil, grouped > 0, let total, let tax = draft.taxCents, total - tax - fees - tips == grouped { subtotal = grouped }
        // Some stores count the bag charge, or the state's charge on each tire or can of paint, in the subtotal.
        let inside = draft.feeCents.reduce(0) { $0 + ($1.key == FeeCheck.bagID || Self.listedIDs.contains($1.key) ? $1.value : 0) }
        if inside > 0, let whole = subtotal, draft.items.reduce(inside, { $0 + $1.cents }) == whole { subtotal = whole - inside }
        let totalsAgree = subtotal != nil && total != nil && draft.taxCents.map { [0, tips].contains(total! - subtotal! - $0 - fees) } == true
        if totalsAgree { score += 6 }
        if let subtotal, draft.items.reduce(0, { $0 + $1.cents }) == subtotal { score += 4 }

        // Without a subtotal line, the total and the tax still show what the items come to.
        if subtotal == nil, fuel == nil, let total, let tax = draft.taxCents, tax > 0, case let goods = total - tax - fees - tips, goods > 0, !draft.items.isEmpty {
            func sum() -> Int { draft.items.reduce(0) { $0 + $1.cents } }
            // Here the savings still had to be taken off.
            if savings > 0, sum() - savings == goods { draft.items.append(.init(name: "Savings", cents: -savings, category: .general)) }
            let cut = draft.items.indices.filter { draft.items[$0].isCutOff }
            if cut.count == 1, case let missing = goods - sum(), missing > 0, missing < 100_00, missing.isMultiple(of: 100) {
                draft.items[cut[0]].cents += missing
                draft.doubts.append(.priceCorrected(draft.items[cut[0]].name))
                score += 6
            } else if sum() == goods { score = Self.fullScore }
        }

        // With no tax line, everything adding up to the total means no tax was charged.
        let itemSum = draft.items.reduce(0) { $0 + $1.cents }
        if draft.taxCents == nil, itemSum > 0, subtotal ?? itemSum == itemSum, itemSum + fees + tips == total {
            draft.taxCents = 0
            score = Self.fullScore
        }

        // No Colorado rate comes near 15%, so a larger amount is another line misread as tax. Marijuana, Boulder's tax on vapes and Aspen's on all tobacco are the exceptions.
        if draft.isFromMarijuanaStore { draft.highestTaxPercent = 30 }
        if words.contains(where: { $0.contains("boulder") }), words.contains(where: { $0.contains(/\b(vapes?|vaping|esd|nic|nicotine|e-?liquid|e-?juice)\b|smoking device/) }) { draft.highestTaxPercent = 50 }
        if words.contains(where: { $0.contains("aspen") }), words.contains(where: { $0.contains(/\b(vapes?|vaping|esd|nic|nicotine|e-?liquid|e-?juice|zyn|pouch(es)?|cigars?|cigarillos?|tobacco|snus|snuff|chew)\b|smoking device/) }) { draft.highestTaxPercent = 55 }
        let highest = draft.highestTaxPercent
        let taxable = subtotal ?? draft.items.reduce(0) { $0 + $1.cents }
        if let tax = draft.taxCents, taxable > 0, !(0...(taxable * highest / 100)).contains(tax) { draft.taxCents = nil }

        if let subtotal, subtotal > 0 {
            if draft.taxCents == nil, let total, case let tax = total - subtotal - fees - tips, tax > 0, tax <= subtotal * highest / 100 {
                draft.taxCents = tax
                draft.doubts.append(.taxFromTotal)
            }
            if draft.items.isEmpty {
                if let items = itemsBelowTotals(rows, subtotal: subtotal) { draft.items = items; score += 4 }
                else { draft.items = [.init(name: "All items", cents: subtotal, category: .general)] }
            }
            if totalsAgree { correctOneDigit(in: &draft, subtotal: subtotal) }
        }
        if let subtotal, draft.items.reduce(0, { $0 + $1.cents }) != subtotal { draft.doubts.append(.itemsDoNotMatchSubtotal) }
        if draft.items.isEmpty { draft.doubts.append(.noItems) }
        if draft.taxCents == nil { draft.doubts.append(.noTax) }
        // A smaller total was reduced by something like a gift card, or misread.
        let charged = draft.items.reduce(0) { $0 + $1.cents } + (draft.taxCents ?? 0) + fees
        draft.printedTotal = total
        if let total, total >= charged { draft.totalCents = total }

        let everything = rows.map { $0.text.lowercased() }
        func mentions(_ words: String...) -> Bool { everything.contains { line in words.contains { line.contains($0) } } }
        draft.isDelivery = draft.feeCents[FeeCheck.deliveryID] != nil || mentions("ship to", "delivered to", "delivery address")
        let restaurant = !draft.isDelivery && mentions("server:", "guest count", "guest number", "eat in", "dine in", "table ")
        let ride = draft.feeCents[FeeCheck.rideID] != nil || mentions("trip fare", "you rode with", "uberx", "lyft fare")
        draft.typesAreSettled = ride || restaurant || isUtilityBill || draft.items.allSatisfy(\.category.isFuel) && fuel != nil
        for i in draft.items.indices where !draft.items[i].category.isFuel {
            draft.items[i].category = ride ? .ride : isUtilityBill ? .homeEnergy : restaurant ? .preparedFood : Self.guessCategory(draft.items[i].name)
            // Tobacco and nicotine need an age check too, but those are usually named.
            if draft.items[i].category == .general, draft.items[i].isAgeRestricted, !draft.isFromMarijuanaStore { draft.items[i].category = .alcohol }
            // Software in a box was already taxed before 2027, like other goods.
            if draft.items[i].category == .general, (draft.taxCents ?? 0) == 0, Self.isSoftware(draft.items[i].name) { draft.items[i].category = .downloadedSoftware }
        }
        let checked = draft.items.filter { $0.category == .alcohol && $0.isAgeRestricted && Self.guessCategory($0.name) != .alcohol }.map(\.name)
        if !checked.isEmpty { draft.doubts.append(.ageRestricted(checked)) }
        return score
    }

    /// Reads "$12.97 @ 2.25%", and checks that it gives the printed tax.
    static func taxGroup(_ text: String, tax: Int) -> ReceiptDraft.TaxGroup? {
        guard let m = text.firstMatch(of: /(\d+)\s?[.,]\s?(\d{2})\s*@\s*(\d{1,2})(?:\s?[.,]\s?(\d{1,3}))?\s*%/),
              let dollars = Int(m.1), let cents = Int(m.2), let whole = Int(m.3) else { return nil }
        let part = m.4.map { $0 + String(repeating: "0", count: 3 - $0.count) }.flatMap { Int($0) } ?? 0
        let group = ReceiptDraft.TaxGroup(cents: dollars * 100 + cents, rate: whole * 1000 + part)
        return abs(group.cents * group.rate - tax * 100_000) <= 100_000 ? group : nil
    }

    /// Reads "2.250% Tax A 0.33", which doesn't say what it was charged on.
    static func taxRate(_ text: String, tax: Int) -> ReceiptDraft.TaxRate? {
        guard tax > 0, !text.contains("@"), let m = text.firstMatch(of: /^\W*(\d{1,2})\s?[.,]\s?(\d{1,3})\s*%/), let whole = Int(m.1), (1...15).contains(whole),
              let part = Int(m.2 + String(repeating: "0", count: 3 - m.2.count)) else { return nil }
        // Only the letter after "Tax", which is often misread.
        let letter = text.firstMatch(of: /%\s*\w{3,4}\s+([A-Z])\b/).map { String($0.1) }
        return .init(rate: whole * 1000 + part, cents: tax, letter: letter)
    }

    /// Finds the state's gun and ammunition tax when the receipt doesn't name it clearly.
    private func findAmmunitionTax(_ draft: inout ReceiptDraft, today: TaxDate) {
        // Without a readable date, only a tax the receipt names counts.
        guard draft.date != nil || draft.feeCents[FeeCheck.exciseID] != nil,
              let excise = engine.exciseTax(on: draft.date ?? today), !draft.items.isEmpty else { return }
        let sum = draft.items.reduce(0) { $0 + $1.cents }
        func fits(_ amount: Int, _ cents: Int) -> Bool { cents >= 50 && abs(excise.cents(on: amount) - cents) <= 1 }
        if draft.feeCents[excise.id] == nil {
            if draft.taxLines.count > 1, draft.taxGroups.isEmpty, let i = draft.taxLines.firstIndex(where: { fits(sum, $0) }) {
                draft.feeCents[excise.id] = draft.taxLines.remove(at: i)
                draft.taxCents = draft.taxLines.reduce(0, +)
                draft.doubts.removeAll { $0 == .noTax || $0 == .taxFromTotal }
            } else if let total = draft.totalCents, let tax = draft.taxCents, tax > 0, !draft.doubts.contains(.taxFromTotal),
                      case let gap = total - sum - tax - draft.tipCents - draft.feeCents.values.reduce(0, +),
                      fits(sum, gap) || draft.items.contains(where: { fits($0.cents, gap) }) {
                draft.feeCents[excise.id] = gap
            } else { return }
            draft.doubts.append(.ammunitionTax)
        }
        guard let paid = draft.feeCents[excise.id], paid > 0 else { return }
        // A single item must be what was taxed, even if its price was misread.
        if fits(sum, paid) || draft.items.count == 1 {
            for i in draft.items.indices { draft.items[i].category = .ammunition }
            draft.typesAreSettled = true
        }
        else if let i = draft.items.firstIndex(where: { fits($0.cents, paid) }) { draft.items[i].category = .ammunition }
    }

    private func rates(in place: String, on date: TaxDate) -> [ItemCategory: Int] {
        Dictionary(uniqueKeysWithValues: [ItemCategory.general, .groceries, .preparedFood].compactMap { c in
            let test = Receipt(date: date, placeID: place, lines: [.init(category: c, cents: 100_000)], printedTaxCents: 0)
            guard let result = try? engine.breakdown(of: test), result.unverifiedItems.isEmpty else { return nil }
            return (c, result.expectedLowCents)
        })
    }

    /// Tells food from other goods by the tax at each rate, and by the letters beside the prices.
    /// Some stores print food's rate on everything, and the rest of the rate on other goods.
    private func useTaxRates(_ draft: inout ReceiptDraft) {
        guard !draft.taxRates.isEmpty, !draft.typesAreSettled, draft.feeCents[FeeCheck.exciseID] == nil, let date = draft.date, let place = draft.placeID,
              draft.taxRates.reduce(0, { $0 + $1.cents }) == draft.taxCents, (1...14).contains(draft.items.count),
              draft.items.allSatisfy({ $0.cents > 0 && [.general, .groceries, .preparedFood, .alcohol].contains($0.category) }) else { return }
        let known = rates(in: place, on: date)
        guard let high = known[.general], let low = known[.groceries], high > low else { return }
        func near(_ a: Int, _ b: Int) -> Bool { abs(a - b) <= 5 }
        let isStacked = draft.taxRates.contains { near($0.rate, high - low) }, all = draft.items.reduce(0) { $0 + $1.cents }
        guard draft.taxRates.allSatisfy({ near($0.rate, high) || near($0.rate, low) || near($0.rate, high - low) }) else { return }
        func fits(_ food: Set<Int>) -> Bool {
            let foodCents = food.reduce(0) { $0 + draft.items[$1].cents }, goods = all - foodCents
            var bases = isStacked ? [(high - low, goods), (low, all)] : [(high, goods), (low, foodCents)]
            bases.removeAll { $0.0 == 0 || $0.1 == 0 }
            return bases.count == draft.taxRates.count && bases.allSatisfy { base in
                !food.contains { draft.items[$0].category == .alcohol } && draft.taxRates.contains { near($0.rate, base.0) && abs(base.1 * $0.rate - $0.cents * 100_000) <= 100_000 }
            }
        }
        func subsets(_ groups: [[Int]]) -> [Set<Int>] { (0..<(1 << groups.count)).map { mask in Set(groups.indices.filter { mask >> $0 & 1 == 1 }.flatMap { groups[$0] }) }.filter(fits) }
        let items = Array(draft.items.indices), letters = Dictionary(grouping: items) { draft.items[$0].taxLetter ?? "" }
        // Every item with the same letter is taxed alike.
        var found = letters[""] == nil ? subsets(Array(letters.values)) : []
        if found.count != 1 { found = subsets(items.map { [$0] }) }
        if found.count > 1 {
            func agreement(_ food: Set<Int>) -> Int { items.count { food.contains($0) == (draft.items[$0].category == .groceries) } }
            let most = found.map(agreement).max()
            found = found.filter { agreement($0) == most }
        }
        guard found.count == 1 else { return }
        for i in items {
            if found[0].contains(i) { draft.items[i].category = .groceries } else if draft.items[i].category == .groceries { draft.items[i].category = .general }
        }
        draft.typesAreSettled = true
    }

    /// Sorts the items by the rates on the tax lines, which are more reliable than their names.
    private func useTaxGroups(_ draft: inout ReceiptDraft) {
        guard !draft.taxGroups.isEmpty, draft.items.allSatisfy({ $0.cents > 0 }), draft.feeCents[FeeCheck.exciseID] == nil,
              let date = draft.date else { return }
        var groups = draft.taxGroups
        // With one tax line, anything it leaves out wasn't taxed.
        if groups.count == 1, let total = draft.totalCents, let tax = draft.taxCents {
            let rest = total - tax - draft.tipCents - draft.feeCents.values.reduce(0, +) - groups[0].cents
            if rest > 0 { groups.append(.init(cents: rest, rate: 0)) }
        }
        func rates(in place: String) -> [ItemCategory: Int] { self.rates(in: place, on: date) }
        if draft.placeID == nil, draft.doubts.contains(.noPlace), groups.count > 1 {
            // Hundreds of towns share the same rates, so this only looks at the cities covered by hand.
            let matches = places.filter { place in
                guard place.isFromStateTables != true else { return false }
                let known = rates(in: place.id)
                return (place.localFees ?? []).isEmpty && [known[.groceries], known[.general]].allSatisfy { r in groups.contains { g in r.map { abs($0 - g.rate) <= 5 } ?? false } }
            }
            // The parts of a city can have the same rates. Then it's just that city.
            let cities = matches.filter { place in !matches.contains { $0.id == place.partOf } }
            if cities.count == 1 {
                draft.placeID = cities[0].id
                draft.doubts.removeAll { $0 == .noPlace }
                draft.doubts.append(.placeFromRates)
            }
        }
        guard let place = draft.placeID else { return }
        let rates = rates(in: place)
        func category(_ rate: Int, now: ItemCategory) -> ItemCategory? {
            func fits(_ c: ItemCategory) -> Bool { rates[c == .alcohol ? .general : c].map { abs($0 - rate) <= 5 } ?? false }
            return fits(now) ? now : [.general, .groceries, .preparedFood].first(where: fits)
        }
        // A rate the app doesn't know says nothing about the items.
        guard groups.allSatisfy({ category($0.rate, now: .general) != nil }) else { return }

        func settle() {
            draft.doubts.removeAll { $0 == .itemsDoNotMatchSubtotal || $0 == .noItems }
            draft.typesAreSettled = true
        }
        if groups.count == 1 {
            guard draft.items.reduce(0, { $0 + $1.cents }) == groups[0].cents else { return }
            for i in draft.items.indices { draft.items[i].category = category(groups[0].rate, now: draft.items[i].category)! }
            draft.typesAreSettled = true
            return
        }
        if groups.count == 2, let (second, missing) = Self.split(draft.items, groups, { category($0.rate, now: $1.category) == $1.category }) {
            for i in draft.items.indices { draft.items[i].category = category(groups[second.contains(i) ? 1 : 0].rate, now: draft.items[i].category)! }
            if let missing {
                let name = draft.unpriced.isEmpty ? "Unreadable item" : Self.itemName(draft.unpriced.joined(separator: " + "))
                draft.items.append(.init(name: name, cents: missing.cents, category: category(groups[missing.group].rate, now: .general)!))
                draft.doubts.append(.priceFilledIn(name))
            }
            return settle()
        }
        draft.items = groups.map { g in
            let percent = String(format: "%g", Double(g.rate) / 1000)
            return .init(name: g.rate == 0 ? "Untaxed items" : "Items taxed at \(percent)%", cents: g.cents, category: category(g.rate, now: .general)!)
        }
        settle()
        draft.doubts.append(.groupedByRate)
    }

    /// Finds which items belong to the second group, allowing for one missing price. Ties go to the split that agrees with
    /// the most item names.
    private static func split(_ items: [ReceiptDraft.Item], _ groups: [ReceiptDraft.TaxGroup],
                              _ agrees: (ReceiptDraft.TaxGroup, ReceiptDraft.Item) -> Bool) -> (Set<Int>, missing: (group: Int, cents: Int)?)? {
        guard (1...14).contains(items.count) else { return nil }
        let fit = groups.map { g in items.map { agrees(g, $0) ? 1 : 0 } }
        var best: (score: Int, mask: Int, missing: (Int, Int)?)?, exact = false
        for mask in 0..<(1 << items.count) {
            var left = groups.map(\.cents), score = 0
            for i in items.indices { let g = mask >> i & 1; left[g] -= items[i].cents; score += fit[g][i] }
            guard left.min()! >= 0, left.contains(0) else { continue }
            let whole = left == [0, 0]
            if exact && !whole { continue }
            if (whole && !exact) || score > best?.score ?? -1 {
                best = (score, mask, whole ? nil : left[0] > 0 ? (0, left[0]) : (1, left[1]))
                exact = whole
            }
        }
        return best.map { b in (Set(items.indices.filter { b.mask >> $0 & 1 == 1 }), b.missing.map { (group: $0.0, cents: $0.1) }) }
    }

    /// Fixes a price such as 8.40 read from a printed 8.48, but only if exactly one such fix makes the items add up.
    static let misreadDigits: Set<Set<Int>> = [[0, 8], [0, 6], [6, 8], [3, 8], [5, 6], [1, 7], [8, 9], [3, 5], [1, 4], [4, 9], [0, 9], [5, 8]]

    private func correctOneDigit(in draft: inout ReceiptDraft, subtotal: Int) {
        let missing = subtotal - draft.items.reduce(0) { $0 + $1.cents }
        guard missing != 0 else { return }
        var fixes: [(item: Int, cents: Int)] = []
        for (i, item) in draft.items.enumerated() where item.cents > 0 {
            for place in [1, 10, 100, 1_000] where item.cents >= place && missing % place == 0 {
                let digit = item.cents / place % 10, fixed = digit + missing / place
                if (0...9).contains(fixed), Self.misreadDigits.contains([digit, fixed]) { fixes.append((i, item.cents + missing)) }
            }
        }
        guard fixes.count == 1 else { return }
        draft.items[fixes[0].item].cents = fixes[0].cents
        draft.doubts.append(.priceCorrected(draft.items[fixes[0].item].name))
    }

    /// Online orders list items after the totals, with each price on a line of its own.
    private func itemsBelowTotals(_ rows: [Row], subtotal: Int) -> [ReceiptDraft.Item]? {
        var items: [ReceiptDraft.Item] = [], start = (rows.lastIndex { if case .total = kind(of: $0) { $0.cents != nil } else { false } } ?? -1) + 1
        for i in rows.indices where i >= start && rows[i].key.isEmpty {
            guard let cents = rows[i].cents, cents != 0 else { continue }
            let name = rows[start..<i].suffix(7).map(\.text).max { $0.count < $1.count }
            items.append(.init(name: Self.itemName(name ?? "Item"), cents: cents, category: .general))
            start = i + 1
        }
        return !items.isEmpty && items.reduce(0, { $0 + $1.cents }) == subtotal ? items : nil
    }

    static func itemName(_ label: String) -> String {
        // A leading "T" marks a taxed item.
        // Some print a dash and a dollar sign between the name and the price.
        let name = label.replacing(/^\s*T\s+/, with: "").replacing(/\s*-\s*\$\s*$/, with: "").trimmingCharacters(in: CharacterSet(charactersIn: " -+*.:_"))
        return name.count > 60 ? String(name.prefix(59)) + "…" : name
    }

    static func lacksNicotineTax(_ name: String) -> Bool {
        name.lowercased().contains(/\b(0\s?mg|(nicotine|nic)[ -]free|coils?|battery|batteries|chargers?|gum|patch|patches|lozenges?)\b/)
    }

    static func guessCategory(_ name: String) -> ItemCategory {
        let foods: Set = ["milk", "bread", "eggs", "egg", "banana", "bananas", "apple", "apples", "cheese", "yogurt", "butter",
                          "chicken", "beef", "rice", "pasta", "cereal", "flour", "lettuce", "tomato", "tomatoes", "onion", "onions",
                          "potato", "potatoes", "carrots", "avocado", "produce", "grocery"]
        let words = name.lowercased().split { !$0.isLetter }.map(String.init)
        if words.contains(where: { ["ammo", "ammunition"].contains($0) }) { return .ammunition }
        if name.lowercased().contains(/\b(marijuana|cannabis|thc|pre-?rolls?|indica|sativa|kief|live (resin|rosin))\b/), !name.lowercased().contains(/\bthc[- ]free\b/), !isMarijuanaAccessory(name) { return .retailMarijuana }
        // Nicotine-free liquid, spare parts and quitting aids don't have the state's nicotine tax.
        if !lacksNicotineTax(name) {
            if words.contains(where: { ["vape", "vapes", "nic", "eliquid", "ejuice", "juul"].contains($0) }) { return .vape }
            if words.contains(where: { ["nicotine", "zyn"].contains($0) }) { return .nicotine }
            if words.contains(where: { ["cigarette", "cigarettes", "marlboro"].contains($0) }) || name.lowercased().contains("pall mall") { return .cigarettes }
            if words.contains(where: { ["tobacco", "cigar", "cigars", "cigarillo", "cigarillos", "swisher", "copenhagen", "skoal", "snus"].contains($0) }),
               !words.contains(where: { ["cutter", "lighter", "case", "humidor"].contains($0) }) { return .tobacco }
        }
        if name.lowercased().contains(/\b(beers?|ale|ipa|lager|stout|pilsner|wine|vodka|whiske?y|bourbon|tequila|champagne|prosecco|merlot|cabernet|chardonnay|sauvignon)\b/),
           !name.lowercased().contains(/\b(root|ginger|vinegar|cooking|glass(es)?|opener|rack|mug|batter(ed)?|bread|cheese|brats?|sauce|charms?|cooler|bag|boots?)\b/) { return .alcohol }
        return words.contains { foods.contains($0) } ? .groceries : .general
    }

    /// Software, apps and online services such as a chatbot. Other subscriptions, such as news or video, may not count as software.
    static func isSoftware(_ name: String) -> Bool {
        let name = name.lowercased()
        if name.contains(/\b(software|saas|antivirus|chatgpt|openai|claude|anthropic|copilot|github|microsoft 365|office 365|adobe|photoshop|creative cloud|quickbooks|turbotax|1password|dropbox|canva|zoom)\b/) { return true }
        return name.contains(/\b(subscription|license)\b/)
            && !name.contains(/\b(news\w*|times|post|magazine|journal|meals?|food|coffee|snacks?|wine|box|crate|gym|fitness|club|music|video|tv|stream\w*|movies?|books?|audio\w*|fishing|hunting|driver\w*|marriage|plates?)\b/)
    }

    // MARK: - Place and store

    private func readPlace(_ rows: [Row], into draft: inout ReceiptDraft) {
        // Names with a note in parentheses are areas, which no receipt prints.
        let cities = places.filter { ($0.localFees ?? []).isEmpty && $0.partOf == nil && !$0.name.contains("(") }
        let lines = rows.flatMap { $0.boxes.map { $0.text.replacing(/(?i)\bft\.?\s*(?=(collins|lupton|morgan)\b)/, with: "Fort ")
            // A tilted photo can lose or garble the first part, such as "F1." or ". ".
            .replacing(/(?i)^.{0,4}?\b(?=(collins|lupton|morgan),?\s+co\b)/, with: "Fort ") } }
        let address = /([A-Za-z][A-Za-z .]*?),?\s+CO\.?\s+\d{5}/
        let addressed = lines.compactMap { $0.firstMatch(of: address).map { String($0.1).trimmingCharacters(in: .whitespaces) } }
        // A street can share a city's name, so use the last one. "Boulder County" isn't Boulder.
        // Many towns are named after common words, such as Eagle and Golden, so those only count right before "CO".
        func city(in text: String, isBeforeState: Bool) -> Place? {
            let text = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            return cities.compactMap { place -> (Place, String.Index)? in
                let name = place.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
                guard text.contains(name) else { return nil }
                let escaped = NSRegularExpression.escapedPattern(for: name)
                if place.isFromStateTables == true {
                    if name == "center", !(isBeforeState && text == name) { return nil }
                    let pattern = "\\b\(escaped)" + (isBeforeState ? "$" : "\\s*,?\\s+(co|colorado)\\b")
                    return text.range(of: pattern, options: .regularExpression).map { (place, text.index($0.lowerBound, offsetBy: name.count)) }
                }
                return text.range(of: "\\b\(escaped)\\b(?! county)", options: [.regularExpression, .backwards]).map { (place, $0.upperBound) }
            }.max { ($0.1, $0.0.name.count) < ($1.1, $1.0.name.count) }?.0
        }

        // These are also common names for streets and stores, so they have to be where a city would be.
        let commonNames: Set = ["aspen", "aurora", "centennial", "greeley", "pueblo", "thornton", "westminster", "windsor"]
        func isWhereACityIs(_ name: String, in line: String) -> Bool {
            line.range(of: "\\b\(name)\\W*(co\\b|colorado\\b|#|\\d|$)", options: [.regularExpression, .caseInsensitive]) != nil
        }
        func reliableCity(in text: String, isBeforeState: Bool = false) -> Place? { city(in: text, isBeforeState: isBeforeState).flatMap { !commonNames.contains($0.id) || isWhereACityIs($0.name, in: text) ? $0 : nil } }

        if let place = addressed.lazy.compactMap({ reliableCity(in: $0, isBeforeState: true) }).first { draft.placeID = place.id }
        else if let place = addressed.lazy.compactMap({ Self.nearest($0, in: cities) }).first { draft.placeID = place.id; draft.doubts.append(.garbledPlace) }
        else if let other = addressed.first { draft.doubts.append(.unsupportedCity(other.capitalized)) }
        else if let place = lines.lazy.compactMap({ reliableCity(in: $0) }).first { draft.placeID = place.id }
        else { draft.doubts.append(.noPlace) }

        findFeeArea(lines, into: &draft)

        // Its logo is a drawing, but its savings lines have the name.
        if lines.contains(where: { $0.contains(/(?i)\bsooper (card|savings)\b/) }) { draft.merchant = "King Soopers"; return }
        for store in ["Amazon", "Walmart", "Target", "Costco", "King Soopers", "Safeway", "Home Depot", "Trader Joe's", "Murdoch's", "Uber", "Lyft"]
        where lines.contains(where: { $0.replacing("’", with: "'").range(of: "\\b\(store)\\b", options: [.regularExpression, .caseInsensitive]) != nil }) { draft.merchant = store; return }
        if draft.items.contains(where: \.category.isFuel), let name = Self.stationName(rows) { draft.merchant = name; return }
        // Many stores print "Name - City" or "NAME CITY" near the top.
        for line in lines where line.firstMatch(of: address) == nil {
            guard let place = reliableCity(in: line), let range = line.range(of: place.name, options: .caseInsensitive) else { continue }
            let name = line[..<range.lowerBound].trimmingCharacters(in: CharacterSet(charactersIn: " -,|#"))
            if name.count > 2 { draft.merchant = name; return }
        }
    }

    /// The one place whose name is within two letters of a misread one. Short names are too much alike for this.
    private static func nearest(_ text: String, in cities: [Place]) -> Place? {
        func letters(_ s: String) -> [Character] { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).filter { $0.isASCII && $0.isLetter } }
        let read = letters(text)
        guard read.count >= 8 else { return nil }
        func edits(to name: [Character]) -> Int {
            guard abs(name.count - read.count) <= 2 else { return 9 }
            var row = Array(0...name.count)
            for (i, a) in read.enumerated() {
                var last = row[0]
                row[0] = i + 1
                for (j, b) in name.enumerated() { (last, row[j + 1]) = (row[j + 1], min(last + (a == b ? 0 : 1), row[j] + 1, row[j + 1] + 1)) }
            }
            return row[name.count]
        }
        let close = cities.filter { place in
            [place.name, place.name.replacing(/^Fort\s/, with: "Ft ")].contains { let name = letters($0); return name.count >= 8 && edits(to: name) <= 2 }
        }
        return close.count == 1 ? close[0] : nil
    }

    /// A shopping center with its own fees shares its city's name, so look for its fees or its own name.
    private func findFeeArea(_ lines: [String], into draft: inout ReceiptDraft) {
        guard let city = draft.placeID else { return }
        let areas = places.filter { $0.localFees != nil && $0.id.hasPrefix(city + "-") }
        func isNamed(_ area: Place) -> Bool {
            (area.nicknames ?? [String(area.id.dropFirst(city.count + 1))]).contains { name in lines.contains { $0.localizedCaseInsensitiveContains(name) } }
        }
        // Centers with nicknames always print their fee, and the same words can be a street, so the name alone isn't enough.
        guard areas.contains(where: { $0.nicknames != nil }) else {
            if let area = areas.first(where: { area in area.localFees!.contains { draft.feeCents[$0.id] != nil } || isNamed(area) }) { draft.placeID = area.id }
            return
        }
        guard let printed = draft.feeCents[Self.improvementFeeID] else { return }
        let goods = draft.items.reduce(0) { $0 + $1.cents }
        func gap(_ area: Place) -> Int { abs(area.localFees![0].ratePer100k * goods / 100_000 - printed) }
        guard let area = areas.first(where: isNamed) ?? areas.min(by: { gap($0) < gap($1) }) else { return }
        // A center can have stores at two rates. The amount tells them apart.
        let best = areas.contains { gap($0) <= 1 } && gap(area) > 1 ? areas.min { gap($0) < gap($1) }! : area
        draft.placeID = best.id
        draft.feeCents[Self.improvementFeeID] = nil
        draft.feeCents[best.localFees![0].id] = printed
    }

    // MARK: - Date

    private func readDate(_ rows: [Row], today: TaxDate, into draft: inout ReceiptDraft) {
        var best: (score: Int, date: TaxDate)?
        for row in rows {
            let line = row.text.lowercased()
            for (date, numeric) in Self.dates(in: row.text) where date <= today {
                var score = numeric ? 2 : 1
                if ["order", "date", "purchase", "sale", "paid", "invoice", "billed", "issued"].contains(where: line.contains) { score += 2 }
                if ["return", "expire", "valid", "through", "by ", "renew", "next "].contains(where: line.contains) { score -= 3 }
                if score > best?.score ?? -10 { best = (score, date) }
            }
        }
        if best == nil {
            // A crease or faded print can garble a date, but the time beside it shows what it is.
            for row in rows { if let date = Self.garbledDate(in: row.text), date <= today { best = (2, date); draft.doubts.append(.garbledDate); break } }
        }
        draft.date = best?.date
        if best == nil { draft.doubts.append(.noDate) } else if best!.score < 2 { draft.doubts.append(.uncertainDate) }
    }

    /// A date such as "10/1b/26 07:15pm" or "10/16726 07:15pm".
    static func garbledDate(in text: String) -> TaxDate? {
        let digits: [Character: Character] = ["&": "6", "O": "0", "o": "0", "D": "0", "Q": "0", "l": "1", "I": "1", "|": "1", "b": "6", "G": "6", "B": "8", "S": "5", "Z": "2"]
        guard let m = text.firstMatch(of: /(?:^|\s)([0-1OolI|]?[\dOolI|])\s?[\/\-.17|lI\\]\s?([0-3OoDQlI|Z][\dOoDQlI|bGBSZ&])\s?[\/\-.17|lI\\]?\s?(20\d{2}|\d{2})\s*\d{1,2}\s?:\s?\d{2}/) else { return nil }
        func number(_ s: Substring) -> Int? { Int(String(s.map { digits[$0] ?? $0 })) }
        guard let month = number(m.1), let day = number(m.2), var year = number(m.3) else { return nil }
        if year < 100 { year += 2000 }
        return year < 2008 ? nil : TaxDate(String(format: "%04d-%02d-%02d", year, month, day))
    }

    static func dates(in text: String) -> [(TaxDate, numeric: Bool)] {
        func make(_ y: Substring, _ m: Int?, _ d: Substring) -> TaxDate? {
            guard var year = Int(y), let m, let day = Int(d) else { return nil }
            if year < 100 { year += 2000 }
            return TaxDate(String(format: "%04d-%02d-%02d", year, m, day))
        }
        func month(_ s: Substring) -> Int? {
            ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
                .firstIndex(of: String(s.lowercased().prefix(3))).map { $0 + 1 }
        }
        var found: [(TaxDate, numeric: Bool)] = []
        for m in text.matches(of: /\b(\d{1,2})[\/-](\d{1,2})[\/-](\d{4}|\d{2})\b/) {
            if let d = make(m.3, Int(m.1), m.2) { found.append((d, true)) }
        }
        // Text recognition sometimes puts a space in the date: "10/22/ 2026".
        for m in text.matches(of: /\b(\d{1,2})\s?\/\s?(\d{1,2})\s?\/\s?(20\d{2})\b/) where m.0.contains(" ") {
            if let d = make(m.3, Int(m.1), m.2) { found.append((d, true)) }
        }
        // The time can follow with no space: "10/22/202615:10".
        for m in text.matches(of: /\b(\d{1,2})[\/-](\d{1,2})[\/-](20\d{2})(?=\d{1,2}:\d{2})/) {
            if let d = make(m.3, Int(m.1), m.2) { found.append((d, true)) }
        }
        for m in text.matches(of: /\b(20\d{2})\s?[-\/.]\s?(\d{1,2})\s?[-\/.]\s?(\d{1,2})(?!\d)/) {
            if let d = make(m.1, Int(m.2), m.3) { found.append((d, true)) }
        }
        for m in text.matches(of: /\b(\d{1,2})\.(\d{1,2})\.(20\d{2})\b/) {
            if let d = make(m.3, Int(m.1), m.2) { found.append((d, true)) }
        }
        // Scans often lose the spaces: "December 5,2026" or "Dec5, 2026".
        for m in text.matches(of: /(?i)\b(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)[.,]?[\s\-\/]*(\d{1,2})(?:st|nd|rd|th)?[\s.,\-\/]*(20\d{2})(?!\d)/) {
            if let d = make(m.3, month(m.1), m.2) { found.append((d, false)) }
        }
        for m in text.matches(of: /(?i)\b(\d{1,2})(?:st|nd|rd|th)?[\s\-\/.]*(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)[\s.,\-\/]*(20\d{2})(?!\d)/) {
            if let d = make(m.3, month(m.2), m.1) { found.append((d, false)) }
        }
        return found
    }
}
