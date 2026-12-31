/// A state sales tax that reaches some of a receipt's items soon after it, so the next purchase or renewal will cost more.
public struct TaxStart: Sendable, Equatable {
    public let from: TaxDate
    public let category: ItemCategory
    /// What these items cost before tax, and the state's tax on the same purchase once it starts.
    public let priceCents: Int, cents: Int
    public let ratePer100k: Int
    public let reason: Reason
    /// The state's own explanation.
    public let source: String
}

extension TaxEngine {
    /// Items the state doesn't tax on the receipt's date but will by the end of the next year.
    /// Local taxes aren't included, because cities that run their own sales tax decide this for themselves.
    public func stateTaxStarting(after receipt: Receipt) -> [TaxStart] {
        guard let state = rules.jurisdictions.first(where: { $0.kind == .state }) else { return [] }
        return ItemCategory.allCases.compactMap { category in
            let price = receipt.lines.filter { $0.category == category }.reduce(0) { $0 + $1.cents }
            guard price > 0, let periods = state.categories[category.rawValue],
                  let now = periods.firstIndex(where: { $0.from <= receipt.date && $0.to.map { receipt.date <= $0 } ?? true }), periods[now].treatment == .exempt,
                  periods.indices.contains(now + 1), case let next = periods[now + 1], next.treatment == .general, next.from.year <= receipt.date.year + 1, let reason = next.reason,
                  let rate = state.rates.first(where: { $0.from <= next.from && $0.to.map { next.from <= $0 } ?? true })?.ratePer100k else { return nil }
            return TaxStart(from: next.from, category: category, priceCents: price, cents: Self.roundedCents(price * rate), ratePer100k: rate, reason: reason, source: next.source)
        }
    }
}

/// The wording both apps show.
extension TaxStart {
    public var title: String { "Sales tax starts in \(from.year)" }
    /// "State sales tax, 2.9% of $20.00"
    public func detail(price: String) -> String {
        let tenths = ratePer100k / 100
        return "State sales tax, \(tenths / 10).\(tenths % 10)% of \(price)"
    }
    public var explanation: String {
        category == .downloadedSoftware
            ? "The state didn't tax this purchase. From \(from.year) it taxes software however you get it: downloaded, as an app, or used online. Expect the tax on renewals too."
            : "The state didn't tax this purchase, but it will from \(from.year)."
    }
    public static let footer = "Your city, county or district may add its own sales tax."
}
