/// Chooses whom the next round is against, among the ranked Pokemon of a league.
///
/// The three are asked different things (the places below), so not every three will do.
public struct TeamPicker: Sendable {
    private struct Candidate {
        let species: RankedSpecies
        let moves: CountableMoves
        let changesForm: Bool

        func uses(_ move: ChargedMove) -> Int { move.fastMovesNeeded(with: moves.fast, charges: 1)![0] }

        /// Something is left over after a throw. Aegislash is out: its throw changes the energy of its fast move.
        var canBeAskedNextThrow: Bool {
            !species.id.rawValue.hasPrefix("aegislash") && moves.charged.contains { uses($0) * moves.fast.energyGain > $0.energy }
        }

        /// Two moves of different cost that become ready one after the other.
        var canBeAskedWhatItCanThrow: Bool {
            guard moves.isComplete, moves.charged.count == 2 else { return false }
            return moves.charged[0].energy != moves.charged[1].energy && uses(moves.charged[0]) != uses(moves.charged[1])
        }

        /// Both times. A 1-turn move leaves no time to count, and another form may charge another way.
        var canBeCalled: Bool { moves.fast.turns >= 2 && !changesForm }

        func fits(_ place: Int) -> Bool {
            switch place {
            case 0: true
            case 1: canBeAskedNextThrow
            default: canBeAskedWhatItCanThrow && canBeCalled
            }
        }
    }

    private let moves: Moves
    /// Best first.
    private let candidates: [Candidate]

    /// Nil if there is no team among them.
    /// - Parameter changesForm: Whether a Pokemon can change its form in battle.
    public init?(rankings: Rankings, moves: Moves, changesForm: (SpeciesID) -> Bool) {
        self.moves = moves
        struct Key: Hashable { let id: String, fast: String, charged: Set<String> }
        var used: Set<Key> = []
        candidates = rankings.top.compactMap { species in
            guard SortedTyping(species.types) != nil, let countable = CountableMoves(species, moves) else { return nil }
            // A shadow with the same moves asks the same, so only the higher ranked of the two is here.
            let shadow = "_shadow", id = species.id.rawValue
            let key = Key(id: id.hasSuffix(shadow) ? String(id.dropLast(shadow.count)) : id, fast: countable.fast.id,
                          charged: Set(species.moveset.dropFirst()))
            guard used.insert(key).inserted else { return nil }
            return Candidate(species: species, moves: countable, changesForm: changesForm(species.id))
        }
        if Self.team(candidates) == nil { return nil }
    }

    /// The three that are due the most, in the order of their questions, and among equals the highest ranked.
    ///
    /// First come those of which a count is due, the longest overdue first, then those never met, then the rest.
    public func nextTeam(_ mastery: Mastery, on today: PracticeDay) -> [RankedSpecies] {
        let urgent = candidates.enumerated().map { (mastery.urgency($1.moves.items, moves, today), $0, $1) }
            .sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2)
        return Self.team(urgent)!.map(\.species)
    }

    private static let orders = [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]]

    /// The first three that can fill the places together. An earlier one is never given up for two later ones.
    private static func team(_ candidates: [Candidate]) -> [Candidate]? {
        for a in candidates.indices {
            for b in candidates.indices[(a + 1)...] {
                for c in candidates.indices[(b + 1)...] {
                    let three = [candidates[a], candidates[b], candidates[c]]
                    let order = orders.first { order in order.indices.allSatisfy { three[order[$0]].fits($0) } }
                    if let order, haveDifferentCounts(three) { return order.map { three[$0] } }
                }
            }
        }
        return nil
    }

    /// There is a count to ask of each, no two the same, and at most one with the answer 5, which is the most common.
    private static func haveDifferentCounts(_ team: [Candidate]) -> Bool {
        let choices = team.reduce([[]]) { (choices: [[(MasteryItem, Int)]], one) in
            choices.flatMap { chosen in zip(one.moves.items, one.moves.charged).map { chosen + [($0, one.uses($1))] } }
        }
        return choices.contains { choice in Set(choice.map(\.0)).count == team.count && choice.count { $0.1 == 5 } <= 1 }
    }
}

/// The wall of a league: how far the user is with each of its ranked Pokemon.
public struct WallState: Equatable, Sendable {
    public enum Standing: Hashable, CaseIterable, Sendable {
        case notMet
        /// Something was asked about it, or one of its counts was, of another Pokemon with the same moves.
        case met
        /// The counts of all its charged moves are known.
        case known
    }

    public struct Tile: Equatable, Sendable, Identifiable {
        public let species: RankedSpecies
        public let standing: Standing
        /// One of its counts was asked before and comes up again today.
        public let isDue: Bool
        public var id: SpeciesID { species.id }
    }

    /// Best first, a tile for every entry: a shadow has its own.
    public let tiles: [Tile]
    public var knownCount: Int { tiles.count { $0.standing == .known } }

    /// - Parameters:
    ///   - metSpecies: That any question was about.
    ///   - today: Nil leaves out what is due.
    public init(rankings: Rankings, mastery: Mastery, met metSpecies: Set<SpeciesID> = [], moves: Moves, on today: PracticeDay? = nil) {
        // A round asks about a shadow and its twin with the same moves as one.
        struct Key: Hashable { let id: Substring, moveset: Set<String> }
        func key(_ species: RankedSpecies) -> Key { Key(id: species.id.rawValue.hasSuffix("_shadow") ? species.id.rawValue.dropLast(7) : species.id.rawValue[...], moveset: Set(species.moveset)) }
        let asked = Set(rankings.top.filter { metSpecies.contains($0.id) }.map(key))
        tiles = rankings.top.map { species in
            guard let countable = CountableMoves(species, moves) else { return Tile(species: species, standing: asked.contains(key(species)) ? .met : .notMet, isDue: false) }
            let isKnown = countable.isComplete && countable.items.allSatisfy { mastery.isKnown($0, moves: moves) }
            let met = countable.items.filter { mastery[$0] != nil }
            return Tile(species: species, standing: isKnown ? .known : met.isEmpty && !asked.contains(key(species)) ? .notMet : .met,
                        isDue: today.map { today in met.contains { mastery.isDue($0, moves: moves, on: today) } } ?? false)
        }
    }

    /// Tiles that were not met before and are now. Pokemon with the same moves light up together.
    public func newCount(since before: WallState) -> Int { zip(tiles, before.tiles).count { $0.standing != .notMet && $1.standing == .notMet } }
    /// Tiles that are known now and were not.
    public func filledCount(since before: WallState) -> Int { zip(tiles, before.tiles).count { $0.standing == .known && $1.standing != .known } }

    /// A part of the wall, as a goal that is near.
    public struct Section: Hashable, Sendable {
        /// From 0.
        public let places: Range<Int>
    }

    /// The top 10, up to 25, 50 and 100.
    public var sections: [Section] {
        let ends = [0, 10, 25, 50, 100].filter { $0 < tiles.count } + [tiles.count]
        return zip(ends, ends.dropFirst()).map { Section(places: $0..<$1) }
    }

    public func knownCount(in section: Section) -> Int { tiles[section.places].count { $0.standing == .known } }
}
