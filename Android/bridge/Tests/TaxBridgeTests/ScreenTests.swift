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
                for name in ["Retail Delivery Fee", "Prearranged Ride Fee", "Road Usage Fee", "Bridge and Tunnel Impact Fee", "Fuels Impact Reduction Fee", "Perfluoroalkyl and Polyfluoroalkyl Substances (PFAS) Fee", "Public Improvement Fee", "Retail Sales Fee"] { rest = rest.replacingOccurrences(of: name, with: "") }
                #expect(rest.firstMatch(of: /\b[Ff]ees?\b/) == nil, "\(route): \(part.text)")
            }
        }
    }
}

@Test func homeAddsUp() {
    let page = screen().page("home")!, all = text(page)
    #expect(all.contains("Taxes and ~fees~ taxes on 3 receipts"))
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
