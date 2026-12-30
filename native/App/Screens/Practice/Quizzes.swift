import BattleCore
import Foundation

/// A quiz to open. The router shows it over everything else.
enum QuizRequest: Hashable, Identifiable {
    /// One kind of question, without an end; or only those missed before.
    case drill(PracticeQuiz, isReview: Bool = false)
    /// Rounds against teams of three. It grows out of the card that opened it.
    case team(from: ZoomSource? = nil)

    var id: Self { self }
}

extension AppModel {
    /// Whether a quiz covers the screen. Nothing may navigate away then: a shared file waits
    /// (`takeWaitingFile`), and a notice in the quiz says so.
    var isQuizActive: Bool { router.quiz != nil }

    /// From the newest data on this phone.
    func quizzes() async throws -> Quizzes {
        guard let moves = await moves() else { throw GameData.Unreadable(file: PvPokeFile.gamemaster.name) }
        var rankings: [League: Rankings] = [:]
        for league in League.allCases {
            guard let list = await self.rankings(league) else { throw GameData.Unreadable(file: PvPokeFile(rankings: league).name) }
            rankings[league] = list
        }
        guard let species = game?.species else { throw GameData.Unreadable(file: PvPokeFile.gamemaster.name) }
        return try await Quizzes.make(rankings: rankings, moves: moves, species: species)
    }

    /// Changes with the data that `quizzes()` reads.
    var quizDataVersion: String { "\(game?.simulated.currentHash ?? "") \(updates.status.rankingsDay)" }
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

/// The questions that the game data on this phone gives. Needs no network.
struct Quizzes: Sendable {
    struct NoQuestions: Error {}

    let moveCounts: [League: MoveCountQuiz]
    let timing: TimingQuiz
    let types = TypeQuiz()
    /// Without a league that has no three Pokemon to ask about.
    let teams: [League: Roster]

    static func make(rankings: [League: Rankings], moves: Moves, species: SpeciesTable) async throws -> Quizzes {
        try await Task.detached {
            guard let timing = TimingQuiz(rankings: League.allCases.compactMap { rankings[$0] }, moves: moves) else { throw NoQuestions() }
            var teams: [League: Roster] = [:]
            for (league, list) in rankings { teams[league] = Roster(list, moves: moves, species: species, league: league) }
            return Quizzes(moveCounts: rankings.compactMapValues { MoveCountQuiz(rankings: $0, moves: moves) }, timing: timing, teams: teams)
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
