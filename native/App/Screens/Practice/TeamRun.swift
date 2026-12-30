import BattleCore
import Foundation
import Observation
import SwiftUI

/// What rounds against a team leave behind until the app is closed. Nothing of it is saved yet.
@MainActor @Observable
final class TeamMemory {
    /// Right the first time, in a row, over all rounds.
    var streak = 0
    fileprivate var met: Set<DrillItem> = []
    private var played: [League: Set<SpeciesID>] = [:]
    /// The questions as the Practice tab read them, so that a round opens without a wait.
    @ObservationIgnored var quizzes: Quizzes?

    func team(_ roster: Roster) -> [Opponent] { roster.nextTeam(after: played[roster.league] ?? []) }

    /// Call when a round is over in which something was answered.
    func didPlay(_ round: Round, in league: League) {
        let team = round.team.map(\.id)
        // All were played, and this team was the first again.
        if let before = played[league], !before.isDisjoint(with: team) { played[league] = [] }
        played[league, default: []].formUnion(team)
    }
}

/// One round on screen. The questions and the score are BattleCore's; this adds the pace.
@MainActor @Observable
final class TeamRun {
    /// The color that fills the screen after a right call.
    enum Flood { case none, full, drained }

    private(set) var round: Round
    /// The energies of the moves are given, because this pair was not asked before.
    private(set) var showsFacts = false
    /// When the first fast move of a live question begins. Nil while the app is in the background.
    private(set) var start: Date?
    /// Fast moves so far in the still form of a live question.
    private(set) var stillMoves = 0
    private(set) var flood = Flood.none
    /// The next question will come by itself.
    private(set) var isMovingOn = false

    /// The view sets both from the system's settings.
    @ObservationIgnored var isStill = false
    @ObservationIgnored var waitsForTap = false

    @ObservationIgnored private let memory: TeamMemory
    /// The time, unless a picture needs a moment of it.
    @ObservationIgnored private let now: () -> Date
    /// Holds a live question at so many turns.
    @ObservationIgnored let frozenTurns: Double?
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var ignoresTapsUntil = ContinuousClock.now

    init(_ round: Round, memory: TeamMemory, frozenTurns: Double? = nil, now: @escaping () -> Date = { .now }) {
        (self.round, self.memory, self.frozenTurns, self.now) = (round, memory, frozenTurns, now)
        began()
    }

    var question: DrillQuestion { round.question }
    var isAsking: Bool { round.phase == .asking }
    /// The player's answer, once there is one. Nil also after "Show me".
    var answer: DrillAnswer? { if case .answered(let answer) = round.phase { answer } else { nil } }
    var verdict: DrillVerdict? { isAsking ? nil : question.verdict(on: answer) }
    /// Tells one question on screen from the next.
    var number: String { "\(round.current) \(round.isReturn)" }

    /// The fact of the question before this one.
    private(set) var receipt: String?

    /// Fast moves that finished by a moment, with the part of the one under way.
    func moves(at date: Date) -> Double {
        guard case .call(let call) = question else { return 0 }
        if isStill { return Double(stillMoves) }
        if let frozenTurns { return call.moves(at: CallQuestion.seconds(turns: frozenTurns)) }
        return start.map { min(call.moves(at: date.timeIntervalSince($0)), Double(call.charge.moves + 1)) } ?? 0
    }

    // MARK: Answers

    func answer(_ answer: DrillAnswer?) {
        guard isAsking, ContinuousClock.now >= ignoresTapsUntil else { return }
        cancel()
        round.answer(answer)
        memory.streak = round.streak
        memory.met.insert(question.item)
        ignoreTaps(for: .milliseconds(350))
        guard round.isRight == true else { return }
        if case .call = question { floodScreen() }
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
            if flood == .full { flood = .drained }
            moveOn()
        }
    }

    private func began() {
        // What was asked before is known to have been met, also in this round.
        showsFacts = !memory.met.contains(question.item)
        (flood, stillMoves) = (.none, 0)
        startClock()
    }

    private func startClock() {
        guard case .call(let call) = question, !isStill, frozenTurns == nil else { return }
        // Time to read the line, and less for the second.
        let lead = call.isAgain && !call.isAfterMiss ? 0.9 : 1.6
        start = now().addingTimeInterval(lead)
        later(lead + call.secondsUntilLate) { $0.answer(.call(after: call.charge.moves + 1)) }
    }

    private func moveOn() {
        guard !waitsForTap else { return }
        isMovingOn = true
        var wait = 0.65
        if case .call = question { wait = isStill ? 1.3 : 2 }
        later(wait) { $0.goOn() }
    }

    private func goOn() {
        cancel()
        let receipt = question.receipt
        withAnimation(hasMotion ? .snappy(duration: 0.3) : nil) {
            self.receipt = receipt
            round.advance()
            if !round.isOver { began() }
        }
        ignoreTaps(for: .milliseconds(200))
    }

    private func floodScreen() {
        // The line comes down first.
        later(0.12) { $0.flood = .full }
        #if DEBUG
        if Harness.quizSteps.last == "flood" { return }
        #endif
        later(1.05) { $0.flood = .drained }
    }

    private func later(_ seconds: Double, _ action: @escaping @MainActor (TeamRun) -> Void) {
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
