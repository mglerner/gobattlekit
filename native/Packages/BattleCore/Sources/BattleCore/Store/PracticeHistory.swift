import Foundation

// What the app saved of its first quizzes, up to schema version 2. Nothing writes it any more; `Mastery(migrating:)` reads it. Do not
// change what is encoded here, or old files and backups no longer open.

/// The raw values are in the saved history.
public enum QuizKind: String, Codable, Hashable, Sendable {
    case firstCharge, chargeSequence, timing, typeEffectiveness
}

/// One of those quizzes. The raw values are in the saved history.
public enum PracticeQuiz: String, Codable, CaseIterable, Sendable {
    case moveCountGreat = "move_count_great"
    case moveCountUltra = "move_count_ultra"
    case moveCountMaster = "move_count_master"
    case timing
    case types = "type"

    public static func moveCount(_ league: League) -> Self {
        switch league {
        case .great: .moveCountGreat
        case .ultra: .moveCountUltra
        case .master: .moveCountMaster
        }
    }

    /// Nil for a quiz that is not about one league.
    public var league: League? { League.allCases.first { .moveCount($0) == self } }
}

/// What a question is about: the same item always gives the same question.
public struct PracticeItem: Codable, Hashable, Sendable {
    public let kind: QuizKind
    /// Species and moves by PvPoke's ids, or types.
    public let ids: [String]

    public init(_ kind: QuizKind, _ ids: [String]) { (self.kind, self.ids) = (kind, ids) }
}

/// How the user has done in each quiz.
public struct PracticeHistory: Codable, Equatable, Sendable {
    public struct Record: Codable, Equatable, Sendable {
        public struct Best: Codable, Equatable, Sendable {
            /// Rounded down.
            public let percent: Int
            public let questions: Int
        }
        public struct Miss: Codable, Equatable, Sendable {
            public let item: PracticeItem
            public private(set) var count: Int
        }

        public private(set) var sessions = 0
        public private(set) var lastPlayed: Date
        /// Of the full quizzes, not of those that only review what was missed: these are easier.
        public private(set) var bestStreak = 0
        /// The highest percentage of a full quiz, and of equal ones that with the most questions.
        public private(set) var best: Best?
        /// Not answered right on the first attempt, and not since then either.
        public private(set) var misses: [Miss] = []
    }

    /// By the raw value of a `PracticeQuiz`.
    private var records: [String: Record] = [:]

    public subscript(quiz: PracticeQuiz) -> Record? { records[quiz.rawValue] }
}
