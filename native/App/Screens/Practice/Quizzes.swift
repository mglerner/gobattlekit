import BattleCore
import Foundation

/// A quiz to open. The router shows it over everything else.
struct QuizRequest: Hashable, Identifiable {
    let quiz: PracticeQuiz
    /// Only the questions missed before.
    var isReview = false

    var id: Self { self }
}

extension AppModel {
    /// Whether a quiz covers the screen. Nothing may navigate away then: a shared file waits
    /// (`takeWaitingFile`), and a notice in the quiz says so.
    var isQuizActive: Bool { router.quiz != nil }
}

extension PracticeQuiz {
    var title: String {
        switch self {
        case .moveCountGreat, .moveCountUltra, .moveCountMaster: "\(league!.label) League move counts"
        case .timing: "Move timing"
        case .types: "Type effectiveness"
        }
    }
}

/// The questions that the bundled data gives. Needs no network.
struct Quizzes: Sendable {
    struct NoQuestions: Error {}

    let moveCounts: [League: MoveCountQuiz]
    let timing: TimingQuiz
    let types = TypeQuiz()

    static func load(species: SpeciesTable) async throws -> Quizzes {
        try await Task.detached {
            func data(_ name: String) throws -> Data {
                guard let url = Bundle.main.url(forResource: name, withExtension: "json") else {
                    throw GameData.Unreadable(file: name)
                }
                return try Data(contentsOf: url)
            }
            guard let moves = Moves(gamemaster: try data("gamemaster")) else { throw GameData.Unreadable(file: "gamemaster") }
            var rankings: [League: Rankings] = [:]
            for league in League.allCases {
                let file = "rankings_\(league.rawValue)"
                guard let list = Rankings(try data(file), species: species) else { throw GameData.Unreadable(file: file) }
                rankings[league] = list
            }
            guard let timing = TimingQuiz(rankings: League.allCases.compactMap { rankings[$0] }, moves: moves) else { throw NoQuestions() }
            return Quizzes(moveCounts: rankings.compactMapValues { MoveCountQuiz(rankings: $0, moves: moves) }, timing: timing)
        }.value
    }

    /// The missed items that can still be asked, most missed first.
    func missed(_ quiz: PracticeQuiz, in history: PracticeHistory?) -> [PracticeItem] {
        let misses = (history?[quiz]?.misses ?? []).sorted { $0.count > $1.count }.map(\.item)
        return switch quiz {
        case .moveCountGreat, .moveCountUltra, .moveCountMaster:
            misses.filter { moveCounts[quiz.league!]?.question(for: $0) != nil }
        case .timing: misses.filter { timing.question(for: $0) != nil }
        case .types: misses.filter { types.question(for: $0) != nil }
        }
    }
}

/// SplitMix64: a short generator whose seed gives the same quiz every time.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
