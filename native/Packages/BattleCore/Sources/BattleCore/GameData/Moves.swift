import Foundation

public struct FastMove: Hashable, Sendable {
    /// PvPoke's moveId, such as "MUD_SHOT".
    public let id: String
    public let name: String
    /// Not zero, but PvPoke's data could make it negative.
    public let energyGain: Int
    /// Half-second turns, 1 or more.
    public let turns: Int
    /// Nil if the data had none, or one that this app does not know.
    public let type: PokemonType?

    public init(id: String, name: String, energyGain: Int, turns: Int, type: PokemonType? = nil) {
        (self.id, self.name, self.energyGain, self.turns, self.type) = (id, name, energyGain, turns, type)
    }
}

public struct ChargedMove: Hashable, Sendable {
    public let id: String
    public let name: String
    /// Zero for Transform and the two Gulp Missile moves, which no fast move can charge.
    public let energy: Int
    /// Nil if the data had none, or one that this app does not know.
    public let type: PokemonType?

    public init(id: String, name: String, energy: Int, type: PokemonType? = nil) {
        (self.id, self.name, self.energy, self.type) = (id, name, energy, type)
    }

    /// How many fast moves reach each of the first `charges` uses of this move, carrying leftover energy
    /// over. Nil unless the fast move gains energy and this move costs some.
    public func fastMovesNeeded(with fast: FastMove, charges: Int = 4) -> [Int]? {
        let gain = fast.energyGain
        guard gain > 0, energy > 0 else { return nil }
        var stored = 0
        return (0..<charges).map { _ in
            let count = (energy - stored + gain - 1) / gain
            stored += count * gain - energy
            return count
        }
    }
}

/// The moves of a PvPoke gamemaster, by moveId. A move that gives energy is fast, any other is charged.
public struct Moves: Sendable {
    public let fast: [String: FastMove]
    public let charged: [String: ChargedMove]
    /// Entries left out because a field was missing or of the wrong type. Unlike the Python app, that
    /// includes a missing name, or turn count of a fast move: guessing either would teach something false.
    public let skipped: Int

    /// Nil if the data is not JSON with a list of moves.
    public init?(gamemaster: Data) {
        struct Gamemaster: Decodable {
            struct Move: Decodable {
                let moveId, name: String
                let energyGain: Int
                let energy, turns: Int?
                let type: String?
            }
            let moves: TolerantList<Move>
        }
        guard let moves = try? JSONDecoder().decode(Gamemaster.self, from: gamemaster).moves else { return nil }
        var fast: [String: FastMove] = [:]
        var charged: [String: ChargedMove] = [:]
        var skipped = moves.skipped
        for move in moves.elements {
            if move.energyGain != 0, let turns = move.turns, turns > 0 {
                fast[move.moveId] = FastMove(id: move.moveId, name: move.name, energyGain: move.energyGain,
                                             turns: turns, type: move.type.flatMap(PokemonType.init))
            } else if move.energyGain == 0, let energy = move.energy {
                charged[move.moveId] = ChargedMove(id: move.moveId, name: move.name, energy: energy, type: move.type.flatMap(PokemonType.init))
            } else {
                skipped += 1
            }
        }
        (self.fast, self.charged, self.skipped) = (fast, charged, skipped)
    }
}

/// A JSON list without the elements that do not decode, so that one odd entry does not lose the rest.
struct TolerantList<Element: Decodable>: Decodable {
    private struct Attempt: Decodable {
        let element: Element?
        init(from decoder: any Decoder) { element = try? Element(from: decoder) }
    }

    let elements: [Element]
    let skipped: Int

    init(from decoder: any Decoder) throws {
        let attempts = try [Attempt](from: decoder)
        elements = attempts.compactMap(\.element)
        skipped = attempts.count - elements.count
    }
}
