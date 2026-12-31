import SwiftUI
import TaxEngine

/// How someone voted on one law. A yes stands out, because it's the vote that raised the tax.
struct VoteBadge: View {
    let isYes: Bool

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: isYes ? "checkmark" : "xmark").accessibilityHidden(true)
            Text(isYes ? "Voted yes" : "Voted no")
        }
            .font(.caption.weight(isYes ? .heavy : .medium)).textCase(isYes ? .uppercase : nil)
            .foregroundStyle(isYes ? Color.white : .secondary)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(isYes ? Color.votedYes : Color(.tertiarySystemFill), in: .capsule)
            .fixedSize()
    }
}

extension Color {
    /// Dark enough for white text in light and dark mode.
    static let votedYes = Color(red: 0.75, green: 0.07, blue: 0.13)
}

extension Legislator.Chamber {
    var seatName: String { self == .senate ? "Senate" : "House" }
}

/// Everyone who has held one seat: their years in office, and their votes on the tax laws in this app.
struct VotingRecordView: View {
    let chamber: Legislator.Chamber
    let district: Int

    var body: some View {
        List {
            if let seat = taxEngine.rules.seatRecord(chamber, district: district, on: MyLegislators.today), let history = taxEngine.rules.seatHistory {
                Section("Now") {
                    if let member = seat.current { MemberCard(member: member, chamber: chamber, district: district, isCurrent: true) }
                    else { Text("This seat is open. No replacement was named when this list was last checked.") }
                }
                Section {
                    if seat.past.isEmpty { Text("No one else is listed for this seat since \(String(history.newDistricts)).").foregroundStyle(.secondary) }
                    ForEach(seat.past) { MemberCard(member: $0, chamber: chamber, district: district, isCurrent: false) }
                } header: { Text("Past members") } footer: {
                    Text("Since the \(String(history.newDistricts)) session. Someone who served only part of a term may be missing.")
                }
                if !seat.beforeNewDistricts.isEmpty {
                    Section {
                        ForEach(seat.beforeNewDistricts) { MemberCard(member: $0, chamber: chamber, district: district, isCurrent: false) }
                    } header: { Text("Before the \(String(history.newDistricts)) map") } footer: {
                        Text("Districts were redrawn for \(String(history.newDistricts)). The old District \(district) covered a different area, so these members may not have represented your home. These lists go back to 2019.")
                    }
                }
                Section {
                    Text("The votes on taxes and charges come from the legislature's official records. Election margins come from the Secretary of State's official results since 2018. Appointments come mostly from news reports.")
                    Link("Election results", destination: URL(string: "https://www.coloradosos.gov/pubs/elections/Results/Archives.html")!)
                }
                .font(.subheadline)
            }
        }
        .navigationTitle("\(chamber.seatName) District \(district)").navigationBarTitleDisplayMode(.inline)
    }
}

private struct MemberCard: View {
    let member: SeatRecord.Member
    let chamber: Legislator.Chamber
    let district: Int
    let isCurrent: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(member.name) (\(member.party))").font(isCurrent ? .title3.bold() : .headline)
                if let first = member.terms.last?.year, let last = member.terms.first?.year, !isCurrent {
                    Text(first == last ? "\(String(last)) session" : "\(String(first))–\(String(last)) sessions").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            votes
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private var votes: some View {
        let laws = taxEngine.rules.taxLaws.filter { $0.vote(of: member.id) != .notInOffice }
        ForEach(laws, id: \.name) { LawVoteRow(law: $0, id: member.id).font(.subheadline) }
        if laws.isEmpty {
            Text("Wasn't in the legislature for the votes tracked here.").font(.subheadline).foregroundStyle(.secondary)
        }
    }
}

extension Decision.Vote {
    /// Nil if they didn't vote.
    var isYes: Bool? {
        switch self {
        case .yes: true
        case .no: false
        case .excused, .notInOffice: nil
        }
    }
}

extension Decision.Sponsorship {
    var words: String? {
        switch self {
        case .original: "Original sponsor of the bill"
        case .later: "Signed on later as a co-sponsor"
        case .none: nil
        }
    }
}
