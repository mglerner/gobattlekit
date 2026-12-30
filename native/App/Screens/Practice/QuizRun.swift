import BattleCore
import Foundation
import Observation

/// One round of a quiz on screen. The questions and the score are BattleCore's; this adds the pace and the
/// list of what was asked.
@MainActor @Observable
final class QuizRun<Question: QuizQuestion> {
    struct Finished: Identifiable {
        let id: Int
        let question: Question
        let wrongAnswers: [Question.Answer]
        /// Nil if the right answer was not found.
        let points: Int?

        var isFirstTry: Bool { points == Question.points[0] }
    }
    struct Countdown: Equatable {
        let start: Date
        let seconds: Double
    }

    /// Nil for a full quiz, which goes on until the user ends it.
    let reviewCount: Int?
    private(set) var finished: [Finished] = []
    private(set) var isDone = false
    /// Runs while the next question will come by itself.
    private(set) var countdown: Countdown?
    private var session: QuizSession<AnyQuiz<Question>>

    @ObservationIgnored private var random: QuizRandom<SeededGenerator>
    @ObservationIgnored private var advance: Task<Void, Never>?
    /// Taps before this moment are the second half of a double tap, meant for what was on screen before.
    @ObservationIgnored private var ignoresTapsUntil = ContinuousClock.now

    init(_ quiz: AnyQuiz<Question>, reviewCount: Int?, seed: UInt64) {
        random = QuizRandom(SeededGenerator(state: seed))
        session = QuizSession(quiz, using: &random)
        self.reviewCount = reviewCount
    }

    var question: Question { session.question }
    var score: QuizScore { session.score }
    var wrongAnswers: [Question.Answer] { session.wrongAnswers }
    /// The current question was answered or is out of tries, and its answer is showing.
    var isRevealed: Bool { session.isQuestionOver }
    /// What the current question gave.
    var last: Finished? { isRevealed ? finished.last : nil }
    var attemptsLeft: Int { Question.points.count - wrongAnswers.count }
    var isLastQuestion: Bool { finished.count == reviewCount }
    var missed: [Finished] { finished.filter { !$0.isFirstTry } }

    /// - Parameter advances: Whether the next question comes by itself: after 1.5 s, or 2.5 s if the answer was not found in
    ///   several tries, as in the old app.
    func answer(_ answer: Question.Answer, advances: Bool) {
        guard ContinuousClock.now >= ignoresTapsUntil, !isDone, !wrongAnswers.contains(answer) else { return }
        let points: Int?
        switch session.answer(answer) {
        case nil, .wrong(attemptsLeft: 1...): return
        case .correct(let given): points = given
        case .wrong: points = nil
        }
        finished.append(Finished(id: finished.count, question: question, wrongAnswers: wrongAnswers, points: points))
        ignoreSecondTap()
        guard advances else { return }
        let seconds = points == nil && Question.points.count > 1 ? 2.5 : 1.5
        countdown = Countdown(start: .now, seconds: seconds)
        advance = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { self?.goOn() }
        }
    }

    /// Stays on the answer until `next()`.
    func hold() {
        advance?.cancel()
        countdown = nil
    }

    /// A touch anywhere stays on the answer, but not the second half of the double tap that gave it. That comes within
    /// 250 ms; a touch after that is meant, though it is too soon for an answer or for "Next".
    func touch() {
        if ContinuousClock.now >= ignoresTapsUntil - .milliseconds(100) { hold() }
    }

    func next() {
        guard ContinuousClock.now >= ignoresTapsUntil, isRevealed else { return }
        goOn()
    }

    /// Ends the round. A question that is not finished does not count.
    func end() {
        hold()
        isDone = true
    }

    private func goOn() {
        hold()
        if isLastQuestion { return end() }
        session.advance(using: &random)
        ignoreSecondTap()
    }

    private func ignoreSecondTap() { ignoresTapsUntil = .now + .milliseconds(350) }
}
