/// When to throw a charged move, given both fast moves.
public struct TimingQuestion: QuizQuestion {
    public static let points = [3, 2, 1]

    public let yours: FastMove
    public let theirs: FastMove
    public var kind: QuizKind { .timing }
    public var options: [ChargeTiming] { ChargeTiming.all }
    public var correctAnswer: ChargeTiming { .best(yourTurns: yours.turns, theirTurns: theirs.turns) }

    public var item: PracticeItem { PracticeItem(kind, [yours.id, theirs.id]) }

    /// The matchup, the same from either side.
    var turnPair: [Int] { [yours.turns, theirs.turns].sorted() }
}

public struct TimingQuiz: QuestionSource {
    /// Chance that the answer is "does not matter". A random pair has it about half the time, which felt
    /// repetitive. Each question decides on its own, so the rate gives nothing away.
    static let doesNotMatterShare = 0.3
    static let maxTries = 50

    private let moves: [FastMove]
    private var previousPair: [Int]?

    /// Uses each fast move of the ranked species once. Nil if there are none.
    ///
    /// A move longer than 5 turns is left out. PvPoke has none; the Python app would count it as 5.
    public init?(rankings: [Rankings], moves: Moves) {
        let ids = Set(rankings.flatMap(\.top).compactMap(\.moveset.first))
        self.moves = ids.sorted().compactMap { moves.fast[$0] }.filter { ChargeTiming.turnCounts.contains($0.turns) }
        if self.moves.isEmpty { return nil }
    }

    /// Draws pairs until one has the wanted kind of answer and not the previous turn counts. If none does in
    /// `maxTries`, the last one is used.
    public mutating func nextQuestion(using random: inout some QuizRandomness) -> TimingQuestion {
        let wantsDoesNotMatter = random.unit() < Self.doesNotMatterShare
        var question: TimingQuestion
        var tries = 0
        repeat {
            question = TimingQuestion(yours: random.pick(moves), theirs: random.pick(moves))
            tries += 1
        } while tries < Self.maxTries && ((question.correctAnswer == .doesNotMatter) != wantsDoesNotMatter
                                          || question.turnPair == previousPair)
        previousPair = question.turnPair
        return question
    }

    public func question(for item: PracticeItem) -> TimingQuestion? {
        guard item.kind == .timing, item.ids.count == 2, let yours = moves.first(where: { $0.id == item.ids[0] }),
              let theirs = moves.first(where: { $0.id == item.ids[1] }) else { return nil }
        return TimingQuestion(yours: yours, theirs: theirs)
    }
}
