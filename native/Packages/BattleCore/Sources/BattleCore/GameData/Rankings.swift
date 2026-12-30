import Foundation

/// One entry of a PvPoke rankings file.
public struct RankedSpecies: Hashable, Sendable {
    public let id: SpeciesID
    /// The gamemaster's name. The rankings files call `mimikyu` "Mimikyu (Busted)" and `aegislash_shield`
    /// "Aegislash (Blade)"; their own name is used only for an id that the gamemaster lacks.
    public let name: String
    public let rating: Double
    /// moveIds, the fast move first. Empty if the file had none.
    public let moveset: [String]
    /// Empty for an id that the gamemaster lacks.
    public let types: [PokemonType]
}

/// The best species of a league. The quizzes ask about these.
public struct Rankings: Sendable {
    public enum Order: Sendable {
        /// PvPoke's own, as on its site: by its `score`, which is the order of the file.
        case pvpoke
        /// By falling `rating`, equals in file order, as the Python app does. Only for comparing with it.
        case legacyRating
    }

    public static let topCount = 100

    /// At most `topCount`, best first.
    public let top: [RankedSpecies]
    /// Entries left out because a field was missing or of the wrong type.
    public let skipped: Int

    /// Nil if the data is not a JSON list.
    public init?(_ data: Data, species: SpeciesTable, order: Order = .pvpoke) {
        struct Entry: Decodable {
            let speciesId: String
            let speciesName: String?
            let rating: Double
            let moveset: [String]?
        }
        guard let list = try? JSONDecoder().decode(TolerantList<Entry>.self, from: data) else { return nil }
        let ranked = switch order {
        case .pvpoke: list.elements
        case .legacyRating: list.elements.enumerated().sorted {
            ($1.element.rating, $0.offset) < ($0.element.rating, $1.offset)
        }.map(\.element)
        }
        top = ranked.prefix(Self.topCount).map { entry in
            let id = SpeciesID(rawValue: entry.speciesId)
            return RankedSpecies(id: id, name: species[id]?.name ?? entry.speciesName ?? entry.speciesId,
                                 rating: entry.rating, moveset: entry.moveset ?? [], types: species[id]?.types ?? [])
        }
        skipped = list.skipped
    }
}
