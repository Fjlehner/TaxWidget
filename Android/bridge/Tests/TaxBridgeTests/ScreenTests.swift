import Foundation
import TaxEngine
import Testing
@testable import TaxBridge

// Every receipt here is made up.
private let bridge = Bridge(rules: try! .colorado())
private let today = TaxDate("2026-12-30")!

private func form(_ store: String, _ date: String?, _ place: String?, tax: Int?, _ items: [(Int, ItemCategory)], fees: [String: Int] = [:], gallons: Int? = nil, delivered: Bool = false) -> Form {
    var f = Form()
    (f.merchant, f.date, f.placeID, f.taxCents, f.feeCents, f.isDelivery) = (store, date.flatMap { TaxDate($0) }, place, tax, fees, delivered)
    f.items = items.map { .init(name: "Item", cents: $0.0, category: $0.1, gallonThousandths: $0.1.isFuel ? gallons : nil) }
    return f
}
private let furniture = form("Furniture store", "2026-12-05", "denver", tax: 82_26, [(899_00, .general)], fees: [FeeCheck.deliveryID: 31], delivered: true)
private let ammunition = form("Sporting goods store", "2026-09-19", "fort-collins", tax: 8_84, [(100_00, .ammunition)], fees: [FeeCheck.exciseID: 6_50])
private let gas = form("Gas station", "2026-10-16", "loveland", tax: 0, [(44_99, .gasoline)], gallons: 12_500)
private let undated = form("No date", nil, "denver", tax: 1_00, [(11_00, .general)])
private let samples = [furniture, gas, ammunition]
/// A senator who voted yes on the delivery law and holds a seat today, and the seat's number.
private let legislators = ["senator": "34", "representative": "7"]

private func screen(_ forms: [Form] = samples, _ params: [String: String] = [:], _ settings: [String: String] = [:], on date: TaxDate = today) -> Screen {
    Screen(bridge: bridge, forms: forms, params: params, settings: settings, today: date)
}
private func json(_ value: any Encodable) -> Any { try! JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) }
private func words(_ value: Marked?) -> String { value?.parts.map { $0.struck ? "~\($0.text)~" : $0.text }.joined() ?? "" }

private func flat(_ e: Element) -> [Element] { [e] + (e.rows ?? []).flatMap(flat) }
private func elements(_ page: Page?) -> [Element] { page?.sections.flatMap(\.rows).flatMap(flat) ?? [] }
private func text(_ page: Page?) -> String {
    (page?.sections ?? []).map { s in ([words(s.title)] + s.rows.flatMap(flat).map { [words($0.text), $0.value ?? "", words($0.detail)].filter { !$0.isEmpty }.joined(separator: " = ") } + [words(s.footer)]).filter { !$0.isEmpty }.joined(separator: "\n") }.joined(separator: "\n\n")
}

private let routes: [(String, [String: String])] = [("home", [:]), ("receipt", ["index": "0"]), ("receipt", ["index": "1"]), ("receipt", ["index": "2"]), ("months", [:]), ("period", ["period": "2026-12"]), ("taxes", [:]), ("shareTaxes", [:]),
    ("changes", [:]), ("legislators", [:]), ("record", ["chamber": "senate", "district": "34"]), ("thanks", [:]), ("backup", [:])] + (0...6).map { ("guide", ["step": String($0)]) }

@Test func everyScreenHasContentAndNeverSaysAnIPhoneThing() {
    for settings in [[:], legislators] {
        for (route, params) in routes {
            let page = screen(samples, params, settings).page(route)
            #expect(page.map { !$0.sections.isEmpty } ?? false, "\(route)")
            #expect(!text(page).contains("this iPhone"), "\(route)")
            _ = json(page!)
        }
    }
}

@Test func everyTapLeadsSomewhere() {
    let actions: Set = ["saveBackup", "openBackup"]
    for settings in [[:], legislators] {
        for (route, params) in routes {
            for e in elements(screen(samples, params, settings).page(route)) {
                guard let next = e.route, !actions.contains(next) else { continue }
                #expect(screen(samples, e.params ?? [:], settings).page(next) != nil, "\(route) to \(next) \(e.params ?? [:])")
            }
        }
    }
}

@Test func feeIsStruckOutUnlessOfficial() {
    for (route, params) in routes {
        for e in elements(screen(samples, params, legislators).page(route)) {
            for part in e.text?.parts ?? [] where !part.struck {
                var rest = part.text
                for name in ["Retail Delivery Fee", "Prearranged Ride Fee", "Road Usage Fee", "Bridge and Tunnel Impact Fee", "Fuels Impact Reduction Fee", "Perfluoroalkyl and Polyfluoroalkyl Substances (PFAS) Fee", "Public Improvement Fee", "Retail Sales Fee", "Daily Vehicle Rental Fee", "Congestion Impact Fee", "Waste Tire Fee",
                             "Plug-In Electric Motor Vehicle Fee", "Electric Motor Vehicle Road Usage Equalization Fee", "Keep Colorado Wild Pass Fee", "Other Vehicle Registration Fees"] { rest = rest.replacingOccurrences(of: name, with: "") }
                #expect(rest.firstMatch(of: /\b[Ff]ees?\b/) == nil, "\(route): \(part.text)")
            }
        }
    }
}

@Test func homeAddsUp() {
    let page = screen().page("home")!, all = text(page)
    #expect(all.contains("Taxes, ~fees~ taxes and surcharges on 3 receipts"))
    let total = samples.reduce(0) { $0 + bridge.paid($1) }
    #expect(all.contains(money(total)))
    let shares = elements(page).first { $0.kind == "bar" }!.shares!
    #expect(shares.reduce(0) { $0 + $1.cents } == total)
}

@Test func monthsAndPeriodsUseTheReceiptDate() {
    let forms = samples + [undated], bars = elements(screen(forms).page("months")).first { $0.kind == "chart" }!.bars!
    #expect(bars.count == 12 && bars[11].cents == bridge.paid(furniture) && bars[8].cents == bridge.paid(ammunition) && bars[0].cents == 0)
    #expect(text(screen(forms).page("months")).contains("1 receipt has no date, so it's only in the all-time total."))
    let december = elements(screen(forms, ["period": "2026-12"]).page("home"))
    #expect(december.filter { $0.route == "receipt" }.map { $0.params!["index"]! } == ["0"])
    // A month whose last receipt is gone falls back to all time.
    #expect(elements(screen(forms, ["period": "2025-01"]).page("home")).first { $0.key == "period" }!.value == "all")
}

@Test func taxesAddUpToTheTotal() {
    let page = screen(samples + [undated]).page("taxes")!
    func cents(_ s: String) -> Int { (s.hasPrefix("−") ? -1 : 1) * Int(s.filter(\.isNumber))! }
    let lines = page.sections.dropFirst().flatMap(\.rows).map { $0.kind == "stack" ? $0.rows![0] : $0 }.map { cents($0.value!) }
    #expect(lines.reduce(0, +) == (samples + [undated]).reduce(0) { $0 + bridge.paid($1) })
}

@Test func sharedImagesHideStoresAndDates() {
    let pages = [screen(samples, [:], legislators).page("shareTaxes"), screen(samples, [:], legislators).page("thanks"), screen(samples, ["period": "2026-12"]).page("shareTaxes")]
    for page in pages {
        let cards = elements(page).flatMap { $0.cards ?? [] }
        #expect(cards.count > 1)
        let all = cards.flatMap { $0.top + $0.parts }.flatMap { [words($0.text), $0.detail ?? "", $0.value ?? ""] }.joined(separator: " ")
        for private_ in ["Furniture", "Gas station", "Sporting", "Dec 5", "December", "Bookcase"] { #expect(!all.contains(private_)) }
        #expect(cards.enumerated().allSatisfy { $1.page == "\($0 + 1) of \(cards.count)" })
    }
}

@Test func turningOffATaxKeepsTheImagesAddingUp() {
    let toggle = elements(screen().page("shareTaxes")).first { $0.kind == "toggle" && $0.isOn == true }!
    let page = screen(samples, ["flipped": toggle.value!]).page("shareTaxes")
    #expect(elements(page).first { words($0.text) == words(toggle.text) }!.isOn == false)
    let rows = elements(page).flatMap { $0.cards ?? [] }.dropFirst().flatMap(\.parts).filter { $0.kind == "row" }
    #expect(rows.contains { words($0.text).contains("other change") })
}

@Test func receiptOpensOnTheYearBefore() {
    let page = screen(samples, ["index": "0"]).page("receipt")!, pick = elements(page).first { $0.key == "year" }!
    #expect(pick.value == "2025" && pick.options!.last!.id == "2008")
    let old = text(screen(samples, ["index": "0", "year": "2008"]).page("receipt"))
    #expect(old.contains("Buying power lost on $100") && old.contains("Alleged Purpose") && !old.contains("Purpose: \n"))
    #expect(old.contains("in 2008"))
}

@Test func voteBoxesShowHowTheyGotTheSeat() {
    // House District 33's member wasn't in office yet, so the box is about who held the seat for that vote.
    let page = text(screen(samples, ["index": "2"], ["senator": "23", "representative": "33"]).page("receipt"))
    #expect(page.contains("Won in 2024 by 73,877 votes over a write-in candidate."))
    #expect(page.contains("Appointed in 2026. Won in 2026 by"))
    #expect(page.contains("Held House District 33 then") && page.contains("Won in 2022 by"))
}

@Test func votesFollowTheChosenSeats() {
    let none = elements(screen(samples, ["index": "2"]).page("receipt"))
    #expect(!none.contains { $0.kind == "panel" })
    #expect(none.contains { words($0.text) == "See your legislators' votes" })
    let page = screen(samples, ["index": "2"], legislators).page("receipt")
    #expect(elements(page).contains { $0.kind == "panel" })
    // Everyone named on an image voted for the law or sponsored it.
    let law = bridge.rules.decisions!["hb24-1349"] ?? bridge.rules.decisions!.values.first { $0.name == "House Bill 24-1349" }!
    for s in bridge.rules.legislature!.districts(.senate) {
        let mine = screen(samples, ["index": "2"], ["senator": String(s)]), member = mine.mine.first
        let button = elements(mine.page("receipt")).first { $0.route == "thankYou" && $0.params?["laws"] != nil }
        #expect((button != nil) == (member.map { law.isBacked(by: $0.id) } ?? false), "Senate District \(s)")
    }
}

@Test func anImageCantNameSomeoneWhoDidNotBackTheLaw() {
    let id = bridge.rules.decisions!.first { $0.value.name == "House Bill 24-1349" }!.key, law = bridge.rules.decisions![id]!
    let no = bridge.rules.legislature!.members.first { $0.chamber == .senate && !law.isBacked(by: $0.id) && $0.serves(on: today) }!
    let made = screen(samples, ["laws": id, "people": no.id, "cents": "100", "when": "w", "what": "x"], ["senator": String(no.district)]).page("thankYou")
    #expect(made == nil)
}

@Test func changesAndReminders() {
    let s = screen(samples, [:], ["changesCity": "wheat-ridge", "alerts": "yes"]), page = text(s.page("changes"))
    #expect(page.contains("Starting Jan 1, 2027") && page.contains("End of 2026"))
    let reminders = s.reminders().list
    #expect(reminders.contains { $0.id == "2027-01-01-1" && $0.day == "2026-12-31" && $0.text.hasPrefix("From Jan 1, 2027. Wheat Ridge sales tax:") })
    // A week before January 1 has already passed.
    #expect(!reminders.contains { $0.id == "2027-01-01-7" })
    #expect(reminders.allSatisfy { !$0.text.contains("fee") })
    #expect(screen(samples, [:], ["changesCity": "wheat-ridge"]).reminders().list.isEmpty)
}

@Test func legislatorListSwitchesInJanuary() {
    let before = screen(on: TaxDate("2027-01-10")!), after = screen(on: TaxDate("2027-01-11")!)
    #expect(text(before.page("legislators")).contains("This list switches to those elected in November 2026"))
    #expect(text(after.page("legislators")).contains("Members for the term that started"))
}

@Test func guideCountsMonthlyChoices() {
    let usual = text(screen([], ["step": "3"]).page("guide")), none = text(screen([], ["step": "3", "gas": "0", "delivery": "0", "ride": "0", "bag": "0"]).page("guide"))
    #expect(usual != none && none.contains("$0.00"))
    #expect(screen([], ["step": "6"]).page("guide")!.next == "Add my first receipt")
    #expect(screen([], ["step": "6"], ["guideSeen": "yes"]).page("guide")!.next == "Done")
}

@Test func widgetKeepsOnlyThisYearAndLater() {
    let old = form("Old", "2025-03-03", "denver", tax: 88, [(10_00, .general)]), w = screen(samples + [old]).widget()
    #expect(Set(w.periods.keys) == ["2026", "2026-12"])
    #expect(w.all!.receipts == "4 receipts" && w.periods["2026"]!.receipts == "3 receipts" && w.periods["2026-12"]!.total == money(bridge.paid(furniture)))
    #expect(screen([]).widget().all == nil)
}

@Test func backupsRoundTrip() throws {
    let saved = samples.enumerated().map { Saved(addedAt: 820_000_000.123456 + Double($0), form: $1) }
    let text = try BackupFile.text(saved, settings: ["senator": "34", "changesCity": "denver", "alerts": "yes", "representative": ""]).text
    let all = BackupFile.restore(text, here: [])
    #expect(all.added.map(\.form) == samples && all.added.map(\.addedAt) == saved.map(\.addedAt))
    #expect(all.choices == ["senator": "34", "changesCity": "denver"] && all.message == "3 receipts added.")
    #expect(BackupFile.restore(text, here: [saved[0].addedAt]).message == "2 receipts added. 1 receipt already here.")
    #expect(BackupFile.restore("{}", here: []).added.isEmpty)
    #expect(BackupFile.restore(#"{"app":"TaxWidget","version":2,"receipts":[],"choices":{}}"#, here: []).message.contains("newer version"))
    // The iPhone app needs an id on every item.
    let items = ((try JSONSerialization.jsonObject(with: Data(text.utf8)) as! [String: Any])["receipts"] as! [[String: Any]]).flatMap { ($0["form"] as! [String: Any])["items"] as! [[String: Any]] }
    #expect(items.allSatisfy { UUID(uuidString: $0["id"] as? String ?? "") != nil })
}

@Test func periodIDs() {
    for p in [Period.all, .year(2026), .month(2026, 3)] { #expect(Period(p.id) == p) }
    #expect(Period("2026-13") == .all && Period(nil) == .all)
}

/// Prints every screen for reading: DUMP=1 swift test --filter dump
@Test(.enabled(if: ProcessInfo.processInfo.environment["DUMP"] != nil)) func dump() {
    for (route, params) in routes { print("######## \(route) \(params)\n\(text(screen(samples, params, legislators).page(route)))\n") }
}

/// As the iPhone app writes it, with an invented receipt.
@Test func readsABackupFromTheIPhone() {
    let text = #"""
    { "app" : "TaxWidget", "choices" : { "senator" : "34" }, "receipts" : [ { "addedAt" : 820369663.022875, "form" : { "date" : "2026-11-14", "feeCents" : { }, "isDelivery" : false,
      "items" : [ { "category" : "preparedFood", "cents" : 6400, "id" : "30DA2C1D-C407-46AE-89C8-099825EB4888", "name" : "Restaurant" } ], "merchant" : "Restaurant", "placeID" : "fort-collins", "taxCents" : 531, "totalCents" : 6931 } } ], "version" : 1 }
    """#
    let r = BackupFile.restore(text, here: [])
    #expect(r.message == "1 receipt added." && r.added[0].form.items[0].cents == 6400 && r.added[0].addedAt == 820369663.022875 && r.choices == ["senator": "34"])
}

@Test func softwareWarnsAboutTheTaxIn2027() {
    let app = form("App", "2026-12-20", "fort-collins", tax: 0, [(20_00, .downloadedSoftware)])
    let page = screen([app], ["index": "0"]).page("receipt")
    #expect(page?.sections[1].title.map { words($0) } == "Sales tax starts in 2027")
    #expect(text(page).contains("+$0.58") && text(page).contains("House Bill 26-1223") && text(page).contains("Alleged Purpose") && text(page).contains("used online"))
    #expect(!text(screen([form("App", "2027-01-02", "fort-collins", tax: 58, [(20_00, .downloadedSoftware)])], ["index": "0"]).page("receipt")).contains("Sales tax starts"))
    #expect(!text(screen(samples, ["index": "0"]).page("receipt")).contains("Sales tax starts"))
}

// MARK: Personal and small business

private let mixed = [furniture, gas, ammunition].enumerated().map { i, f in var f = f; if i != 1 { f.isBusiness = true }; return f }

@Test func theUseChoiceOnlyShowsOnceAReceiptIsTagged() {
    for route in ["home", "months", "taxes", "thanks"] {
        #expect(!elements(screen(samples, ["use": "business"]).page(route)).contains { $0.key == "use" }, "\(route)")
        #expect(elements(screen(mixed).page(route)).first { $0.key == "use" }?.options?.map(\.id) == ["all", "personal", "business"], "\(route)")
    }
}

@Test func eachUseCountsOnlyItsReceipts() {
    func total(_ forms: [Form]) -> String { money(forms.reduce(0) { $0 + bridge.paid($1) }) }
    for (use, forms, name) in [("business", [furniture, ammunition], "2 small business receipts"), ("personal", [gas], "1 personal receipt"), ("all", samples, "3 receipts")] {
        for route in ["home", "months", "taxes"] { #expect(elements(screen(mixed, ["use": use]).page(route)).first { $0.style == "big" }?.text.map { words($0) } == total(forms), "\(route) \(use)") }
        let home = screen(mixed, ["use": use]).page("home")
        #expect(text(home).contains(name))
        // Every page opened from here keeps the choice, and rows still open the right receipt.
        #expect(elements(home).filter { ["taxes", "months", "thanks"].contains($0.route) }.allSatisfy { $0.params?["use"] == use })
        #expect(elements(home).filter { $0.route == "receipt" }.map { mixed[Int($0.params!["index"]!)!].merchant } == forms.map(\.merchant))
        let cards = elements(screen(mixed, ["use": use]).page("shareTaxes")).flatMap { $0.cards ?? [] }
        #expect(cards[0].parts.contains { $0.text.map { words($0) } == "on \(name)" } && cards[0].parts.contains { $0.text.map { words($0) } == total(forms) })
        #expect(words(cards[0].top[0].text).hasSuffix(use == "business" ? "my small business" : "me"))
    }
    // The two kinds add up to the whole.
    let w = screen(mixed).widget()
    #expect(w.all!.total == total(samples) && w.byUse!["business"]!.all!.total == total([furniture, ammunition]) && w.byUse!["personal"]!.all!.receipts == "1 personal receipt")
}

@Test func thankYouImagesFollowTheUse() {
    func all(_ page: Page?) -> String { elements(page).flatMap { $0.cards ?? [] }.flatMap { $0.top + $0.parts }.map { words($0.text) }.joined(separator: "\n") }
    let governor = "governor:" + bridge.rules.governors.first { g in bridge.rules.signedLaws.contains { $0.governor == g && $0.name == "House Bill 24-1349" } }!
    let business = all(screen(mixed, ["use": "business", "who": governor]).page("thanks")), both = all(screen(mixed, ["who": governor]).page("thanks"))
    #expect(business.contains("helping my small business part with") && business.contains("small business receipt") && both.contains("helping me part with"))
    // A tagged receipt words its own image, and an untagged one doesn't.
    for (forms, isBusiness) in [(mixed, true), (samples, false)] {
        let button = elements(screen(forms, ["index": "2"]).page("receipt")).first { $0.route == "thankYou" }!
        let image = all(screen(forms, button.params!).page("thankYou"))
        #expect(image.contains("my small business") == isBusiness && image.contains("extra on one small business receipt") == isBusiness)
        for i in 0..<20 { #expect(screen(forms, button.params!.merging(["line": String(i)]) { $1 }).page("thankYou") != nil) }
    }
}

@Test func aGoneUseFallsBackToAll() {
    #expect(text(screen([gas], ["use": "business"]).page("home")).contains("on 1 receipt"))
    let onlyBusiness = [mixed[0]]
    #expect(text(screen(onlyBusiness, ["use": "personal"]).page("home")).contains("on 1 receipt"))
}

@Test func theTagIsKeptInBackups() throws {
    let text = try BackupFile.text(mixed.enumerated().map { Saved(addedAt: Double($0), form: $1) }, settings: [:]).text
    #expect(BackupFile.restore(text, here: []).added.map(\.form) == mixed)
    // Backups made before there were tags still open.
    #expect(BackupFile.restore(try BackupFile.text([Saved(addedAt: 1, form: gas)], settings: [:]).text, here: []).added[0].form.isBusiness == nil)
}

@Test func chargesOnRentalsTiresPaintAndPrepaidPhones() {
    let rental = form("Car rental", "2026-12-20", "fort-collins", tax: 9_96, [(120_00, .general)], fees: [FeeCheck.vehicleRentalID: 732, FeeCheck.congestionID: 939])
    let phone = form("Corner store", "2026-12-23", "fort-collins", tax: 2_08, [(25_00, .general)], fees: [FeeCheck.prepaid911ID: 223, FeeCheck.prepaid988ID: 30, FeeCheck.prepaidTDAID: 8])
    let old = form("Tire shop", "2026-12-21", "fort-collins", tax: 33_20, [(400_00, .general)], fees: [FeeCheck.wasteTireID: 800])
    let forms = [rental, phone, old]
    let first = text(screen(forms, ["index": "0"], legislators).page("receipt")), second = text(screen(forms, ["index": "1"], legislators).page("receipt"))
    #expect(first.contains("Matches the expected amount: 3 days at $2.44 each") && first.contains("sales tax and ~fees~ taxes") && !first.contains("Surcharges"))
    #expect(second.contains("Charge is the state's word") && second.contains("sales tax and charges") && !second.contains("~"))
    #expect(text(screen(forms, ["index": "2", "year": "2020"]).page("receipt")).contains("The Waste Tire Fee amount for 2020 isn't confirmed, so it isn't compared."))
    // Home and the report add up to the same total.
    let total = forms.reduce(0) { $0 + bridge.paid($1) }
    #expect(elements(screen(forms).page("home")).first { $0.kind == "bar" }!.shares!.reduce(0) { $0 + $1.cents } == total)
    let lines = screen(forms).page("taxes")!.sections.dropFirst().flatMap(\.rows).map { $0.kind == "stack" ? $0.rows![0] : $0 }.map { ($0.value!.hasPrefix("−") ? -1 : 1) * Int($0.value!.filter(\.isNumber))! }
    #expect(lines.reduce(0, +) == total)
}

@Test func stateChargesCanBeAddedByHand() {
    func review(_ f: Form) -> Review {
        var request = Request(op: "review")
        request.form = f
        return bridge.review(request)
    }
    var f = form("Tire shop", "2026-12-21", "fort-collins", tax: 33_20, [(400_00, .general)])
    var r = review(f)
    #expect(r.addableCharges.map(\.cents).prefix(7) == [244, 313, 200, 115, 223, 30, 8] && r.addableCharges.count == 19 && Set(r.addableCharges.map(\.group)).count == 4 && r.fees.isEmpty && r.chargesNote == nil)
    // Stays on screen while its amount is being typed.
    f.feeCents[FeeCheck.wasteTireID] = 0
    r = review(f)
    #expect(r.fees.map(\.id) == [FeeCheck.wasteTireID] && r.addableCharges.count == 18 && r.chargesNote != nil && words(r.chargesTitle) == "Sales tax, ~fees~ taxes and total")
}

@Test func registrationHasNoItems() throws {
    func review(_ f: Form) -> Review {
        var request = Request(op: "review")
        request.form = f
        return bridge.review(request)
    }
    var f = Form()
    (f.merchant, f.date, f.placeID, f.taxCents) = ("Vehicle registration", TaxDate("2026-12-22"), "fort-collins", 0)
    #expect(!review(f).canSave)
    f.feeCents = [FeeCheck.ownershipTaxID: 210_00, FeeCheck.roadSafetyID: 1930, FeeCheck.otherRegistrationID: 41_78]
    let r = review(f)
    #expect(r.canSave && r.addableCharges.count == 16 && words(r.chargesTitle) == "Taxes, ~fees~ taxes, surcharges and total")
    // Each kind goes by the state's own name, and sales tax isn't named when a registration has none.
    let page = text(screen([f], ["index": "0"]).page("receipt"))
    #expect(page.contains("Specific Ownership Tax, ~fees~ taxes and surcharges") && page.contains("Surcharges") && !page.contains("sales tax,") && !page.lowercased().contains("state charge"))
}

/// The review screen adds up the receipt, so it can be compared with the printed amounts.
@Test func reviewAddsUpTheReceipt() {
    func review(_ f: Form) -> Review {
        var request = Request(op: "review")
        request.form = f
        return bridge.review(request)
    }
    var f = Form()
    (f.date, f.placeID) = (TaxDate("2026-11-14"), "fort-collins")
    #expect(review(f).subtotalCents == nil && review(f).addedCents == nil)
    f.items = [.init(name: "Lamp", cents: 30_00, category: .general), .init(name: "Coupon", cents: -5_00, category: .general)]
    // No total until the sales tax is known.
    #expect(review(f).subtotalCents == 25_00 && review(f).addedCents == nil && review(f).totalNote == nil)
    (f.taxCents, f.feeCents, f.totalCents) = (208, [FeeCheck.wasteTireID: 300], 30_08)
    #expect(review(f).addedCents == 30_08 && review(f).totalNote == nil)
    f.totalCents = 35_13
    #expect(words(review(f).totalNote).contains("$5.05 more"))
    f.totalCents = 30_00
    #expect(words(review(f).totalNote).contains("$0.08 less"))
    f.totalCents = nil
    #expect(review(f).addedCents == 30_08 && review(f).totalNote == nil)
}

/// The receipt's own Tax A and Tax B, from the scan to the saved receipt's page and its backup.
@Test func printedTaxLinesAreKeptAndExplained() throws {
    let rows = ["CORNER GROCERY", "PEAK CANS 6PK 8.00 T", "Age Restricted: 21", "CRUNCHY SNACK 6.49 B", "TAX 0.81", "BALANCE 15.30", "FT. COLLINS CO 80524", "2.250% Tax A 0.33", "6.050% Tax B 0.48", "TOTAL TAX 0.81", "11/14/2026"]
    let scan = bridge.scan(rows.enumerated().map { .init(text: $0.element, x: 0.1, y: Double($0.offset) * 0.03, w: 0.8, h: 0.02) }, today: TaxDate("2027-01-01")!)
    #expect(scan.form.items.map(\.category) == [.alcohol, .groceries] && scan.form.printedTaxes?.map(\.cents) == [33, 48])
    var request = Request(op: "review")
    request.form = scan.form
    #expect(bridge.review(request).printedTaxes.map(\.name) == ["Tax A, 2.25%", "Tax B, 6.05%"])
    request.form?.taxCents = 90
    #expect(bridge.review(request).printedTaxes.isEmpty)
    let page = String(decoding: try JSONEncoder().encode(Screen(bridge: bridge, forms: [], params: [:], settings: [:], today: TaxDate("2027-01-01")!).receipt(scan.form)), as: UTF8.self)
    for words in ["Tax A, 2.25%", "for alcohol", "Both apply to alcohol, 8.3% in all", "Liquor Tax", "8¢ a gallon for beer", "show the volume"] { #expect(page.contains(words), "\(words)") }
    let back = BackupFile.restore(try BackupFile.text([Saved(addedAt: 5, form: scan.form)], settings: [:]).text, here: [])
    #expect(back.added.first?.form.printedTaxes == scan.form.printedTaxes)
}
