/// What a group of receipts paid because of each tax, largest first. Every line together adds up to the total paid.
public struct PaidByTax: Sendable {
    public struct Line: Sendable, Identifiable {
        public let id: String
        /// A charge's official name. Nil for a sales tax change, which goes by its reason's title.
        public let officialName: String?
        /// Who charges it.
        public let charger: String?
        public internal(set) var cents: Int
        public internal(set) var from: TaxDate?
        public let law: ChargeLaw?
    }

    /// Taxes and charges added since the rules begin. A change that lowered the tax is negative.
    public internal(set) var added: [Line] = []
    /// What each government's starting rate still costs. `from` is when the records for that place begin, which is later for some shopping centers.
    public internal(set) var older: [Line] = []
    /// Charges no government law created, such as a shopping center's.
    public internal(set) var centers: [Line] = []
    /// Sales tax that couldn't be tied to a law: no date or city, or an amount that doesn't match the rates.
    public internal(set) var unsortedCents = 0
    public internal(set) var unsortedReceipts = 0

    public var addedCents: Int { added.reduce(0) { $0 + $1.cents } }
}

extension TaxEngine {
    public func paidByTax(on receipts: [Receipt]) -> PaidByTax {
        struct Start: Hashable { let id: String, date: TaxDate }
        var result = PaidByTax(), older: [Start: Int] = [:]
        func add(_ line: PaidByTax.Line, to list: inout [PaidByTax.Line]) {
            guard let i = list.firstIndex(where: { $0.id == line.id }) else { list.append(line); return }
            list[i].cents += line.cents
            if let new = line.from, let old = list[i].from, new < old { list[i].from = new }
        }
        /// Changes by one government, so rounding can be settled within it.
        var changed: [Start: [String]] = [:]
        for receipt in receipts {
            for (id, cents) in receipt.printedFeeCents.sorted(by: { $0.key < $1.key }) where cents != 0 {
                let fromLaw = centsFromLaw(cents, for: id, on: receipt.date)
                if fromLaw != cents { add(.init(id: id, officialName: nil, charger: FeeCheck.names[id], cents: cents - fromLaw, from: rules.coverageFrom, law: nil), to: &result.older) }
                guard fromLaw != 0 else { continue }
                let law = rules.law(behind: id)
                // An older law that isn't on the list of laws since the rules begin.
                if let law, law.reason.decision == nil, law.from == nil {
                    add(.init(id: id, officialName: nil, charger: FeeCheck.names[id], cents: fromLaw, from: rules.coverageFrom, law: nil), to: &result.older)
                    continue
                }
                let center = rules.places.lazy.compactMap { $0.localFees?.first { $0.id == id } }.first
                let line = PaidByTax.Line(id: id, officialName: FeeCheck.names[id] ?? center?.name ?? id, charger: nil, cents: fromLaw, from: law?.from, law: law)
                if law == nil { add(line, to: &result.centers) } else { add(line, to: &result.added) }
            }
            for charge in fuelCharges(in: receipt) where charge.cents != 0 {
                let law = rules.law(behind: charge.id)
                if let from = law?.from, from >= rules.coverageFrom {
                    add(.init(id: charge.id, officialName: charge.name, charger: nil, cents: charge.cents, from: from, law: law), to: &result.added)
                } else {
                    add(.init(id: charge.id, officialName: nil, charger: charge.name, cents: charge.cents, from: rules.coverageFrom, law: nil), to: &result.older)
                }
            }
            guard receipt.printedTaxCents != 0 else { continue }
            let start = place(receipt.placeID)?.coverageFrom ?? rules.coverageFrom
            guard let split = try? breakdown(of: receipt), split.verdict == .matches, split.unattributedCents == 0,
                  let c = try? compare(receipt, to: start) else {
                result.unsortedCents += receipt.printedTaxCents
                result.unsortedReceipts += 1
                continue
            }
            for share in split.shares { older[Start(id: share.jurisdictionID, date: start), default: 0] += share.cents }
            for change in c.changes where change.cents != 0 {
                let id = change.reason.map { "\(change.id)|\($0.title)|\($0.authority)" } ?? "\(change.id)|\(change.effectiveOn)"
                add(.init(id: id, officialName: nil, charger: change.name, cents: change.cents, from: change.effectiveOn,
                          law: change.reason.map { ChargeLaw(from: change.effectiveOn, reason: $0, note: nil, explainedBy: nil) }), to: &result.added)
                if jurisdictionIDs.contains(change.id) {
                    let key = Start(id: change.id, date: start)
                    older[key, default: 0] -= change.cents
                    if !(changed[key]?.contains(id) ?? false) { changed[key, default: []].append(id) }
                } else {
                    // Sales tax on top of the ammunition tax went to every government on the receipt.
                    for (share, part) in zip(split.shares, Self.split(change.cents, by: split.shares.map(\.cents))) { older[Start(id: share.jurisdictionID, date: start), default: 0] -= part }
                }
            }
        }
        for (key, cents) in older where cents != 0 {
            let j = jurisdiction(key.id)
            let isOld = j?.rates.contains { Self.covers($0.from, $0.to, key.date) } ?? false
            // Cents left over from rounding belong with a tax this government really charged.
            if cents < 0 || !isOld, let largest = result.added.indices.filter({ changed[key]?.contains(result.added[$0].id) ?? false }).max(by: { result.added[$0].cents < result.added[$1].cents }) {
                result.added[largest].cents += cents
            } else {
                result.older.append(.init(id: "\(key.id)|\(key.date)", officialName: nil, charger: j?.name ?? key.id, cents: cents, from: key.date, law: nil))
            }
        }
        func sort(_ list: [PaidByTax.Line]) -> [PaidByTax.Line] { list.filter { $0.cents != 0 }.sorted { ($1.cents, $0.id) < ($0.cents, $1.id) } }
        (result.added, result.older, result.centers) = (sort(result.added), sort(result.older), sort(result.centers))
        return result
    }

    private var jurisdictionIDs: Set<String> { Set(rules.jurisdictions.map(\.id)) }
}
