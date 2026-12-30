/// The raw values are in the saved practice history.
public enum QuizKind: String, Codable, Hashable, Sendable {
    case firstCharge, chargeSequence, timing, typeEffectiveness
}

public protocol QuizQuestion: Sendable {
    associatedtype Answer: Hashable, Sendable
    /// Points for answering right on the first attempt, the second, and so on. As many attempts as points.
    static var points: [Int] { get }
    var kind: QuizKind { get }
    /// The answers to offer, in display order. Always includes the right one.
    var options: [Answer] { get }
    var correctAnswer: Answer { get }
    /// What the question is about, for the practice history.
    var item: PracticeItem { get }
}

/// Makes the questions of one quiz, remembering what it must to avoid repetition.
public protocol QuestionSource<Question>: Sendable {
    associatedtype Question: QuizQuestion
    mutating func nextQuestion(using random: inout some QuizRandomness) -> Question
    /// The question about an item. Nil if this quiz no longer asks it, as after an update of the rankings.
    func question(for item: PracticeItem) -> Question?
}

public struct QuizScore: Hashable, Sendable {
    public struct Tally: Hashable, Sendable {
        /// Answered right on any attempt.
        public var correct = 0
        public var total = 0
    }

    public fileprivate(set) var points = 0
    /// What the finished questions could have given.
    public fileprivate(set) var maxPoints = 0
    /// Questions in a row answered right on the first attempt.
    public fileprivate(set) var streak = 0
    public fileprivate(set) var bestStreak = 0
    /// Of the finished questions.
    public fileprivate(set) var tallies: [QuizKind: Tally] = [:]
}

public enum AnswerResult: Hashable, Sendable {
    case correct(points: Int)
    case wrong(attemptsLeft: Int)
}

/// A running quiz: the current question, the attempts at it and the score.
public struct QuizSession<Source: QuestionSource>: Sendable {
    public private(set) var question: Source.Question
    public private(set) var score = QuizScore()
    /// The current question was answered right or is out of attempts.
    public private(set) var isQuestionOver = false
    /// The wrong answers given to the current question, in order.
    public private(set) var wrongAnswers: [Source.Question.Answer] = []
    private var attempts = 0
    private var source: Source

    public init(_ source: Source, using random: inout some QuizRandomness) {
        self.source = source
        question = self.source.nextQuestion(using: &random)
    }

    /// Nil, and nothing changes, if the question is already over: a second tap cannot score again.
    @discardableResult
    public mutating func answer(_ answer: Source.Question.Answer) -> AnswerResult? {
        guard !isQuestionOver else { return nil }
        let points = Source.Question.points
        attempts += 1
        let isCorrect = answer == question.correctAnswer
        let attemptsLeft = points.count - attempts
        if isCorrect, attempts == 1 {
            score.streak += 1
            score.bestStreak = max(score.bestStreak, score.streak)
        } else {
            score.streak = 0
        }
        if isCorrect || attemptsLeft == 0 {
            isQuestionOver = true
            score.maxPoints += points[0]
            score.tallies[question.kind, default: .init()].total += 1
        }
        guard isCorrect else {
            wrongAnswers.append(answer)
            return .wrong(attemptsLeft: attemptsLeft)
        }
        score.points += points[attempts - 1]
        score.tallies[question.kind, default: .init()].correct += 1
        return .correct(points: points[attempts - 1])
    }

    /// Does nothing until the current question is over, so that a second tap cannot skip one.
    public mutating func advance(using random: inout some QuizRandomness) {
        guard isQuestionOver else { return }
        question = source.nextQuestion(using: &random)
        attempts = 0
        wrongAnswers = []
        isQuestionOver = false
    }
}
