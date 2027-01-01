import BattleCore
import Foundation

/// Everything the page of one Pokemon shows in one league.
struct PokemonFacts: Sendable {
    let verdict: SpeciesVerdict
    /// Nil if none are published, or if they are withheld.
    let builds: SpeciesBuilds?
    let vintage: BuildVintage?
    /// The copies in order, for each preset, and the facts of every IV spread among them.
    let ranking: CopyRanking
    /// The page's answer. Empty without copies.
    let answers: [BuildPreset: BuildAnswer]
    let words: [BuildPreset: BuildWords]
    /// The copies by build. Empty without builds.
    let sections: [BuildPreset: [CopySection]]
    /// What `verdict` says of each copy, by id.
    let checks: [String: CopyVerdict]
    /// Why there are no wins. Nil if they are counted.
    let missing: MissingWins?
    /// Of the dive, for a link to the site. Empty without one.
    let opponents: [MetaExplorerLink.Pokemon]
    /// What powering up means for each copy, by id.
    let advice: [String: PowerUpAdvice]
    /// What it can still evolve into that has builds in this league.
    let evolvesInto: [Species]
    /// The Mega and Primal forms that it can take, now or once evolved, and that have builds in this league.
    let forms: [Species]
    /// The species whose game data changed since the simulations, if builds and wins are withheld for that.
    let changed: [String]
    /// The app works with newer game data than the simulations did, though nothing here changed as far as is known.
    let isOlder: Bool

    var recommendations: [BuildPreset: BuildRecommendation] { ranking.orders }
}

/// Where one copy stands on the page of a species it can be built as.
struct PagePlace: Sendable {
    let placement: BuildPlacement?
    /// "Would be #2 of your 13 Quagsire." Nil if matchups that are not on this phone could change it.
    let sentence: String?
    /// The same as a figure.
    let figure: BuildWords.PlaceFigure?
    /// The same once it is saved.
    let savedSentence: String?
}

/// Two to six copies side by side, or one against the rank 1 spread.
struct CompareFacts: Sendable {
    let species: Species
    let league: League
    let play: DivePlay
    let comparison: DiveComparison
    let copies: [CopyVerdict]
    let builds: SpeciesBuilds?
    let vintage: BuildVintage?
    let moveset: String
    let opponents: [DiveOpponent]
    /// As in `PokemonFacts`. Then nothing of the comparison may be shown.
    let changed: [String]
    let isOlder: Bool
}

extension BundledBuilds {
    /// Read once, by whoever needs it first.
    static let inApp = BundledBuilds()
}

/// Works out what the Pokemon and Compare screens show, off the main actor, and remembers recent answers.
///
/// A decoded dive takes some 5 MB, so it is dropped once the results of the player's copies are taken from it.
actor BuildDesk {
    static let shared = BuildDesk()

    struct Question: Sendable {
        let id: SpeciesID
        let league: League
        /// The whole box; the desk picks the copies that are or can become `id`.
        let box: [OwnedCopy]
        let engine: VerdictEngine
        let species: SpeciesTable
        let simulated: SimulatedData
    }

    private struct Key: Hashable {
        let id: SpeciesID
        let league: League
        let copies: [DiveCopy]
        let states: [String: CopyState]
        /// The dive's file, or nothing.
        let dive: String?
        let isWithheld: Bool
        let gameData: String
    }
    private struct Answer {
        let ranking: CopyRanking
        let opponents: [MetaExplorerLink.Pokemon]
        let missing: MissingWins?
        let changed: [String]
    }

    private struct Held: Hashable {
        let id: SpeciesID
        let league: League
        let gameData: String
    }

    private var heldForOpponents: [Held: Bool] = [:]
    private let bundled = BundledBuilds.inApp
    private var moves: Moves?
    /// The latest last.
    private var answers: [(key: Key, answer: Answer)] = []
    /// A box of 3000 Pokemon has some 300 species, and each answer takes a few kilobytes.
    private static let kept = 400

    func builds(for id: SpeciesID, in league: League) -> SpeciesBuilds? { bundled?.builds(for: id, in: league) }

    /// When the builds of a league, and the matchups that come with them, were simulated: "Simulated Dec 19, 2026, for level 50".
    func simulated(in league: League) -> String? {
        guard let bundled, let days = bundled.simulatedDates(in: league) else { return nil }
        return bundled.vintage.simulated(from: dateText(days.lowerBound), to: dateText(days.upperBound))
    }

    func facts(_ question: Question, _ state: DiveState) async -> PokemonFacts? {
        #if DEBUG
        let start = ContinuousClock.now
        defer { Harness.time("facts \(question.id.rawValue)", since: start) }
        #endif
        let id = question.id, league = question.league
        let owned = question.engine.copies(of: id, in: question.box)
        guard let verdict = question.engine.verdict(for: id, copies: owned) else { return nil }
        let known = bundled?.builds(for: id, in: league)
        let hash = bundled?.vintage.stamps.gamemasterHash ?? ""
        var changed = known.map { question.simulated.affects(id, $0.moveset, simulatedWith: hash) } == true ? [verdict.species.name] : []
        // In the order of `verdict`, which is by rank, so that ties are listed the same way every time.
        let copies = verdict.copies.map(\.diveCopy), checks = Dictionary(uniqueKeysWithValues: verdict.copies.map { ($0.id.uuidString, $0) })
        let advice = checks.mapValues { question.engine.powerUpAdvice(for: $0.copy.pokemon, as: id, hasBuilds: known != nil) }
        let states = Dictionary(uniqueKeysWithValues: checks.map { ($0, CopyState($1, advice[$0])) })

        var dive: ProvidedDive?
        var missing: MissingWins?
        switch state {
        case .ready(let provided): dive = provided
        case .missing(let reason): missing = reason
        }
        if !changed.isEmpty { (dive, missing) = (nil, .gameDataChanged) }

        let key = Key(id: id, league: league, copies: copies, states: states, dive: dive?.id, isWithheld: !changed.isEmpty,
                      gameData: question.simulated.currentHash)
        let answer: Answer
        if let known = answers.first(where: { $0.key == key })?.answer {
            answer = known
        } else {
            var core: DiveCore?, averages: DiveAverages?
            if let dive {
                do {
                    core = try await dive.load()
                    averages = dive.averages()
                } catch { missing = .unreadable }
            }
            // The builds rest on the battles against all of the opponents.
            if let core {
                changed = Self.changed(core.opponents, question.species, question.simulated, simulatedWith: core.stamps.gamemasterHash)
                if !changed.isEmpty { missing = .gameDataChanged }
            }
            if !changed.isEmpty { core = nil }
            let builds = changed.isEmpty ? known : nil
            guard let ranking = CopyRanking(copies, states, as: id, in: league, builds: builds, vintage: bundled?.vintage, dive: core, averages: averages,
                                            species: question.species) else { return nil }
            if case .refused = ranking.diveUse { missing = .notWithBuilds }
            answer = Answer(ranking: ranking,
                            opponents: core?.opponents.map { .init(species: $0.species, isShadow: $0.isShadow) } ?? [],
                            missing: missing, changed: changed)
            answers.append((key, answer))
            if answers.count > Self.kept { answers.removeFirst() }
        }
        let builds = answer.changed.isEmpty ? known : nil, name = verdict.species.name
        if dive != nil { missing = answer.missing }
        return PokemonFacts(
            verdict: verdict, builds: builds, vintage: bundled?.vintage, ranking: answer.ranking,
            answers: answer.ranking.orders.compactMapValues {
                BuildAnswer($0, species: name, league: league, checks: checks, advice: advice, isWithheld: missing == .gameDataChanged)
            },
            words: answer.ranking.orders.mapValues { BuildWords($0, species: name, league: league, checks: checks, advice: advice) },
            sections: builds.map { builds in answer.ranking.orders.mapValues { $0.sections(builds) } } ?? [:],
            checks: checks, missing: missing, opponents: answer.opponents, advice: advice,
            evolvesInto: bundled?.buildable(from: id, in: league, species: question.species)
                .filter { $0 != id }.compactMap { question.species[$0] } ?? [],
            forms: question.engine.temporaryForms(of: id).filter { bundled?.builds(for: $0.id, in: league) != nil },
            changed: answer.changed, isOlder: question.simulated.currentHash != hash)
    }

    /// The species of a box by what the builds say of them, as their pages do.
    func standings(_ box: BoxVerdict, _ preset: BuildPreset, _ species: SpeciesTable, _ simulated: SimulatedData) -> BoxStandings {
        #if DEBUG
        let start = ContinuousClock.now
        defer { Harness.time("standings", since: start) }
        #endif
        let league = box.league, hash = bundled?.vintage.stamps.gamemasterHash ?? ""
        var builds: [SpeciesID: SpeciesBuilds] = [:], held: Set<SpeciesID> = []
        for id in box.all.map(\.id) {
            guard let known = bundled?.builds(for: id, in: league) else { continue }
            builds[id] = known
            if simulated.affects(id, known.moveset, simulatedWith: hash) {
                held.insert(id)
            } else if simulated.currentHash != hash {
                // The page also holds them back for a changed opponent, and who those are is in the matchups.
                let key = Held(id: id, league: league, gameData: simulated.currentHash)
                if heldForOpponents[key] == nil, let opponents = BundledDives.opponents(in: league, known) {
                    heldForOpponents[key] = !Self.changed(opponents, species, simulated, simulatedWith: hash).isEmpty
                }
                if heldForOpponents[key] == true { held.insert(id) }
            }
        }
        return BoxStandings(box, preset: preset, builds: { builds[$0] }, isWithheld: held.contains)
    }

    /// How many copies the box has of the whole line of a species.
    func lineCount(_ question: Question) -> Int { SpeciesLine(of: question.id, in: question.species).copies(in: question.box, question.species).count }

    /// Which copies of a line to keep, from the same facts as the pages of its species. Like the Box it never downloads.
    /// - Parameter questions: About the same species, one for each league.
    func keep(_ questions: [Question]) async -> KeepFacts? {
        guard let question = questions.first, let species = question.species[question.id] else { return nil }
        #if DEBUG
        let start = ContinuousClock.now
        defer { Harness.time("keep \(question.id.rawValue)", since: start) }
        #endif
        let line = SpeciesLine(of: question.id, in: question.species), copies = line.copies(in: question.box, question.species)
        var pages: [KeepList.Page] = []
        for one in questions {
            for id in line.pages(in: one.engine, first: one.id, hasBuilds: { bundled?.builds(for: $0, in: one.league) != nil }) {
                let builds = bundled?.builds(for: id, in: one.league)
                let about = Question(id: id, league: one.league, box: copies, engine: one.engine, species: one.species, simulated: one.simulated)
                guard let facts = await facts(about, BundledDives.state(in: one.league, builds)) else { continue }
                pages.append(KeepList.Page(facts.verdict, facts.ranking, isJudged: line.finals.contains(id) || builds != nil, isWithheld: facts.missing == .gameDataChanged))
            }
        }
        return KeepFacts(species, copies, KeepList(copies, pages: pages, in: question.species))
    }

    /// For Check, with the copy already in the question's box. Nil where the page would give it no place.
    func place(of copy: OwnedCopy.ID, _ question: Question, _ state: DiveState, preset: BuildPreset) async -> PagePlace? {
        guard let facts = await facts(question, state), let recommendation = facts.recommendations[preset], let words = facts.words[preset],
              let verdict = recommendation.verdicts.first(where: { $0.id == copy.uuidString }) else { return nil }
        guard verdict.place != nil else { return nil }
        let isSure = recommendation.isFirstSure(facts.missing)
        return PagePlace(placement: verdict.placement, sentence: isSure ? words.placeOnPage(verdict) : nil, figure: isSure ? words.placeFigure(verdict) : nil,
                         savedSentence: isSure ? words.placeOnPage(verdict, isSaved: true) : nil)
    }

    /// Nil if a copy is gone or the dive cannot be used.
    func compare(_ request: CompareRequest, _ question: Question, _ dive: ProvidedDive, play: DivePlay) async -> CompareFacts? {
        #if DEBUG
        let start = ContinuousClock.now
        defer { Harness.time("compare \(question.id.rawValue)", since: start) }
        #endif
        guard let species = question.species[question.id],
              let verdict = question.engine.verdict(for: question.id, copies: question.engine.copies(of: question.id, in: question.box))
        else { return nil }
        var chosen: [CopyVerdict] = []
        for name in request.copies {
            guard let copy = verdict.copies.first(where: { copy in
                (copy.id.uuidString == name || copy.ivText == name) && !chosen.contains { $0.id == copy.id }
            }) else { return nil }
            chosen.append(copy)
        }
        guard let core = try? await dive.load() else { return nil }
        let hash = core.stamps.gamemasterHash, simulated = question.simulated
        // The species is often one of its own opponents.
        let changed = (simulated.affects(question.id, core.moveset, simulatedWith: hash) ? [species.name] : [])
            + Self.changed(core.opponents, question.species, question.simulated, simulatedWith: hash).filter { $0 != species.name }
        guard let comparison = DiveComparison(chosen.map(\.diveCopy), in: core, play: play) else { return nil }
        return CompareFacts(species: species, league: question.league, play: play, comparison: comparison, copies: chosen,
                            builds: bundled?.builds(for: question.id, in: question.league),
                            vintage: core.stamps == bundled?.vintage.stamps ? bundled?.vintage : nil,
                            moveset: names(core.moveset), opponents: core.opponents, changed: changed,
                            isOlder: simulated.currentHash != hash)
    }

    private static func changed(_ opponents: [DiveOpponent], _ species: SpeciesTable, _ simulated: SimulatedData, simulatedWith hash: String) -> [String] {
        opponents.filter { opponent in
            simulated.affects(species.id(species: opponent.species, shadow: opponent.isShadow), opponent.moveset,
                                       simulatedWith: hash)
        }.map(\.name)
    }

    /// "Psycho Cut, Dynamic Punch and Ice Punch"
    private func names(_ moveset: DiveMoveset) -> String {
        if moves == nil {
            moves = Bundle.main.url(forResource: "gamemaster", withExtension: "json").flatMap { try? Data(contentsOf: $0) }.flatMap(Moves.init)
        }
        let names = [moves?.fast[moveset.fast]?.name ?? moveset.fast] + moveset.charged.map { moves?.charged[$0]?.name ?? $0 }
        return names.formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
    }
}

extension AppModel {
    /// Nil until the data is open and the verdicts are up to date.
    func question(about id: SpeciesID) -> BuildDesk.Question? {
        guard isSettled, let results else { return nil }
        return .init(id: id, league: results.engine.league, box: data.imported + data.manual, engine: results.engine,
                     species: results.game.species, simulated: results.game.simulatedNow)
    }

    /// The same for every league.
    func questions(about id: SpeciesID) -> [BuildDesk.Question]? {
        guard isSettled, let results else { return nil }
        return League.allCases.compactMap { league in
            results.engines[league].map { .init(id: id, league: league, box: data.imported + data.manual, engine: $0, species: results.game.species, simulated: results.game.simulatedNow) }
        }
    }

    /// Changes whenever the answer to a question could: every change of the data, the settings or the game data makes new
    /// results.
    var questionKey: some Hashable {
        struct Key: Hashable {
            let results: UUID?
            let isSettled: Bool
        }
        return Key(results: results?.id, isSettled: isSettled)
    }
}

extension GameData {
    /// With what the harness says of it.
    @MainActor var simulatedNow: SimulatedData {
        var simulated = simulated
        #if DEBUG
        simulated.isAllChanged = Harness.isSet("-gameDataChanged")
        #endif
        return simulated
    }
}

/// What the Box says of builds: the groups, and the first line of a row, which is the headline of the species' page.
///
/// Lines are worked out for the rows on screen only, by the same `BuildDesk` as the page. It never downloads: without matchups on
/// the phone the row says less, until the page has been open.
@MainActor @Observable
final class BoxAnswers {
    static let shared = BoxAnswers()
    private struct Key: Hashable {
        let id: SpeciesID
        let preset: BuildPreset
    }
    private var rows: [Key: String] = [:]
    private var groups: [BuildPreset: BoxStandings] = [:]
    /// The verdicts that `rows` go with.
    private var results: UUID?

    func text(for id: SpeciesID, _ preset: BuildPreset, _ model: AppModel) -> String? {
        results == model.results?.id ? rows[Key(id: id, preset: preset)] : nil
    }

    func standings(_ preset: BuildPreset, _ model: AppModel) -> BoxStandings? { results == model.results?.id ? groups[preset] : nil }

    func loadStandings(_ preset: BuildPreset, _ model: AppModel) async {
        guard standings(preset, model) == nil, model.isSettled, let now = model.results else { return }
        let found = await BuildDesk.shared.standings(now.box, preset, now.game.species, now.game.simulatedNow)
        guard now.id == model.results?.id else { return }
        if results != now.id { (rows, groups, results) = ([:], [:], now.id) }
        groups[preset] = found
    }

    func load(_ id: SpeciesID, _ preset: BuildPreset, _ model: AppModel) async {
        guard text(for: id, preset, model) == nil, let question = model.question(about: id), let results = model.results?.id else { return }
        let builds = await BuildDesk.shared.builds(for: id, in: question.league)
        guard let facts = await BuildDesk.shared.facts(question, BundledDives.state(in: question.league, builds)), !Task.isCancelled else { return }
        add(facts, of: results, model)
    }

    /// Also from the page, which may know more by now.
    /// - Parameter asked: The results that the question was from. An answer that comes after them is not kept: it may name a build
    ///   that newer game data hides.
    func add(_ facts: PokemonFacts, of asked: UUID, _ model: AppModel) {
        guard model.isSettled, asked == model.results?.id else { return }
        if results != asked { (rows, groups, results) = ([:], [:], asked) }
        for (preset, recommendation) in facts.recommendations {
            rows[Key(id: facts.verdict.id, preset: preset)] = facts.answers[preset]?.row(recommendation, missing: facts.missing)
        }
    }
}

/// "Medicham, Azumarill and 3 more"
func namesText(_ names: [String]) -> String {
    let shown = names.count > 4 ? Array(names.prefix(3)) + ["\(names.count - 3) more"] : names
    return shown.formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
}
