/// Ten questions, one answer each: against a team of three, or a drill of one kind of question.
///
/// Every question is drawn at the start, so a round needs no randomness later. A missed one may come back once; that changes
/// neither the score nor the streak.
public struct Round: Sendable {
    public enum Kind: Hashable, Sendable {
        case team
        case drill(Drill)
    }

    /// One kind of question, about any of the ranked Pokemon. The raw values are in routes.
    public enum Drill: String, Hashable, CaseIterable, Sendable { case counts, timing, types }

    /// What each opponent of a team is asked.
    static let plan: [[DrillFormat]] = [[.read, .count], [.read, .count, .nextThrow], [.read, .count, .canThrow, .call, .callAgain]]
    /// Questions in a round against a team, without those that come back.
    public static var length: Int { plan.joined().count }
    /// The same in a drill.
    public static let drillLength = 10
    /// Missed questions that come back in one round.
    static let mostReturns = 2
    /// Nothing comes back once so many questions were asked, so only those missed two or more before it do.
    static let lastBeforeNoReturns = 7
    /// How many of the questions, from the first, come back if they are missed.
    public static var returning: Int { lastBeforeNoReturns - 2 }

    public enum Outcome: Hashable, Sendable {
        case right, missed
        /// Missed, and right when it came back.
        case recovered
    }

    public struct Slot: Sendable {
        /// Which of the three. 0 in a drill.
        public let opponent: Int
        public fileprivate(set) var question: DrillQuestion
        /// The same question with its answers in other places. Nil for one that cannot come back.
        fileprivate let comeback: DrillQuestion?
        /// Nil until it is answered.
        public fileprivate(set) var outcome: Outcome?
        public var isMissed: Bool { outcome == .missed || outcome == .recovered }
        /// Nil also if the player asked to be shown.
        public fileprivate(set) var answer: DrillAnswer?
        /// How many questions had been asked when it was missed.
        fileprivate var missedAt: Int?
        fileprivate var hasReturned = false

        fileprivate init(_ opponent: Int, _ question: DrillQuestion, comeback: DrillQuestion?) {
            (self.opponent, self.question, self.comeback) = (opponent, question, comeback)
        }
    }

    public enum Phase: Hashable, Sendable {
        case asking
        /// With the answer, or nil if the player asked to be shown.
        case answered(DrillAnswer?)
        case over
    }

    /// One answer as it was given, also to a question that came back.
    public struct Given: Hashable, Sendable {
        public let question: DrillQuestion
        /// Nil if the player asked to be shown.
        public let answer: DrillAnswer?
        public let isReturn: Bool
    }

    public let kind: Kind
    /// Empty in a drill.
    public let team: [Opponent]
    /// The same team once more, right after its round. What is right then does not count toward what is known.
    public let isRematch: Bool
    public private(set) var slots: [Slot]
    /// The slot of the question on screen.
    public private(set) var current = 0
    /// The question on screen was missed before.
    public private(set) var isReturn = false
    public private(set) var phase = Phase.asking
    /// Right the first time, in a row. Goes on from the round before.
    public private(set) var streak: Int
    /// The longest that the streak was in this round.
    public private(set) var longestStreak: Int
    /// Every answer, in order.
    public private(set) var given: [Given] = []
    /// Questions asked, with those that came back.
    private var asked = 1
    /// The first slot that was not asked yet.
    private var next = 1

    private init(_ kind: Kind, team: [Opponent] = [], isRematch: Bool = false, slots: [Slot], streak: Int) {
        (self.kind, self.team, self.isRematch, self.slots, self.streak, longestStreak) = (kind, team, isRematch, slots, streak, streak)
    }

    // MARK: Drawing

    /// Against a team. Nil if it cannot be asked everything. The first two may change places, so that both answers to Next throw come
    /// up about as often: most Pokemon have only one of them.
    /// - Parameters:
    ///   - avoided: What was asked before, which is asked again only if there is nothing else.
    ///   - byDue: Puts what should be asked first in front.
    public init?(_ team: [Opponent], streak: Int = 0, isRematch: Bool = false, avoiding avoided: Set<MasteryItem> = [],
                 byDue: DueOrder = { $0 }, using random: inout some QuizRandomness) {
        guard team.count == Self.plan.count, zip(team, Self.plan).allSatisfy({ one, formats in formats.allSatisfy(one.supports) }),
              var counted = Self.counted(team, avoiding: avoided, byDue: byDue, using: &random) else { return nil }
        let wantsSame = random.index(below: 2) == 0
        var (team, nextThrow) = (team, NextThrowQuestion.draw(team[1], isSame: wantsSame, using: &random))
        if nextThrow == nil, let other = NextThrowQuestion.draw(team[0], isSame: wantsSame, using: &random) {
            team.swapAt(0, 1)
            counted.swapAt(0, 1)
            nextThrow = other
        }
        guard let nextThrow = nextThrow ?? .draw(team[1], isSame: !wantsSame, using: &random) else { return nil }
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
                    question = .read(.draw(one, except: avoided, byDue: byDue, using: &random))
                    avoided.formUnion(question.items)
                    comeback = question
                case .count:
                    question = .count(.draw(one, counted[place], using: &random))
                    comeback = .count(.draw(one, counted[place], using: &random))
                case .nextThrow:
                    question = .nextThrow(nextThrow)
                    comeback = question
                case .canThrow: question = .canThrow(.draw(one, using: &random))
                case .call: question = .call(CallQuestion(opponent: one, charged: called, charge: one.charge(called), isAgain: false))
                case .callAgain:
                    question = .call(CallQuestion(opponent: one, charged: called, charge: one.charge(called, from: one.charge(called).leftOver), isAgain: true))
                case .timing: return nil
                }
                slots.append(Slot(place, question, comeback: comeback))
            }
        }
        self.init(.team, team: team, isRematch: isRematch, slots: slots, streak: streak)
    }

    /// Which move of each to count: nothing that was avoided if there is another way, and then what is the most due.
    private static func counted(_ team: [Opponent], avoiding avoided: Set<MasteryItem>, byDue: DueOrder,
                                using random: inout some QuizRandomness) -> [ChargedMove]? {
        let choices = moveChoices(team).map { moves in (moves: moves, items: zip(team, moves).map { $0.item($1) }) }
        func news(_ items: [MasteryItem]) -> Int { items.count { !avoided.contains($0) } }
        guard let most = choices.map({ news($0.items) }).max() else { return nil }
        let order = byDue(random.shuffled(Array(Set(choices.flatMap(\.items))).sorted()))
        func places(_ items: [MasteryItem]) -> [Int] { items.map { order.firstIndex(of: $0)! }.sorted() }
        return choices.filter { news($0.items) == most }.min { places($0.items).lexicographicallyPrecedes(places($1.items)) }?.moves
    }

    /// Which move of each to count, in every way that repeats no fact and has the answer 5 at most once: it is the most common one.
    static func moveChoices(_ team: [Opponent]) -> [[ChargedMove]] {
        team.reduce([[]]) { choices, one in choices.flatMap { chosen in one.charged.map { chosen + [$0] } } }.filter { moves in
            let asked = Array(zip(team, moves))
            return Set(asked.map { $0.item($1) }).count == team.count && asked.count { $0.charge($1).moves == 5 } <= 1
        }
    }

    /// Ten counts of different Pokemon, the most due first drawn, at most one with the answer 5. Nil if there are too few.
    public static func counts(_ roster: Roster, streak: Int = 0, byDue: DueOrder = { $0 }, using random: inout some QuizRandomness) -> Round? {
        let all = random.shuffled(roster.opponents.flatMap { one in one.charged.map { (one, $0) } })
        let byItem = Dictionary(grouping: all) { $0.0.item($0.1) }
        var seen: Set<MasteryItem> = []
        let items = all.map { $0.0.item($0.1) }.filter { seen.insert($0).inserted }
        var chosen: [(Opponent, ChargedMove)] = [], fives = 0
        for item in byDue(items) where chosen.count < drillLength {
            guard let pair = byItem[item]?.first(where: { pair in !chosen.contains { $0.0.id == pair.0.id } }) else { continue }
            let isFive = pair.0.charge(pair.1).moves == 5
            if isFive, fives == 1 { continue }
            fives += isFive ? 1 : 0
            chosen.append(pair)
        }
        guard chosen.count == drillLength else { return nil }
        let slots = random.shuffled(chosen).map { one, move in
            Slot(0, .count(.draw(one, move, using: &random)), comeback: .count(.draw(one, move, using: &random)))
        }
        return Round(.drill(.counts), slots: slots, streak: streak)
    }

    /// Ten attacks into ten different typings. The three answers come up about evenly. Nil if there are too few.
    public static func types(_ roster: Roster, streak: Int = 0, byDue: DueOrder = { $0 }, using random: inout some QuizRandomness) -> Round? {
        let shuffled = random.shuffled(roster.opponents)
        var byTyping: [SortedTyping: Opponent] = [:]
        for one in shuffled { byTyping[SortedTyping(one.types)!] = byTyping[SortedTyping(one.types)!] ?? one }
        let typings = shuffled.filter { byTyping[SortedTyping($0.types)!] == $0 }
        var left = byDue(random.shuffled(typings.flatMap { one in PokemonType.allCases.map(one.item) })), slots: [Slot] = []
        for _ in 0..<drillLength {
            let answer = random.pick(ReadAnswer.allCases)
            guard let (one, attack) = left.lazy.compactMap({ item -> (Opponent, PokemonType)? in
                guard case .read(let attack, let typing) = item, ReadAnswer(steps: attack.steps(against: typing.types)) == answer else { return nil }
                return (byTyping[typing]!, attack)
            }).first else { return nil }
            left.removeAll { if case .read(_, let typing) = $0 { typing == SortedTyping(one.types) } else { false } }
            let question = DrillQuestion.read(ReadQuestion(opponent: one, attack: attack))
            slots.append(Slot(0, question, comeback: question))
        }
        return Round(.drill(.types), slots: slots, streak: streak)
    }

    /// Ten different pairs of turns.
    public static func timing(_ moves: TimingMoves, streak: Int = 0, byDue: DueOrder = { $0 }, using random: inout some QuizRandomness) -> Round {
        let slots = moves.questions(byDue: byDue, using: &random).map { Slot(0, .timing($0), comeback: .timing($0)) }
        return Round(.drill(.timing), slots: slots, streak: streak)
    }

    // MARK: Playing

    public var question: DrillQuestion { isReturn ? slots[current].comeback ?? slots[current].question : slots[current].question }
    public var isOver: Bool { phase == .over }
    /// First answers, without those of questions that came back.
    public var answered: Int { slots.count { $0.outcome != nil } }
    public var right: Int { slots.count { $0.outcome == .right } }
    public var missed: [Slot] { slots.filter(\.isMissed) }

    /// Nil asks to be shown, which is a miss. Nothing happens once the question is answered: a second tap cannot change it.
    public mutating func answer(_ answer: DrillAnswer?) {
        guard phase == .asking else { return }
        let isRight = answer.map(question.isRight) ?? false
        phase = .answered(answer)
        given.append(Given(question: question, answer: answer, isReturn: isReturn))
        if isReturn {
            if isRight { slots[current].outcome = .recovered }
            return
        }
        slots[current].outcome = isRight ? .right : .missed
        slots[current].answer = answer
        streak = isRight ? streak + 1 : 0
        longestStreak = max(longestStreak, streak)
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

    /// The missed question to ask now: 3 questions after the miss, or 2 if the 7th comes next. None come once that was asked, so what
    /// is missed in the 6th or later never comes back.
    private var returning: Int? {
        guard next < Self.lastBeforeNoReturns, slots.count(where: \.hasReturned) < Self.mostReturns else { return nil }
        return slots.indices.prefix(Self.returning).first { index in
            guard let missedAt = slots[index].missedAt, !slots[index].hasReturned, slots[index].comeback != nil else { return false }
            let later = asked + 1 - missedAt
            return later >= 3 || later == 2 && next == Self.lastBeforeNoReturns - 1
        }
    }
}
