import Testing
@testable import TaxEngine

private let taxes = TaxEngine(rules: try! .colorado())
private func receipt(_ place: String, _ day: String, _ category: ItemCategory = .general, _ cents: Int = 100_00, fees: [String: Int] = [:], tax: Int? = nil) throws -> Receipt {
    func make(_ tax: Int) -> Receipt { Receipt(date: TaxDate(day)!, placeID: place, lines: [.init(category: category, cents: cents)], printedTaxCents: tax, printedFeeCents: fees) }
    return make(try tax ?? taxes.breakdown(of: make(0)).expectedLowCents)
}
private func sum(_ r: PaidByTax) -> Int { (r.added + r.older + r.centers).reduce(r.unsortedCents) { $0 + $1.cents } }

@Test func taxesAreListedByLaw() throws {
    let r = taxes.paidByTax(on: [try receipt("fort-collins", "2026-12-20"), try receipt("fort-collins", "2026-12-21")])
    let parks = try #require(r.added.first { $0.law?.reason.title.contains("parks, transit and climate") ?? false })
    #expect(parks.cents == 100 && parks.from == TaxDate("2024-01-01") && parks.charger == "City of Fort Collins")
    #expect(r.older.first { $0.charger == "State of Colorado" }?.cents == 580)
    #expect(sum(r) == 1660 && r.unsortedCents == 0)
}

@Test func printedChargesHaveTheirOwnLines() throws {
    let r = taxes.paidByTax(on: [try receipt("lakewood-belmar", "2026-12-20", fees: ["lakewood-belmar-pif": 250, FeeCheck.deliveryID: 31]),
                                  try receipt("denver", "2026-12-20", .ammunition, fees: [FeeCheck.exciseID: 650], tax: 974)])
    #expect(r.centers.map(\.cents) == [250] && r.centers[0].officialName == "Public Improvement Fee")
    #expect(r.added.first { $0.id == FeeCheck.deliveryID }?.cents == 31)
    #expect(r.added.first { $0.id == FeeCheck.exciseID }?.cents == 650)
    #expect(r.added.contains { $0.law?.reason.title.hasPrefix("sales tax charged on top") ?? false })
}

@Test func wrongTaxIsNotTiedToALaw() throws {
    let r = taxes.paidByTax(on: [try receipt("denver", "2026-12-20", tax: 500)])
    #expect(r.unsortedCents == 500 && r.unsortedReceipts == 1 && r.added.isEmpty && r.older.isEmpty)
}

@Test func laterRecordsKeepTheirOwnStart() throws {
    // Centerra's rates are only known from 2024, so nothing there can be called a 2008 rate.
    let r = taxes.paidByTax(on: [try receipt("loveland-centerra", "2026-12-20"), try receipt("loveland", "2026-12-20")])
    let state = r.older.filter { $0.charger == "State of Colorado" }
    #expect(Set(state.map(\.from)) == [TaxDate("2008-01-01"), TaxDate("2024-01-01")])
    // Centerra's own 2.25% is taxed too: 2.9% of $102.25.
    #expect(state.map(\.cents) == [297, 290])
}

/// Nothing is lost or counted twice, and no government shows a rate it didn't have.
@Test(arguments: everyPlace) func linesAddUpEverywhere(_ part: Int) throws {
    for place in places(taxes.rules, part: part) {
        for category in ItemCategory.allCases {
            let all = try ["2012-06-01", "2019-06-01", "2023-06-01", "2026-12-20", "2027-02-01"].filter { TaxDate($0)! >= place.coverageFrom ?? taxes.rules.coverageFrom }
                .flatMap { day in try [199, 1234, 100_00].map { try receipt(place.id, day, category, $0) } }
            let r = taxes.paidByTax(on: all)
            #expect(sum(r) == all.reduce(0) { $0 + $1.printedTaxCents }, "\(place.id) \(category)")
            #expect(r.older.allSatisfy { $0.cents > 0 }, "\(place.id) \(category)")
        }
    }
}
