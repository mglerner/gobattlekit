import Foundation

/// The kinds of question in a round.
public enum DrillFormat: Hashable, CaseIterable, Sendable {
    /// How hard an attack hits, by type.
    case read
    /// How many fast moves to charge a move.
    case count
    /// How many more, from what a throw left over.
    case nextThrow
    /// Which of its charged moves a Pokemon has the energy for.
    case canThrow
    /// Live: tap when the move is ready.
    case call
    /// The same move once more, from the energy that the first throw left over.
    case callAgain
    /// After which fast move to throw. Never in a round against a team.
    case timing
}

public enum ReadAnswer: Int, Hashable, CaseIterable, Sendable {
    /// Always offered in this order.
    case resisted, neutral, superEffective

    public init(steps: Int) { self = steps < 0 ? .resisted : steps > 0 ? .superEffective : .neutral }
}

public enum DrillAnswer: Hashable, Sendable {
    case read(ReadAnswer)
    /// So many fast moves.
    case count(Int)
    case canThrow(ThrowChoice)
    /// The tap came when so many fast moves had finished. One more than it takes: there was no tap in time.
    case call(after: Int)
    /// Throw after so many of your fast moves. Nil: it makes no difference.
    case timing(after: Int?)
}

public enum DrillQuestion: Hashable, Sendable {
    case read(ReadQuestion)
    case count(CountQuestion)
    case nextThrow(NextThrowQuestion)
    case canThrow(CanThrowQuestion)
    case call(CallQuestion)
    case timing(TimingDrillQuestion)

    /// A question can have several right answers. An answer to another kind of question is wrong.
    public func isRight(_ answer: DrillAnswer) -> Bool {
        switch (self, answer) {
        case (.read(let question), .read(let answer)): answer == question.answer
        case (.count(let question), .count(let count)): count == question.charge.moves
        case (.nextThrow(let question), .count(let count)): count == question.charge.moves
        case (.canThrow(let question), .canThrow(let choice)): choice == question.answer
        case (.call(let question), .call(let count)): count == question.charge.moves
        case (.timing(let question), .timing(let count)): question.isRight(after: count)
        default: false
        }
    }

    /// The charged moves that the question is about, in the order of `items`.
    public var charged: [ChargedMove] {
        switch self {
        case .read, .timing: []
        case .count(let question): [question.charged]
        case .nextThrow(let question): [question.charged]
        case .canThrow(let question): [question.cheaper, question.dearer]
        case .call(let question): [question.charged]
        }
    }

    /// The facts that the question is about.
    public var items: [MasteryItem] {
        switch self {
        case .read(let question): [question.opponent.item(question.attack)]
        case .count(let question): [question.opponent.item(question.charged)]
        case .nextThrow(let question): [question.opponent.item(question.charged)]
        case .canThrow(let question): [question.cheaper, question.dearer].map(question.opponent.item)
        case .call(let question): [question.opponent.item(question.charged)]
        case .timing(let question): [question.item]
        }
    }

    /// The facts that a wrong answer shows not to be known. All of them after "Show me" (nil).
    public func misjudged(by answer: DrillAnswer?) -> [MasteryItem] {
        guard case .canThrow(let question) = self, case .canThrow(let choice) = answer else { return items }
        return question.misjudged(by: choice).map(question.opponent.item)
    }

    /// Whom it is about. Nil for timing, which is about two moves.
    public var opponent: Opponent? {
        switch self {
        case .read(let question): question.opponent
        case .count(let question): question.opponent
        case .nextThrow(let question): question.opponent
        case .canThrow(let question): question.opponent
        case .call(let question): question.opponent
        case .timing: nil
        }
    }

    /// What can be tapped, in the order on screen. None for a live question.
    public var options: [DrillAnswer] {
        switch self {
        case .read: ReadAnswer.allCases.map(DrillAnswer.read)
        case .count(let question): question.options.map(DrillAnswer.count)
        case .nextThrow(let question): question.options.map(DrillAnswer.count)
        case .canThrow: ThrowChoice.allCases.map(DrillAnswer.canThrow)
        case .call: []
        case .timing: TimingDrillQuestion.counts.map { DrillAnswer.timing(after: $0) } + [.timing(after: nil)]
        }
    }
}

/// "Dragon into Clefable. How well does it hit?"
public struct ReadQuestion: Hashable, Sendable {
    public let opponent: Opponent
    public let attack: PokemonType

    public var steps: Int { attack.steps(against: opponent.types) }
    public var answer: ReadAnswer { ReadAnswer(steps: steps) }

    /// Draws the answer first and then the type that has it and is the most due, or neutral attacks would be more than half.
    static func draw(_ opponent: Opponent, except avoided: Set<MasteryItem>, byDue: DueOrder, using random: inout some QuizRandomness) -> ReadQuestion {
        let new = PokemonType.allCases.filter { !avoided.contains(opponent.item($0)) }
        let attacks = new.isEmpty ? PokemonType.allCases : new
        let groups = ReadAnswer.allCases.map { answer in attacks.filter { ReadAnswer(steps: $0.steps(against: opponent.types)) == answer } }
        let group = random.shuffled(random.pick(groups.filter { !$0.isEmpty })), first = byDue(group.map(opponent.item))[0]
        return ReadQuestion(opponent: opponent, attack: group.first { opponent.item($0) == first }!)
    }
}

/// "How many Bubbles to Play Rough?" From 0 energy.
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

/// "Tap when it can throw Surf."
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
    /// The call before was missed, or not asked just now, so this one goes on as if that move had been thrown on time.
    public internal(set) var isAfterMiss = false

    /// Half-second turns.
    static let secondsPerTurn = 0.5
    private var secondsPerMove: Double { Double(opponent.fast.turns) * Self.secondsPerTurn }

    /// How many fast moves have finished so long after the first one began, with the part of the next one.
    public func moves(at seconds: Double) -> Double { max(seconds, 0) / secondsPerMove }

    /// What a tap at that moment means.
    public func answer(at seconds: Double) -> DrillAnswer { .call(after: min(Int(moves(at: seconds)), charge.moves + 1)) }

    /// When the move after the one that makes it ready finishes. Without a tap by then there was no call in time.
    public var secondsUntilLate: Double { Double(charge.moves + 1) * secondsPerMove }

    /// The seconds that so many turns take.
    public static func seconds(turns: Double) -> Double { turns * secondsPerTurn }
}

/// The same facts, the most due first. Equals stay in their order.
public typealias DueOrder = ([MasteryItem]) -> [MasteryItem]

/// The energy up to one use of a charged move.
public struct EnergyCharge: Hashable, Sendable {
    /// Left over from the use before.
    public let start: Int
    public let gain: Int
    public let moves: Int
    public let cost: Int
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
