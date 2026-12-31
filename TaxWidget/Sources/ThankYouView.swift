import SwiftUI
import TaxEngine

/// One law on a thank-you image, and what the people named did for it.
struct Gift {
    let name: String
    let what: String
    let record: String

    init(_ law: SignedLaw) {
        (name, what) = (law.name, law.charge)
        record = Self.text(law.name, "Signed into law in \(String(law.year))", law.hadVoters)
    }

    init(_ law: Decision, from people: [Legislator]) {
        (name, what) = (law.name, law.charge ?? law.name)
        let did = people.filter { law.isBacked(by: $0.id) }.map { p in
            (name: p.name.split(separator: " ").dropFirst().joined(separator: " "), words: ThankYou.record(law, p.id).trimmingCharacters(in: CharacterSet(charactersIn: ",")))
        }
        func after(_ name: String, _ words: String) -> String { "\(name) \(words.prefix(1).lowercased() + words.dropFirst())" }
        let did1 = if people.count == 1 { did[0].words }
            else if did.count > 1, Set(did.map(\.words)).count == 1 { after("Both", did[0].words) }
            else { did.map { after($0.name, $0.words) }.joined(separator: "; ") }
        record = Self.text(law.name, did1, law.yesHundredths != nil)
    }

    /// The bill, what was done, and whether voters approved it as well.
    private static func text(_ bill: String, _ did: String, _ hadVoters: Bool) -> String {
        "\(bill.replacingOccurrences(of: "House Bill ", with: "HB").replacingOccurrences(of: "Senate Bill ", with: "SB")). \(did)." + (hadVoters ? " Voters then approved it." : "")
    }
}

/// The facts on a thank-you image. Only legislators who voted for a law or sponsored it, or the governor who signed it, are ever named.
struct ThankYou: Identifiable {
    let id = UUID()
    let names: [String]
    let gifts: [Gift]
    let isGovernor: Bool
    let cents: Int
    /// Completes the amount, such as "extra on one receipt".
    let when: String
    let what: String

    /// Nil when none of these people backed every one of these laws, or nothing extra was paid.
    init?(people: [Legislator], laws: [Decision], cents: Int, when: String, what: String) {
        let backers = people.filter { p in !laws.isEmpty && laws.allSatisfy { $0.isBacked(by: p.id) } }
        guard !backers.isEmpty, cents > 0 else { return nil }
        (names, gifts, isGovernor) = (backers.map(\.title), laws.map { Gift($0, from: backers) }, false)
        (self.cents, self.when, self.what) = (cents, when, what)
    }

    /// Thanks the governor who signed these laws. Nil when they weren't all signed by the same one, or nothing extra was paid.
    init?(signed laws: [SignedLaw], cents: Int, when: String, what: String) {
        guard let governor = laws.first?.governor, laws.allSatisfy({ $0.governor == governor }), cents > 0 else { return nil }
        (names, gifts, isGovernor) = ([governor], laws.map(Gift.init), true)
        (self.cents, self.when, self.what) = (cents, when, what)
    }

    /// Reads before the bill's name, such as "Sponsored and voted for".
    static func record(_ law: Decision, _ id: String) -> String {
        let role = switch law.sponsorship(of: id) {
        case .original: "Sponsored"
        case .later: "Co-sponsored"
        case .some(.none), nil: ""
        }
        if law.vote(of: id)?.isYes ?? false { return role.isEmpty ? "Voted for" : "\(role) and voted for" }
        // Named a sponsor without a yes vote: say how they voted.
        if case .no = law.vote(of: id) { return "\(role), but voted against," }
        return role
    }
}

struct ThankYouCard: View {
    let thanks: ThankYou
    let signOff: String
    /// 0 is the thank-you itself. The rest show the laws and each person's record.
    let page: Int

    static func set(_ thanks: ThankYou, signOff: String) -> [ThankYouCard] {
        (0...thanks.gifts.pages(ofAtMost: 3).count).map { ThankYouCard(thanks: thanks, signOff: signOff, page: $0) }
    }

    static let signOffs = [
        "Truly, you shouldn't have. No, really.",
        // Politicians in general say Colorado is unaffordable. These don't claim that the people named on the image said it.
        "Colorado is unaffordable, they say. I wonder why.", "Nothing says \"affordable Colorado\" like one more tax.",
        "Who knew an affordable Colorado would cost so much?", "Any more affordable and I'll have to move to Wyoming.",
        "Let me know when the affordable part starts.",
        "I was only going to waste it on groceries.", "What would I ever do with my own money?",
        "I'm sure you needed it more than I did.", "My wallet has never felt lighter.", "It's the thought that counts. And the cents.",
        "Keeping it myself would have been so awkward.", "And here I thought I had enough bills.", "Please, don't go to any more trouble.",
        "I'll treasure the receipt always.",
    ]
    private let gold = Color.thanksGold

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            let pages = thanks.gifts.pages(ofAtMost: 3), number = "\(page + 1) of \(pages.count + 1)"
            if page > 0 { GiftsPage(names: thanks.names, gifts: pages[page - 1], isOnly: thanks.gifts.count == 1, isGovernor: thanks.isGovernor, number: number) } else {
            ThanksHeader(names: thanks.names)
            Spacer(minLength: 8)
            Text("for so generously helping me part with").font(.system(size: 17))
            Text(thanks.cents.dollars).font(.system(size: 60, weight: .heavy)).foregroundStyle(gold).minimumScaleFactor(0.5).lineLimit(1)
            Text(thanks.when).font(.system(size: 17, weight: .semibold))
            Text(marking: thanks.what).font(.system(size: 17)).padding(.top, 4).lineLimit(3).minimumScaleFactor(0.7)
            Spacer(minLength: 8)
            Rectangle().fill(.white.opacity(0.35)).frame(height: 1).padding(.bottom, 12)
            ThanksSignature(line: signOff, page: number)
            }
        }
        .modifier(CardFrame())
    }
}

struct ThankYouView: View {
    let thanks: ThankYou
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                ShareableCards(note: thanks.isGovernor ? "The images don't show the store, the date or your items." : "The images name your legislators, which hints at where you live. They don't show the store, the date or your items.") { ThankYouCard.set(thanks, signOff: $0) }
                    .padding()
            }
            .navigationTitle("Thank-you images").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// One or more pictures with a choice of last lines and share buttons. Every picture is 4:5, so it fits a phone screen in a social feed.
struct ShareableCards<Card: View>: View {
    var title = "Thank-you image"
    /// Empty for pictures with no last line to choose.
    var lines = ThankYouCard.signOffs
    let note: String
    let cards: (_ signOff: String) -> [Card]
    @State private var line = 0

    var body: some View {
        let cards = cards(lines.isEmpty ? "" : lines[line])
        VStack(spacing: 18) {
            CardPages(title: title, cards: cards, images: cards.compactMap(render), line: line) {
                if !lines.isEmpty { Button("Try another line", systemImage: "arrow.triangle.2.circlepath") { line = (line + 1) % lines.count }.buttonStyle(.borderless) }
            }
            Text(note + (cards.count > 4 ? " X allows 4 images in one post." : "")).font(.footnote).foregroundStyle(.secondary)
        }
    }

    @MainActor private func render(_ card: Card) -> Image? {
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        renderer.isOpaque = true
        return renderer.uiImage.map(Image.init(uiImage:))
    }
}

/// Keeps the page being looked at apart from the pictures, so swiping doesn't draw them again.
private struct CardPages<Card: View, Extra: View>: View {
    let title: String
    let cards: [Card], images: [Image]
    let line: Int
    @ViewBuilder let extra: Extra
    @State private var page: Int? = 0

    private var current: Int { min(page ?? 0, images.count - 1) }

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                ForEach(images.indices, id: \.self) { i in
                    images[i].resizable().scaledToFit().clipShape(.rect(cornerRadius: 20)).frame(maxWidth: CardFrame.size.width)
                        .containerRelativeFrame(.horizontal)
                        .accessibilityRepresentation { cards[i].accessibilityElement(children: .combine) }
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned).scrollPosition(id: $page).scrollIndicators(.hidden)
        // The last line is on the first picture.
        .onChange(of: line) { withAnimation { page = 0 } }
        if images.count > 1 {
            HStack(spacing: 8) {
                ForEach(images.indices, id: \.self) { Circle().fill($0 == current ? Color.primary : Color.secondary.opacity(0.4)).frame(width: 7, height: 7) }
            }
            .accessibilityElement().accessibilityLabel("Image \(current + 1) of \(images.count)")
        }
        extra
        if images.count > 1 {
            ShareLink(items: images) { SharePreview(title, image: $0) } label: { shareLabel(images.count == 2 ? "Share both images" : "Share all \(images.count) images") }
                .buttonStyle(.borderedProminent).controlSize(.large)
            ShareLink("Share only this one", item: images[current], preview: SharePreview(title, image: images[current])).buttonStyle(.borderless)
        } else if let image = images.first {
            ShareLink(item: image, preview: SharePreview(title, image: image)) { shareLabel("Share image") }
                .buttonStyle(.borderedProminent).controlSize(.large)
        }
    }

    private func shareLabel(_ text: String) -> some View {
        Label { Text(text) } icon: { Image(systemName: "square.and.arrow.up").foregroundStyle(.white) }.frame(maxWidth: .infinity)
    }
}

/// The size and colors of every shared picture.
struct CardFrame: ViewModifier {
    static let size = CGSize(width: 360, height: 450)

    func body(content: Content) -> some View {
        content.foregroundStyle(.white).multilineTextAlignment(.leading)
            .padding(24).frame(width: Self.size.width, height: Self.size.height, alignment: .leading).background(Color.thanksNavy)
            .environment(\.colorScheme, .light).dynamicTypeSize(.large)
    }
}

extension Array {
    /// Splits into groups of nearly the same size, none longer than `most`.
    func pages(ofAtMost most: Int) -> [[Element]] {
        let pages = (count + most - 1) / most
        return (0..<pages).map { Array(self[$0 * count / pages..<($0 + 1) * count / pages]) }
    }
}
