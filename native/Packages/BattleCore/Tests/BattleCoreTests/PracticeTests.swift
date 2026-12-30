@testable import BattleCore
import Foundation
import Testing

@Suite struct PracticeHistoryTests {
    private let fire = PracticeItem(.typeEffectiveness, ["fire", "ice"])
    private let ice = PracticeItem(.typeEffectiveness, ["ice", "ice"])
    private let bug = PracticeItem(.typeEffectiveness, ["bug", "ice"])
    private let early = Date(timeIntervalSince1970: 1), late = Date(timeIntervalSince1970: 2)

    /// A score from a real session in which these answers were right.
    private func score(_ right: [Bool]) -> QuizScore {
        var random = QuizRandom()
        var session = QuizSession(TypeQuiz(), using: &random)
        for isRight in right {
            let question = session.question
            session.answer(isRight ? question.correctAnswer : question.options.first { $0 != question.correctAnswer }!)
            session.advance(using: &random)
        }
        return session.score
    }

    private func results(_ items: [PracticeItem], _ right: [Bool]) -> [PracticeResult] {
        zip(items, right).map { PracticeResult($0, isFirstTry: $1) }
    }

    @Test func cheers() {
        #expect(score([]).cheer == nil)
        #expect(score([true, true]).cheer == "Flawless")
        #expect(score([true, true, true, true, false]).cheer == "Sharp")
        #expect(score([true, false]).cheer == "Getting there")
        #expect(score([true, false, false]).cheer == "Keep at it")
    }

    @Test func keepsTheBestAndTheMisses() throws {
        var data = UserData()
        data.recordPractice(.types, score: score([true, false, false]), results: results([fire, ice, bug], [true, false, false]), isReview: false, at: early)
        var record = try #require(data.practiceHistory?[.types])
        #expect(record.sessions == 1 && record.lastPlayed == early && record.bestStreak == 1)
        #expect(record.best == .init(percent: 33, questions: 3))
        #expect(record.misses.map(\.item) == [ice, bug] && record.misses.map(\.count) == [1, 1])
        #expect(data.practiceHistory?[.timing] == nil)

        // A review counts and clears misses, but is no record.
        data.recordPractice(.types, score: score([true, false]), results: results([ice, bug], [true, false]), isReview: true, at: late)
        record = try #require(data.practiceHistory?[.types])
        #expect(record.sessions == 2 && record.lastPlayed == late && record.bestStreak == 1)
        #expect(record.best == .init(percent: 33, questions: 3))
        #expect(record.misses.map(\.item) == [bug] && record.misses.map(\.count) == [2])

        // Of equal percentages the longer quiz is the better.
        for (right, best) in [([true], (100, 1)), ([true, true], (100, 2)), ([true], (100, 2)), ([true, false], (100, 2))] {
            data.recordPractice(.types, score: score(right), results: results([fire, fire], right), isReview: false)
            #expect(data.practiceHistory?[.types]?.best == .init(percent: best.0, questions: best.1))
        }
        #expect(data.practiceHistory?[.types]?.bestStreak == 2)
    }

    @Test func aQuizWithoutAnswersIsNotKept() {
        var data = UserData()
        data.recordPractice(.types, score: score([]), results: [], isReview: false)
        #expect(data == UserData())
    }

    @Test func leagues() {
        #expect(League.allCases.map { PracticeQuiz.moveCount($0).league } == League.allCases)
        #expect(PracticeQuiz.timing.league == nil && PracticeQuiz.types.league == nil)
    }
}

@Suite struct ReviewTests {
    @Test func everyItemGivesItsQuestionAgain() throws {
        let rankings = try ["great", "ultra", "master"].map { try quizRankings($0) }
        var random = QuizRandom()
        func check(_ quiz: some QuestionSource) {
            var quiz = quiz
            for _ in 0..<500 {
                let question = quiz.nextQuestion(using: &random), again = quiz.question(for: question.item)
                #expect(again?.item == question.item && again?.correctAnswer == question.correctAnswer)
                #expect(again?.options == question.options)
            }
            #expect(quiz.question(for: PracticeItem(.timing, ["NO", "SUCH"])) == nil)
            #expect(quiz.question(for: PracticeItem(.typeEffectiveness, ["fire"])) == nil)
        }
        for ranking in rankings { check(try #require(MoveCountQuiz(rankings: ranking, moves: quizMoves()))) }
        check(try #require(TimingQuiz(rankings: rankings, moves: quizMoves())))
        check(TypeQuiz())
    }

    @Test func asksEachOnce() throws {
        let items = [["fire", "ice"], ["ice", "ice"], ["no", "type"], ["bug", "ice"]].map { PracticeItem(.typeEffectiveness, $0) }
        var quiz = AnyQuiz(try #require(ReviewQuiz(TypeQuiz(), items: items)))
        var random = QuizRandom()
        for _ in 0..<20 {
            #expect(Set((0..<3).map { _ in quiz.nextQuestion(using: &random).item }) == Set([items[0], items[1], items[3]]))
        }
        #expect(ReviewQuiz(TypeQuiz(), items: [items[2]]) == nil)
        #expect(ReviewQuiz(TypeQuiz(), items: []) == nil)
    }

    @Test func wrongAnswersOfTheCurrentQuestion() throws {
        var random = QuizRandom()
        var session = QuizSession(try #require(TimingQuiz(rankings: [quizRankings("great")], moves: quizMoves())), using: &random)
        let wrong = session.question.options.filter { $0 != session.question.correctAnswer }
        session.answer(wrong[3])
        session.answer(wrong[1])
        session.answer(session.question.correctAnswer)
        session.answer(wrong[0])  // over
        #expect(session.wrongAnswers == [wrong[3], wrong[1]])
        session.advance(using: &random)
        #expect(session.wrongAnswers.isEmpty)
    }
}

@Suite struct QuizTextTests {
    private func move(_ turns: Int, _ gain: Int = 5) -> FastMove { FastMove(id: "M\(turns)", name: "Move", energyGain: gain, turns: turns) }

    /// What the explanation says of the best moment is true of every pair of turn counts.
    @Test func timingExplanations() {
        for yours in ChargeTiming.turnCounts {
            for theirs in ChargeTiming.turnCounts {
                let question = TimingQuestion(yours: move(yours), theirs: move(theirs))
                let into = (1...40).map(question.turnsIntoTheirs)
                switch question.correctAnswer {
                case .doesNotMatter:
                    #expect(into.allSatisfy { $0 == 0 })
                    #expect(question.explanation.contains("end together") || question.explanation.contains("ends together"))
                case .pattern(let pattern):
                    let best = into.max()!
                    #expect(into.indices.filter { into[$0] == best }.map { $0 + 1 }.prefix(4) == pattern.moments()[...])
                    #expect(question.explanation.contains("\(best) turn\(best == 1 ? "" : "s") into its \(theirs)."))
                }
            }
        }
        #expect(TimingQuestion(yours: move(5), theirs: move(4)).explanation
            == "After 3 of your fast moves, theirs is 3 turns into its 4. None of yours ends later in theirs, so throwing then gives away the fewest turns. It comes round again every 4 of yours.")
        #expect(TimingQuestion(yours: move(4), theirs: move(2)).explanation
            == "Your 4 turns are a multiple of their 2, so every one of yours ends together with one of theirs.")
    }

    @Test func moveCountText() throws {
        let quiz = try #require(MoveCountQuiz(rankings: quizRankings("great"), moves: quizMoves()))
        let ids = ["azumarill", "BUBBLE", "PLAY_ROUGH"]
        let first = try #require(quiz.question(for: PracticeItem(.firstCharge, ids)))
        #expect(first.prompt == "How many times must Azumarill use Bubble to charge Play Rough?")
        #expect(first.explanation == "Bubble gives 11 energy, Play Rough costs 60. That makes 66 after 6, but only 55 after 5.")
        let four = try #require(quiz.question(for: PracticeItem(.chargeSequence, ids)))
        #expect(four.correctAnswer.text == "6, 5, 6, 5")
        #expect(four.explanation == "Bubble gives 11 energy, Play Rough costs 60. Energy left over counts towards the next one.")
        #expect(MoveCountAnswer.more.text == "More than 20")
    }

    @Test func multipliers() {
        #expect(Effectiveness.allCases.map(\.multiplierText) == ["0.391x", "0.625x", "1x", "1.6x"])
        #expect(TypeQuestion(attacker: .grass, defender: .dragon).explanation == "Grass attacks do 0.625x damage to Dragon types.")
        #expect(ChargeTiming.pattern(TimingPattern(start: 2, step: 3)).text == "2, 5, 8, 11, ...")
    }
}
