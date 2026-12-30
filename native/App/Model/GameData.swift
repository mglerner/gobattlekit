import BattleCore
import Foundation

/// PvPoke's species in use, the targets that ship in the app, and how the two compare.
struct GameData: Sendable {
    /// The days the bundled files are from, ISO dates.
    struct Dates: Decodable, Sendable {
        let gamemaster: String
        let rankings: [String: String]
    }
    struct Unreadable: Error { let file: String }

    let species: SpeciesTable
    let dex: DexNumbers
    let bundled: BundledTargets
    let dates: Dates
    /// Species whose stats or types are not those of the gamemaster in the app.
    let changedSpecies: Set<SpeciesID>
    /// For which species the simulations in the app still hold.
    let simulated: SimulatedData

    /// The vintage of a league's simulated targets, if this is not the game data that they are from.
    func outdatedTargets(in league: League) -> BundledTargets.Vintage? {
        bundled.vintages[league].flatMap { $0.gamemasterHash == simulated.currentHash ? nil : $0 }
    }
}

/// "19 Dec 2026" from "2026-12-19", in the user's own order. The text itself if it is not a date.
func dateText(_ iso: String) -> String {
    let style = Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day()
    guard let date = try? Date(iso, strategy: style) else { return iso }
    var shown = Date.FormatStyle(date: .abbreviated, time: .omitted)
    shown.timeZone = .gmt
    return date.formatted(shown)
}
