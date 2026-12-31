import Testing
import TaxEngine

@Test func useChoicesFollowTheReceipts() {
    #expect(ReceiptUse.choices([]) == [] && ReceiptUse.choices([false, false]) == [])
    #expect(ReceiptUse.choices([true, false]) == [.all, .personal, .business] && ReceiptUse.choices([true]) == [.all, .business])
    #expect(ReceiptUse.business.ifOffered([false]) == .all && ReceiptUse.business.ifOffered([true, false]) == .business && ReceiptUse.personal.ifOffered([true]) == .all)
}

@Test func everyReceiptIsInExactlyOneUse() {
    for isBusiness in [true, false] {
        #expect(ReceiptUse.all.includes(isBusiness: isBusiness))
        #expect(ReceiptUse.personal.includes(isBusiness: isBusiness) != ReceiptUse.business.includes(isBusiness: isBusiness))
    }
    #expect(ReceiptUse.business.receipts(1) == "1 small business receipt" && ReceiptUse.personal.receipts(2) == "2 personal receipts" && ReceiptUse.all.receipts(2) == "2 receipts")
}

@Test func closingLinesAreAllDifferent() {
    for use in ReceiptUse.allCases { #expect(Set(use.signOffs).count == use.signOffs.count && use.signOffs.count >= 14) }
}
