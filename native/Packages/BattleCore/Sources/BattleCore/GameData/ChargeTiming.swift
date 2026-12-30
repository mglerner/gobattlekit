/// The best moments to throw a charged move: after `start` fast moves, then every `step` more.
public struct TimingPattern: Hashable, Sendable {
    public let start: Int
    public let step: Int

    public init(start: Int, step: Int) { (self.start, self.step) = (start, step) }

    /// The first `count` moments, such as 2, 5, 8, 11.
    public func moments(_ count: Int = 4) -> [Int] { (0..<count).map { start + $0 * step } }
}

public enum ChargeTiming: Hashable, Sendable {
    case pattern(TimingPattern)
    case doesNotMatter

    /// The turn counts that fast moves have.
    public static let turnCounts = 1...5

    /// Every answer that some pair of turn counts has, "does not matter" last.
    public static let all: [ChargeTiming] = {
        let patterns = Set(turnCounts.flatMap { yours in
            turnCounts.compactMap { theirs -> TimingPattern? in
                guard case .pattern(let pattern) = best(yourTurns: yours, theirTurns: theirs) else { return nil }
                return pattern
            }
        })
        return patterns.sorted { ($0.start, $0.step) < ($1.start, $1.step) }.map(pattern) + [.doesNotMatter]
    }()

    /// Whether throwing after so many of your fast moves is one of the best moments. Never if it does not matter, because then no
    /// moment is better than another.
    public func isBest(after count: Int) -> Bool {
        guard case .pattern(let pattern) = self else { return false }
        return count >= pattern.start && (count - pattern.start) % pattern.step == 0
    }

    /// The numbers of your fast moves that end as far as possible into one of theirs. It does not matter
    /// if yours always end together with one of theirs. Both turn counts must be positive.
    public static func best(yourTurns: Int, theirTurns: Int) -> ChargeTiming {
        guard yourTurns % theirTurns != 0 else { return .doesNotMatter }
        let into = (1...2 * theirTurns).map { $0 * yourTurns % theirTurns }
        let best = into.indices.filter { into[$0] == into.max() }.map { $0 + 1 }
        return .pattern(TimingPattern(start: best[0], step: best[1] - best[0]))
    }
}
