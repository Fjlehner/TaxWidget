/// Which receipts a report or image covers. A receipt itself is only ever personal or small business, and is personal unless tagged.
public enum ReceiptUse: String, CaseIterable, Codable, Sendable {
    case all, personal, business

    public var title: String {
        switch self {
        case .all: "Personal and small business"
        case .personal: "Personal"
        case .business: "Small business"
        }
    }

    public func includes(isBusiness: Bool) -> Bool { self == .all || (self == .business) == isBusiness }

    /// The choices worth offering for these receipts. Empty until one is tagged small business, so nobody else sees the choice.
    public static func choices(_ areBusiness: [Bool]) -> [ReceiptUse] {
        guard areBusiness.contains(true) else { return [] }
        return areBusiness.contains(false) ? [.all, .personal, .business] : [.all, .business]
    }

    /// This choice, or all receipts once the last one it covered is gone.
    public func ifOffered(_ areBusiness: [Bool]) -> ReceiptUse { Self.choices(areBusiness).contains(self) ? self : .all }

    /// Such as "small business receipts".
    private var adjective: String { self == .all ? "" : title.lowercased() + " " }
    public func receipts(_ count: Int) -> String { "\(count) \(adjective)\(count == 1 ? "receipt" : "receipts")" }
    /// Follows an amount, such as " on personal receipts". Empty for all of them.
    public var onReceipts: String { self == .all ? "" : " on \(adjective)receipts" }

    /// Who paid, on a shared image.
    public var payer: String { self == .business ? "my small business" : "me" }
    /// Who paid and when, on an image about one receipt.
    public static func oneReceipt(isBusiness: Bool) -> String { "extra on one \(isBusiness ? "small business " : "")receipt" }

    /// The last line of a thank-you image.
    public var signOffs: [String] {
        let own = self == .business
            ? ["I was only going to spend it on payroll.", "Who needs a profit margin, anyway?", "My small business just got smaller.", "Every small business needs a silent partner. Mine has a tax rate."]
            : ["I was only going to waste it on groceries."]
        return ["Truly, you shouldn't have. No, really."] + (self == .business ? own : []) + [
            // Politicians in general say Colorado is unaffordable. These don't claim that the people named on the image said it.
            "Colorado is unaffordable, they say. I wonder why.", "Nothing says \"affordable Colorado\" like one more tax.",
            "Who knew an affordable Colorado would cost so much?", "Any more affordable and I'll have to move to Wyoming.",
            "Let me know when the affordable part starts.",
        ] + (self == .business ? [] : own) + [
            "What would I ever do with my own money?",
            "I'm sure you needed it more than I did.", "My wallet has never felt lighter.", "It's the thought that counts. And the cents.",
            "Keeping it myself would have been so awkward.", "And here I thought I had enough bills.", "Please, don't go to any more trouble.",
            "I'll treasure the receipt always.",
        ]
    }
}
