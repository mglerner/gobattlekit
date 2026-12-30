import Foundation

/// The kinds of question in a round against a team.
public enum DrillFormat: Hashable, CaseIterable, Sendable {
    /// How hard an attack hits, by type.
    case read
    /// How many fast moves to charge a move.
    case count
    /// Live: tap when the move is ready.
    case call
    /// The same move once more, from the energy that the first throw left over.
    case callAgain
}

/// The fact that a question is about. The same fact may be asked about several Pokemon.
public enum DrillItem: Hashable, Sendable {
    /// An attack into a Pokemon's types, in the order of `PokemonType.allCases`.
    case read(PokemonType, [PokemonType])
    /// Move ids. The league does not matter.
    case count(fast: String, charged: String)
    case timing(yourTurns: Int, theirTurns: Int)

    public static func read(_ attack: PokemonType, into types: [PokemonType]) -> Self {
        .read(attack, PokemonType.allCases.filter(types.contains))
    }
}

public enum ReadAnswer: Int, Hashable, CaseIterable, Sendable {
    /// Always offered in this order.
    case resisted, neutral, superEffective

    public init(steps: Int) { self = steps < 0 ? .resisted : steps > 0 ? .superEffective : .neutral }
}

public enum DrillAnswer: Hashable, Sendable {
    case read(ReadAnswer)
    case count(Int)
    /// The tap came when so many fast moves had finished.
    case call(after: Int)
}

public enum DrillQuestion: Hashable, Sendable {
    case read(ReadQuestion)
    case count(CountQuestion)
    case call(CallQuestion)

    /// A question can have several right answers. An answer to another kind of question is wrong.
    public func isRight(_ answer: DrillAnswer) -> Bool {
        switch (self, answer) {
        case (.read(let question), .read(let answer)): answer == question.answer
        case (.count(let question), .count(let count)): count == question.charge.moves
        case (.call(let question), .call(let count)): count == question.charge.moves
        default: false
        }
    }

    public var item: DrillItem {
        switch self {
        case .read(let question): .read(question.attack, into: question.opponent.types)
        case .count(let question): .count(fast: question.opponent.fast.id, charged: question.charged.id)
        case .call(let question): .count(fast: question.opponent.fast.id, charged: question.charged.id)
        }
    }

    public var opponent: Opponent {
        switch self {
        case .read(let question): question.opponent
        case .count(let question): question.opponent
        case .call(let question): question.opponent
        }
    }

    /// What can be tapped, in the order on screen. None for a live question.
    public var options: [DrillAnswer] {
        switch self {
        case .read: ReadAnswer.allCases.map(DrillAnswer.read)
        case .count(let question): question.options.map(DrillAnswer.count)
        case .call: []
        }
    }
}

/// "Dragon attack into Clefable: how hard does it hit?"
public struct ReadQuestion: Hashable, Sendable {
    public let opponent: Opponent
    public let attack: PokemonType

    public var steps: Int { attack.steps(against: opponent.types) }
    public var answer: ReadAnswer { ReadAnswer(steps: steps) }

    /// Draws the answer first and then a type that has it, or neutral attacks would be more than half.
    static func draw(_ opponent: Opponent, except avoided: Set<DrillItem>, using random: inout some QuizRandomness) -> ReadQuestion {
        let new = PokemonType.allCases.filter { !avoided.contains(.read($0, into: opponent.types)) }
        let attacks = new.isEmpty ? PokemonType.allCases : new
        let groups = ReadAnswer.allCases.map { answer in attacks.filter { ReadAnswer(steps: $0.steps(against: opponent.types)) == answer } }
        return ReadQuestion(opponent: opponent, attack: random.pick(random.pick(groups.filter { !$0.isEmpty })))
    }
}

/// "How many Bubble to charge Play Rough, from 0 energy?"
public struct CountQuestion: Hashable, Sendable {
    /// Six numbers in a row.
    static let optionCount = 6

    public let opponent: Opponent
    public let charged: ChargedMove
    public let charge: EnergyCharge
    /// The first of the numbers on offer.
    let first: Int

    public var options: [Int] { Array(first..<first + Self.optionCount) }

    /// The place of the answer among the six is drawn evenly from those that need no number below 1.
    static func draw(_ opponent: Opponent, _ charged: ChargedMove, using random: inout some QuizRandomness) -> CountQuestion {
        let charge = opponent.charge(charged), place = random.index(below: min(charge.moves, optionCount))
        return CountQuestion(opponent: opponent, charged: charged, charge: charge, first: charge.moves - place)
    }
}

/// "Jellicent is attacking. Tap when Surf is ready."
///
/// A tap is judged by the fast moves that had finished, never by milliseconds: right after the one that makes the move ready
/// until the next one finishes.
public struct CallQuestion: Hashable, Sendable {
    public let opponent: Opponent
    public let charged: ChargedMove
    /// `start` is not 0 for the second call.
    public let charge: EnergyCharge
    /// The second call of the two.
    public let isAgain: Bool
    /// The call before was missed, so this one goes on as if that move had been thrown on time.
    public internal(set) var isAfterMiss = false

    /// Half-second turns.
    static let secondsPerTurn = 0.5
    private var secondsPerMove: Double { Double(opponent.fast.turns) * Self.secondsPerTurn }

    /// How many fast moves have finished so long after the first one began, with the part of the next one.
    public func moves(at seconds: Double) -> Double { max(seconds, 0) / secondsPerMove }

    /// What a tap at that moment means.
    public func answer(at seconds: Double) -> DrillAnswer { .call(after: min(Int(moves(at: seconds)), charge.moves + 1)) }

    /// When the move after the one that makes it ready finishes. Without a tap by then it is one late.
    public var secondsUntilLate: Double { Double(charge.moves + 1) * secondsPerMove }

    /// The seconds that so many turns take.
    public static func seconds(turns: Double) -> Double { turns * secondsPerTurn }
}

extension EnergyCharge {
    /// Energy stops here.
    public static let cap = 100

    /// From `start` energy until `cost` is reached.
    init(start: Int = 0, gain: Int, cost: Int) {
        self.init(start: start, gain: gain, moves: max(cost - start + gain - 1, 0) / gain, cost: cost)
    }

    public func energy(after count: Int) -> Int { min(start + count * gain, Self.cap) }

    /// After a throw as soon as it is ready.
    public var leftOver: Int { energy(after: moves) - cost }
}
