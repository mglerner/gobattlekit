import BattleCore
import Foundation
import Observation
import SwiftUI

/// One round on screen. The questions and the score are BattleCore's; this adds the pace.
@MainActor @Observable
final class RoundRun {
    /// The color that fills the screen after a right call.
    enum Flood { case none, full, drained }

    private(set) var round: Round
    /// The charged moves whose energy is given: those of the question, if one of its counts was not asked before.
    private(set) var movesWithEnergy: [ChargedMove] = []
    /// When the first fast move of a live question begins. Nil while the app is in the background.
    private(set) var start: Date?
    /// Fast moves so far in the still form of a live question.
    private(set) var stillMoves = 0
    private(set) var flood = Flood.none
    /// One more wave runs through it while it is full.
    private(set) var floodWaves = false
    /// The answer has taken the place of the question. After a right call only once the color covers both, so that it never uncovers the question.
    private(set) var showsResult = false
    /// The next question will come by itself.
    private(set) var isMovingOn = false

    /// The view sets both from the system's settings.
    @ObservationIgnored var isStill = false
    @ObservationIgnored var waitsForTap = false
    /// There is no color over a screen that scrolls.
    @ObservationIgnored var floods = true

    /// How many of the round's answers are in the saved data.
    @ObservationIgnored var saved = 0

    /// Before the round.
    @ObservationIgnored private let mastery: Mastery
    @ObservationIgnored private let gameMoves: Moves
    /// The time, unless a picture needs a moment of it.
    @ObservationIgnored private let now: () -> Date
    /// Holds a live question at so many turns.
    @ObservationIgnored let frozenTurns: Double?
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var ignoresTapsUntil = ContinuousClock.now

    init(_ round: Round, mastery: Mastery, moves: Moves, frozenTurns: Double? = nil, now: @escaping () -> Date = { .now }) {
        (self.round, self.mastery, self.gameMoves, self.frozenTurns, self.now) = (round, mastery, moves, frozenTurns, now)
        began()
    }

    var question: DrillQuestion { round.question }
    var isAsking: Bool { round.phase == .asking }
    /// The player's answer, once there is one. Nil also after "Show me".
    var answer: DrillAnswer? { if case .answered(let answer) = round.phase { answer } else { nil } }
    var verdict: DrillVerdict? { showsResult ? question.verdict(on: answer) : nil }
    /// Tells one question on screen from the next.
    var number: String { "\(round.current) \(round.isReturn)" }

    /// The fact of the question before this one, where it helps with this one or at least does no harm.
    private(set) var receipt: String?

    /// Fast moves that finished by a moment, with the part of the one under way.
    func moves(at date: Date) -> Double {
        guard case .call(let call) = question else { return 0 }
        if isStill { return Double(stillMoves) }
        if let frozenTurns { return call.moves(at: CallQuestion.seconds(turns: max(frozenTurns, 0))) }
        return start.map { min(call.moves(at: date.timeIntervalSince($0)), Double(call.charge.moves + 1)) } ?? 0
    }

    /// Before the first fast move of a live question: 3, 2, 1. Nil once it has begun.
    func beat(at date: Date) -> Int? {
        guard case .call(let call) = question, !isStill, isAsking else { return nil }
        if let frozenTurns { return frozenTurns < 0 ? Int(-frozenTurns.rounded(.down)) : nil }
        guard let start, date < start else { return nil }
        return min(Int((start.timeIntervalSince(date) / Self.beatLength(call)).rounded(.up)), 3)
    }

    /// Seconds since the last fast move finished. The same for every one, whether it made the move ready or not. Nil before the first.
    func sinceLanding(at date: Date) -> Double? {
        guard case .call(let call) = question, isAsking else { return nil }
        let moves = moves(at: date), into = moves - moves.rounded(.down)
        return moves >= 1 ? into * CallQuestion.seconds(turns: Double(call.opponent.fast.turns)) : nil
    }

    // MARK: Answers

    func answer(_ answer: DrillAnswer?) {
        guard isAsking, ContinuousClock.now >= ignoresTapsUntil else { return }
        cancel()
        round.answer(answer)
        ignoreTaps(for: .milliseconds(350))
        guard round.isRight == true else { return showsResult = true }
        if case .call = question { floodScreen() } else { showsResult = true }
        moveOn()
    }

    /// The live pad: judged by the moment of the touch.
    func call(at date: Date) {
        guard case .call(let call) = question, !isStill, frozenTurns == nil, let start, date >= start else { return }
        answer(call.answer(at: date.timeIntervalSince(start)))
    }

    /// The still form: one more fast move.
    func addMove() {
        guard isAsking, case .call(let call) = question, ContinuousClock.now >= ignoresTapsUntil else { return }
        stillMoves += 1
        if stillMoves > call.charge.moves { answer(.call(after: stillMoves)) }
    }

    /// The still form: "It's ready".
    func callStill() { answer(.call(after: stillMoves)) }

    /// After a miss, or a right answer that waits.
    func next() {
        guard !isAsking, ContinuousClock.now >= ignoresTapsUntil else { return }
        goOn()
    }

    func end() {
        cancel()
        round.end()
    }

    // MARK: Pace

    /// The app left the foreground: nothing goes on without the player.
    func pause() {
        cancel()
        start = nil
    }

    /// A live question starts over, and so does the wait after an answer.
    func resume() {
        if isAsking {
            startClock()
        } else if round.isRight == true, !round.isOver {
            if !showsResult || flood == .full { (flood, showsResult) = (.drained, true) }
            moveOn()
        }
    }

    private func began() {
        let met = Set(round.given.flatMap(\.question.items))
        // One that is new is enough: half of the energies on the screen would look like a puzzle. A question that starts from an energy, or
        // asks about two moves, is a sum: it gives them until the counts are known.
        let isSum = switch question { case .nextThrow, .canThrow: true; default: false }
        let isNew = zip(question.charged, question.items).contains { _, item in
            isSum ? !mastery.isKnown(item, moves: gameMoves) : !met.contains(item) && !mastery.hasMet(item, moves: gameMoves)
        }
        movesWithEnergy = isNew ? question.charged : []
        (flood, floodWaves, showsResult, stillMoves) = (.none, false, false, 0)
        startClock()
    }

    private func startClock() {
        guard case .call(let call) = question, !isStill, frozenTurns == nil else { return }
        let lead = 3 * Self.beatLength(call)
        start = now().addingTimeInterval(lead)
        later(lead + call.secondsUntilLate) { $0.answer(.call(after: call.charge.moves + 1)) }
    }

    /// Of the three before a live question. Time to read its line, and less for the second.
    private static func beatLength(_ call: CallQuestion) -> Double { call.isAgain && !call.isAfterMiss ? 0.4 : 0.6 }

    private func moveOn() {
        guard !waitsForTap else { return }
        isMovingOn = true
        // Time to read what it says: one line, or two.
        var wait = question.verdict(on: answer).details.isEmpty ? 0.9 : 1.5
        if case .call = question { wait = 2.5 }
        later(wait) { $0.goOn() }
    }

    private func goOn() {
        cancel()
        let last = question
        withAnimation(hasMotion ? .snappy(duration: 0.3) : nil) {
            round.advance()
            receipt = round.isOver ? nil : last.receipt(before: question)
            if !round.isOver { began() }
        }
        ignoreTaps(for: .milliseconds(200))
    }

    /// The line comes down, the color runs out from it, a last wave runs through it, and it drains back to what is left over.
    private func floodScreen() {
        guard floods else { return showsResult = true }
        later(0.14) { $0.flood = .full }
        #if DEBUG
        if let held = Harness.flood {
            (showsResult, flood) = (held.isDraining, .full)
            return
        }
        #endif
        later(0.66) { $0.floodWaves = true }
        later(0.7) { $0.showsResult = true }
        later(1.25) { $0.flood = .drained }
    }

    private func later(_ seconds: Double, _ action: @escaping @MainActor (RoundRun) -> Void) {
        tasks.append(Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds), tolerance: .zero)
            if !Task.isCancelled, let self { action(self) }
        })
    }

    private func cancel() {
        for task in tasks { task.cancel() }
        tasks = []
        isMovingOn = false
    }

    private func ignoreTaps(for duration: Duration) { ignoresTapsUntil = .now + duration }
}
