import SwiftUI

/// Picks from a list too long for a menu. It opens a page that can be searched.
struct ChoiceButton<ID: Hashable>: View {
    struct Group { var title: String? = nil; let choices: [(id: ID, name: String)] }

    let title: String
    @Binding var selection: ID?
    let groups: [Group]
    @State private var isOpen = false
    @State private var search = ""

    private var chosen: String? { groups.lazy.flatMap(\.choices).first { $0.id == selection }?.name }

    var body: some View {
        Button { isOpen = true } label: {
            HStack(alignment: .firstTextBaseline) {
                Text(title).foregroundStyle(Color.primary)
                Spacer(minLength: 16)
                Text(marking: chosen ?? "Choose").multilineTextAlignment(.trailing)
                Image(systemName: "chevron.up.chevron.down").font(.caption).accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .sheet(isPresented: $isOpen, onDismiss: { search = "" }) { list }
    }

    private var list: some View {
        NavigationStack {
            ScrollViewReader { page in
                List {
                    ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                        let found = group.choices.filter { search.isEmpty || $0.name.localizedStandardContains(search.trimmingCharacters(in: .whitespaces)) }
                        if !found.isEmpty {
                            Section {
                                ForEach(found, id: \.id) { choice in
                                    Button { selection = choice.id; isOpen = false } label: {
                                        HStack {
                                            Text(marking: choice.name).foregroundStyle(Color.primary)
                                            Spacer()
                                            if choice.id == selection { Image(systemName: "checkmark").accessibilityHidden(true) }
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .accessibilityAddTraits(choice.id == selection ? .isSelected : [])
                                    .id(choice.id)
                                }
                            } header: { if let title = group.title { Text(title) } }
                        }
                    }
                }
                .onAppear { if let selection { page.scrollTo(selection, anchor: .center) } }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always))
            .autocorrectionDisabled()
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { isOpen = false } } }
        }
    }
}
