import Foundation

/// Base stats by display name, read from a PvPoke gamemaster. Nil if the data cannot be decoded.
///
/// Display names are not unique; the last entry wins. This is the Python app's index. Prefer `SpeciesTable`,
/// which also knows ids.
public func speciesIndex(gamemaster: Data) -> [String: BaseStats]? {
    struct Gamemaster: Decodable {
        struct Pokemon: Decodable {
            struct Stats: Decodable { let atk, def, hp: Int }
            let speciesName: String
            let baseStats: Stats
        }
        let pokemon: [Pokemon]
    }
    guard let decoded = try? JSONDecoder().decode(Gamemaster.self, from: gamemaster) else { return nil }
    var index: [String: BaseStats] = [:]
    for mon in decoded.pokemon {
        let stats = mon.baseStats
        guard let base = BaseStats(attack: stats.atk, defense: stats.def, stamina: stats.hp) else { return nil }
        index[mon.speciesName] = base
    }
    return index
}

/// The gamemaster display name for a PokeGenie name, form and shadow flag. Unknown forms pass through.
public func speciesName(name: String, form: String, isShadow: Bool) -> String {
    let displayForm = switch form {
    case "", "Normal": ""
    case "Alola": "Alolan"
    case "Galar": "Galarian"
    case "Hisui": "Hisuian"
    case "Paldea": "Paldean"
    default: form
    }
    return name + (displayForm.isEmpty ? "" : " (\(displayForm))") + (isShadow ? " (Shadow)" : "")
}
