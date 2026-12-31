import BattleCore
import Foundation

/// Rounds to open. The router shows them over everything else, and they grow out of the card that opened them.
struct QuizRequest: Hashable, Identifiable {
    let kind: Round.Kind
    var source: ZoomSource?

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

    /// Makes what the user knows out of the results of the older quizzes, once. Without a word if it cannot be done now: the results
    /// stay, and it is tried again before anything new is saved.
    func takeOverPracticeHistory() async {
        guard data.hasOldHistory, let quizzes = try? await quizzes() else { return }
        let today = environment.today()
        _ = await reasonNotToSave { quizzes.takeOverHistory(in: &$0, on: today) }
    }

    /// Changes with the data that `quizzes()` reads.
    var quizDataVersion: String { "\(game?.simulated.currentHash ?? "") \(updates.status.rankingsDay)" }
}

/// The questions that the game data on this phone gives. Needs no network.
struct Quizzes: Sendable {
    let moves: Moves
    /// Of every league.
    let rankings: [League: Rankings]
    /// Without a league that has no three Pokemon to ask about.
    let teams: [League: Roster]
    let timing: TimingMoves?

    static func make(rankings: [League: Rankings], moves: Moves, species: SpeciesTable) async throws -> Quizzes {
        try await Task.detached {
            var teams: [League: Roster] = [:]
            for (league, list) in rankings { teams[league] = Roster(list, moves: moves, species: species, league: league) }
            return Quizzes(moves: moves, rankings: rankings, teams: teams, timing: TimingMoves(rankings: ordered(rankings), moves: moves))
        }.value
    }

    private static func ordered(_ rankings: [League: Rankings]) -> [Rankings] { League.allCases.compactMap { rankings[$0] } }

    /// What to ask next. Nil if the data has too little to ask about.
    /// - Parameters:
    ///   - rematch: The round to play once more against the same team.
    ///   - data: What the user knows and the streak come from here.
    func round(_ kind: Round.Kind, in league: League, rematch: Round? = nil, _ data: UserData, on today: PracticeDay,
               using random: inout some QuizRandomness) -> Round? {
        let mastery = data.mastery ?? Mastery(), streak = mastery.streak
        let byDue: DueOrder = { mastery.byDue($0, moves: moves, on: today) }
        if case .drill(.timing) = kind { return timing.map { .timing($0, streak: streak, byDue: byDue, using: &random) } }
        guard let roster = teams[league] else { return nil }
        return switch kind {
        case .drill(.counts): .counts(roster, streak: streak, byDue: byDue, using: &random)
        case .drill(.types): .types(roster, streak: streak, byDue: byDue, using: &random)
        default:
            Round(rematch?.team ?? roster.nextTeam(mastery, on: today), streak: streak, isRematch: rematch != nil,
                  avoiding: Set(rematch?.slots.flatMap(\.question.items) ?? []), byDue: byDue, using: &random)
        }
    }

    func wall(_ league: League, _ data: UserData, on today: PracticeDay) -> WallState? {
        rankings[league].map { WallState(rankings: $0, mastery: data.mastery ?? Mastery(), met: data.metSpecies, moves: moves, on: today) }
    }

    func takeOverHistory(in data: inout UserData, on today: PracticeDay) {
        data.takeOverHistory(moves: moves, rankings: Self.ordered(rankings), on: today)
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
