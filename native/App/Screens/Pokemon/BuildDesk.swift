import BattleCore
import Foundation

/// Everything the page of one Pokemon shows in one league.
struct PokemonFacts: Sendable {
    let verdict: SpeciesVerdict
    /// Nil if none are published, or if they are withheld.
    let builds: SpeciesBuilds?
    let vintage: BuildVintage?
    /// The copies in the order worth building, for each preset.
    let recommendations: [BuildPreset: BuildRecommendation]
    /// Why there are no wins. Nil if they are counted.
    let missing: MissingWins?
    /// Of the dive, for a link to the site. Empty without one.
    let opponents: [MetaExplorerLink.Pokemon]
    /// What it can still evolve into that has builds in this league.
    let evolvesInto: [Species]

    var checks: [String: CopyVerdict] { Dictionary(uniqueKeysWithValues: verdict.copies.map { ($0.id.uuidString, $0) }) }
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
        let isWithheld: Bool
    }

    private struct Key: Hashable {
        let id: SpeciesID
        let league: League
        let copies: [DiveCopy]
        /// The dive's file, or nothing.
        let dive: String?
        let isWithheld: Bool
    }
    private struct Answer {
        let recommendations: [BuildPreset: BuildRecommendation]
        let opponents: [MetaExplorerLink.Pokemon]
        let missing: MissingWins?
    }

    private lazy var bundled = BundledBuilds()
    private var moves: Moves?
    /// The latest last.
    private var answers: [(key: Key, answer: Answer)] = []
    private static let kept = 16

    func builds(for id: SpeciesID, in league: League) -> SpeciesBuilds? { bundled?.builds(for: id, in: league) }

    func facts(_ question: Question, _ state: DiveState) async -> PokemonFacts? {
        #if DEBUG
        let start = ContinuousClock.now
        defer { Harness.time("facts \(question.id.rawValue)", since: start) }
        #endif
        let id = question.id, league = question.league
        let owned = question.engine.copies(of: id, in: question.box)
        guard let verdict = question.engine.verdict(for: id, copies: owned) else { return nil }
        let builds = question.isWithheld ? nil : bundled?.builds(for: id, in: league)
        // In the order of `verdict`, which is by rank, so that ties are listed the same way every time.
        let copies = verdict.copies.map(Self.diveCopy)

        var dive: ProvidedDive?
        var missing: MissingWins?
        switch state {
        case .ready(let provided): dive = provided
        case .missing(let reason): missing = reason
        }
        if question.isWithheld { (dive, missing) = (nil, .gameDataChanged) }

        let key = Key(id: id, league: league, copies: copies, dive: dive?.id, isWithheld: question.isWithheld)
        let answer: Answer
        if let known = answers.first(where: { $0.key == key })?.answer {
            answer = known
        } else {
            var core: DiveCore?
            if let dive {
                do { core = try await dive.load() } catch { missing = .unreadable }
            }
            var recommendations: [BuildPreset: BuildRecommendation] = [:]
            for preset in BuildPreset.allCases {
                recommendations[preset] = BuildRecommendation(copies, as: id, in: league, preset: preset, builds: builds,
                                                              vintage: bundled?.vintage, dive: core, species: question.species)
            }
            if case .refused = recommendations[.allShields]?.diveUse { missing = .notWithBuilds }
            answer = Answer(recommendations: recommendations,
                            opponents: core?.opponents.map { .init(species: $0.species, isShadow: $0.isShadow) } ?? [],
                            missing: missing)
            answers.append((key, answer))
            if answers.count > Self.kept { answers.removeFirst() }
        }
        return PokemonFacts(
            verdict: verdict, builds: builds, vintage: bundled?.vintage, recommendations: answer.recommendations,
            missing: dive == nil ? missing : answer.missing, opponents: answer.opponents,
            evolvesInto: question.isWithheld ? [] : bundled?.buildable(from: id, in: league, species: question.species)
                .filter { $0 != id }.compactMap { question.species[$0] } ?? [])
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
        guard let core = try? await dive.load(), let comparison = DiveComparison(chosen.map(Self.diveCopy), in: core, play: play) else { return nil }
        return CompareFacts(species: species, league: question.league, play: play, comparison: comparison, copies: chosen,
                            builds: bundled?.builds(for: question.id, in: question.league), vintage: bundled?.vintage,
                            moveset: names(core.moveset), opponents: core.opponents)
    }

    private static func diveCopy(_ copy: CopyVerdict) -> DiveCopy {
        let isKnown = copy.build != .unknownLevel
        return DiveCopy(id: copy.id.uuidString, ivs: copy.ivs, level: isKnown ? copy.copy.pokemon.level : nil)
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
        guard isSettled, let results, let game else { return nil }
        return .init(id: id, league: results.engine.league, box: data.imported + data.manual, engine: results.engine,
                     species: game.species, isWithheld: gameDataChangedSinceBuilds)
    }

    /// Changes whenever the answer to a question could.
    var questionKey: some Hashable {
        struct Key: Hashable {
            let isSettled: Bool, isWithheld: Bool
            let preferences: String
            let imported: Date?
            let count: Int
            let edits: [Date]
            let play: String
        }
        return Key(isSettled: isSettled, isWithheld: gameDataChangedSinceBuilds, preferences: "\(data.preferences)",
                   imported: data.importedAt, count: data.imported.count + data.manual.count,
                   edits: data.manual.map(\.updatedAt) + data.targets.map(\.updatedAt), play: matchupPlay.rawValue)
    }
}
