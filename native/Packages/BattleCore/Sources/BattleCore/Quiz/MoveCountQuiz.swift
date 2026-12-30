public enum MoveCountAnswer: Hashable, Sendable {
    public static let largestCount = 20

    /// 1 to `largestCount`.
    case count(Int)
    /// Above `largestCount`.
    case more
    /// Fast moves before each of the first four uses.
    case sequence([Int])

    /// The answer to "how many fast moves until the first one".
    public static func first(_ count: Int) -> Self { count <= largestCount ? .count(count) : .more }
}

/// The energy up to one use of a charged move.
public struct EnergyCharge: Hashable, Sendable {
    /// Left over from the use before.
    public let start: Int
    public let gain: Int
    public let moves: Int
    public let cost: Int
    public var total: Int { start + moves * gain }
}

/// How many fast moves until the charged move is ready: the first time, or each of the first four times.
public struct MoveCountQuestion: QuizQuestion {
    public static let points = [3, 2, 1]

    public let species: RankedSpecies
    public let fast: FastMove
    public let charged: ChargedMove
    /// `.firstCharge` or `.chargeSequence`.
    public let kind: QuizKind
    public let options: [MoveCountAnswer]
    public let correctAnswer: MoveCountAnswer
    public var item: PracticeItem { PracticeItem(kind, [species.id.rawValue, fast.id, charged.id]) }

    /// The answer as energy: one use, or the first four.
    public var charges: [EnergyCharge] {
        var start = 0
        return (charged.fastMovesNeeded(with: fast, charges: kind == .firstCharge ? 1 : 4) ?? []).map { moves in
            defer { start += moves * fast.energyGain - charged.energy }
            return EnergyCharge(start: start, gain: fast.energyGain, moves: moves, cost: charged.energy)
        }
    }

    /// `sequence` is `charged.fastMovesNeeded(with: fast)`.
    fileprivate init(species: RankedSpecies, fast: FastMove, charged: ChargedMove, sequence: [Int], kind: QuizKind) {
        (self.species, self.fast, self.charged, self.kind) = (species, fast, charged, kind)
        let first = sequence[0]
        if kind == .firstCharge {
            correctAnswer = .first(first)
            options = (1...MoveCountAnswer.largestCount).map { .count($0) } + [.more]
        } else {
            correctAnswer = .sequence(sequence)
            // Leftover energy can save one fast move each time, never more.
            let later = [first, first - 1]
            options = later.flatMap { a in later.flatMap { b in later.map { c in .sequence([first, a, b, c]) } } }
        }
    }
}

public struct MoveCountQuiz: QuestionSource {
    static let firstChargeShare = 0.7
    /// The most questions of a kind in a row.
    static let longestRun: [QuizKind: Int] = [.firstCharge: 4, .chargeSequence: 2]

    private struct Entry {
        let species: RankedSpecies
        let fast: FastMove
        let charged: [(move: ChargedMove, sequence: [Int])]
    }

    private let entries: [Entry]
    private var previousTurns: Int?
    private var previousKind: QuizKind?
    private var run = 0

    /// Uses the ranked species that have a known fast move and two different known charged moves, all with
    /// energy. Nil if there are none.
    public init?(rankings: Rankings, moves: Moves) {
        entries = rankings.top.compactMap { species in
            guard let fast = species.moveset.first.flatMap({ moves.fast[$0] }) else { return nil }
            let ids = species.moveset.dropFirst()
            let charged = ids.compactMap { id in
                moves.charged[id].flatMap { move in move.fastMovesNeeded(with: fast).map { (move, $0) } }
            }
            guard Set(ids).count >= 2, charged.count == ids.count else { return nil }
            return Entry(species: species, fast: fast, charged: charged)
        }
        if entries.isEmpty { return nil }
    }

    public mutating func nextQuestion(using random: inout some QuizRandomness) -> MoveCountQuestion {
        // Three 1-turn moves in a row felt repetitive.
        let varied = entries.filter { $0.fast.turns != previousTurns }
        let entry = random.pick(varied.isEmpty ? entries : varied)
        previousTurns = entry.fast.turns
        let (charged, sequence) = random.pick(entry.charged)
        return MoveCountQuestion(species: entry.species, fast: entry.fast, charged: charged, sequence: sequence,
                                 kind: nextKind(using: &random))
    }

    public func question(for item: PracticeItem) -> MoveCountQuestion? {
        guard [.firstCharge, .chargeSequence].contains(item.kind) else { return nil }
        for entry in entries {
            for (charged, sequence) in entry.charged where [entry.species.id.rawValue, entry.fast.id, charged.id] == item.ids {
                return MoveCountQuestion(species: entry.species, fast: entry.fast, charged: charged, sequence: sequence, kind: item.kind)
            }
        }
        return nil
    }

    private mutating func nextKind(using random: inout some QuizRandomness) -> QuizKind {
        let kind: QuizKind
        if let previousKind, run >= Self.longestRun[previousKind]! {
            kind = previousKind == .firstCharge ? .chargeSequence : .firstCharge
        } else {
            kind = random.unit() < Self.firstChargeShare ? .firstCharge : .chargeSequence
        }
        run = kind == previousKind ? run + 1 : 1
        previousKind = kind
        return kind
    }
}
