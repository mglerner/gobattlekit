import BattleCore
import BattleUI
import SwiftUI

/// The hub: the player's copies of one species, what each meets or misses, and how to find a better one.
struct PokemonScreen: View {
    @Environment(AppModel.self) private var model
    let id: SpeciesID
    @State private var verdict: SpeciesVerdict?
    @State private var scroll = ScrollPosition()

    var body: some View {
        ScrollView {
            if let verdict { PokemonPage(verdict: verdict).padding(Spacing.l) }
        }
        .scrollPosition($scroll)
        .navigationTitle(verdict?.species.name ?? "")
        .navigationBarTitleDisplayMode(.large)
        .holdsReadiness(while: verdict == nil || verdict?.league != model.league)
        // Again after any change to the data, the league or the settings.
        .task(id: model.results?.engine.league.rawValue.appending("\(model.data.preferences)")) {
            verdict = await model.verdict(for: id)
            #if DEBUG
            Harness.scroll($scroll)
            #endif
        }
        .accessibilityIdentifier("pokemon")
    }
}

private struct PokemonPage: View {
    let verdict: SpeciesVerdict

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xl) {
            VStack(alignment: .leading, spacing: Spacing.s) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Spacing.l) { types }
                    VStack(alignment: .leading, spacing: Spacing.xs) { types }
                }
                Text("\(verdict.league.label) League: \(verdict.league.capText(maxLevel: verdict.maxLevel))")
                    .typeRole(.detail).foregroundStyle(.inkSoft)
                if let caveat = verdict.caveat {
                    Text(caveat).typeRole(.detail).foregroundStyle(.ink)
                        .padding(.leading, Spacing.m)
                        .overlay(alignment: .leading) { Rectangle().fill(.quietMark).frame(width: 2) }
                        .padding(.top, Spacing.xs)
                }
            }
            CopiesSection(verdict: verdict)
            if verdict.targets.isEmpty {
                PageSection("Targets") {
                    Text("Nobody has written or simulated a target for \(verdict.species.name) in \(verdict.league.label) League.")
                        .typeRole(.body).foregroundStyle(.ink)
                }
            } else {
                SearchSection(verdict: verdict)
                TargetsSection(verdict: verdict)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var types: some View { ForEach(verdict.species.types, id: \.self) { TypeChip($0) } }
}

/// A part of a page under a heading.
struct PageSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text(title).typeRole(.section).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
