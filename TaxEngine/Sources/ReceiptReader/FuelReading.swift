import Foundation
import TaxEngine

/// Pump receipts print gallons and a price per gallon, each to a thousandth, instead of items.
struct FuelSale: Equatable {
    var cents: Int
    var gallonThousandths: Int?
    var isDiesel = false
    /// The gallons weren't readable, so they come from the amount and the price.
    var isWorkedOut = false
}

extension ReceiptReader {
    /// Finds the gallons and price that multiply to an amount on the receipt.
    static func fuelSale(_ rows: [Row]) -> FuelSale? {
        let lines = rows.map { $0.text.lowercased() }
        guard lines.contains(where: { $0.contains(/\b(pump|fuel|gallons?|gals?|unleaded|unlead|unl|diesel|dsl|ppg)\b|\/\s?g(al)?\b/) }) else { return nil }
        struct Number { let value: Int, saysPrice: Bool, saysGallons: Bool }
        var numbers: [Number] = [], amounts: Set<Int> = []
        for line in lines {
            let savings = line.contains(/\b(saved?|savings|discount|off|reward)\b/)
            for m in line.matches(of: /(?:^|[^\d.,])(\d{1,3})\s?[.,]\s?(\d{3})(?![\d.,])/) where !savings {
                // Gallons and price can share a line: "20.000 GAL @ 4.199/GAL".
                let before = line[..<m.1.startIndex], after = line[m.range.upperBound...]
                let isBoth = line.contains(/\d\s*(gallons?|gals?|g)?\s*(@|x)\s*\$?\s*\d/)
                let saysPrice = before.contains(/[@$]\s*$/) || after.contains(/^\s*(\/|per)\s?g/) || !isBoth && line.contains(/\/\s?g|price|ppg/)
                numbers.append(Number(value: Int(m.1)! * 1000 + Int(m.2)!, saysPrice: saysPrice, saysGallons: !saysPrice && (isBoth || line.contains(/\b(gallons?|gals?|volume|vol|qty)\b/))))
            }
            for m in line.matches(of: /(?:^|[^\d.,])(\d{1,4})\s?[.,]\s?(\d{2})(?![\d.,])/) where !savings { amounts.insert(Int(m.1)! * 100 + Int(m.2)!) }
        }
        let isDiesel = lines.contains { $0.contains(/\b(diesel|dsl|dies|ulsd)\b/) }
        func isPrice(_ n: Number) -> Bool { (1_000...9_999).contains(n.value) }

        // In a tilted photo a number can land beside the label above or below it, so labels only decide between pairs that fit.
        var best: (score: Int, sale: FuelSale)?
        for g in numbers.indices where numbers[g].value >= 100 {
            for p in numbers.indices where p != g && isPrice(numbers[p]) {
                let cents = (numbers[g].value * numbers[p].value + 5_000) / 10_000
                // Pumps can round or drop the last fraction of a cent.
                guard let paid = amounts.filter({ abs($0 - cents) <= 1 }).min(by: { abs($0 - cents) < abs($1 - cents) }) else { continue }
                let score = (numbers[g].saysGallons ? 2 : 0) + (numbers[p].saysPrice ? 2 : 0) - (numbers[g].saysPrice ? 2 : 0) - (numbers[p].saysGallons ? 2 : 0) + (g < p ? 1 : 0)
                if score > best?.score ?? .min { best = (score, FuelSale(cents: paid, gallonThousandths: numbers[g].value, isDiesel: isDiesel)) }
            }
        }
        if let best { return best.sale }

        // One of the numbers wasn't readable. The line for the fuel itself gives the amount.
        let label = /fuel|\bgas\b|unleaded|\bunl\b|diesel|\bdsl\b/
        guard numbers.contains(where: { $0.saysGallons || $0.saysPrice }),
              let paid = rows.first(where: { row in (row.cents ?? 0) > 0 && row.label.lowercased().contains(label) && !row.label.lowercased().contains(/tax|saved|discount/) })?.cents else { return nil }
        if let price = numbers.first(where: { $0.saysPrice && isPrice($0) })?.value {
            return FuelSale(cents: paid, gallonThousandths: (paid * 10_000 + price / 2) / price, isDiesel: isDiesel, isWorkedOut: true)
        }
        // Without a readable price, only a believable amount for each gallon counts.
        let gallons = numbers.first { $0.saysGallons && $0.value > 0 && (100...999).contains(paid * 1_000 / $0.value) }?.value
        return FuelSale(cents: paid, gallonThousandths: gallons, isDiesel: isDiesel)
    }

    /// Replaces the line for the fuel with one item that has its gallons.
    static func apply(_ fuel: FuelSale, rows: [Row], total: Int?, to items: inout [ReceiptDraft.Item]) {
        let item = ReceiptDraft.Item(name: fuel.isDiesel ? "Diesel" : "Gasoline", cents: fuel.cents, category: fuel.isDiesel ? .diesel : .gasoline, gallonThousandths: fuel.gallonThousandths)
        if total == nil || total == fuel.cents { items = [item] }
        else if let i = items.firstIndex(where: { $0.cents == fuel.cents }) { items[i] = item }
        else { items.insert(item, at: 0) }
    }

    /// Pump receipts rarely say more than the station's name at the top.
    static func stationName(_ rows: [Row]) -> String? {
        let lines = rows.map(\.text)
        for name in ["Circle K", "Kum & Go", "Maverik", "7-Eleven", "Loaf 'N Jug", "Conoco", "Phillips 66", "Sinclair", "Chevron", "Exxon", "Valero", "QuikTrip", "Murphy", "Costco", "Sam's Club", "King Soopers", "Safeway", "Shell"]
        where lines.contains(where: { $0.replacing("’", with: "'").range(of: "\\b\(NSRegularExpression.escapedPattern(for: name))\\b", options: [.regularExpression, .caseInsensitive]) != nil }) { return name }
        for line in lines.prefix(3) {
            let name = line.replacing(/\s*(#|no\.?)?\s*\d+\s*$/.ignoresCase(), with: "").trimmingCharacters(in: CharacterSet(charactersIn: " -*#.,:"))
            guard name.filter(\.isLetter).count >= 4, !name.contains(where: \.isNumber),
                  !name.lowercased().contains(/\b(order|date|time|welcome|receipt|term|invoice|store|thank|customer|copy|reprint)\b/) else { continue }
            return name
        }
        return nil
    }
}
