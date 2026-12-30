import BattleCore
import Foundation
import Testing

/// Replays the draws that generate_quiz_goldens.py recorded: [x] for a number, [count, index] for a choice.
private struct RecordedDraws: QuizRandomness {
    var draws: [[Double]] = []

    mutating func unit() -> Double {
        guard draws.first?.count == 1 else { return unexpected(0) }
        return draws.removeFirst()[0]
    }

    mutating func index(below count: Int) -> Int {
        guard draws.first?.count == 2, draws[0][0] == Double(count) else { return unexpected(0) }
        return Int(draws.removeFirst()[1])
    }

    private func unexpected<T>(_ value: T) -> T {
        Issue.record("drew something else than Python, which had \(draws.first ?? [])")
        return value
    }
}

private struct SplitMix64: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

private func seeded(_ seed: UInt64) -> QuizRandom<SplitMix64> { QuizRandom(SplitMix64(state: seed)) }

/// One question of a golden session. Taps are [option, points, max points, streak, best streak, is over].
private protocol PlayedQuestion: Decodable {
    var draws: [[Double]] { get }
    var right: Int { get }
    var taps: [[Int]] { get }
    var tallies: [Int] { get }
}

/// Sessions of the real Python screens: the same draws must give the same questions, options and scores.
@Suite struct QuizReplayTests {
    private struct Sessions: Decodable {
        struct Case<Question: Decodable>: Decodable {
            let name: String
            let league, gamemaster: String?
            let rankings: [String]?
            let questions: [Question]

            func moves() throws -> Moves {
                try gamemaster.map { try #require(Moves(gamemaster: Data($0.utf8))) } ?? quizMoves()
            }

            func allRankings() throws -> [Rankings] {
                try rankings?.map {
                    try #require(Rankings(Data($0.utf8), species: gopvpsimSpecies(), order: .legacyRating))
                } ?? ["great", "ultra", "master"].map { try quizRankings($0, order: .legacyRating) }
            }
        }
        struct MoveCount: PlayedQuestion {
            let species, kind: String
            let ids: [String]
            let draws: [[Double]], right: Int, taps: [[Int]], tallies: [Int]
        }
        struct Timing: PlayedQuestion {
            let names: [String], turns: [Int]
            let draws: [[Double]], right: Int, taps: [[Int]], tallies: [Int]
        }
        struct TypePair: PlayedQuestion {
            let types: [String]
            let draws: [[Double]], right: Int, taps: [[Int]], tallies: [Int]
        }
        let move_count: [Case<MoveCount>]
        let timing: [Case<Timing>]
        let type: [TypePair]
    }

    private func replay<Source: QuestionSource, Played: PlayedQuestion>(
        _ source: Source, _ questions: [Played], check: (Source.Question, Played, Comment) throws -> Void
    ) throws {
        var draws = RecordedDraws(draws: try #require(questions.first).draws)
        var session = QuizSession(source, using: &draws)
        for (number, played) in questions.enumerated() {
            let label: Comment = "question \(number)"
            if number > 0 {
                draws.draws = played.draws
                session.advance(using: &draws)
            }
            #expect(draws.draws.isEmpty, label)
            let question = session.question
            try check(question, played, label)
            #expect(question.options.firstIndex(of: question.correctAnswer) == played.right, label)
            for tap in played.taps {
                let (wasOver, before) = (session.isQuestionOver, session.score)
                let result = session.answer(question.options[tap[0]])
                let score = session.score
                #expect([score.points, score.maxPoints, score.streak, score.bestStreak, session.isQuestionOver ? 1 : 0]
                            == Array(tap[1...]), label)
                switch result {
                case .correct(let points): #expect(tap[0] == played.right && score.points - before.points == points)
                case .wrong(let left): #expect(tap[0] != played.right && (left == 0) == session.isQuestionOver)
                case nil: #expect(wasOver && score == before)
                }
            }
            if !played.tallies.isEmpty {
                let (first, sequence) = (session.score.tallies[.firstCharge], session.score.tallies[.chargeSequence])
                #expect([first?.correct ?? 0, first?.total ?? 0, sequence?.correct ?? 0, sequence?.total ?? 0]
                            == played.tallies, label)
            }
        }
    }

    @Test func moveCount() throws {
        let cases = try golden("quiz_sessions", as: Sessions.self).move_count
        #expect(cases.map(\.questions.count) == [250, 250, 250, 60])
        for c in cases {
            let league = try #require(["great": 0, "ultra": 1, "master": 2][c.league ?? ""])
            let quiz = try #require(MoveCountQuiz(rankings: c.allRankings()[league], moves: c.moves()), "\(c.name)")
            try replay(quiz, c.questions) { question, played, label in
                #expect(question.species.id.rawValue == played.species, label)
                #expect([question.fast.id, question.charged.id] == played.ids, label)
                #expect(question.kind == (played.kind == "first" ? .firstCharge : .chargeSequence), label)
                #expect(question.options.count == (played.kind == "first" ? 21 : 8), label)
            }
        }
    }

    @Test func timing() throws {
        let cases = try golden("quiz_sessions", as: Sessions.self).timing
        #expect(cases.map(\.questions.count) == [400, 5])
        for c in cases {
            let quiz = try #require(TimingQuiz(rankings: c.allRankings(), moves: c.moves()), "\(c.name)")
            try replay(quiz, c.questions) { question, played, label in
                #expect([question.yours.name, question.theirs.name] == played.names, label)
                #expect([question.yours.turns, question.theirs.turns] == played.turns, label)
            }
        }
    }

    @Test func type() throws {
        let questions = try golden("quiz_sessions", as: Sessions.self).type
        #expect(questions.count == 400)
        try replay(TypeQuiz(), questions) { question, played, label in
            #expect([question.attacker.rawValue, question.defender.rawValue] == played.types, label)
        }
    }
}

/// Long runs with a seeded generator. The bounds are at least 4 standard deviations wide.
@Suite struct QuizDistributionTests {
    private func questions<Source: QuestionSource>(_ count: Int, _ source: Source, seed: UInt64) -> [Source.Question] {
        var (source, random) = (source, seeded(seed))
        return (0..<count).map { _ in source.nextQuestion(using: &random) }
    }

    private func share<T>(_ items: [T], _ matches: (T) -> Bool) -> Double {
        Double(items.count(where: matches)) / Double(items.count)
    }

    @Test(arguments: ["great", "ultra", "master"])
    func moveCount(_ league: String) throws {
        let quiz = try #require(MoveCountQuiz(rankings: quizRankings(league), moves: quizMoves()))
        let asked = questions(20_000, quiz, seed: 1)
        // 70% before the run caps. By the chain of runs of at most 4 and at most 2:
        // mean first run 1+.7+.49+.343 = 2.533, mean sequence run 1.3, so 2.533/3.833.
        #expect(abs(share(asked) { $0.kind == .firstCharge } - 0.6609) < 0.015)

        var longest: [QuizKind: Int] = [:]
        var run = 0
        for (i, question) in asked.enumerated() {
            run = i > 0 && asked[i - 1].kind == question.kind ? run + 1 : 1
            longest[question.kind] = max(longest[question.kind] ?? 0, run)
            #expect(question.options.contains(question.correctAnswer))
            if i > 0 { #expect(question.fast.turns != asked[i - 1].fast.turns) }
        }
        #expect(longest == [.firstCharge: 4, .chargeSequence: 2])
        #expect(Set(asked.map(\.species.id)).count > 90)
    }

    /// The meter fills to just past the cost, never a move too many, and starts from what was left over.
    @Test func energyOfTheAnswer() throws {
        let quiz = try #require(MoveCountQuiz(rankings: quizRankings("great"), moves: quizMoves()))
        for question in questions(200, quiz, seed: 3) {
            let charges = question.charges
            #expect(charges.count == (question.kind == .firstCharge ? 1 : 4) && charges[0].start == 0)
            #expect(charges.allSatisfy { $0.total >= $0.cost && $0.total - $0.gain < $0.cost })
            for (one, next) in zip(charges, charges.dropFirst()) { #expect(next.start == one.total - one.cost) }
            #expect(question.correctAnswer == (question.kind == .firstCharge ? .first(charges[0].moves) : .sequence(charges.map(\.moves))))
        }
    }

    @Test func timing() throws {
        let rankings = try ["great", "ultra", "master"].map { try quizRankings($0) }
        let asked = questions(20_000, try #require(TimingQuiz(rankings: rankings, moves: quizMoves())), seed: 2)
        #expect(abs(share(asked) { $0.correctAnswer == .doesNotMatter } - 0.3) < 0.015)
        for (question, next) in zip(asked, asked.dropFirst()) {
            #expect(Set([question.yours.turns, question.theirs.turns]) != Set([next.yours.turns, next.theirs.turns]))
        }
    }

    @Test func type() {
        let asked = questions(32_400, TypeQuiz(), seed: 3)
        let counts = Dictionary(grouping: asked) { [$0.attacker, $0.defender] }.mapValues(\.count)
        #expect(counts.count == 324)
        #expect(counts.values.allSatisfy { 50...150 ~= $0 })
    }

    /// The first questions of a seed, from PvPoke's order. Update them if the rankings snapshot changes.
    @Test func pinnedQuestions() throws {
        let rankings = try ["great", "ultra", "master"].map { try quizRankings($0) }
        let counts = try rankings.map { ranking in
            questions(5, try #require(MoveCountQuiz(rankings: ranking, moves: quizMoves())), seed: 5)
                .map { "\($0.species.id.rawValue) \($0.fast.id) \($0.charged.id)" }
        }
        #expect(counts == [
            ["azumarill BUBBLE PLAY_ROUGH", "altaria DRAGON_BREATH MOONBLAST", "gourgeist_large INCINERATE SEED_BOMB",
             "blastoise BITE HYDRO_CANNON", "aegislash_shield AEGISLASH_CHARGE_PSYCHO_CUT SHADOW_BALL"],
            ["cresselia PSYCHO_CUT MOONBLAST", "snorlax_shadow PSYWAVE BODY_SLAM",
             "articuno_shadow POWDER_SNOW HURRICANE", "turtonator INCINERATE BRUTAL_SWING",
             "crustle FURY_CUTTER X_SCISSOR"],
            ["enamorus_therian FAIRY_WIND MOONBLAST", "reshiram_shadow DRAGON_BREATH FUSION_FLARE",
             "zacian_hero QUICK_ATTACK PLAY_ROUGH", "gyarados DRAGON_BREATH AQUA_TAIL",
             "raikou THUNDER_SHOCK AURA_SPHERE"],
        ])
        let timing = questions(5, try #require(TimingQuiz(rankings: rankings, moves: quizMoves())), seed: 6)
            .map { "\($0.yours.id) \($0.theirs.id)" }
        #expect(timing == ["CONFUSION MUD_SHOT", "DRAGON_TAIL THUNDER_FANG", "SCRATCH WATERFALL",
                           "VOLT_SWITCH METAL_CLAW", "SNARL WING_ATTACK"])
    }

    @Test func sameSeedSameQuiz() {
        let first = questions(50, TypeQuiz(), seed: 9).map { [$0.attacker, $0.defender] }
        #expect(questions(50, TypeQuiz(), seed: 9).map { [$0.attacker, $0.defender] } == first)
        #expect(questions(50, TypeQuiz(), seed: 10).map { [$0.attacker, $0.defender] } != first)
    }
}

@Suite struct QuizSessionTests {
    @Test func advanceWaitsForTheQuestionToEnd() {
        var random = seeded(4)
        var session = QuizSession(TypeQuiz(), using: &random)
        for _ in 0..<50 {
            let question = session.question
            session.advance(using: &random)
            #expect([session.question.attacker, session.question.defender] == [question.attacker, question.defender])
            session.answer(question.correctAnswer)
            session.advance(using: &random)
            #expect(!session.isQuestionOver)
        }
        #expect(session.score.points == 50 && session.score.bestStreak == 50)
        let tally = session.score.tallies[.typeEffectiveness]
        #expect(tally?.correct == 50 && tally?.total == 50)
    }

    @Test func nothingToAsk() throws {
        let rankings = try #require(Rankings(Data(#"[{"speciesId": "ditto", "rating": 1, "moveset": ["TRANSFORM"]}]"#.utf8),
                                             species: gopvpsimSpecies()))
        #expect(try MoveCountQuiz(rankings: rankings, moves: quizMoves()) == nil)
        #expect(try TimingQuiz(rankings: [rankings], moves: quizMoves()) == nil)
        #expect(try TimingQuiz(rankings: [], moves: quizMoves()) == nil)
    }
}
