import BattleCore
import BattleUI
import SwiftUI

/// The hub: which of the player's copies of one species to build and why, what there is to build, and how to
/// find a better one.
struct PokemonScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dives) private var dives
    let id: SpeciesID
    @State private var facts: PokemonFacts?
    /// How many copies there are of it and of all that is of the same line.
    @State private var lineCount = 0
    @State private var picked: [String]?
    @State private var scroll = ScrollPosition()

    var body: some View {
        ScrollView {
            if let facts { PokemonPage(facts: facts, lineCount: lineCount, choices: .shared, picked: $picked).padding(Spacing.l) }
        }
        .screenBackground(model.game?.species[id]?.types.first?.fill ?? .brand)
        .scrollPosition($scroll)
        .accessibilityIdentifier("pokemon")  // before the bar, whose identifiers it would replace
        .safeAreaInset(edge: .bottom, spacing: 0) { if let picked { PickBar(species: id, picked: picked) { self.picked = nil } } }
        .navigationTitle(model.game?.species[id]?.name ?? "")
        .navigationBarTitleDisplayMode(.large)
        .holdsReadiness(while: facts == nil || facts?.verdict.league != model.league)
        // Again after any change to the data, the league or the settings.
        .task(id: model.questionKey) { await load() }
    }

    private func load() async {
        guard let question = model.question(about: id), let results = model.results?.id else { return }
        #if DEBUG
        let start = ContinuousClock.now
        #endif
        let builds = await BuildDesk.shared.builds(for: id, in: question.league)
        lineCount = await BuildDesk.shared.lineCount(question)
        for await state in dives.dive(for: id, in: question.league, builds: builds) {
            let facts = await BuildDesk.shared.facts(question, state)
            guard !Task.isCancelled else { return }
            if facts?.verdict.league != self.facts?.verdict.league { picked = nil }
            self.facts = facts
            if let facts { BoxAnswers.shared.add(facts, of: results, model) }
        }
        #if DEBUG
        // The main actor is free again once the page is laid out.
        try? await Task.sleep(for: .milliseconds(1))
        Harness.time("page \(id.rawValue)", since: start)
        Harness.scroll($scroll)
        #endif
    }
}

private struct PokemonPage: View {
    let facts: PokemonFacts
    let lineCount: Int
    let choices: BuildChoices
    @Binding var picked: [String]?

    private var verdict: SpeciesVerdict { facts.verdict }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xl) {
            VStack(alignment: .leading, spacing: Spacing.m) {
                caveat
                if let recommendation = facts.recommendations[choices.preset], let words = facts.words[choices.preset] {
                    WhichToBuildSection(facts: facts, lineCount: lineCount, recommendation: recommendation, words: words, choices: choices, picked: $picked)
                        .accessibilitySortPriority(1)  // the answer is what the page is for
                }
            }
            .accessibilityElement(children: .contain)
            if picked == nil {
                if !verdict.copies.isEmpty { AskButton(request: AskRequest(species: verdict.id)) }
                if let builds = facts.builds, let vintage = facts.vintage {
                    BuildsSection(builds: builds, vintage: vintage, changedOpponents: facts.changedOpponents, preset: choices.preset, copies: ordered.filter { $0.place != nil })
                } else if facts.missing == .gameDataChanged {
                    PageSection("Builds") {
                        VStack(alignment: .leading, spacing: Spacing.s) {
                            HatchBand()
                            Text("Not shown, because PvPoke's data changed since they were simulated.").typeRole(.body).foregroundStyle(.ink)
                        }
                        .card()
                    }
                }
                if let noTargets = verdict.noTargets {
                    PageSection("Targets") {
                        Text(noTargets).typeRole(.body).foregroundStyle(.ink).card().accessibilityIdentifier("pokemon.notargets")
                    }
                } else {
                    StrictFloorsSection(verdict: verdict, copies: ordered.compactMap { facts.checks[$0.id] })
                    SearchSection(verdict: verdict)
                }
                if !facts.opponents.isEmpty {
                    SiteLink(league: verdict.league, species: verdict.species, builds: facts.builds, opponents: facts.opponents,
                             copies: ordered.filter { $0.place != nil }.map(\.copy.ivs), owned: verdict.copies.map(\.copy.pokemon))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var ordered: [BuildRecommendation.Verdict] { facts.recommendations[choices.preset]?.verdicts ?? [] }

    @ViewBuilder private var caveat: some View {
        if let caveat = verdict.caveat {
            Label { Text(caveat).typeRole(.detail).foregroundStyle(.ink) } icon: { Image(systemName: "info.circle.fill").foregroundStyle(.brand) }
                .card(padding: Spacing.m)
        }
    }
}

struct TypeChips: View {
    let types: [PokemonType]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Spacing.s) { chips }
            VStack(alignment: .leading, spacing: Spacing.xs) { chips }
        }
    }

    private var chips: some View { ForEach(types, id: \.self) { TypeChip($0, isOnHero: true) } }
}

/// While the player picks copies: go on, or stop.
private struct PickBar: View {
    let species: SpeciesID
    let picked: [String]
    let cancel: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Spacing.m) { buttons }
            VStack(spacing: Spacing.s) { buttons }
        }
        .padding(Spacing.m)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    @ViewBuilder private var buttons: some View {
        Button("Cancel", action: cancel).buttonStyle(.outlined).accessibilityIdentifier("pokemon.pick.cancel")
        if picked.count < 2 {
            Text(picked.isEmpty ? "Pick 2 to 6 copies" : "Pick another copy").typeRole(.body).foregroundStyle(.ink)
                .accessibilityIdentifier("pokemon.pick.hint")
        } else {
            RouteLink(route: .compare(CompareRequest(species: species, copies: picked)), section: "pick") {
                Text("Compare \(picked.count) copies")
            }
            .buttonStyle(.solid)
            .accessibilityIdentifier("pokemon.pick.compare")
        }
    }
}

/// To the site's Meta Explorer, on the player's own copies, and to the Pokemon's dive page with them in its list.
struct SiteLink: View {
    let league: League
    let species: Species
    let builds: SpeciesBuilds?
    let opponents: [MetaExplorerLink.Pokemon]
    let copies: [IVs]
    /// Every copy on this page, for the link to the dive page. Nil for no such link.
    var owned: [OwnedPokemon]?
    var play: DivePlay?
    @Environment(\.openURL) private var openURL
    @Environment(AppModel.self) private var model

    var body: some View {
        let link = MetaExplorerLink(
            league: league,
            pokemon: .init(species: builds?.diveSpecies ?? species.unshadowedName, isShadow: species.isShadow),
            opponents: opponents, copies: copies, play: play)
        VStack(alignment: .leading, spacing: Spacing.s) {
            Button { openURL(link.url) } label: {
                Label("Compare on pogodives.com", systemImage: "arrow.up.right")
            }
            .buttonStyle(.outlined)
            .accessibilityIdentifier("pokemon.site")
            Text("Opens with \(link.copyCount == 0 ? "" : link.copyCount == 1 ? "this copy and " : "\(link.copyCount) of your copies and ")\(link.opponentCount) opponents, which are sent to the site.")
                .typeRole(.note).foregroundStyle(.inkSoft)
            if let builds, let owned, let table = model.game?.species {
                let page = DivePageLink(page: builds.page, species: species.id, copies: owned, table: table)
                Button { openURL(page.url) } label: {
                    Label("\(species.name) on pogodives.com", systemImage: "arrow.up.right")
                }
                .buttonStyle(.outlined)
                .accessibilityIdentifier("pokemon.divepage")
                Text(page.note)
                    .typeRole(.note).foregroundStyle(.inkSoft)
            }
        }
    }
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
