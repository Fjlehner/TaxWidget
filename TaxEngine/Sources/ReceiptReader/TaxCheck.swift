import TaxEngine

/// A sales tax that doesn't fit the official rates, with nothing on the receipt to back it up.
public struct TaxDoubt: Sendable, Equatable {
    public let expectedCents: Int
    /// The two amounts differ by one digit that is easy to misread.
    public let looksMisread: Bool
}

/// A sales tax for a receipt that doesn't show one.
public enum TaxGuess: Sendable, Equatable {
    /// What was paid beyond the items and fees fits the official rates.
    case fromTotal(Int)
    /// The items and fees already add up to the total.
    case noneCharged
    /// What the rates give, with nothing on the receipt to confirm it.
    case fromRates(Int)
}

extension ReceiptReader {
    /// Ignores any tax the receipt already has. Nil when the rates for that city and date aren't known.
    public func taxGuess(_ receipt: Receipt, totalCents: Int?) -> TaxGuess? {
        let untaxed = Receipt(date: receipt.date, placeID: receipt.placeID, lines: receipt.lines, printedTaxCents: 0,
                              isDelivery: receipt.isDelivery, printedFeeCents: receipt.printedFeeCents)
        guard let result = try? engine.breakdown(of: untaxed) else { return nil }
        if let totalCents {
            let gap = totalCents - receipt.lines.reduce(0) { $0 + $1.cents } - receipt.printedFeeCents.values.reduce(0, +)
            if gap == 0 { return .noneCharged }
            if gap > 0, (result.expectedLowCents - result.toleranceCents...result.expectedHighCents + result.toleranceCents).contains(gap) { return .fromTotal(gap) }
        }
        return .fromRates(result.expectedLowCents)
    }

    /// Nil when the tax fits the rates, or when the total confirms it. A confirmed tax that doesn't fit is the store's doing.
    public func taxDoubt(_ receipt: Receipt, totalCents: Int?) -> TaxDoubt? {
        let tax = receipt.printedTaxCents
        guard receipt.lines.reduce(tax, { $0 + $1.cents }) + receipt.printedFeeCents.values.reduce(0, +) != totalCents,
              let result = try? engine.breakdown(of: receipt), result.verdict == .higher || result.verdict == .lower else { return nil }
        let expected = tax > result.expectedHighCents ? result.expectedHighCents : result.expectedLowCents
        let near = (expected - result.toleranceCents)...(expected + result.toleranceCents)
        return TaxDoubt(expectedCents: expected, looksMisread: near.contains { Self.isOneDigitApart(tax, $0) })
    }

    /// A misread tax makes the total look too small. It is corrected only if the total and the official rates agree on
    /// the same amount, and that amount is one easily misread digit away.
    func correctTax(_ draft: ReceiptDraft) -> ReceiptDraft {
        guard let total = draft.printedTotal, let tax = draft.taxCents, let gap = taxGap(draft), !gap.fits,
              !draft.doubts.contains(.taxFromTotal), !draft.doubts.contains(.itemsDoNotMatchSubtotal) else { return draft }
        let real = total - draft.items.reduce(0) { $0 + $1.cents } - draft.feeCents.values.reduce(0, +) - draft.tipCents
        guard real > 0, Self.isOneDigitApart(tax, real) else { return draft }
        var new = draft
        (new.taxCents, new.totalCents) = (real, total)
        guard taxGap(new)?.fits == true else { return draft }
        new.doubts.append(.taxCorrected(from: tax))
        return new
    }

    static func isOneDigitApart(_ a: Int, _ b: Int) -> Bool {
        let x = Array(String(a)), y = Array(String(b))
        guard a > 0, b > 0, x.count == y.count else { return false }
        let different = zip(x, y).filter { $0 != $1 }
        return different.count == 1 && (misreadDigits.contains([different[0].0.wholeNumberValue!, different[0].1.wholeNumberValue!])
                                        || Set([different[0].0, different[0].1]) == ["6", "9"])
    }
}
