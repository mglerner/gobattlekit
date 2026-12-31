@testable import BattleCore
import Foundation
import Testing

/// What is saved of rounds, and what their end says.
@Suite struct RoundRecordTests {
    private let today = Shipped.today

    private func right(_ question: DrillQuestion) -> DrillAnswer {
        if case .call(let call) = question { .call(after: call.charge.moves) } else { question.options.first(where: question.isRight)! }
    }

    private func wrong(_ question: DrillQuestion) -> DrillAnswer {
        if case .call = question { .call(after: 0) } else { question.options.first { !question.isRight($0) }! }
    }

    private func round(streak: Int = 0, isRematch: Bool = false) throws -> Round {
        var random = seeded(5)
        return try #require(Round(Shipped.roster(.great).nextTeam(Mastery(), on: today), streak: streak, isRematch: isRematch, using: &random))
    }

    /// Answers what is asked until the end, or until so many first answers were given.
    private func play(_ round: inout Round, until count: Int = 10, isRight: (Round) -> Bool = { _ in true }) {
        while !round.isOver, round.answered < count || round.isReturn {
            round.answer(isRight(round) ? right(round.question) : wrong(round.question))
            round.advance()
        }
    }

    /// Only the first answers to Read and Count raise. The others are in the round for practice.
    @Test func whatRaises() throws {
        let moves = try Shipped.moves.get()
        var data = UserData(), round = try round()
        play(&round)
        data.record(round, in: .great, moves: moves, on: today)
        let mastery = try #require(data.mastery)
        #expect(Set(mastery.items) == Set([0, 1, 2, 3, 5, 6].flatMap { round.slots[$0].question.items }) && mastery.items.count == 6)
        #expect(mastery.items.allSatisfy { mastery[$0]?.step == 1 && mastery.hasMet($0, moves: moves) } && mastery.streak == 10 && mastery.bestStreak == 10)
        #expect(data.flawlessLeagues == [.great])

        var again = try self.round(isRematch: true), other = UserData()
        play(&again)
        other.record(again, in: .great, moves: moves, on: today)
        #expect(other.mastery?.items == [] && other.mastery?.streak == 10)
    }

    /// A miss in any format is a miss of the count that was misjudged.
    @Test func whatAMissTakesAway() throws {
        let moves = try Shipped.moves.get()
        for slot in 0..<10 {
            for shows in [false, true] {
                var data = UserData(), round = try round()
                while !round.isOver {
                    let isMiss = round.current == slot
                    round.answer(isMiss ? shows ? nil : wrong(round.question) : right(round.question))
                    round.advance()
                }
                data.record(round, in: .great, moves: moves, on: today)
                let missed = data.mastery!.items.filter { data.mastery![$0]!.isMissed }
                let question = round.slots[slot].question, expected = question.misjudged(by: shows ? nil : wrong(question))
                #expect(Set(missed) == Set(expected) && !missed.isEmpty, "\(slot)")
                #expect(data.flawlessLeagues.isEmpty)
            }
        }
    }

    /// Right when it came back is no reason to call it known.
    @Test func aComebackDoesNotRaise() throws {
        let moves = try Shipped.moves.get()
        var data = UserData(), round = try round()
        play(&round) { $0.isReturn || $0.current != 1 }
        #expect(round.slots[1].outcome == .recovered && round.given.count == 11 && round.given.contains { $0.isReturn })
        data.record(round, in: .great, moves: moves, on: today)
        let item = round.slots[1].question.items[0]
        #expect(data.mastery?[item]?.isMissed == true && data.mastery?[item]?.step == 0)
    }

    /// Saved when the app goes to the background and again at the end: the same as saved once.
    @Test func savedInParts() throws {
        let moves = try Shipped.moves.get()
        var round = try round(streak: 3), parts = UserData()
        var saved = 0
        for count in [2, 2, 5, 10] {
            play(&round, until: count) { $0.isReturn || $0.current != 3 }
            parts.record(round, from: saved, in: .great, moves: moves, on: today)
            saved = round.given.count
        }
        var whole = UserData()
        whole.record(round, in: .great, moves: moves, on: today)
        #expect(parts == whole && round.isOver && saved == 11)
        let before = parts
        parts.record(round, from: saved, in: .great, moves: moves, on: today.adding(9))
        #expect(parts == before)
        var nothing = UserData()
        nothing.record(try self.round(), in: .great, moves: moves, on: today)
        #expect(nothing == UserData())
    }

    @Test func reports() throws {
        let moves = try Shipped.moves.get(), rankings = try Shipped.rankings(.great)
        func report(_ round: Round, _ before: UserData, on day: PracticeDay) -> (RoundReport, UserData) {
            var after = before
            after.record(round, in: .great, moves: moves, on: day)
            return (RoundReport(round, in: .great, before: before, after: after, rankings: rankings, moves: moves), after)
        }
        var first = try round()
        play(&first)
        let (one, afterOne) = report(first, UserData(), on: today)
        #expect(one.wallText == "3 new tiles." && one.wallDetail == "Get their counts right on two days to fill them.")
        #expect(one.records == ["Longest run yet: 10", "First 10 of 10 in Great League"])
        #expect(one.before.tiles.allSatisfy { $0.standing == .notMet } && one.after.tiles.count { $0.standing == .met } >= 3)

        // The same again is neither new nor a record, and a shorter run is none either.
        let (two, afterTwo) = report(first, afterOne, on: today.adding(1))
        #expect(two.wallText?.contains("new") == false && two.wallText?.hasPrefix("You have met ") == true && two.records.isEmpty)
        #expect(afterTwo.flawlessLeagues == [.great])

        var early = try round()
        play(&early, until: 2)
        early.end()
        let (three, _) = report(early, UserData(), on: today)
        #expect(three.wallText == "1 new tile." && three.records.isEmpty)

        var random = seeded(3)
        var timing = Round.timing(try Shipped.timingMoves(), using: &random)
        play(&timing)
        let (four, _) = report(timing, UserData(), on: today)
        #expect(four.wallText == nil && four.records == ["Longest run yet: 10"])
        var counts = try #require(Round.counts(Shipped.roster(.great), using: &random))
        play(&counts) { _ in false }
        let (five, afterFive) = report(counts, UserData(), on: today)
        #expect(five.wallText == "\(five.after.newCount(since: five.before)) new tiles." && five.after.newCount(since: five.before) >= 10 && five.records.isEmpty && afterFive.flawlessLeagues.isEmpty)
    }

    @Test func leagues() {
        #expect(League.allCases.map { PracticeQuiz.moveCount($0).league } == League.allCases)
        #expect(PracticeQuiz.timing.league == nil && PracticeQuiz.types.league == nil)
    }
}
