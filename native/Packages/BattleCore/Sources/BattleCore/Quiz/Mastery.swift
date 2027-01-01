/// Where an answer was given.
public enum AnswerContext: Hashable, CaseIterable, Sendable {
    /// The first time in a round against a new team or in a small drill, in the format of the item itself: Read, Count or Timing.
    case firstAsk
    /// A missed question that came back.
    case comeback
    /// Any question in a rematch.
    case rematch
    case nextThrow, whatCanItThrow
    /// The first call of a pair. It asks for another move than the one just counted, from 0 energy, and shows nothing, so a right one is a count.
    case callIt
    /// The second, which starts with the energy that was left over.
    case callAgain

    /// Whether a right answer counts. A miss always does.
    public var canRaise: Bool { self == .firstAsk || self == .callIt }
}

/// What the user knows, and when to ask it again.
///
/// Nothing here reads the clock, and the game data is a parameter: what was learned with other numbers than those of `moves`
/// is not known, from the moment that `moves` is the new data. No order depends on that of a dictionary.
public struct Mastery: Equatable, Sendable {
    public struct Entry: Equatable, Sendable {
        /// 0 for a missed item, else the place in `intervals`, counted from 1.
        public internal(set) var step = 0
        /// The first day on which a right answer raises it.
        public internal(set) var due: PracticeDay
        /// The last days on which it was answered right since the last miss, at most two, in the order of the answers.
        public internal(set) var rightDays: [PracticeDay] = []
        /// Missed, and no right answer counted since.
        public internal(set) var isMissed = false
        /// What it was learned with. Nil for anything but a count.
        public internal(set) var numbers: CountNumbers?

        /// A rise or a miss put the item where it is on this day.
        fileprivate var moved: PracticeDay { due.adding(-Mastery.interval(step)) }
    }

    /// Days until an item is asked again, by step.
    public static let intervals = [1, 3, 7, 16, 35]
    static func interval(_ step: Int) -> Int { intervals[max(step, 1) - 1] }

    private var byItem: [MasteryItem: Entry] = [:]
    /// Right the first time in a row, up to now and at most. They go on from round to round.
    public private(set) var streak = 0
    public private(set) var bestStreak = 0

    public init() {}

    public subscript(item: MasteryItem) -> Entry? { byItem[item] }
    /// Sorted.
    public var items: [MasteryItem] { byItem.keys.sorted() }

    // MARK: Answers

    /// Call it once for each answer, in the order they were given. Nothing happens for a count that these moves do not have.
    /// - Parameter item: In Next throw, What can it throw and Call it, the count of the move that was judged.
    public mutating func record(_ item: MasteryItem, isRight: Bool, as context: AnswerContext, moves: Moves, on today: PracticeDay) {
        let numbers = item.numbers(in: moves)
        if case .count = item, numbers == nil { return }
        guard isRight else {
            byItem[item] = Entry(due: today.adding(Self.interval(0)), isMissed: true, numbers: numbers)
            return
        }
        guard context.canRaise else { return }
        var entry = current(item, moves) ?? Entry(due: today, numbers: numbers)
        if let last = entry.rightDays.last, last >= today {
            // Counted today, or on a day still to come. One day ahead is a flight to the west. More is a clock that was wrong
            // or is now: the answer is no second day, but what is due starts from today.
            guard last.days(since: today) > 1 else { return }
            entry.rightDays[entry.rightDays.count - 1] = today
            entry.due = min(entry.due, today.adding(Self.interval(entry.step)))
        } else {
            if isDue(entry, on: today) {
                entry.step = min(entry.step + 1, Self.intervals.count)
                entry.due = today.adding(Self.interval(entry.step))
            }
            entry.rightDays = (entry.rightDays + [today]).suffix(2)
            entry.isMissed = false
        }
        byItem[item] = entry
    }

    /// The answers of a round from the one at `first` on, and its streak.
    mutating func record(_ round: Round, from first: Int = 0, moves: Moves, on today: PracticeDay) {
        for given in round.given.dropFirst(first) {
            let isRight = given.answer.map(given.question.isRight) ?? false
            // A question about two moves shows only with a miss which of them is not known.
            for item in isRight ? given.question.items : given.question.misjudged(by: given.answer) {
                record(item, isRight: isRight, as: round.context(of: given), moves: moves, on: today)
            }
        }
        recordStreak(round.streak, longest: round.longestStreak)
    }

    /// Call it when a round is saved.
    /// - Parameters:
    ///   - streak: As it is now.
    ///   - longest: The longest it was during the round.
    public mutating func recordStreak(_ streak: Int, longest: Int) {
        (self.streak, bestStreak) = (streak, max(bestStreak, longest, streak))
    }

    /// "Best yet: 14 in a row". Nil unless it is, or if it is too short to mention. Ask before `recordStreak`.
    public func longestRunText(_ longest: Int) -> String? {
        longest >= 5 && longest > bestStreak ? "Best yet: \(longest) in a row" : nil
    }

    // MARK: Questions

    /// Asked before, and with the numbers that hold now.
    public func hasMet(_ item: MasteryItem, moves: Moves) -> Bool { current(item, moves) != nil }

    /// Right on two different days, not missed since, and with the numbers that hold now.
    public func isKnown(_ item: MasteryItem, moves: Moves) -> Bool {
        current(item, moves).map { !$0.isMissed && $0.rightDays.count >= 2 } ?? false
    }

    /// Also true for what was never asked, or was learned with other numbers.
    public func isDue(_ item: MasteryItem, moves: Moves, on today: PracticeDay) -> Bool {
        current(item, moves).map { isDue($0, on: today) } ?? true
    }

    /// How many different counts of these Pokemon were asked before and come up again today.
    public func dueCount(of team: [Opponent], moves: Moves, on today: PracticeDay) -> Int {
        dueCount(Set(team.flatMap { one in one.charged.map(one.item) }), moves: moves, on: today)
    }
    func dueCount(_ items: Set<MasteryItem>, moves: Moves, on today: PracticeDay) -> Int { items.count { byItem[$0] != nil && isDue($0, moves: moves, on: today) } }

    /// The same items: first those that are due, the longest overdue first, then those never asked, then the others by their day.
    /// Equals stay in their order.
    public func byDue(_ items: [MasteryItem], moves: Moves, on today: PracticeDay) -> [MasteryItem] {
        items.enumerated().map { (urgency([$1], moves, today), $0, $1) }.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2)
    }

    /// How soon a Pokemon with these counts should be met, the smallest first: something is due, nothing was ever asked,
    /// nothing is due yet. If some were asked and others not, those others are due the day after.
    func urgency(_ items: [MasteryItem], _ moves: Moves, _ today: PracticeDay) -> Urgency {
        let asked = items.compactMap { byItem[$0] == nil ? nil : due($0, moves, today) }
        guard var due = asked.map(\.due).min(), let first = asked.map(\.moved).min() else { return Urgency(group: 1, day: today) }
        if asked.count < items.count { due = min(due, first.adding(1)) }
        return Urgency(group: due <= today ? 0 : 2, day: due)
    }

    struct Urgency: Comparable {
        let group: Int
        let day: PracticeDay
        static func < (a: Self, b: Self) -> Bool { (a.group, a.day) < (b.group, b.day) }
    }

    /// An asked item. What is due for another reason than its day is due today.
    private func due(_ item: MasteryItem, _ moves: Moves, _ today: PracticeDay) -> (due: PracticeDay, moved: PracticeDay) {
        guard let entry = current(item, moves), entry.due <= today || !isDue(entry, on: today) else { return (today, today) }
        return (entry.due, entry.moved)
    }

    /// The day has come, or it is further away than it can be: the clock was set back since.
    private func isDue(_ entry: Entry, on today: PracticeDay) -> Bool {
        entry.due <= today || entry.due.days(since: today) > Self.interval(entry.step) + 1
    }

    /// Nil if it was never asked, or with other numbers.
    private func current(_ item: MasteryItem, _ moves: Moves) -> Entry? {
        byItem[item].flatMap { $0.numbers == item.numbers(in: moves) ? $0 : nil }
    }
}

extension Round {
    func context(of given: Given) -> AnswerContext {
        if given.isReturn { return .comeback }
        if isRematch { return .rematch }
        return switch given.question {
        case .read, .count, .timing: .firstAsk
        case .nextThrow: .nextThrow
        case .canThrow: .whatCanItThrow
        case .call(let call): call.isAgain ? .callAgain : .callIt
        }
    }
}

extension MasteryItem {
    /// Nil for anything but a count, and for one that these moves do not have.
    func numbers(in moves: Moves) -> CountNumbers? {
        guard case .count(let fast, let charged) = self, let fast = moves.fast[fast], let charged = moves.charged[charged] else { return nil }
        return CountNumbers(fast, charged)
    }
}

// MARK: Saving

extension Mastery: Codable {
    private enum CodingKeys: String, CodingKey { case items, streak, bestStreak }

    private struct Saved: Codable {
        let item: MasteryItem
        let step: Int
        let due: PracticeDay
        let right: [PracticeDay]
        /// Left out if false.
        let missed: Bool?
        let gain, cost, turns: Int?

        init(_ item: MasteryItem, _ entry: Entry) {
            (self.item, step, due, right) = (item, entry.step, entry.due, entry.rightDays)
            missed = entry.isMissed ? true : nil
            (gain, cost, turns) = (entry.numbers?.gain, entry.numbers?.cost, entry.numbers?.turns)
        }

        /// Nil if it makes no sense.
        var entry: Entry? {
            guard 0...Mastery.intervals.count ~= step else { return nil }
            var numbers: CountNumbers?
            if case .count = item {
                guard let gain, let cost, let turns else { return nil }
                numbers = CountNumbers(gain: gain, cost: cost, turns: turns)
            }
            let isMissed = missed ?? false
            return Entry(step: step, due: due, rightDays: isMissed ? [] : right.suffix(2), isMissed: isMissed, numbers: numbers)
        }
    }

    /// Never throws: this is one field of all the user's data, and a throw would make the whole file unreadable. An item that
    /// does not decode is left out, and so is a field that this version does not know.
    public init(from decoder: any Decoder) throws {
        guard let values = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        for saved in (try? values.decode(TolerantList<Saved>.self, forKey: .items))?.elements ?? [] {
            if let entry = saved.entry { byItem[saved.item] = entry }
        }
        streak = max((try? values.decode(Int.self, forKey: .streak)) ?? 0, 0)
        bestStreak = max((try? values.decode(Int.self, forKey: .bestStreak)) ?? 0, streak)
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(items.map { Saved($0, byItem[$0]!) }, forKey: .items)
        try values.encode(streak, forKey: .streak)
        try values.encode(bestStreak, forKey: .bestStreak)
    }
}

extension Mastery {
    /// For the migration.
    init(missed: [MasteryItem], bestStreak: Int, moves: Moves, on today: PracticeDay) {
        for item in missed { byItem[item] = Entry(due: today, isMissed: true, numbers: item.numbers(in: moves)) }
        self.bestStreak = bestStreak
    }
}
