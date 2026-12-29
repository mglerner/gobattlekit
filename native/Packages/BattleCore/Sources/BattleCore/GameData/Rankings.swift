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
}

/// The best species of a league, as the Python app picks them.
public struct Rankings: Sendable {
    public static let topCount = 100

    /// At most `topCount`, by falling `rating`; equals stay in file order.
    ///
    /// That is not PvPoke's own order: its site, and the file, go by another field, `score`.
    public let top: [RankedSpecies]
    /// Entries left out because a field was missing or of the wrong type.
    public let skipped: Int

    /// Nil if the data is not a JSON list.
    public init?(_ data: Data, species: SpeciesTable) {
        struct Entry: Decodable {
            let speciesId: String
            let speciesName: String?
            let rating: Double
            let moveset: [String]?
        }
        guard let list = try? JSONDecoder().decode(TolerantList<Entry>.self, from: data) else { return nil }
        let ranked = list.elements.enumerated().sorted {
            ($1.element.rating, $0.offset) < ($0.element.rating, $1.offset)
        }
        top = ranked.prefix(Self.topCount).map { _, entry in
            let id = SpeciesID(rawValue: entry.speciesId)
            return RankedSpecies(id: id, name: species[id]?.name ?? entry.speciesName ?? entry.speciesId,
                                 rating: entry.rating, moveset: entry.moveset ?? [])
        }
        skipped = list.skipped
    }
}
