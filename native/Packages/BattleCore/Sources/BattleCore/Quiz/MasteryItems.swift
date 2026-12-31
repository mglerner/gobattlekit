/// The one or two types of a Pokemon, in alphabetical order, so that Water and Ground is Ground and Water.
public struct SortedTyping: Hashable, Sendable {
    public let types: [PokemonType]

    /// Nil unless there are one or two different types.
    public init?(_ types: [PokemonType]) {
        let sorted = Set(types).sorted { $0.rawValue < $1.rawValue }
        guard 1...2 ~= sorted.count else { return nil }
        self.types = sorted
    }
}

/// A fact that the user can know. The league and the Pokemon are no part of it: Bubble charges Play Rough after as many
/// uses for each that has both.
public enum MasteryItem: Hashable, Sendable {
    /// How many fast moves charge a charged move, by PvPoke's move ids.
    case count(fast: String, charged: String)
    /// When to throw, by the turns of the two fast moves. 3 against 2 is another item than 2 against 3.
    case timing(yours: Int, theirs: Int)
    /// How hard an attack hits.
    case read(PokemonType, SortedTyping)

    /// Nil unless there are one or two types. Their order does not matter.
    public static func read(_ attack: PokemonType, into types: [PokemonType]) -> MasteryItem? {
        SortedTyping(types).map { .read(attack, $0) }
    }
}

extension MasteryItem {
    /// How the item is saved: "count/BUBBLE/PLAY_ROUGH", "timing/3/2", "read/dragon/fairy" or "read/water/fire+ground".
    public var key: String {
        switch self {
        case .count(let fast, let charged): "count/\(fast)/\(charged)"
        case .timing(let yours, let theirs): "timing/\(yours)/\(theirs)"
        case .read(let attack, let typing): "read/\(attack.rawValue)/" + typing.types.map(\.rawValue).joined(separator: "+")
        }
    }

    /// Nil for anything that `key` does not write.
    public init?(key: String) {
        let parts = key.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, !parts[1].isEmpty, !parts[2].isEmpty else { return nil }
        switch parts[0] {
        case "count":
            self = .count(fast: parts[1], charged: parts[2])
        case "timing":
            guard let yours = Int(parts[1]), let theirs = Int(parts[2]), yours > 0, theirs > 0 else { return nil }
            self = .timing(yours: yours, theirs: theirs)
        case "read":
            let types = parts[2].split(separator: "+", omittingEmptySubsequences: false).map { PokemonType(rawValue: String($0)) }
            guard let attack = PokemonType(rawValue: parts[1]), !types.contains(nil),
                  let item = MasteryItem.read(attack, into: types.compactMap(\.self)) else { return nil }
            self = item
        default: return nil
        }
        guard self.key == key else { return nil }
    }
}

extension MasteryItem: Comparable {
    public static func < (a: MasteryItem, b: MasteryItem) -> Bool { a.key < b.key }
}

extension MasteryItem: Codable {
    public init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer(), key = try value.decode(String.self)
        guard let item = MasteryItem(key: key) else { throw DecodingError.dataCorruptedError(in: value, debugDescription: "Not an item: \(key)") }
        self = item
    }

    public func encode(to encoder: any Encoder) throws {
        var value = encoder.singleValueContainer()
        try value.encode(key)
    }
}

/// The numbers behind a count. When new game data changes one, what was learned is no longer true.
public struct CountNumbers: Hashable, Sendable {
    public let gain, cost, turns: Int

    /// Nil if the fast move can never charge the other: energy stops at 100.
    init?(_ fast: FastMove, _ charged: ChargedMove) {
        guard fast.energyGain > 0, 1...100 ~= charged.energy else { return nil }
        self.init(gain: fast.energyGain, cost: charged.energy, turns: fast.turns)
    }

    init(gain: Int, cost: Int, turns: Int) { (self.gain, self.cost, self.turns) = (gain, cost, turns) }
}

/// The moves of a ranked Pokemon, as far as they can be counted.
struct CountableMoves {
    let fast: FastMove
    /// In PvPoke's order.
    let charged: [ChargedMove]
    /// Every charged move of the moveset is in `charged`.
    let isComplete: Bool

    var items: [MasteryItem] { charged.map { .count(fast: fast.id, charged: $0.id) } }

    /// Nil if there is nothing to count.
    init?(_ species: RankedSpecies, _ moves: Moves) {
        guard let fast = species.moveset.first.flatMap({ moves.fast[$0] }) else { return nil }
        // PvPoke writes "none" for a Pokemon that has only one charged move.
        let ids = species.moveset.dropFirst().filter { $0 != "none" }
        var charged: [ChargedMove] = []
        for move in ids.compactMap({ moves.charged[$0] }) where CountNumbers(fast, move) != nil && !charged.contains(move) {
            charged.append(move)
        }
        guard !charged.isEmpty else { return nil }
        (self.fast, self.charged, self.isComplete) = (fast, charged, Set(ids).count == charged.count)
    }
}
