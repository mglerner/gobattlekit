import Foundation

/// The gamemaster's speciesId, such as `weezing_galarian_shadow`. What code should store and compare;
/// display names are only for the screen and for reading other apps' files.
public struct SpeciesID: RawRepresentable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }

    static let aegislashBlade = SpeciesID(rawValue: "aegislash_blade")
}

/// One gamemaster entry. A shadow is an entry of its own.
public struct Species: Hashable, Sendable {
    private static let shadowSuffix = " (Shadow)"

    public let id: SpeciesID
    /// Display name, such as "Weezing (Galarian) (Shadow)".
    public let name: String
    public let base: BaseStats
    /// One or two. Empty if the gamemaster was trimmed without them.
    public var types: [PokemonType] = []
    /// Turns into another form in battle, which may have other moves: Aegislash, say.
    public var changesForm = false
    /// If this is a Mega or Primal form.
    public var temporary: TemporaryForm?

    public var isShadow: Bool { name.hasSuffix(Self.shadowSuffix) }
    /// The name without " (Shadow)". With `isShadow`, how gopvpsim's .pgdx files name a species.
    public var unshadowedName: String { isShadow ? String(name.dropLast(Self.shadowSuffix.count)) : name }

    static func shadowName(_ name: String) -> String {
        name.hasSuffix(shadowSuffix) ? name : name + shadowSuffix
    }
}

/// The species of a PvPoke gamemaster, one per display name.
///
/// PvPoke repeats an entry under a second id, tagged `duplicate`, when a cup ranks two of its movesets.
/// Such an id is not in the table; its name belongs to the untagged entry. If several untagged entries
/// share a name, the last one wins, as it does in the Python app.
public struct SpeciesTable: Sendable {
    /// Species that exist only inside gopvpsim (its `SPECIES_VARIANTS`), and the real one each stands for.
    private static let gopvpsimVariants = ["Minior (Core only)": "Minior (Core)"]

    public let evolution: EvolutionLines
    private let byID: [SpeciesID: Species]
    private let idByName: [String: SpeciesID]

    /// Nil if the data cannot be decoded.
    public init?(gamemaster: Data) {
        guard let entries = try? JSONDecoder().decode(Gamemaster.self, from: gamemaster).pokemon else { return nil }
        var byName: [String: Species] = [:]
        for entry in entries where !(entry.isDuplicate && byName[entry.speciesName] != nil) {
            let stats = entry.baseStats
            guard let base = BaseStats(attack: stats.atk, defense: stats.def, stamina: stats.hp) else { return nil }
            byName[entry.speciesName] = Species(id: SpeciesID(rawValue: entry.speciesId), name: entry.speciesName,
                                                base: base,
                                                types: (entry.types ?? []).compactMap(PokemonType.init),
                                                changesForm: entry.formChange != nil)
        }
        var byID = Dictionary(byName.values.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        idByName = byName.mapValues(\.id)
        evolution = EvolutionLines(entries, idByName: idByName)
        for id in byID.keys {
            guard let base = id.baseOfTemporaryForm.flatMap({ byID[$0] }) else { continue }
            byID[id]!.temporary = TemporaryForm(base: base.id, baseName: base.name, isPrimal: id.rawValue.hasSuffix("_primal"),
                                                baseHasEarlier: evolution.lines.values.contains { $0.firstIndex(of: base.id) ?? 0 > 0 })
        }
        self.byID = byID
    }

    public subscript(id: SpeciesID) -> Species? { byID[id] }

    /// Every species, by display name.
    public var all: [Species] { byID.values.sorted { ($0.name, $0.id.rawValue) < ($1.name, $1.id.rawValue) } }

    /// The species with exactly this display name, such as `OwnedPokemon.species`.
    public func id(named name: String) -> SpeciesID? { idByName[name] }

    /// The species a .pgdx file means by a name and a shadow flag. The way back is
    /// `Species.unshadowedName` and `Species.isShadow`.
    ///
    /// Agrees with gopvpsim's `species_id`, except that a species with no gamemaster entry gives nil
    /// where gopvpsim makes up an id. "Minior (Core only)" gives the id of "Minior (Core)", so for that
    /// one the way back loses the variant.
    public func id(species: String, shadow: Bool) -> SpeciesID? {
        let name = Self.gopvpsimVariants[species] ?? species
        return idByName[shadow ? Species.shadowName(name) : name]
    }
}

/// The parts of a PvPoke gamemaster that `SpeciesTable` reads.
struct Gamemaster: Decodable {
    struct Entry: Decodable {
        struct Stats: Decodable { let atk, def, hp: Int }
        struct Family: Decodable {
            let id, parent: String?
            let evolutions: [String]?
        }
        let speciesId, speciesName: String
        let baseStats: Stats
        let types: [String]?  // "none" for a missing second one
        let tags: [String]?
        let family: Family?
        let formChange: Present?

        /// Something is there, whatever it is.
        struct Present: Decodable { init(from decoder: any Decoder) {} }

        var isDuplicate: Bool { tags?.contains("duplicate") ?? false }
    }
    let pokemon: [Entry]
}
