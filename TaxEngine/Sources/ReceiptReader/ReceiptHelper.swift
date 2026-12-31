import Foundation
import TaxEngine
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Asks Apple's on-device model about the parts the rules can't settle. Nothing leaves the device.
/// Devices without the model, and any answer that is late or fails a check, keep the rules' result.
public enum ReceiptHelper {
    public static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26, macOS 26, *) { return SystemLanguageModel.default.isAvailable }
        #endif
        return false
    }

    /// Shows the model's own answers while testing.
    nonisolated(unsafe) public static var trace: (@Sendable (String) -> Void)?
    private static func log(_ text: @autoclosure () -> String) {
        #if DEBUG
        trace?(text())
        #endif
    }

    public static func improve(_ draft: ReceiptDraft, reader: ReceiptReader) async -> ReceiptDraft {
        #if canImport(FoundationModels)
        guard #available(iOS 26, macOS 26, *), SystemLanguageModel.default.isAvailable else { return draft }
        var draft = draft
        if reader.needsReading(draft), let reading = await answer(within: 15, { [draft] in try await read(draft.lines) }) {
            draft = reader.fitPart(reader.applying(reading, to: draft))
        }
        let open = Array(reader.unsettledItems(draft).prefix(40))
        if !open.isEmpty, let types = await answer(within: 10, { [draft] in try await types(of: open.map { draft.items[$0].name }) }) {
            draft = reader.applying(types: Dictionary(uniqueKeysWithValues: types.compactMap { n, type in
                open.indices.contains(n - 1) ? (open[n - 1], type) : nil
            }), to: draft)
        }
        if reader.needsStore(draft), let store = await answer(within: 6, { [lines = reader.storeLines(draft)] in try await store(in: lines) }) {
            draft = reader.applying(store: store, to: draft)
        }
        #endif
        // Better item types can show what the tax should be.
        return reader.correctTax(draft)
    }

    #if canImport(FoundationModels)
    /// Gives up on time even if the model ignores being cancelled.
    private static func answer<T: Sendable>(within seconds: Double, _ work: @escaping @Sendable () async throws -> T) async -> T? {
        let (results, continuation) = AsyncStream.makeStream(of: T?.self)
        let task = Task {
            do { continuation.yield(try await work()) } catch { log("failed: \(error)"); continuation.yield(nil) }
        }
        let timer = Task { try? await Task.sleep(for: .seconds(seconds)); continuation.yield(nil) }
        defer { task.cancel(); timer.cancel(); continuation.finish() }
        for await result in results { return result }
        return nil
    }

    @available(iOS 26, macOS 26, *)
    private static func ask<T: Generable & Sendable>(_ instructions: String, _ prompt: String, as type: T.Type, limit: Int) async throws -> T {
        try await LanguageModelSession(instructions: instructions)
            .respond(to: prompt, generating: type, options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: limit)).content
    }

    @available(iOS 26, macOS 26, *)
    private static func types(of names: [String]) async throws -> [Int: ItemCategory] {
        let list = names.enumerated().map { "\($0.offset + 1). \($0.element.prefix(40))" }.joined(separator: "\n")
        let answer = try await ask("""
            You sort items from a store receipt. Names are often shortened, with letters left out. For every numbered item, first write its likely full name, then give it one kind:
            groceries: food for home, such as meat, produce, bread, milk, coffee beans, frozen meals, sauces.
            restaurantFood: food or drink made ready to eat, such as a burger, a latte, noodles or fries.
            ammunition: only cartridges, shells, guns or gun parts.
            vape: vapes, vape pods, e-liquid, e-juice and nicotine salts.
            nicotinePouch: nicotine pouches, such as Zyn or Velo.
            cigarettes: packs or cartons of cigarettes, such as Marlboro, Camel, Newport or American Spirit.
            tobacco: cigars, cigarillos, chewing tobacco, snuff and pipe tobacco, such as Copenhagen, Grizzly or Swisher.
            other: everything else, including candy, soda, alcohol, lighters, vape coils and batteries, vitamins, pet food, cleaning supplies, clothes and tools.
            If you are not sure, use other.
            """, list, as: SortedItems.self, limit: 60 + 45 * names.count)
        log("types: \(answer.items.map { "\($0.number)=\($0.fullName)/\($0.kind)" })")
        return Dictionary(answer.items.map { item in
            let type: ItemCategory = switch item.kind {
            case .groceries: .groceries
            case .restaurantFood: .preparedFood
            case .ammunition: .ammunition
            case .vape: .vape
            case .nicotinePouch: .nicotine
            case .cigarettes: .cigarettes
            case .tobacco: .tobacco
            case .other: .general
            }
            return (item.number, type)
        }, uniquingKeysWith: { first, _ in first })
    }

    @available(iOS 26, macOS 26, *)
    private static func read(_ lines: [String]) async throws -> SuggestedReading {
        let answer = try await ask("""
            You read store receipts. The text was scanned, so lines can be out of order and prices can be on another line than the item.
            Copy names and amounts exactly as printed. Never work out or invent an amount. The subtotal, tax, tip, payment and change are not items.
            """, lines.prefix(120).map { String($0.prefix(80)) }.joined(separator: "\n"), as: ReadReceipt.self, limit: 1200)
        log("read: \(answer)")
        return SuggestedReading(items: answer.items.map { ($0.name, $0.price) }, tax: answer.salesTax, total: answer.total)
    }

    @available(iOS 26, macOS 26, *)
    private static func store(in lines: [String]) async throws -> String {
        try await ask("You find the name of the store or restaurant on a receipt. Copy it exactly as printed. Leave it empty if it isn't there.",
                      lines.map { String($0.prefix(80)) }.joined(separator: "\n"), as: StoreName.self, limit: 60).name
    }
    #endif
}

#if canImport(FoundationModels)
@available(iOS 26, macOS 26, *)
@Generable private struct SortedItems {
    @Generable enum Kind { case groceries, restaurantFood, ammunition, vape, nicotinePouch, cigarettes, tobacco, other }
    @Generable struct Item {
        @Guide(description: "The item's number in the list") var number: Int
        @Guide(description: "The likely full name, at most five words") var fullName: String
        var kind: Kind
    }
    @Guide(.maximumCount(40)) var items: [Item]
}

@available(iOS 26, macOS 26, *)
@Generable private struct ReadReceipt {
    @Generable struct Item {
        var name: String
        @Guide(description: "The price as printed, such as 4.99") var price: String
    }
    @Guide(.maximumCount(40)) var items: [Item]
    @Guide(description: "The sales tax as printed, such as 1.43") var salesTax: String
    @Guide(description: "The total paid as printed, such as 19.14") var total: String
}

@available(iOS 26, macOS 26, *)
@Generable private struct StoreName {
    @Guide(description: "The store's name only, without the city or address") var name: String
}
#endif
