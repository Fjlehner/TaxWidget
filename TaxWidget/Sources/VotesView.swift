import SwiftUI
import TaxEngine

/// The districts someone picked. Only these two choices are kept, never an address.
enum MyLegislators {
    static let senatorKey = "senator", representativeKey = "representative"

    static var today: TaxDate {
        #if DEBUG
        // Lets a test run open the app as of another day: -today 2027-01-12
        if let day = UserDefaults.standard.string(forKey: "today").flatMap({ TaxDate($0) }) { return day }
        #endif
        return TaxDate(.now)
    }

    static func district(_ saved: String, _ chamber: Legislator.Chamber) -> Int? {
        taxEngine.rules.legislature?.district(saved: saved, chamber)
    }

    static func seats(senator: String, representative: String) -> [(Legislator.Chamber, Int)] {
        [(senator, Legislator.Chamber.senate), (representative, .house)].compactMap { saved, chamber in district(saved, chamber).map { (chamber, $0) } }
    }

    /// The people now in the chosen seats.
    static func current(senator: String, representative: String) -> [Legislator] {
        seats(senator: senator, representative: representative).compactMap { member($0.0, $0.1) }
    }

    static func member(_ chamber: Legislator.Chamber, _ district: Int) -> Legislator? {
        taxEngine.rules.legislature?.member(chamber, district: district, on: today)
    }
}

extension Legislator {
    var title: String { "\(chamber == .senate ? "Sen." : "Rep.") \(name)" }
}

struct LegislatorsView: View {
    /// Receipts to count on a thank-you image. Nil when this was opened from one receipt.
    var forms: [ReceiptForm]?
    @AppStorage(MyLegislators.senatorKey) private var senator = ""
    @AppStorage(MyLegislators.representativeKey) private var representative = ""
    @Environment(\.dismiss) private var dismiss
    @State private var showGuide = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DistrictPickers()
                } footer: {
                    Text("Your choice stays on this iPhone. It follows your district when someone new takes the seat.")
                }
                if !seats.isEmpty {
                    Section("Voting records") {
                        ForEach(seats, id: \.0) { chamber, district in
                            NavigationLink("\(chamber.seatName) District \(district), now and before") { VotingRecordView(chamber: chamber, district: district) }
                        }
                    }
                }
                if let forms {
                    Section { NavigationLink { ThankAllView(forms: forms) } label: { Label("Thank them, or a governor", systemImage: "heart.text.square") } }
                }
                Section { Button("Show the guide", systemImage: "book") { showGuide = true } }
                Section {
                    Link("Find your district", destination: URL(string: "https://leg.colorado.gov/find-my-legislator")!)
                } footer: {
                    if let l = taxEngine.rules.legislature {
                        if MyLegislators.today >= l.newTermStarts {
                            Text("Members for the term that started \(l.newTermStarts.short). Last checked \(l.asOf.short), so later changes aren't included.")
                        } else {
                            Text("Members as of \(l.asOf.short). This list switches to those elected in November 2026 on \(l.newTermStarts.short).")
                        }
                    }
                }
            }
            .sheet(isPresented: $showGuide) { GuideView() }
            .navigationTitle("Your legislators").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private var seats: [(Legislator.Chamber, Int)] { MyLegislators.seats(senator: senator, representative: representative) }
}

struct DistrictPickers: View {
    @AppStorage(MyLegislators.senatorKey) private var senator = ""
    @AppStorage(MyLegislators.representativeKey) private var representative = ""

    var body: some View {
        picker("State senator", .senate, $senator)
        picker("State representative", .house, $representative)
    }

    private func picker(_ title: String, _ chamber: Legislator.Chamber, _ choice: Binding<String>) -> some View {
        let district = Binding { MyLegislators.district(choice.wrappedValue, chamber) } set: { choice.wrappedValue = $0.map(String.init) ?? "" }
        return Picker(title, selection: district) {
            Text("Not chosen").tag(Int?.none)
            ForEach(taxEngine.rules.legislature?.districts(chamber) ?? [], id: \.self) { number in
                let member = MyLegislators.member(chamber, number)
                Text("District \(number): \(member.map { "\($0.name) (\($0.party))" } ?? "open seat")").tag(Int?.some(number))
            }
        }
        .pickerStyle(.navigationLink)
    }}

extension EnvironmentValues {
    /// Whether the open receipt is tagged small business.
    @Entry var isBusinessReceipt = false
}

/// How a change was decided, and how the chosen legislators voted.
struct DecisionView: View {
    let decision: Decision
    /// Names the charge on a thank-you image.
    let thanksFor: String
    /// What the shopper really paid because of this law, for a thank-you image.
    var paidCents = 0
    @AppStorage(MyLegislators.senatorKey) private var senator = ""
    @AppStorage(MyLegislators.representativeKey) private var representative = ""
    @State private var isChoosing = false
    @State private var thanks: ThankYou?
    @Environment(\.isBusinessReceipt) private var isBusiness

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            switch decision.kind {
            case .legislature: legislature
            case .voters: voters
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 10))
        .sheet(isPresented: $isChoosing) { LegislatorsView() }
        .sheet(item: $thanks) { ThankYouView(thanks: $0) }
    }

    @ViewBuilder private var legislature: some View {
        if let house = decision.house, let senate = decision.senate {
            let seats = MyLegislators.seats(senator: senator, representative: representative)
            ForEach(seats, id: \.0) { chamber, district in
                if let member = MyLegislators.member(chamber, district) { yours(member) }
                else {
                    Text("State \(chamber.seatName) District \(district) is an open seat. No replacement was named when this list was last checked.")
                    before(chamber, district)
                }
            }
            if let image = ThankYou(people: MyLegislators.current(senator: senator, representative: representative), laws: [decision],
                                                cents: paidCents, when: ReceiptUse.oneReceipt(isBusiness: isBusiness), what: thanksFor) {
                Button("Make thank-you images", systemImage: "heart.text.square") { thanks = tagged(image) }
                    .buttonStyle(.borderless).fontWeight(.semibold).padding(.top, 4)
            }
            thankGovernor
            Button(seats.isEmpty ? "See your legislators' votes" : "Voting records and districts") { isChoosing = true }
                .buttonStyle(.borderless).padding(.bottom, 4)
            Text("House \(house.yes)–\(house.no), Senate \(senate.yes)–\(senate.no)").fontWeight(.medium)
            if let yes = decision.yesHundredths { Text("Voters then approved it: \(percent(yes)) yes, \(percent(10_000 - yes)) no").fontWeight(.medium) }
            if let governor = decision.signedBy { Text("Signed by \(governor)") }
            if let sponsors = decision.sponsors { Text("Original sponsors: \(sponsors.originalNames.formatted(.list(type: .and)))") }
            if let note = decision.note { Text(note).foregroundStyle(.secondary) }
            HStack(spacing: 16) {
                link("House vote", house.source)
                link("Senate vote", senate.source)
                if let sponsors = decision.sponsors { link("Original bill", sponsors.source) }
                if let result = decision.resultSource { link("Result", result) }
            }
        } else {
            Text("\(decision.name): individual votes weren't found.").foregroundStyle(.secondary)
            if let signed { Text("Signed by \(signed.governor)") }
            thankGovernor
        }
    }

    /// Words the image for a small business when the receipt is tagged as one.
    private func tagged(_ image: ThankYou) -> ThankYou {
        var image = image
        if isBusiness { image.use = .business }
        return image
    }

    private var signed: SignedLaw? { taxEngine.rules.signedLaws.first { $0.name == decision.name } }

    /// Offered whichever legislators are chosen, since the governor signed it for everyone.
    @ViewBuilder private var thankGovernor: some View {
        if let signed, let image = ThankYou(signed: [signed], cents: paidCents, when: ReceiptUse.oneReceipt(isBusiness: isBusiness), what: thanksFor) {
            Button("Thank \(signed.governor)", systemImage: "signature") { thanks = tagged(image) }
                .buttonStyle(.borderless).fontWeight(.semibold).padding(.top, 4)
        }
    }

    @ViewBuilder private var voters: some View {
        if let yes = decision.yesHundredths {
            Text("Voters: \(percent(yes)) yes, \(percent(10_000 - yes)) no").fontWeight(.medium)
            switch decision.count {
            case .electionNight: Text("Election-night count. The final count may differ slightly.").foregroundStyle(.secondary)
            case .reported: Text("As reported, not checked against the certified count.").foregroundStyle(.secondary)
            case .final, nil: EmptyView()
            }
        } else {
            Text("Voters approved this. The vote count wasn't found.")
        }
        if let by = decision.placedBy {
            if let vote = decision.referral {
                Text(ballotVote(vote, by))
                Text("That vote is from published reports, not the official minutes.").foregroundStyle(.secondary)
            } else if by == "a citizen petition" {
                Text("Put on the ballot by a citizen petition.")
            } else {
                Text("Put on the ballot by \(by). How each member voted wasn't found.")
            }
        }
        Text("Voters decided this, not your state legislators.").foregroundStyle(.secondary)
        HStack(spacing: 16) {
            if let source = decision.source { link("Result", source) }
            if let vote = decision.referral { link("Vote to put it on the ballot", vote.source) }
        }
    }

    /// One of the chosen legislators. A yes vote gets a colored panel so it can't be missed.
    @ViewBuilder private func yours(_ l: Legislator) -> some View {
        let vote = decision.vote(of: l.id)
        if let isYes = vote?.isYes {
            panel("Your \(l.chamber == .senate ? "senator" : "representative")", l.title, isYes, role: decision.sponsorship(of: l.id)?.words, seat: seat(l), note: then(vote, l))
        } else if case .excused = vote {
            Text("\(l.title) was excused from the final vote.")
            if let seat = seat(l) { Text(seat).foregroundStyle(.secondary) }
        } else {
            Text("\(l.title) wasn't in the legislature for this vote.")
            if let seat = seat(l) { Text(seat).foregroundStyle(.secondary) }
            before(l.chamber, l.district)
        }
    }

    private func seat(_ l: Legislator) -> String? { taxEngine.rules.seatSummary(of: l.id, in: l.chamber, on: MyLegislators.today) }

    /// Whoever held the seat when the bill passed.
    @ViewBuilder private func before(_ chamber: Legislator.Chamber, _ district: Int) -> some View {
        if let then = taxEngine.rules.vote(on: decision, from: chamber, district: district) {
            let name = "\(chamber == .senate ? "Sen." : "Rep.") \(then.name)"
            let lines = taxEngine.rules.seatHistory.flatMap { then.date.year < $0.newDistricts ? "District lines were redrawn for \(String($0.newDistricts)), so this may not have been your district then." : nil }
            if let isYes = then.isYes {
                panel("Held \(chamber.seatName) District \(district) then", name, isYes, role: then.sponsorship?.words,
                      seat: then.id.flatMap { taxEngine.rules.seatSummary(of: $0, in: chamber, on: then.date, isPast: true) }, note: lines)
            } else {
                Text("\(name) held \(chamber.seatName) District \(district) then and was excused from the final vote.")
            }
        }
    }

    private func panel(_ caption: String, _ name: String, _ isYes: Bool, role: String?, seat: String?, note: String?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(caption).font(.caption).foregroundStyle(.secondary)
            HStack {
                Text(name).font(isYes ? .headline : .subheadline.weight(.medium))
                Spacer()
                VoteBadge(isYes: isYes)
            }
            if let role { Text(role).fontWeight(.semibold) }
            if let seat { Text(seat) }
            if let note { Text(note).foregroundStyle(.secondary) }
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(isYes ? Color.votedYes.opacity(0.12) : .clear, in: .rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(isYes ? Color.votedYes : Color(.separator), lineWidth: isYes ? 2 : 1) }
        .accessibilityElement(children: .combine)
    }

    /// Says so when they voted from the other chamber.
    private func then(_ vote: Decision.Vote?, _ l: Legislator) -> String? {
        switch vote {
        case .yes(let chamber), .no(let chamber): chamber == l.chamber ? nil : "Was in the \(chamber.seatName) then"
        default: nil
        }
    }

    private func ballotVote(_ v: Decision.Referral, _ by: String) -> String {
        let body = by.prefix(1).uppercased() + by.dropFirst()
        let tally = if let yes = v.yes, let no = v.no { " \(yes)–\(no)" } else { v.votedNo.isEmpty ? " unanimously" : "" }
        var text = "\(body) voted\(tally) to put this on the ballot."
        if !v.votedNo.isEmpty { text += " \(v.votedNo.formatted(.list(type: .and))) voted no. Everyone else who voted said yes." }
        else if v.yes != nil { text += " No one voted no." }
        if let absent = v.absent { text += " \(absent.formatted(.list(type: .and))) was absent." }
        return text
    }

    private func percent(_ hundredths: Int) -> String {
        hundredths % 100 == 0 ? "\(hundredths / 100)%" : String(format: "%.2f%%", Double(hundredths) / 100)
    }

    @ViewBuilder private func link(_ title: String, _ address: String) -> some View {
        if let url = URL(string: address) { Link(title, destination: url).buttonStyle(.borderless) }
    }
}
