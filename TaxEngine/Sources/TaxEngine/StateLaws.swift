import Foundation

/// A state law that added or raised a tax or fee. Laws that only restored a tax, and ones for businesses alone, are left out.
public struct StateLaw: Codable, Sendable, Identifiable {
    public let name: String
    public let year: Int
    public let purpose: String
    /// The fuller record of this law, if the rules have one.
    public let decision: String?
    /// The measure voters had to approve before it took effect.
    public let ballot: String?
    /// These are only here when `decision` doesn't have them.
    public let summary: String?, source: String?, signedBy: String?, note: String?
    /// A short name for what the law charges, for a thank-you image.
    public let charge: String?
    /// The final votes. Nil when no source for them was found.
    public let houseYes: Int?, houseNo: Int?, senateYes: Int?, senateNo: Int?
    public let voteSource: String?
    public var id: String { name }
}

/// A law a governor signed, as shown on a thank-you image.
public struct SignedLaw: Sendable, Identifiable, Equatable {
    /// The decision's id when there is one, so it matches `paidByLaw`.
    public let id: String
    public let name: String, charge: String, governor: String
    public let year: Int
    /// Whether voters also had to approve it.
    public let hadVoters: Bool
}

/// How many local tax increases have taken effect, and who approved them.
public struct LocalIncreases: Sendable, Equatable {
    public let byVoters: Int, byOfficials: Int
}

extension TaxRules {
    /// Every state tax or fee law since 2008 with the governor who signed it, newest first.
    /// Adds laws that only restored a tax, which legislators are thanked for too.
    public var signedLaws: [SignedLaw] {
        let listed = (stateLaws ?? []).compactMap { law -> SignedLaw? in
            let d = law.decision.flatMap { decisions?[$0] }
            guard let charge = law.charge ?? d?.charge, let governor = law.signedBy ?? d?.signedBy else { return nil }
            return SignedLaw(id: law.decision ?? law.name, name: law.name, charge: charge, governor: governor, year: law.year, hadVoters: law.ballot != nil)
        }
        let others = (decisions ?? [:]).compactMap { id, d -> SignedLaw? in
            guard !listed.contains(where: { $0.id == id }), let charge = d.charge, let governor = d.signedBy, let year = d.house?.date.year else { return nil }
            return SignedLaw(id: id, name: d.name, charge: charge, governor: governor, year: year, hadVoters: d.yesHundredths != nil)
        }
        return (listed + others).sorted { ($0.year, $0.name) > ($1.year, $1.name) }
    }

    /// The governors who signed any of them, most recent first.
    public var governors: [String] {
        var seen: Set<String> = []
        return signedLaws.map(\.governor).filter { seen.insert($0).inserted }
    }

    public func votes(on law: StateLaw) -> (house: (yes: Int, no: Int), senate: (yes: Int, no: Int))? {
        if let d = law.decision.flatMap({ decisions?[$0] }), let h = d.house, let s = d.senate { return ((h.yes, h.no), (s.yes, s.no)) }
        guard let hy = law.houseYes, let hn = law.houseNo, let sy = law.senateYes, let sn = law.senateNo else { return nil }
        return ((hy, hn), (sy, sn))
    }

    /// Increases by cities, counties and districts since the rules begin. State laws that changed a local tax don't count,
    /// and neither does a tax that replaced another at the same rate.
    public func localIncreases(through date: TaxDate) -> LocalIncreases {
        var voters: Set<String> = [], officials: Set<String> = []
        func add(_ reason: Reason?, _ j: Jurisdiction) {
            guard let reason else { return }
            switch reason.decision.flatMap({ decisions?[$0]?.kind }) {
            case .legislature: break
            case .voters: voters.insert(reason.decision!)
            case nil: officials.insert("\(j.id) \(reason.title)")
            }
        }
        for j in jurisdictions where j.kind != .state {
            for (i, p) in j.rates.enumerated() where p.from > coverageFrom && p.from <= date {
                guard p.ratePer100k > (i == 0 ? 0 : j.rates[i - 1].ratePer100k) else {
                    // A lower total can still hold a new tax.
                    if i > 0, p.ratePer100k < j.rates[i - 1].ratePer100k { for part in p.parts ?? [] where part.ratePer100k > 0 { add(part.reason, j) } }
                    continue
                }
                if let parts = p.parts { for part in parts where part.ratePer100k > 0 { add(part.reason, j) } } else { add(p.reason, j) }
            }
            for rules in j.categories.values {
                for (old, new) in zip(rules, rules.dropFirst()) where new.from > coverageFrom && new.from <= date {
                    let began = old.treatment == .exempt && new.treatment != .exempt
                    if began || (new.ownRatePer100k ?? 0) > (old.ownRatePer100k ?? 0) { add(new.reason, j) }
                }
            }
        }
        return LocalIncreases(byVoters: voters.count, byOfficials: officials.count)
    }

    func validateStateLaws() throws {
        let laws = stateLaws ?? []
        guard Set(laws.map(\.name)).count == laws.count, zip(laws, laws.dropFirst()).allSatisfy({ $0.year <= $1.year }) else { throw TaxError.invalidRules("state laws: repeated or out of order") }
        for law in laws {
            let d = law.decision.flatMap { decisions?[$0] }
            guard law.decision == nil || d?.name == law.name, law.summary ?? d?.summary != nil, law.source ?? d?.source != nil, law.charge ?? d?.charge != nil, law.signedBy ?? d?.signedBy != nil, !law.purpose.isEmpty
            else { throw TaxError.invalidRules("\(law.name): bad state law") }
        }
    }
}
