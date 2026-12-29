import Foundation

/// National dex numbers, read from the same PvPoke gamemaster as the `SpeciesTable`.
public struct DexNumbers: Sendable {
    private let numbers: [SpeciesID: Int]

    /// Nil if the data cannot be decoded. Entries without a number are left out.
    public init?(gamemaster: Data, species: SpeciesTable) {
        struct Gamemaster: Decodable {
            struct Entry: Decodable { let speciesName: String; let dex: Int? }
            let pokemon: [Entry]
        }
        guard let decoded = try? JSONDecoder().decode(Gamemaster.self, from: gamemaster) else { return nil }
        var numbers: [SpeciesID: Int] = [:]
        for entry in decoded.pokemon {
            if let id = species.id(named: entry.speciesName), let dex = entry.dex { numbers[id] = dex }
        }
        self.numbers = numbers
    }

    public subscript(id: SpeciesID) -> Int? { numbers[id] }
}
