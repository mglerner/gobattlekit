import BattleCore
import Foundation

/// What ships in the app: PvPoke's species and the targets. All of one date; see tools/golden.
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

    static func load() throws -> GameData {
        func data(_ name: String) throws -> Data {
            guard let url = Bundle.main.url(forResource: name, withExtension: "json") else { throw Unreadable(file: name) }
            return try Data(contentsOf: url)
        }
        let gamemaster = try data("gamemaster")
        guard let species = SpeciesTable(gamemaster: gamemaster),
              let dex = DexNumbers(gamemaster: gamemaster, species: species) else { throw Unreadable(file: "gamemaster") }
        guard let bundled = BundledTargets(species: species) else { throw Unreadable(file: "bundled targets") }
        return GameData(species: species, dex: dex, bundled: bundled,
                        dates: try JSONDecoder().decode(Dates.self, from: data("data_dates")))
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
