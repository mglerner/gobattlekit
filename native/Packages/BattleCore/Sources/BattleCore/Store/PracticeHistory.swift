import Foundation

/// One of the quizzes. The raw values are in the saved history.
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

public struct PracticeResult: Hashable, Sendable {
    public let item: PracticeItem
    public let isFirstTry: Bool

    public init(_ item: PracticeItem, isFirstTry: Bool) { (self.item, self.isFirstTry) = (item, isFirstTry) }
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
            public fileprivate(set) var count: Int
        }

        public fileprivate(set) var sessions = 0
        public fileprivate(set) var lastPlayed: Date
        /// Of the full quizzes, not of those that only review what was missed: these are easier.
        public fileprivate(set) var bestStreak = 0
        /// The highest percentage of a full quiz, and of equal ones that with the most questions.
        public fileprivate(set) var best: Best?
        /// Not answered right on the first attempt, and not since then either.
        public fileprivate(set) var misses: [Miss] = []
    }

    /// By the raw value of a `PracticeQuiz`.
    private var records: [String: Record] = [:]

    public subscript(quiz: PracticeQuiz) -> Record? { records[quiz.rawValue] }

    mutating func record(_ quiz: PracticeQuiz, score: QuizScore, results: [PracticeResult], isReview: Bool, at date: Date) {
        guard let percent = score.percent else { return }
        var record = self[quiz] ?? Record(lastPlayed: date)
        record.sessions += 1
        record.lastPlayed = date
        if !isReview {
            record.bestStreak = max(record.bestStreak, score.bestStreak)
            if (percent, results.count) > (record.best?.percent ?? -1, record.best?.questions ?? 0) {
                record.best = .init(percent: percent, questions: results.count)
            }
        }
        for result in results {
            let index = record.misses.firstIndex { $0.item == result.item }
            switch (result.isFirstTry, index) {
            case (true, let index?): record.misses.remove(at: index)
            case (false, let index?): record.misses[index].count += 1
            case (false, nil): record.misses.append(.init(item: result.item, count: 1))
            case (true, nil): break
            }
        }
        records[quiz.rawValue] = record
    }
}

extension QuizScore {
    /// Rounded down. Nil before the first question is finished.
    public var percent: Int? { maxPoints > 0 ? 100 * points / maxPoints : nil }
}
