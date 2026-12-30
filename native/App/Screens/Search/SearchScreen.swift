import BattleCore
import BattleUI
import SwiftUI

/// One field over every species in the game data, the player's copies, and the targets of the league.
struct SearchScreen: View {
    @Environment(AppModel.self) private var model
    /// With the hash of the gamemaster it was made from.
    @State private var index: (hash: String, names: SearchIndex)?
    @State private var found: (query: SearchQuery, results: SearchResults)?
    @State private var recent: [String] = []

    private var query: SearchQuery { SearchQuery(model.router.searchText) }

    /// Everything that the results depend on.
    private struct Request: Hashable {
        let query: SearchQuery
        let league: League
        /// `AppModel.questionKey`
        let question: AnyHashable
    }

    var body: some View {
        @Bindable var router = model.router
        Group {
            if query.isEmpty {
                RecentList(recent: recent, league: model.league, search: { router.searchText = $0 }, clear: { keep([]) })
            } else if let found {
                if found.results.isEmpty {
                    Message(title: "Nothing found", id: "search.none", symbol: "questionmark", league: model.league,
                            text: "No Pokemon, no copy of yours and no target in \(model.league.label) League matches \"\(router.searchText)\". Try part of a name, or IVs such as 7/15.") { router.searchText = "" }
                } else {
                    ResultList(results: found.results, league: model.league, library: model.targetLibrary).id(found.query)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .screenBackground(model.league.accent)
        .navigationTitle("Search")
        // A large title would come and go while the user types, and move the field.
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $router.searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Pokemon, copies, targets")
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .accessibilityIdentifier("search")
        .holdsReadiness(while: !query.isEmpty && found?.query != query)
        .task { recent = RecentSearches(folder: model.updates.folder).load() }
        .task(id: Request(query: query, league: model.league, question: AnyHashable(model.questionKey))) { await search() }
        // A search that led somewhere is worth keeping.
        .onChange(of: router.path(.search).wrappedValue.count) { old, new in
            if new > old, !query.isEmpty { keep(RecentSearches.adding(router.searchText, to: recent)) }
        }
    }

    private func search() async {
        let query = query
        guard !query.isEmpty, model.isSettled, let results = model.results else { return }
        let copies = model.data.imported + model.data.manual
        let species = results.game.species, hash = results.game.simulated.currentHash
        let known = index.flatMap { $0.hash == hash ? $0.names : nil }
        let answer = await Task.detached(priority: .userInitiated) {
            let index = known ?? SearchIndex(species)
            return (index, SearchResults(query, index: index, results: results, copies: copies))
        }.value
        guard !Task.isCancelled else { return }
        index = (hash, answer.0)
        found = (query, answer.1)
    }

    private func keep(_ searches: [String]) {
        recent = searches
        RecentSearches(folder: model.updates.folder).save(searches)
    }
}

private struct ResultList: View {
    let results: SearchResults
    let league: League
    let library: TargetLibrary?

    var body: some View {
        List { Rows {
            group("Pokemon", "species", results.species, first: 6) { hit in
                RouteLink(route: .pokemon(hit.id), section: "species") { ResultRow(title: hit.species.name, detail: hit.detail, types: hit.species.types) }
                    .accessibilityIdentifier("search.species.\(hit.id.rawValue)")
            }
            group("Your copies", "copies", results.copies, first: 5) { hit in
                let row = ResultRow(title: "\(hit.copy.pokemon.species) \(hit.ivText)", detail: hit.detail, types: hit.types ?? [.normal], mark: hit.verdict.map(VerdictMark.Kind.init))
                if let page = hit.page {
                    RouteLink(route: .pokemon(page), section: hit.id) { row }
                        .accessibilityIdentifier("search.copy.\(page.rawValue).\(hit.ivText)")
                } else {
                    row
                }
            }
            group("Targets in \(league.label) League", "targets", results.targets, first: 5) { hit in
                RouteLink(route: library?.ref(of: hit.target, for: hit.species.id, in: league).map(Route.target) ?? .pokemon(hit.species.id), section: hit.id) {
                    ResultRow(title: "\(hit.species.name): \(hit.target.name)", detail: hit.target.asks, note: hit.target.origin)
                }
                .accessibilityIdentifier("search.target.\(hit.id)")
            }
        } }
        .groupedLook(league.accent)
        .scrollDismissesKeyboard(.immediately)
        .accessibilityIdentifier("search.results")
    }

    @ViewBuilder
    private func group<Hit: Identifiable>(_ title: String, _ id: String, _ hits: [Hit], first: Int,
                                          @ViewBuilder row: @escaping (Hit) -> some View) -> some View {
        if !hits.isEmpty { ResultGroup(title: title, id: id, hits: hits, first: first, row: row) }
    }
}

private struct ResultGroup<Hit: Identifiable, Row: View>: View {
    let title: String
    let id: String
    let hits: [Hit]
    let first: Int
    @ViewBuilder let row: (Hit) -> Row
    @State private var showsAll = false

    var body: some View {
        // One more row is no longer than the button that would hide it.
        let isCut = !showsAll && hits.count > first + 1
        Section {
            ForEach(isCut ? Array(hits.prefix(first)) : hits) { row($0) }
            if isCut {
                Button("Show all \(hits.count)") { showsAll = true }
                    .buttonStyle(.inline)
                    .accessibilityIdentifier("search.\(id).all")
            }
        } header: {
            FormHeader("\(title) (\(hits.count))")
        }
    }
}

private struct ResultRow: View {
    let title: String
    let detail: String
    var note: String?
    var types: [PokemonType]?
    var mark: VerdictMark.Kind?
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        HStack(spacing: Spacing.m) {
            if let types, !type.isAccessibilitySize { TypeTile(types, size: 38) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).typeRole(.rowName).foregroundStyle(.ink)
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    if let mark { VerdictMark(mark, size: 14).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 } }
                    Text(detail).typeRole(.detail).foregroundStyle(.inkSoft)
                }
                if let note { Text(note).typeRole(.note).foregroundStyle(.inkSoft) }
            }
        }
        .padding(.vertical, Spacing.xs)
        .frame(minHeight: minimumTouchSize, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Before anything is typed.
private struct RecentList: View {
    let recent: [String]
    let league: League
    @Environment(\.dynamicTypeSize) private var type
    let search: (String) -> Void
    let clear: () -> Void

    var body: some View {
        if recent.isEmpty {
            Message(title: "What you can find", id: "search.empty", symbol: "magnifyingglass", league: league,
                    text: "Any Pokemon by name, with or without copies of your own. Your copies, also by IVs such as 7/15/13. Targets by name.")
        } else {
            List { Rows {
                Section {
                    ForEach(recent, id: \.self) { text in
                        Button { search(text) } label: {
                            HStack(spacing: Spacing.m) {
                                if !type.isAccessibilitySize { Image(systemName: "clock.arrow.circlepath").foregroundStyle(.brand).accessibilityHidden(true) }
                                Text(text).foregroundStyle(.ink)
                            }
                                .typeRole(.body)
                                .frame(maxWidth: .infinity, minHeight: minimumTouchSize, alignment: .leading)
                                .contentShape(.rect)
                        }
                        .accessibilityIdentifier("search.recent.\(text)")
                    }
                    Button("Clear recent searches", action: clear)
                        .buttonStyle(.inline)
                        .accessibilityIdentifier("search.recent.clear")
                } header: {
                    FormHeader("Recent")
                }
            } }
            .groupedLook(league.accent)
            .accessibilityIdentifier("search.recent")
        }
    }
}

private struct Message: View {
    let title: String
    let id: String
    let symbol: String
    let league: League
    let text: String
    /// Nil if there is nothing to clear.
    var clear: (() -> Void)?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.m) {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text(title).typeRole(.hero).accessibilityAddTraits(.isHeader)
                    Text(text).typeRole(.body)
                }
                .heroCard(.hero(league), symbol: symbol)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(id)
                if let clear { Button("Clear the search", action: clear).buttonStyle(.outlined).accessibilityIdentifier("search.none.clear") }
            }
            .padding(Spacing.l)
        }
    }
}
