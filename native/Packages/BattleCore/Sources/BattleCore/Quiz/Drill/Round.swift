/// A round against a team of three: a fixed list of questions, one answer each.
///
/// Every question is drawn at the start, so a round needs no randomness later. A missed one may come back once; that changes
/// neither the score nor the streak.
public struct Round: Sendable {
    /// What each opponent is asked. The full round will have ten questions: more formats go in here.
    static let plan: [[DrillFormat]] = [[.read, .count], [.read, .count], [.read, .count, .call, .callAgain]]
    /// Questions in a round, without those that come back.
    public static var length: Int { plan.joined().count }
    /// Missed questions that come back in one round.
    static let mostReturns = 2

    public enum Outcome: Hashable, Sendable {
        case right, missed
        /// Missed, and right when it came back.
        case recovered
    }

    public struct Slot: Sendable {
        /// Which of the three.
        public let opponent: Int
        public fileprivate(set) var question: DrillQuestion
        /// The same question with its answers in other places.
        fileprivate let comeback: DrillQuestion?
        /// Nil until it is answered.
        public fileprivate(set) var outcome: Outcome?
        /// Nil also if the player asked to be shown.
        public fileprivate(set) var answer: DrillAnswer?
        /// How many questions had been asked when it was missed.
        fileprivate var missedAt: Int?
        fileprivate var hasReturned = false
    }

    public enum Phase: Hashable, Sendable {
        case asking
        /// With the answer, or nil if the player asked to be shown.
        case answered(DrillAnswer?)
        case over
    }

    public let team: [Opponent]
    public private(set) var slots: [Slot]
    /// The slot of the question on screen.
    public private(set) var current = 0
    /// The question on screen was missed before.
    public private(set) var isReturn = false
    public private(set) var phase = Phase.asking
    /// Right the first time, in a row. Goes on from the round before.
    public private(set) var streak: Int
    /// Questions asked, with those that came back.
    private var asked = 1
    /// The first slot that was not asked yet.
    private var next = 1

    /// Nil if the team cannot be asked everything. Avoids what was asked before where it can.
    public init?(_ team: [Opponent], streak: Int = 0, avoiding avoided: Set<DrillItem> = [], using random: inout some QuizRandomness) {
        guard team.count == Self.plan.count, zip(team, Self.plan).allSatisfy({ one, formats in formats.allSatisfy(one.supports) }) else { return nil }
        let choices = Self.moveChoices(team)
        func news(_ moves: [ChargedMove]) -> Int {
            zip(team, moves).count { !avoided.contains(.count(fast: $0.fast.id, charged: $1.id)) }
        }
        guard let most = choices.map(news).max() else { return nil }
        let counted = random.pick(choices.filter { news($0) == most })
        var avoided = avoided, slots: [Slot] = []
        for (place, formats) in Self.plan.enumerated() {
            let one = team[place]
            // Not the move that was just counted.
            let others = one.charged.filter { $0 != counted[place] }
            let called = others.isEmpty ? counted[place] : random.pick(others)
            for format in formats {
                let question: DrillQuestion
                var comeback: DrillQuestion?
                switch format {
                case .read:
                    question = .read(.draw(one, except: avoided, using: &random))
                    avoided.insert(question.item)
                    comeback = question
                case .count:
                    question = .count(.draw(one, counted[place], using: &random))
                    comeback = .count(.draw(one, counted[place], using: &random))
                case .call: question = .call(CallQuestion(opponent: one, charged: called, charge: one.charge(called), isAgain: false))
                case .callAgain:
                    question = .call(CallQuestion(opponent: one, charged: called, charge: one.charge(called, from: one.charge(called).leftOver), isAgain: true))
                }
                slots.append(Slot(opponent: place, question: question, comeback: comeback))
            }
        }
        (self.team, self.slots, self.streak) = (team, slots, streak)
    }

    /// Which move of each to count, in every way that repeats no fact and has the answer 5 at most once: it is the most common one.
    static func moveChoices(_ team: [Opponent]) -> [[ChargedMove]] {
        team.reduce([[]]) { choices, one in choices.flatMap { chosen in one.charged.map { chosen + [$0] } } }.filter { moves in
            let asked = Array(zip(team, moves))
            return Set(asked.map { DrillItem.count(fast: $0.fast.id, charged: $1.id) }).count == team.count
                && asked.count { $0.charge($1).moves == 5 } <= 1
        }
    }

    public var question: DrillQuestion { isReturn ? slots[current].comeback ?? slots[current].question : slots[current].question }
    public var isOver: Bool { phase == .over }
    /// First answers, without those of questions that came back.
    public var answered: Int { slots.count { $0.outcome != nil } }
    public var right: Int { slots.count { $0.outcome == .right } }
    public var missed: [Slot] { slots.filter { $0.outcome == .missed || $0.outcome == .recovered } }

    /// Nil asks to be shown, which is a miss. Nothing happens once the question is answered: a second tap cannot change it.
    public mutating func answer(_ answer: DrillAnswer?) {
        guard phase == .asking else { return }
        let isRight = answer.map(question.isRight) ?? false
        phase = .answered(answer)
        if isReturn {
            if isRight { slots[current].outcome = .recovered }
            return
        }
        slots[current].outcome = isRight ? .right : .missed
        slots[current].answer = answer
        streak = isRight ? streak + 1 : 0
        if !isRight { slots[current].missedAt = asked }
    }

    /// Whether the answer on screen was right. Nil while asking.
    public var isRight: Bool? {
        guard case .answered(let answer) = phase else { return nil }
        return answer.map(question.isRight) ?? false
    }

    /// The next question, or the end. Does nothing until this one is answered.
    public mutating func advance() {
        guard case .answered = phase else { return }
        if let back = returning {
            (current, isReturn, phase) = (back, true, .asking)
            slots[back].hasReturned = true
        } else if next < slots.count {
            if case .call(var call) = slots[next].question, call.isAgain {
                call.isAfterMiss = slots[next - 1].outcome != .right
                slots[next].question = .call(call)
            }
            (current, isReturn, phase) = (next, false, .asking)
            next += 1
        } else {
            phase = .over
            return
        }
        asked += 1
    }

    /// The user stops here. A question without an answer does not count.
    public mutating func end() { phase = .over }

    /// The missed question to ask now: 3 questions after the miss, or 2 if the live questions come next. None come after those have begun.
    private var returning: Int? {
        guard next < slots.count, !isLive(next - 1), slots.count(where: \.hasReturned) < Self.mostReturns else { return nil }
        return slots.indices.first { index in
            guard let missedAt = slots[index].missedAt, !slots[index].hasReturned, slots[index].comeback != nil else { return false }
            let later = asked + 1 - missedAt
            return later == 3 || later == 2 && isLive(next)
        }
    }

    private func isLive(_ slot: Int) -> Bool { if case .call = slots[slot].question { true } else { false } }
}
