/// "You: Dragon Tail, 3 turns. They: Thunder Fang, 2 turns. Throw after which of your moves?"
///
/// The energy is there already, and both fast moves start together and follow each other without a pause.
public struct TimingDrillQuestion: Hashable, Sendable {
    /// The numbers on offer, beside "No difference". The first good moment of every pair is among them.
    public static let counts = 1...4

    public let yours: FastMove
    public let theirs: FastMove

    public var timing: ChargeTiming { .best(yourTurns: yours.turns, theirTurns: theirs.turns) }
    var item: MasteryItem { .timing(yours: yours.turns, theirs: theirs.turns) }

    /// - Parameter count: Nil for "No difference".
    func isRight(after count: Int?) -> Bool { count.map(timing.isBest) ?? (timing == .doesNotMatter) }

    /// The right ones among the numbers on offer. None if it makes no difference.
    public var goodCounts: [Int] { Self.counts.filter(timing.isBest) }

    /// How many turns of the opponent's fast move are left once `count` of yours have finished. All of them if one of theirs ends at
    /// that moment, because the next one begins.
    public func turnsLeft(after count: Int) -> Int { theirs.turns - count * yours.turns % theirs.turns }
}

/// The fast moves that timing questions are about: those of the ranked Pokemon.
public struct TimingMoves: Sendable {
    private let byTurns: [Int: [FastMove]]

    /// A move longer than 5 turns is left out; PvPoke has none. Nil if there are too few for a drill.
    public init?(rankings: [Rankings], moves: Moves) {
        let ids = Set(rankings.flatMap(\.top).compactMap(\.moveset.first)).sorted()
        byTurns = Dictionary(grouping: ids.compactMap { moves.fast[$0] }.filter { ChargeTiming.turnCounts.contains($0.turns) }, by: \.turns)
        let pairs = pairs
        guard pairs.count(where: Self.makesNoDifference) >= Self.sameCount, pairs.count >= Round.drillLength + Self.sameCount else { return nil }
    }

    /// Questions of a drill whose answer is "No difference". By chance it would be nearly half.
    static let sameCount = 3

    private var pairs: [MasteryItem] {
        let turns = byTurns.keys.sorted()
        return turns.flatMap { yours in turns.map { .timing(yours: yours, theirs: $0) } }
    }

    private static func makesNoDifference(_ item: MasteryItem) -> Bool {
        guard case .timing(let yours, let theirs) = item else { return false }
        return ChargeTiming.best(yourTurns: yours, theirTurns: theirs) == .doesNotMatter
    }

    /// Different pairs of turns, the most due of each kind, in a random order.
    func questions(byDue: DueOrder, using random: inout some QuizRandomness) -> [TimingDrillQuestion] {
        let ordered = byDue(random.shuffled(pairs))
        let items = ordered.filter(Self.makesNoDifference).prefix(Self.sameCount)
            + ordered.filter { !Self.makesNoDifference($0) }.prefix(Round.drillLength - Self.sameCount)
        return random.shuffled(Array(items)).compactMap { item in
            guard case .timing(let yours, let theirs) = item else { return nil }
            let mine = random.pick(byTurns[yours]!), others = byTurns[theirs]!.filter { $0 != mine }
            return TimingDrillQuestion(yours: mine, theirs: others.isEmpty ? mine : random.pick(others))
        }
    }
}
