import Foundation
import TaxEngine

// What a screen is made of. Each screen is described here and drawn by one renderer in Kotlin (Elements.kt), so the wording,
// the order and every number are decided in Swift.

struct Page: Encodable {
    var title = ""
    var sections: [Section] = []
    /// Only in the first-time guide.
    var step: Int?, lastStep: Int?, next: String?
}

struct Section: Encodable {
    var title: Marked?, footer: Marked?
    var rows: [Element]
    /// Drawn on the page itself, without a card.
    var isPlain: Bool?

    init(_ title: String, footer: String? = nil, _ rows: [Element]) { (self.title, self.footer, self.rows) = (Marked(title), footer.map(Marked.init), rows) }
    init(footer: String? = nil, isPlain: Bool? = nil, _ rows: [Element]) { (self.footer, self.rows, self.isPlain) = (footer.map(Marked.init), rows, isPlain) }
}

struct Share: Encodable { let name: Marked, color: String, cents: Int, amount: String }

struct Element: Encodable {
    struct Option: Encodable { let id: String, name: Marked; var group: String? }
    struct Bar: Encodable { let name: String, letter: String, cents: Int, amount: String }

    let kind: String
    var text: Marked?, detail: Marked?
    var value: String?, style: String?, icon: String?
    /// Where a tap leads.
    var url: String?, route: String?, params: [String: String]?
    /// What a tap or a choice changes: something on this screen, or a saved setting when `saves` is true.
    var key: String?, saves: Bool?
    var options: [Option]?
    var isOn: Bool?
    var number: Int?, step: Int?
    var rows: [Element]?
    var shares: [Share]?
    var bars: [Bar]?
    var cards: [Card]?

    private init(_ kind: String) { self.kind = kind }

    /// Styles: big, title, headline, medium, small, faint, note, red. Unset is ordinary text.
    static func text(_ text: String, _ style: String? = nil) -> Element { make("text") { $0.text = Marked(text); $0.style = style } }
    static func pair(_ name: String, _ value: String, detail: String? = nil, style: String? = nil) -> Element {
        make("pair") { $0.text = Marked(name); $0.value = value; $0.detail = detail.map(Marked.init); $0.style = style }
    }
    static func stack(_ rows: [Element]) -> Element { make("stack") { $0.rows = rows } }
    /// The gray box around votes.
    static func box(_ rows: [Element]) -> Element { make("box") { $0.rows = rows } }
    /// One person's vote. A yes gets a red panel so it can't be missed.
    static func panel(isYes: Bool, _ rows: [Element]) -> Element { make("panel") { $0.isOn = isYes; $0.rows = rows } }
    static func vote(_ name: String, isYes: Bool?, style: String? = nil) -> Element { make("vote") { $0.text = Marked(name); $0.isOn = isYes; $0.style = style } }
    static func links(_ links: [(String, String?)]) -> Element {
        make("links") { $0.rows = links.compactMap { title, url in url.map { url in make("link") { $0.text = Marked(title); $0.url = url } } } }
    }
    static func go(_ text: String, _ route: String, _ params: [String: String] = [:], detail: String? = nil, value: String? = nil, icon: String? = nil) -> Element {
        make("go") { $0.text = Marked(text); $0.route = route; $0.params = params; $0.detail = detail.map(Marked.init); $0.value = value; $0.icon = icon }
    }
    static func button(_ text: String, icon: String? = nil, route: String, _ params: [String: String] = [:]) -> Element {
        make("button") { $0.text = Marked(text); $0.icon = icon; $0.route = route; $0.params = params }
    }
    static func button(_ text: String, icon: String? = nil, set key: String, to value: String) -> Element {
        make("button") { $0.text = Marked(text); $0.icon = icon; $0.key = key; $0.value = value }
    }
    static func pick(_ text: String, _ key: String, _ chosen: String, saves: Bool = false, _ options: [Option]) -> Element {
        make("pick") { $0.text = Marked(text); $0.key = key; $0.value = chosen; $0.saves = saves; $0.options = options }
    }
    /// `to` is what the key becomes when it's tapped.
    static func toggle(_ text: String, _ key: String, isOn: Bool, to value: String, saves: Bool = false, detail: String? = nil) -> Element {
        make("toggle") { $0.text = Marked(text); $0.key = key; $0.isOn = isOn; $0.value = value; $0.saves = saves; $0.detail = detail.map(Marked.init) }
    }
    static func stepper(_ text: String, _ key: String, _ number: Int, by step: Int, detail: String) -> Element {
        make("stepper") { $0.text = Marked(text); $0.key = key; $0.number = number; $0.step = step; $0.detail = Marked(detail) }
    }
    static func iconText(_ text: String, _ icon: String) -> Element { make("iconText") { $0.text = Marked(text); $0.icon = icon } }
    static func split(_ shares: [Share]) -> [Element] {
        guard !shares.isEmpty else { return [] }
        return (shares.contains { $0.cents > 0 } ? [make("bar") { $0.shares = shares }] : []) + shares.map { s in make("share") { $0.shares = [s] } }
    }
    static func chart(_ bars: [Bar]) -> Element { make("chart") { $0.bars = bars } }
    static func cards(_ cards: [Card]) -> Element { make("cards") { $0.cards = cards } }
    static let logo = Element("logo")

    private static func make(_ kind: String, _ fill: (inout Element) -> Void) -> Element {
        var e = Element(kind)
        fill(&e)
        return e
    }
}

/// A picture to share, 360 by 450 points. The signature at the bottom is always added.
struct Card: Encodable {
    struct Part: Encodable {
        var kind = "text"
        var text: Marked?, detail: String?, value: String?
        var size = 17.0
        var isBold = false, isSerif = false
        /// white, soft or gold.
        var color = "white"
        var lines: Int?
        /// Space above it.
        var gap = 0.0

        static func text(_ text: String, _ size: Double = 17, bold: Bool = false, serif: Bool = false, color: String = "white", lines: Int? = nil, gap: Double = 0) -> Part {
            Part(text: Marked(text), size: size, isBold: bold, isSerif: serif, color: color, lines: lines, gap: gap)
        }
        static func row(_ name: String, _ value: String, detail: String? = nil, bold: Bool = false, gap: Double = 0) -> Part {
            Part(kind: "row", text: Marked(name), detail: detail, value: value, isBold: bold, gap: gap)
        }
        static let space = Part(kind: "space"), rule = Part(kind: "rule")
    }
    /// Beside the logo, then the rest at full width.
    let top: [Part], parts: [Part]
    /// Such as "2 of 3".
    let page: String?
}

extension Array {
    /// Splits into groups of nearly the same size, none longer than `most`.
    func pages(ofAtMost most: Int) -> [[Element]] {
        let pages = (count + most - 1) / most
        return (0..<pages).map { Array(self[$0 * count / pages..<($0 + 1) * count / pages]) }
    }
}

let monthNames = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]

/// Which receipts a total covers, by the date on the receipt.
enum Period: Hashable {
    case all, year(Int), month(Int, Int)

    init(_ id: String?) {
        let parts = (id ?? "").split(separator: "-").compactMap { Int($0) }
        self = parts.count == 2 && (1...12).contains(parts[1]) ? .month(parts[0], parts[1]) : parts.count == 1 ? .year(parts[0]) : .all
    }
    var id: String {
        switch self {
        case .all: "all"
        case .year(let y): String(y)
        case .month(let y, let m): "\(y)-\(m < 10 ? "0" : "")\(m)"
        }
    }
    var title: String {
        switch self {
        case .all: "All time"
        case .year(let y): String(y)
        case .month(let y, let m): "\(monthNames[m - 1]) \(y)"
        }
    }
    func contains(_ date: TaxDate?) -> Bool {
        switch self {
        case .all: true
        case .year(let y): date?.year == y
        case .month(let y, let m): date?.year == y && date?.month == m
        }
    }
}

/// Joins several choices kept under one key. Laws and taxes have commas and bars in their ids.
let separator = "\u{1F}"
extension String { var parts: [String] { split(separator: Character(separator)).map(String.init) } }
extension String { var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() } }
func signed(_ cents: Int) -> String { (cents > 0 ? "+" : "−") + money(abs(cents)) }
func count(_ n: Int, _ one: String, _ many: String? = nil) -> String { "\(n) \(n == 1 ? one : many ?? one + "s")" }
