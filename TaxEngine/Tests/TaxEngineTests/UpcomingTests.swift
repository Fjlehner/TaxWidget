import Testing
@testable import TaxEngine

private let start = TaxDate("2026-12-31")!, end = TaxDate("2027-12-31")!
private func changes(_ place: String) throws -> [UpcomingChange] { try TaxEngine(rules: .colorado()).changes(in: place, after: start, through: end) }
private func general(_ place: String) throws -> [String: Int] {
    try changes(place).reduce(into: [:]) { if case .salesTax(let cents, .general, _) = $1.amount { $0["\($1.id) \($1.from)", default: 0] += cents } }
}

@Test func salesTaxChangesIn2027() throws {
    #expect(try general("fort-collins") == ["larimer 2027-01-01": 30, "frpr 2027-07-01": 33])
    #expect(try general("denver") == ["frpr 2027-07-01": 33])
    let ridge = try general("wheat-ridge"), north = try general("wheat-ridge-north")
    #expect(ridge["wheat-ridge 2027-01-01"] == 100 && ridge["west-metro-fire 2027-01-01"] == 75 && north["west-metro-fire 2027-01-01"] == nil)
    #expect(try general("aspen").isEmpty)
}

/// The changes shown for a city add up to the difference in its sales tax.
@Test(arguments: everyPlace) func changesAddUpEverywhere(_ part: Int) throws {
    let engine = TaxEngine(rules: try .colorado())
    for place in places(engine.rules, part: part) {
        let r = try engine.compare(Receipt(date: end, placeID: place.id, lines: [.init(category: .general, cents: 100_00)], printedTaxCents: 0), to: start)
        #expect(try general(place.id).values.reduce(0, +) == r.differenceCents, "\(place.id)")
    }
}

@Test func stateChargesIn2027() throws {
    let all = try changes("denver"), july = TaxDate("2027-07-01")!
    func amount(_ id: String) -> UpcomingChange.Amount? { all.first { $0.id == id }?.amount }
    #expect(amount("co-road-usage") == .each(was: 6, now: 7, unit: "gallon"))
    #expect(amount("co-cigarette") == .each(was: 224, now: 264, unit: "pack"))
    #expect(amount("co-tobacco") == .share(was: 56_000, now: 62_000) && amount("co-nicotine") == .share(was: 56_000, now: 62_000))
    #expect(amount(FeeCheck.deliveryID) == .notAnnounced(currentCents: 31, unit: "delivery") && amount(FeeCheck.rideID) == .notAnnounced(currentCents: 36, unit: "ride"))
    let software = try #require(all.first { $0.reason?.decision == "hb26-1223" })
    if case .salesTax(let cents, .downloadedSoftware, _) = software.amount { #expect(cents == 290 + 100 + 10) } else { Issue.record("\(software)") }
    #expect(all.count { $0.reason?.decision == "hb26-1223" } == 1)
    let larimer = try #require(changes("fort-collins").first { $0.reason?.decision == "hb26-1223" })
    #expect(larimer.amount == .salesTax(cents: 290 + 105, on: .downloadedSoftware, isPartial: false))
    #expect(software.from == TaxDate("2027-01-01") && all.filter { $0.id.hasPrefix("co-") && ![FeeCheck.prepaid911ID, FeeCheck.roadSafetyID].contains($0.id) }.allSatisfy { $0.from == july })
    #expect(all.allSatisfy { $0.reason != nil } && all.map(\.from) == all.map(\.from).sorted())
    let aspen = try changes("aspen")
    #expect(!all.contains { $0.id == "aspen-cigarette" } && aspen.contains { $0.id == "aspen-cigarette" })
}

@Test func pastPurchasesAreRepriced() throws {
    let engine = TaxEngine(rules: try .colorado()), day = TaxDate("2026-12-20")!
    func receipt(_ place: String, _ category: ItemCategory) -> Receipt { Receipt(date: day, placeID: place, lines: [.init(category: category, cents: 100_00)], printedTaxCents: 0) }
    let r = engine.reprice([receipt("fort-collins", .general), receipt("denver", .general), receipt("denver", .groceries)], from: day, to: end)
    #expect(r.count == 3 && r.after - r.before == 63 + 33)
}
