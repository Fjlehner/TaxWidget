import Foundation

/// National consumer prices by month, used to show what inflation did to a dollar.
public struct PriceIndex: Codable, Sendable {
    public let name: String, publisher: String, source: String
    /// Index values in thousandths, keyed by "2008-11". A month the publisher never released is left out.
    public let months: [String: Int]
}

/// What $100 buys after inflation, compared with the same calendar month in an earlier year.
public struct BuyingPower: Sendable, Equatable {
    /// The first day of each month compared.
    public let from: TaxDate, to: TaxDate
    /// What it took in the earlier month to buy what $100 buys in the later one.
    public let worthCents: Int
    /// Negative in the rare case that prices fell.
    public var lostCents: Int { 100_00 - worthCents }
}

extension TaxRules {
    /// Nil when no published month up to `date` has a match in `year`.
    public func buyingPower(since year: Int, on date: TaxDate) -> BuyingPower? {
        guard let months = priceIndex?.months else { return nil }
        let limit = String(date.description.prefix(7))
        for key in months.keys.filter({ $0 <= limit }).sorted(by: >) {
            let earlier = "\(year)" + key.dropFirst(4)
            guard earlier < key else { return nil }
            guard let now = months[key], let then = months[earlier],
                  let from = TaxDate(earlier + "-01"), let to = TaxDate(key + "-01") else { continue }
            return BuyingPower(from: from, to: to, worthCents: (100_00 * then + now / 2) / now)
        }
        return nil
    }

    func validatePriceIndex() throws {
        guard let index = priceIndex else { return }
        guard !index.months.isEmpty, index.months.allSatisfy({ TaxDate($0.key + "-01") != nil && $0.value > 0 })
        else { throw TaxError.invalidRules("bad price index") }
    }
}
