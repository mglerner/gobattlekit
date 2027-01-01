@testable import BattleCore
import Foundation
import Testing

/// Moves by id: fast ones as (gain, turns), charged ones by their cost.
func masteryMoves(fast: [String: (Int, Int)], charged: [String: Int]) throws -> Moves {
    let list: [[String: Any]] = fast.map { ["moveId": $0, "name": $0, "energyGain": $1.0, "turns": $1.1] }
        + charged.map { ["moveId": $0, "name": $0, "energyGain": 0, "energy": $1] }
    return try #require(Moves(gamemaster: JSONSerialization.data(withJSONObject: ["moves": list])))
}

private func day(_ text: String) -> PracticeDay { PracticeDay(text)! }

@Suite struct PracticeDayTests {
    private func calendar(_ zone: String, _ identifier: Calendar.Identifier = .gregorian) -> Calendar {
        var calendar = Calendar(identifier: identifier)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    private func date(_ text: String) throws -> Date { try Date(text, strategy: .iso8601) }

    @Test func aDayEndsAtMidnightWhereTheUserIs() throws {
        let newYork = calendar("America/New_York")
        #expect(try PracticeDay(date("2026-12-31T04:59:59Z"), in: newYork).text == "2026-12-30")
        #expect(try PracticeDay(date("2026-12-31T05:00:00Z"), in: newYork).text == "2026-12-31")
        // One moment, two days.
        let moment = try date("2026-06-30T20:00:00Z")
        #expect(PracticeDay(moment, in: newYork).text == "2026-06-30")
        #expect(PracticeDay(moment, in: calendar("Asia/Tokyo")).text == "2026-07-01")
        #expect(PracticeDay(moment, in: calendar("Pacific/Kiritimati")).text == "2026-07-01")
    }

    /// The days of 23 and 25 hours are days like others.
    @Test func summerTime() throws {
        let newYork = calendar("America/New_York")
        for (start, end) in [("2026-03-08T05:00:00Z", "2026-03-09T03:59:59Z"), ("2026-11-01T04:00:00Z", "2026-11-02T04:59:59Z")] {
            let first = try PracticeDay(date(start), in: newYork), last = try PracticeDay(date(end), in: newYork)
            #expect(first == last)
            #expect(try PracticeDay(date(end) + 1, in: newYork) == first.adding(1))
            #expect(try PracticeDay(date(start) - 1, in: newYork) == first.adding(-1))
        }
    }

    @Test func otherCalendarsGiveTheSameDay() throws {
        let moment = try date("2026-12-30T12:00:00Z")
        for identifier in [Calendar.Identifier.buddhist, .japanese, .islamicUmmAlQura, .hebrew] {
            #expect(PracticeDay(moment, in: calendar("UTC", identifier)).text == "2026-12-30")
        }
    }

    @Test func arithmeticAndText() throws {
        #expect(day("2026-12-30").adding(3) == day("2027-01-02") && day("2028-02-28").adding(1).text == "2028-02-29")
        #expect(day("2027-01-02").days(since: day("2026-12-30")) == 3 && day("2026-12-30") < day("2027-01-02"))
        #expect(day("1970-01-01").adding(-1).text == "1969-12-31")
        for bad in ["", "2026-12-32", "2027-02-29", "2026-1-02", "2026-13-01", "2026-12-30T", "20261230", "-026-12-30", "+026-12-30", "2026-12-3x"] {
            #expect(PracticeDay(bad) == nil, "\(bad)")
        }
        #expect(try String(decoding: JSONEncoder().encode([day("2026-12-30")]), as: UTF8.self) == #"["2026-12-30"]"#)
    }
}

@Suite struct MasteryItemTests {
    @Test func keys() throws {
        let items: [(MasteryItem?, String)] = [
            (.count(fast: "BUBBLE", charged: "PLAY_ROUGH"), "count/BUBBLE/PLAY_ROUGH"),
            (.timing(yours: 3, theirs: 2), "timing/3/2"),
            (.read(.dragon, into: [.fairy]), "read/dragon/fairy"),
            (.read(.water, into: [.ground, .fire]), "read/water/fire+ground"),
        ]
        for (item, key) in items {
            let item = try #require(item)
            #expect(item.key == key && MasteryItem(key: key) == item)
            let bytes = try JSONEncoder().encode([item])
            #expect(try JSONDecoder().decode([MasteryItem].self, from: bytes) == [item])
        }
        #expect(MasteryItem.timing(yours: 3, theirs: 2) != .timing(yours: 2, theirs: 3))
        #expect(MasteryItem.read(.ice, into: [.water, .ground]) == .read(.ice, into: [.ground, .water]))
        #expect(MasteryItem.read(.ice, into: []) == nil && MasteryItem.read(.ice, into: [.fire, .water, .bug]) == nil)
        #expect(items.compactMap(\.0).shuffled().sorted().map(\.key) == items.map(\.1).sorted())
    }

    @Test(arguments: ["", "count/BUBBLE", "count//X", "count/A/B/C", "timing/3/x", "timing/0/2", "timing/03/2", "read/dragon/none",
                      "read/dragon/water+fire", "read/dragon/fire+fire", "read/dragon/bug+fire+water", "read/nothing/fire", "flip/A/B"])
    func notAKey(_ key: String) { #expect(MasteryItem(key: key) == nil) }
}

@Suite struct MasteryTests {
    private let item = MasteryItem.count(fast: "F", charged: "C")
    private let start = day("2026-12-30")
    private func moves(gain: Int = 10, turns: Int = 3, cost: Int = 50) throws -> Moves {
        try masteryMoves(fast: ["F": (gain, turns), "G": (7, 2)], charged: ["C": cost, "D": 40, "FREE": 0])
    }

    /// Answers on days counted from `start`.
    private func mastery(_ answers: [(Int, Bool)], _ moves: Moves) -> Mastery {
        var mastery = Mastery()
        for (day, isRight) in answers { mastery.record(item, isRight: isRight, as: .firstAsk, moves: moves, on: start.adding(day)) }
        return mastery
    }

    @Test func steps() throws {
        let moves = try moves()
        var mastery = Mastery(), today = start
        #expect(mastery.isDue(item, moves: moves, on: today) && mastery[item] == nil)
        for (step, days) in [(1, 1), (2, 3), (3, 7), (4, 16), (5, 35), (5, 35)] {
            #expect(mastery.isDue(item, moves: moves, on: today))
            mastery.record(item, isRight: true, as: .firstAsk, moves: moves, on: today)
            let entry = try #require(mastery[item])
            #expect(entry.step == step && entry.due == today.adding(days))
            // Not again today, nor on any day before it is due.
            for early in 0..<days {
                #expect(!mastery.isDue(item, moves: moves, on: today.adding(early)))
                var copy = mastery
                copy.record(item, isRight: true, as: .firstAsk, moves: moves, on: today.adding(early))
                #expect(copy[item]?.step == step && copy[item]?.due == entry.due)
            }
            today = entry.due
        }
        // Later than due is as good.
        mastery = self.mastery([(0, true), (100, true)], moves)
        #expect(mastery[item]?.step == 2 && mastery[item]?.due == start.adding(103))
    }

    @Test func knownIsRightOnTwoDaysAndNotMissedSince() throws {
        let moves = try moves()
        let cases: [([(Int, Bool)], Bool)] = [
            ([], false), ([(0, true)], false), ([(0, true), (0, true)], false), ([(0, true), (1, true)], true), ([(0, true), (9, true)], true),
            ([(0, true), (1, true), (1, false)], false), ([(0, true), (1, true), (2, false), (3, true)], false),
            ([(0, true), (1, true), (2, false), (3, true), (4, true)], true),
            // Right later on the day of the miss is a day.
            ([(0, false), (0, true)], false), ([(0, false), (0, true), (1, true)], true), ([(0, true), (0, false), (1, true)], false),
        ]
        for (answers, isKnown) in cases { #expect(mastery(answers, moves).isKnown(item, moves: moves) == isKnown, "\(answers)") }
    }

    @Test func aMissSendsItBack() throws {
        let moves = try moves()
        var mastery = mastery([(0, true), (1, true), (4, true), (11, true), (12, false)], moves)
        #expect(mastery[item] == .init(step: 0, due: start.adding(13), rightDays: [], isMissed: true, numbers: .init(gain: 10, cost: 50, turns: 3)))
        // Right on the same day is no longer missed, but does not rise.
        mastery.record(item, isRight: true, as: .firstAsk, moves: moves, on: start.adding(12))
        #expect(mastery[item]?.step == 0 && mastery[item]?.isMissed == false && mastery[item]?.due == start.adding(13))
        mastery.record(item, isRight: true, as: .firstAsk, moves: moves, on: start.adding(13))
        #expect(mastery[item]?.step == 1 && mastery.isKnown(item, moves: moves))
    }

    @Test func onlyAFirstAskAndAFirstCallRaise() throws {
        let moves = try moves(), learned = mastery([(0, true), (1, true)], moves)
        #expect(AnswerContext.allCases.filter(\.canRaise) == [.firstAsk, .callIt])
        for context in AnswerContext.allCases where !context.canRaise {
            var mastery = learned
            mastery.record(item, isRight: true, as: context, moves: moves, on: start.adding(20))
            #expect(mastery == learned)
            mastery.record(item, isRight: false, as: context, moves: moves, on: start.adding(20))
            #expect(mastery[item]?.isMissed == true && !mastery.isKnown(item, moves: moves))
            let missed = mastery
            mastery.record(item, isRight: true, as: context, moves: moves, on: start.adding(21))
            #expect(mastery == missed)
            var new = Mastery()
            new.record(item, isRight: true, as: context, moves: moves, on: start)
            #expect(new == Mastery())
            new.record(item, isRight: false, as: context, moves: moves, on: start)
            #expect(new[item]?.isMissed == true)
        }
    }

    @Test func newNumbersTakeKnownAwayAtOnce() throws {
        let old = try moves(), learned = mastery([(0, true), (1, true), (4, true)], old), today = start.adding(5)
        for new in try [moves(gain: 9), moves(turns: 4), moves(cost: 55), masteryMoves(fast: [:], charged: ["C": 50])] {
            #expect(learned.isKnown(item, moves: old) && !learned.isKnown(item, moves: new))
            #expect(!learned.isDue(item, moves: old, on: today) && learned.isDue(item, moves: new, on: today))
        }
        // It is learned from the start again.
        let new = try moves(cost: 55)
        var again = learned
        again.record(item, isRight: true, as: .firstAsk, moves: new, on: today)
        #expect(again[item] == .init(step: 1, due: today.adding(1), rightDays: [today], isMissed: false, numbers: .init(gain: 10, cost: 55, turns: 3)))
        #expect(!again.isKnown(item, moves: old) && !again.isKnown(item, moves: new))
    }

    @Test func whatCannotBeCountedIsNotKept() throws {
        let moves = try moves()
        var mastery = Mastery()
        for charged in ["NONE", "FREE"] { mastery.record(.count(fast: "F", charged: charged), isRight: false, as: .firstAsk, moves: moves, on: start) }
        #expect(mastery == Mastery())
        mastery.record(.timing(yours: 3, theirs: 2), isRight: true, as: .firstAsk, moves: moves, on: start)
        #expect(mastery.items.map(\.key) == ["timing/3/2"] && mastery[mastery.items[0]]?.numbers == nil)
    }

    /// A phone whose clock ran years ahead must not keep an item from being asked, nor give a second day for free.
    @Test func aClockThatIsSetBack() throws {
        let moves = try moves()
        var mastery = mastery([(3000, true)], moves)
        #expect(mastery.isDue(item, moves: moves, on: start))
        mastery.record(item, isRight: true, as: .firstAsk, moves: moves, on: start)
        #expect(mastery[item]?.step == 1 && mastery[item]?.rightDays == [start] && mastery[item]?.due == start.adding(1))
        #expect(!mastery.isDue(item, moves: moves, on: start) && !mastery.isKnown(item, moves: moves))
        mastery.record(item, isRight: true, as: .firstAsk, moves: moves, on: start.adding(1))
        #expect(mastery[item]?.step == 2 && mastery.isKnown(item, moves: moves))

        // What was known stays so.
        mastery = self.mastery([(3000, true), (3001, true), (0, true)], moves)
        #expect(mastery.isKnown(item, moves: moves) && mastery[item]?.step == 2 && mastery[item]?.due == start.adding(3))
        // A miss with the wrong clock is made good on the first right day.
        mastery = self.mastery([(3000, false)], moves)
        #expect(mastery.isDue(item, moves: moves, on: start))
        mastery.record(item, isRight: true, as: .firstAsk, moves: moves, on: start)
        #expect(mastery[item]?.step == 1 && mastery[item]?.isMissed == false)
    }

    /// Back over the date line: the same day comes twice and counts once.
    @Test func aFlightToTheWest() throws {
        let moves = try moves(), learned = mastery([(5, true)], moves)
        var mastery = learned
        for day in [4, 5] {
            #expect(!mastery.isDue(item, moves: moves, on: start.adding(day)))
            mastery.record(item, isRight: true, as: .firstAsk, moves: moves, on: start.adding(day))
            #expect(mastery == learned)
        }
        mastery.record(item, isRight: true, as: .firstAsk, moves: moves, on: start.adding(6))
        #expect(mastery.isKnown(item, moves: moves))
    }

    @Test func mostDueFirst() throws {
        let moves = try moves()
        let items = [("F", "C"), ("F", "D"), ("G", "C"), ("G", "D")].map { MasteryItem.count(fast: $0, charged: $1) }
        var mastery = Mastery()
        #expect(mastery.byDue(items, moves: moves, on: start) == items)
        for (item, day) in [(items[0], 9), (items[1], 5), (items[3], 2)] {
            mastery.record(item, isRight: false, as: .firstAsk, moves: moves, on: start.adding(day))
        }
        #expect(mastery.byDue(items, moves: moves, on: start.adding(9)) == [items[3], items[1], items[2], items[0]])
    }

    @Test func streaks() {
        var mastery = Mastery()
        #expect(mastery.longestRunText(4) == nil && mastery.longestRunText(5) == "Best yet: 5 in a row")
        mastery.recordStreak(3, longest: 14)
        #expect(mastery.streak == 3 && mastery.bestStreak == 14)
        #expect(mastery.longestRunText(14) == nil && mastery.longestRunText(15) == "Best yet: 15 in a row")
        mastery.recordStreak(0, longest: 6)
        #expect(mastery.streak == 0 && mastery.bestStreak == 14)
    }

    // MARK: Saving

    @Test func savedText() throws {
        let moves = try moves()
        var mastery = mastery([(0, true), (1, true)], moves)
        mastery.record(try #require(.read(.ice, into: [.water, .bug])), isRight: false, as: .rematch, moves: moves, on: start)
        mastery.recordStreak(2, longest: 7)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let bytes = try encoder.encode(mastery)
        #expect(String(decoding: bytes, as: UTF8.self) == #"{"bestStreak":7,"items":["#
            + #"{"cost":50,"due":"2027-01-03","gain":10,"item":"count/F/C","right":["2026-12-30","2026-12-31"],"step":2,"turns":3},"#
            + #"{"due":"2026-12-31","item":"read/ice/bug+water","missed":true,"right":[],"step":0}],"streak":2}"#)
        #expect(try JSONDecoder().decode(Mastery.self, from: bytes) == mastery)
    }

    /// The order of the answers, and so that of the dictionary, is not in the file.
    @Test func orderDoesNotShow() throws {
        let moves = try quizMoves()
        let items = moves.fast.keys.sorted().prefix(40).map { MasteryItem.count(fast: $0, charged: "PLAY_ROUGH") }
        func saved(_ items: [MasteryItem]) throws -> Data {
            var mastery = Mastery()
            for item in items { mastery.record(item, isRight: true, as: .firstAsk, moves: moves, on: start) }
            #expect(mastery.items == mastery.items.sorted())
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            return try encoder.encode(mastery)
        }
        let first = try saved(Array(items))
        for _ in 0..<5 { #expect(try saved(items.shuffled()) == first) }
    }

    @Test func oneBadItemIsDroppedAlone() throws {
        let good = #"{"item":"count/F/C","step":2,"due":"2027-01-03","right":["2026-12-30","2026-12-31"],"gain":10,"cost":50,"turns":3,"new":{"a":1}}"#
        let bad = [
            #"{"item":"count/F/D","step":2,"due":"2027-01-03","right":[],"gain":10,"cost":40}"#,
            #"{"item":"timing/3/2","step":6,"due":"2027-01-03","right":[]}"#, #"{"item":"timing/3/2","step":-1,"due":"2027-01-03","right":[]}"#,
            #"{"item":"timing/3/2","step":"1","due":"2027-01-03","right":[]}"#, #"{"item":"timing/3/2","step":1,"due":"2027-02-30","right":[]}"#,
            #"{"item":"timing/3/2","step":1,"due":"2027-01-03","right":["soon"]}"#, #"{"item":"timing/3/2","step":1,"right":[]}"#,
            #"{"item":"flip/3/2","step":1,"due":"2027-01-03","right":[]}"#, "null", "7", "[]", #""text""#,
        ]
        let last = #"{"item":"timing/2/3","step":0,"due":"2027-01-01","right":[],"missed":true}"#
        let text = #"{"version":9,"items":["# + ([good] + bad + [last]).joined(separator: ",") + #"],"streak":2,"bestStreak":14,"later":[1]}"#
        let mastery = try JSONDecoder().decode(Mastery.self, from: Data(text.utf8))
        #expect(mastery.items.map(\.key) == ["count/F/C", "timing/2/3"])
        #expect(mastery.streak == 2 && mastery.bestStreak == 14)
        #expect(try mastery.isKnown(item, moves: moves()) && mastery[.timing(yours: 2, theirs: 3)]?.isMissed == true)
    }

    /// It is one field of a file with all the user's data, which must still open.
    @Test func damageNeverThrows() throws {
        struct File: Decodable { let mastery: Mastery?, other: Int }
        for text in ["7", "[]", #""x""#, "{}", #"{"items":3,"streak":"a","bestStreak":null}"#, #"{"items":{}}"#, #"{"streak":-4}"#] {
            let file = try JSONDecoder().decode(File.self, from: Data(#"{"mastery":\#(text),"other":1}"#.utf8))
            #expect(file.mastery == Mastery() && file.other == 1, "\(text)")
        }
        #expect(try JSONDecoder().decode(File.self, from: Data(#"{"other":1}"#.utf8)).mastery == nil)
    }
}

@Suite struct MasteryMigrationTests {
    /// Written by schema version 2.
    private static let version2 = #"""
        {"data":{"imported":[],"manual":[],"practiceHistory":{"records":{
          "move_count_great":{"best":{"percent":80,"questions":10},"bestStreak":9,"lastPlayed":820000000.5,"misses":[
            {"count":2,"item":{"ids":["azumarill","BUBBLE","PLAY_ROUGH"],"kind":"firstCharge"}},
            {"count":1,"item":{"ids":["azumarill","BUBBLE","ICE_BEAM"],"kind":"chargeSequence"}},
            {"count":1,"item":{"ids":["azumarill","BUBBLE","NO_SUCH_MOVE"],"kind":"firstCharge"}},
            {"count":1,"item":{"ids":["azumarill","BUBBLE","TRANSFORM"],"kind":"firstCharge"}},
            {"count":1,"item":{"ids":["BUBBLE"],"kind":"firstCharge"}}],"sessions":3},
          "move_count_ultra":{"bestStreak":2,"lastPlayed":820000000,"misses":[
            {"count":1,"item":{"ids":["marill","BUBBLE","PLAY_ROUGH"],"kind":"firstCharge"}}],"sessions":1},
          "timing":{"bestStreak":17,"lastPlayed":820000000,"misses":[
            {"count":1,"item":{"ids":["DRAGON_TAIL","MUD_SHOT"],"kind":"timing"}},
            {"count":1,"item":{"ids":["MUD_SHOT","DRAGON_TAIL"],"kind":"timing"}},
            {"count":1,"item":{"ids":["MUD_SHOT","GONE"],"kind":"timing"}}],"sessions":2},
          "type":{"bestStreak":5,"lastPlayed":820000000,"misses":[
            {"count":1,"item":{"ids":["dragon","fairy"],"kind":"typeEffectiveness"}},
            {"count":1,"item":{"ids":["fire","flying"],"kind":"typeEffectiveness"}},
            {"count":1,"item":{"ids":["fire","none"],"kind":"typeEffectiveness"}}],"sessions":1}}},
         "preferences":{"bestBuddy":false,"selectedLeague":"great","showGeneratedTargets":true,"skippedIntros":[]},
         "prunedTargets":[],"targets":[],"unreadableTargets":[]},
         "format":"gobattlekit-user-data","schemaVersion":2}
        """#

    @Test func missesOfAllFourKinds() async throws {
        let container = try Container()
        try container.write(Data(Self.version2.utf8), to: container.storeFile)
        let store = container.store()
        let history = try #require(try await store.load().practiceHistory)
        #expect(try await store.opening() == .normal)
        #expect(PracticeQuiz.allCases.map { history[$0]?.misses.count ?? 0 } == [5, 1, 0, 3, 3])

        let moves = try quizMoves(), today = day("2026-12-30")
        let turns = try ["DRAGON_TAIL", "MUD_SHOT"].map { try #require(moves.fast[$0]).turns }
        #expect(turns == [3, 2])
        // The golden gamemaster has no types. Here Fairy alone is a real typing, and Flying alone is not.
        let species = try #require(SpeciesTable(gamemaster: Data(#"""
            {"pokemon":[{"speciesId":"clefable","speciesName":"Clefable","types":["fairy","none"],"baseStats":{"atk":178,"def":162,"hp":216}},
                        {"speciesId":"altaria","speciesName":"Altaria","types":["dragon","flying"],"baseStats":{"atk":141,"def":201,"hp":181}}]}
            """#.utf8)))
        let typed = try #require(Rankings(Data(#"[{"speciesId":"altaria","rating":700},{"speciesId":"clefable","rating":690}]"#.utf8), species: species))
        #expect(typed.top.map(\.types) == [[.dragon, .flying], [.fairy]])
        let rankings = try [quizRankings("great"), quizRankings("ultra"), quizRankings("master"), typed]

        let mastery = Mastery(migrating: history, moves: moves, rankings: rankings, on: today)
        #expect(mastery.items.map(\.key) == ["count/BUBBLE/PLAY_ROUGH", "read/dragon/fairy", "timing/2/3", "timing/3/2"])
        for item in mastery.items {
            #expect(mastery[item]?.isMissed == true && mastery[item]?.step == 0 && mastery.isDue(item, moves: moves, on: today))
            #expect(!mastery.isKnown(item, moves: moves))
        }
        #expect(mastery[.count(fast: "BUBBLE", charged: "PLAY_ROUGH")]?.numbers == .init(gain: 11, cost: 60, turns: moves.fast["BUBBLE"]!.turns))
        #expect(mastery.bestStreak == 17 && mastery.streak == 0)
        #expect(Mastery(migrating: history, moves: moves, rankings: rankings.reversed(), on: today) == mastery)
        #expect(try JSONDecoder().decode(Mastery.self, from: JSONEncoder().encode(mastery)) == mastery)

        // Right on the first day it rises like a new one.
        var next = mastery
        next.record(.timing(yours: 3, theirs: 2), isRight: true, as: .firstAsk, moves: moves, on: today)
        #expect(next[.timing(yours: 3, theirs: 2)]?.step == 1)
        // A pair that no ranked Pokemon has is asked by no one.
        #expect(Mastery(migrating: history, moves: moves, rankings: [], on: today).items.map(\.key) == ["timing/2/3", "timing/3/2"])
    }

    /// The file of version 2 as the app opens it: taken over once, saved as version 3, and nothing else in it lost.
    @Test func anOldFileIsTakenOverOnce() async throws {
        let container = try Container()
        try container.write(Data(Self.version2.utf8), to: container.storeFile)
        let store = container.store(), old = try await store.load()
        #expect(old.hasOldHistory && old.mastery == nil && old.flawlessLeagues.isEmpty && !old.preferences.waitsAfterAnswer)
        let moves = try Shipped.moves.get(), rankings = try League.allCases.map(Shipped.rankings), today = Shipped.today
        try await store.update { $0.takeOverHistory(moves: moves, rankings: rankings, on: today) }

        let new = try await container.store().load()
        #expect(new.mastery?.items.map(\.key) == ["count/BUBBLE/PLAY_ROUGH", "read/dragon/fairy", "timing/2/3", "timing/3/2"])
        #expect(new.mastery?.bestStreak == 17 && !new.hasOldHistory && new.practiceHistory == old.practiceHistory)
        #expect(try String(decoding: Data(contentsOf: container.storeFile), as: UTF8.self).contains(#""schemaVersion":5"#))
        #expect(try Data(contentsOf: container.previousFile) == Data(Self.version2.utf8))
        var rest = new
        rest.practiceHistory = old.practiceHistory
        #expect(rest.preferences == old.preferences && rest.imported == old.imported && rest.targets == old.targets)

        // Later answers are not overwritten by a second time.
        try await store.update { $0.takeOverHistory(moves: moves, rankings: rankings, on: today.adding(5)) }
        #expect(try await store.load() == new)

        // A backup of version 2 replaces everything, and is taken over in turn.
        try await store.importBackup(Data(Self.version2.utf8))
        #expect(try await store.load().hasOldHistory)
        // Without a history there is nothing to do.
        var empty = UserData()
        empty.takeOverHistory(moves: moves, rankings: rankings, on: today)
        #expect(empty == UserData())
    }

    @Test func nothingToMigrate() throws {
        #expect(try Mastery(migrating: PracticeHistory(), moves: quizMoves(), rankings: [], on: day("2026-12-30")) == Mastery())
    }
}
