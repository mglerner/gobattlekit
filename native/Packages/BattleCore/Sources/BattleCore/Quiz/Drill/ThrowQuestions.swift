// The questions about what comes after the first count: the next throw, and which move a Pokemon can throw.

/// "Azumarill threw Play Rough as soon as it could. 6 energy left. How many Bubble until the next one?"
public struct NextThrowQuestion: Hashable, Sendable {
    public let opponent: Opponent
    public let charged: ChargedMove
    /// From what the first throw left over, which is never nothing.
    public let charge: EnergyCharge

    /// As many as the first time, or one fewer. Smaller first.
    public var options: [Int] {
        let first = opponent.charge(charged).moves
        return [first - 1, first]
    }

    /// The moves that leave something over. Aegislash is out: its throw changes the energy of its fast move.
    static func all(_ opponent: Opponent) -> [NextThrowQuestion] {
        guard !opponent.id.rawValue.hasPrefix("aegislash") else { return [] }
        return opponent.charged.compactMap { move in
            let first = opponent.charge(move)
            guard first.leftOver > 0, first.moves > 1 else { return nil }
            return NextThrowQuestion(opponent: opponent, charged: move, charge: opponent.charge(move, from: first.leftOver))
        }
    }

    /// As many as the first time, rather than one fewer.
    var isSame: Bool { charge.moves == options[1] }

    /// Nil if none has that answer.
    static func draw(_ opponent: Opponent, isSame: Bool, using random: inout some QuizRandomness) -> NextThrowQuestion? {
        let fitting = all(opponent).filter { $0.isSame == isSame }
        return fitting.isEmpty ? nil : random.pick(fitting)
    }
}

/// What a Pokemon has the energy for, in the order on screen.
public enum ThrowChoice: Int, Hashable, CaseIterable, Sendable {
    case nothing
    /// Only the move that costs less.
    case cheaper
    case either
}

/// "Quagsire: 5 Mud Shots finished, from 0 energy, nothing thrown yet. What does it have the energy for?"
public struct CanThrowQuestion: Hashable, Sendable {
    public let opponent: Opponent
    /// By cost.
    public let cheaper, dearer: ChargedMove
    /// Fast moves that have finished.
    public let count: Int

    /// Up to the cost of the dearer move.
    public var charge: EnergyCharge { opponent.charge(dearer) }
    public var energy: Int { charge.energy(after: count) }

    public var answer: ThrowChoice {
        count < opponent.charge(cheaper).moves ? .nothing : count < opponent.charge(dearer).moves ? .cheaper : .either
    }

    /// The moves that the choice says are ready and are not, or the other way round.
    func misjudged(by choice: ThrowChoice) -> [ChargedMove] {
        func isReady(_ choice: ThrowChoice) -> [Bool] { [choice != .nothing, choice == .either] }
        return zip([cheaper, dearer], zip(isReady(choice), isReady(answer))).filter { $1.0 != $1.1 }.map(\.0)
    }

    /// The two moves by cost, if the question has three possible answers: they cost different energy, become ready one after the
    /// other, and the first not at once.
    static func moves(_ opponent: Opponent) -> (cheaper: ChargedMove, dearer: ChargedMove)? {
        guard opponent.knowsAllMoves, opponent.charged.count == 2 else { return nil }
        let moves = opponent.charged.sorted { $0.energy < $1.energy }, counts = moves.map { opponent.charge($0).moves }
        return moves[0].energy < moves[1].energy && counts[0] < counts[1] && counts[0] > 1 ? (moves[0], moves[1]) : nil
    }

    /// Every count that is asked: from two before the first move is ready to one after the second is.
    static func all(_ opponent: Opponent) -> [CanThrowQuestion] {
        guard let (cheaper, dearer) = moves(opponent) else { return [] }
        let first = opponent.charge(cheaper).moves, second = opponent.charge(dearer).moves
        return (max(first - 2, 1)...second + 1).map { CanThrowQuestion(opponent: opponent, cheaper: cheaper, dearer: dearer, count: $0) }
    }

    /// Draws the answer first, so that the three come up evenly.
    static func draw(_ opponent: Opponent, using random: inout some QuizRandomness) -> CanThrowQuestion {
        let answer = random.pick(ThrowChoice.allCases)
        return random.pick(all(opponent).filter { $0.answer == answer })
    }
}
