import BattleCore
import BattleUI
import SwiftUI

/// Every species of the game data without its shadow, first those the user has.
struct SpeciesPicker: View {
    @Environment(AppModel.self) private var model
    let choose: (SpeciesID) -> Void
    @State private var search = ""
    @State private var all: [Species] = []
    @State private var owned: [Species] = []

    var body: some View {
        let found = search.isEmpty ? all : all.filter { $0.name.localizedStandardContains(search) }
        List { Rows {
            if search.isEmpty && !owned.isEmpty {
                Section { ForEach(owned, id: \.id) { row($0) } } header: { header("In your Box") }
                Section { ForEach(found, id: \.id) { row($0) } } header: { header("All") }
            } else {
                ForEach(found, id: \.id) { row($0) }
            }
        } }
        .groupedLook(model.league.accent)
        .overlay { if found.isEmpty && !search.isEmpty { ContentUnavailableView.search(text: search) } }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Species")
        .autocorrectionDisabled()
        .navigationTitle("Choose a Pokemon")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard let game = model.game else { return }
            all = game.species.all.filter { !$0.isShadow }
            let ids = Set((model.data.manual + model.data.imported).map(\.pokemon.species)).compactMap { name in
                game.species.id(named: name).flatMap { game.species[$0] }.flatMap { game.species.id(species: $0.unshadowedName, shadow: false) }
            }
            let own = Set(ids)
            owned = all.filter { own.contains($0.id) }
        }
        .holdsReadiness(while: all.isEmpty)
        .accessibilityIdentifier("species")
    }

    private func header(_ title: String) -> some View {
        FormHeader(title)
    }

    private func row(_ species: Species) -> some View {
        Button { choose(species.id) } label: {
            HStack(spacing: Spacing.m) {
                TypeTile(species.types, size: 32)
                Text(species.name).typeRole(.body).foregroundStyle(.ink)
            }
                .frame(maxWidth: .infinity, minHeight: minimumTouchSize, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("species.row.\(species.id.rawValue)")
    }
}
