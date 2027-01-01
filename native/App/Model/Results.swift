import BattleCore
import Foundation

extension BundledBuilds {
    /// Read once, by whoever needs it first.
    static let inApp = BundledBuilds()
}

/// Verdicts for one state of the data and the settings, with the game data that they are from.
///
/// What a screen says about the age of the game data, and what it hides because of it, comes from here too. So the screens go
/// from one state to the next in one step, and never set the verdicts of one gamemaster beside a note about another.
struct Results: Sendable {
    /// New each time, for views that load something of their own.
    let id = UUID()
    let game: GameData
    /// Of the chosen league.
    let engine: VerdictEngine
    /// Of every league, for what is about all three.
    let engines: [League: VerdictEngine]
    let box: BoxVerdict
    /// How many species have targets, for the league picker.
    let coverage: [League: Int]

    init(_ game: GameData, _ data: UserData) {
        var sources = [TargetSource(user: data.targets, species: game.species), TargetSource(game.bundled, changed: game.changedSpecies)]
        if !data.preferences.showGeneratedTargets { sources = sources.map { $0.droppingGenerated() } }
        let engines = Dictionary(uniqueKeysWithValues: League.allCases.map {
            ($0, VerdictEngine(species: game.species, dex: game.dex, league: $0, bestBuddy: data.preferences.bestBuddy, sources: sources,
                               speciesWithBuilds: Set(BundledBuilds.inApp?.species(in: $0) ?? [])))
        })
        self.game = game
        self.engines = engines
        engine = engines[data.preferences.selectedLeague]!
        box = engine.box(data.imported + data.manual)
        coverage = engines.mapValues(\.speciesWithTargets.count)
    }
}
