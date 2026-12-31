@testable import BattleCore
import Foundation
import Testing

@Suite struct TeamPickerTests {
    private let today = PracticeDay("2026-12-30")!

    /// Fast moves F1 (1 turn), F2 and F3 of 10 energy, S2 of 7. Charged moves are named by their cost.
    private func moves() throws -> Moves {
        try masteryMoves(fast: ["F1": (10, 1), "F2": (10, 2), "F3": (10, 3), "S2": (7, 2), "T2": (8, 2)],
                         charged: ["C35": 35, "C40": 40, "C45": 45, "C50": 50, "D50": 50, "C55": 55, "C60": 60, "C70": 70, "FREE": 0])
    }

    /// Best first: id, then moveset.
    private func rankings(_ list: [(String, String)], types: [PokemonType] = [.water]) throws -> Rankings {
        let entries = list.map { ["speciesId": $0.0, "rating": 700, "moveset": $0.1.split(separator: " ").map(String.init)] as [String: Any] }
        let pokemon = list.map { ["speciesId": $0.0, "speciesName": $0.0, "types": types.map(\.rawValue), "baseStats": ["atk": 1, "def": 1, "hp": 1]] as [String: Any] }
        let species = try #require(SpeciesTable(gamemaster: JSONSerialization.data(withJSONObject: ["pokemon": pokemon])))
        return try #require(Rankings(JSONSerialization.data(withJSONObject: entries), species: species))
    }

    private func picker(_ list: [(String, String)], changing: Set<String> = []) throws -> TeamPicker? {
        try TeamPicker(rankings: rankings(list), moves: moves()) { changing.contains($0.rawValue) }
    }

    private func team(_ list: [(String, String)], changing: Set<String> = []) throws -> [String]? {
        try picker(list, changing: changing)?.nextTeam(Mastery(), on: today).map(\.id.rawValue)
    }

    @Test func theHighestRankedThree() throws {
        #expect(try team([("a", "F2 C45 C60"), ("b", "F3 C35 C70"), ("c", "S2 C40 C60"), ("d", "F2 C35 C70")]) == ["a", "b", "c"])
        #expect(try team([("a", "F2 C45 C60"), ("b", "F3 C35 C70")]) == nil)
    }

    /// Who can only be first goes there, and a lower one comes in if none of the three can be last.
    @Test func places() throws {
        let good = [("a", "S2 C40 C60"), ("b", "S2 C35 C70")]
        // Not last: equal cost, equal count, one charged move, an unknown one, a 1-turn move, a form change.
        for odd in ["F2 C50 D50", "F2 C35 C40", "F2 C45", "F2 C45 none", "F2 C45 GONE", "F1 C45 C60"] {
            #expect(try team([("a", "S2 C50 D50"), ("b", odd), ("c", "S2 C35 C60")])?.last == "c", "\(odd)")
            #expect(try team([("a", "S2 C50 D50"), ("b", odd), ("c", "F1 C45 C70")]) == nil, "\(odd)")
        }
        #expect(try team(good + [("c", "F3 C45 C60")], changing: ["c"]) == ["a", "c", "b"])
        #expect(try team(good + [("c", "F3 C45 C60")], changing: ["a", "b", "c"]) == nil)
        // Not second: nothing is left over, or Aegislash.
        #expect(try team([("a", "S2 C40 C60"), ("exact", "F2 C40 C60"), ("c", "S2 C45 C60")]) == ["a", "c", "exact"])
        #expect(try team([("aegislash_shield", "S2 C40 C60"), ("aegislash_blade", "T2 C40 C70"), ("c", "S2 C35 C70")], changing: ["aegislash_shield", "aegislash_blade"]) == nil)
        // Not at all: nothing to count, or no types.
        #expect(try team(good + [("c", "F2 FREE"), ("d", "GONE C45"), ("e", ""), ("f", "F3 C45 C60")])?.contains("f") == true)
        #expect(try TeamPicker(rankings: rankings(good + [("c", "F3 C45 C60")], types: []), moves: moves()) { _ in false } == nil)
    }

    @Test func shadowsWithTheSameMovesCountOnce() throws {
        let rest = [("b", "F3 C35 C70"), ("c", "S2 C40 C60")]
        #expect(try team([("a_shadow", "F2 C45 C60"), ("a", "F2 C60 C45")] + rest) == ["a_shadow", "b", "c"])
        #expect(try team([("a_shadow", "F2 C45 C60"), ("a", "F2 C45 C70")] + rest) == ["a_shadow", "a", "b"])
    }

    /// The round asks no count twice and at most one whose answer is 5.
    @Test func theCountsOfATeamDiffer() throws {
        #expect(try team([("a", "S2 C40"), ("b", "S2 C40"), ("c", "S2 C35 C60"), ("d", "T2 C45 C60")]) == ["a", "c", "d"])
        #expect(try team([("a", "F2 C45"), ("b", "F3 C45"), ("c", "S2 C40 C60"), ("d", "T2 C35 C60")]) == ["a", "c", "d"])
    }

    @Test func theMostDueComeFirst() throws {
        let list = [("a", "F2 C45 C60"), ("b", "F3 C35 C70"), ("c", "S2 C40 C60"), ("d", "T2 C45 C60"), ("e", "F2 C35 C70"), ("f", "F3 C45 C60")]
        let picker = try #require(try picker(list)), moves = try moves()
        var mastery = Mastery()
        func answer(_ keys: [String], _ isRight: Bool = true, on day: Int) {
            for key in keys { mastery.record(MasteryItem(key: "count/" + key)!, isRight: isRight, as: .firstAsk, moves: moves, on: today.adding(day)) }
        }
        func team(on day: Int) -> [String] { picker.nextTeam(mastery, on: today.adding(day)).map(\.id.rawValue) }
        // One count of each of the first three: the others are next, also if one was missed.
        answer(["F2/C45", "F3/C35"], on: 0)
        answer(["S2/C40"], false, on: 0)
        #expect(team(on: 0) == ["d", "e", "f"])
        // Tomorrow they are due, before anyone new.
        #expect(team(on: 1) == ["a", "b", "c"])
        // All met today: the rest of them wait for tomorrow, and the order is that of the ranking.
        answer(["T2/C45", "F2/C35", "F3/C45"], on: 0)
        #expect(team(on: 0) == ["a", "b", "c"])
        // What is overdue the longest goes first. The other counts of a, b and c are due since day 1.
        answer(["F2/C45", "F2/C60", "F3/C35", "F3/C70", "S2/C40", "S2/C60"], on: 1)
        #expect(team(on: 1) == ["d", "e", "f"])
        answer(["T2/C45", "T2/C60", "F2/C35", "F2/C70", "F3/C45", "F3/C60"], on: 2)
        #expect(team(on: 3) == ["a", "b", "c"])
    }

    @Test func newGameDataMakesDue() throws {
        let list = [("a", "F2 C45 C60"), ("b", "F3 C35 C70"), ("c", "S2 C40 C60"), ("d", "T2 C45 C60")]
        let old = try masteryMoves(fast: ["T2": (9, 2)], charged: ["C45": 45, "C60": 60])
        var mastery = Mastery()
        for charged in ["C45", "C60"] { mastery.record(.count(fast: "T2", charged: charged), isRight: true, as: .firstAsk, moves: old, on: today) }
        #expect(try #require(try picker(list)).nextTeam(mastery, on: today).map(\.id.rawValue) == ["d", "a", "b"])
    }

    /// What the app ships with.
    private static func bundled(_ name: String) throws -> Data {
        let native = (0..<5).reduce(URL(filePath: #filePath)) { url, _ in url.deletingLastPathComponent() }
        return try Data(contentsOf: native.appending(path: "App/Resources/\(name).json"))
    }

    /// Many days of playing all right: each team can be asked everything, and in the end all is known that can be.
    @Test(arguments: League.allCases) func everyLeague(_ league: League) throws {
        struct Forms: Decodable {
            struct Entry: Decodable { struct Change: Decodable {}; let speciesId: String; let formChange: Change? }
            let pokemon: [Entry]
        }
        let gamemaster = try Self.bundled("gamemaster")
        let changing = Set(try JSONDecoder().decode(Forms.self, from: gamemaster).pokemon.filter { $0.formChange != nil }.map(\.speciesId))
        #expect(changing.contains("aegislash_shield"))
        let moves = try #require(Moves(gamemaster: gamemaster)), species = try #require(SpeciesTable(gamemaster: gamemaster))
        let rankings = try #require(Rankings(Self.bundled("rankings_\(league.rawValue)"), species: species))
        let picker = try #require(TeamPicker(rankings: rankings, moves: moves) { changing.contains($0.rawValue) })
        var mastery = Mastery(), teams: [[SpeciesID]] = []
        #expect(WallState(rankings: rankings, mastery: mastery, moves: moves).knownCount == 0)
        for round in 0..<400 {
            let day = today.adding(round / 8), team = picker.nextTeam(mastery, on: day)
            #expect(picker.nextTeam(mastery, on: day) == team)
            #expect(Set(team.map(\.id)).count == 3)
            teams.append(team.map(\.id))
            #expect(!team[1].id.rawValue.hasPrefix("aegislash") && !changing.contains(team[2].id.rawValue))
            let third = try team[2].moveset.dropFirst().map { try #require(moves.charged[$0]) }, fast = try #require(moves.fast[team[2].moveset[0]])
            #expect(third.count == 2 && third[0].energy != third[1].energy && fast.turns >= 2)
            #expect(third[0].fastMovesNeeded(with: fast, charges: 1) != third[1].fastMovesNeeded(with: fast, charges: 1))
            for one in team {
                let items = try #require(CountableMoves(one, moves)).items
                mastery.record(mastery.byDue(items, moves: moves, on: day)[0], isRight: true, as: .firstAsk, moves: moves, on: day)
            }
        }
        #expect(Set(teams[..<8].joined()).count == 24)  // no one twice on the first day
        let wall = WallState(rankings: rankings, mastery: mastery, moves: moves)
        #expect(wall.tiles.count == 100 && wall.tiles.map(\.species) == rankings.top)
        #expect(wall.knownCount > 60, "\(wall.knownCount)")
    }
}

@Suite struct WallTests {
    private let today = PracticeDay("2026-12-30")!

    private func moves(_ cost: Int = 60) throws -> Moves { try masteryMoves(fast: ["F": (10, 2)], charged: ["A": 45, "B": cost, "C": 70]) }

    private func rankings(_ movesets: [[String]]) throws -> Rankings {
        let entries = movesets.enumerated().map { ["speciesId": "s\($0)", "rating": 700, "moveset": $1] as [String: Any] }
        let species = try #require(SpeciesTable(gamemaster: Data(#"{"pokemon":[]}"#.utf8)))
        return try #require(Rankings(JSONSerialization.data(withJSONObject: entries), species: species))
    }

    @Test func standings() throws {
        let rankings = try rankings([["F", "A", "B"], ["F", "B", "A"], ["F", "A", "C"], ["F", "A", "none"], ["F", "A", "GONE"], ["F", "C"], []])
        func wall(_ mastery: Mastery, _ moves: Moves) -> WallState { WallState(rankings: rankings, mastery: mastery, moves: moves) }
        let moves = try moves()
        let empty = wall(Mastery(), moves)
        #expect(empty.tiles.allSatisfy { $0.standing == .notMet } && empty.countText == "You have met 0 of the top 7." && empty.title == "Color in the top 100")

        var mastery = Mastery()
        for charged in ["A", "B"] { mastery.record(.count(fast: "F", charged: charged), isRight: true, as: .firstAsk, moves: moves, on: today) }
        let first = wall(mastery, moves)
        #expect(first.tiles.map(\.standing) == [.met, .met, .met, .met, .met, .notMet, .notMet] && first.knownCount == 0)
        #expect(first.newCount(since: empty) == 5 && first.newCount(since: first) == 0 && first.roundText(since: empty) == "5 new on your wall." && empty.roundText(since: empty) == nil)
        #expect(first.roundText(since: first) == "You have met 5 of the top 7.")

        for charged in ["A", "B"] { mastery.record(.count(fast: "F", charged: charged), isRight: true, as: .firstAsk, moves: moves, on: today.adding(1)) }
        let second = wall(mastery, moves)
        #expect(second.tiles.map(\.standing) == [.known, .known, .met, .known, .met, .notMet, .notMet])
        #expect(second.countText == "3 of the top 7 known." && second.title == second.countText)
        #expect(second.filledCount(since: first) == 3 && second.roundText(since: first) == "3 tiles filled. 3 of the top 7 known.")
        #expect(second.roundText(since: empty) == "3 tiles filled, 5 new. 3 of the top 7 known." && second.roundText(since: second) == "3 of the top 7 known.")
        // Right on two days in a row: the second day is over, and it is asked again in three.
        func due(_ day: Int) -> [Bool] { WallState(rankings: rankings, mastery: mastery, moves: moves, on: today.adding(day)).tiles.map(\.isDue) }
        #expect(second.dueCount == 0 && due(1).allSatisfy { !$0 } && due(9) == [true, true, true, true, true, false, false])
        func detail(_ day: Int) -> String { WallState(rankings: rankings, mastery: mastery, moves: moves, on: today.adding(day)).filledDetail }
        #expect(detail(1) == "A tile fills only after right counts on two different days.")
        #expect(detail(9) == detail(1) + " Of all 7, 5 have a count due today.")  // more than the 3 that are filled
        let items: Set<MasteryItem> = [.count(fast: "F", charged: "A"), .count(fast: "F", charged: "B"), .count(fast: "F", charged: "C")]
        #expect(mastery.dueCount(items, moves: moves, on: today.adding(1)) == 0 && mastery.dueCount(items, moves: moves, on: today.adding(9)) == 2)  // C was never asked

        // New game data, then a miss.
        #expect(try wall(mastery, self.moves(65)).tiles.map(\.standing) == [.met, .met, .met, .known, .met, .notMet, .notMet])
        mastery.record(.count(fast: "F", charged: "B"), isRight: false, as: .callIt, moves: moves, on: today.adding(2))
        #expect(wall(mastery, moves).countText == "1 of the top 7 known.")
    }

    /// Calling it right on two days makes nothing known, and one late call takes away what was: so the short lines say "only" and "missed".
    @Test func onlyTheCountQuestionFills() throws {
        let moves = try moves(), rankings = try rankings([["F", "A"]]), item = MasteryItem.count(fast: "F", charged: "A")
        func known(_ answers: [(AnswerContext, Bool)]) -> Int {
            var mastery = Mastery()
            for (day, answer) in answers.enumerated() { mastery.record(item, isRight: answer.1, as: answer.0, moves: moves, on: today.adding(day)) }
            return WallState(rankings: rankings, mastery: mastery, moves: moves).knownCount
        }
        for context in AnswerContext.allCases where context != .firstAsk {
            #expect(known([(context, true), (context, true)]) == 0 && known([(.firstAsk, true), (.firstAsk, true)]) == 1)
            #expect(known([(.firstAsk, true), (.firstAsk, true), (context, false)]) == 0)
        }
        // A miss in between starts the two days over.
        #expect(known([(.firstAsk, true), (.callIt, false), (.firstAsk, true)]) == 0)
    }

    private func wall(known: Int, of total: Int) throws -> WallState {
        let moves = try masteryMoves(fast: ["F": (10, 2)], charged: ["A": 45, "B": 60])
        var mastery = Mastery()
        for day in 0..<2 { mastery.record(.count(fast: "F", charged: "A"), isRight: true, as: .firstAsk, moves: moves, on: today.adding(day)) }
        return try WallState(rankings: rankings((0..<total).map { ["F", $0 < known ? "A" : "B"] }), mastery: mastery, moves: moves)
    }

    @Test func words() throws {
        for (known, text) in [(0, "You have met 0 of the top 100."), (1, "1 of the top 100 known."),
                              (14, "14 of the top 100 known."), (100, "All of the top 100 known.")] {
            #expect(try wall(known: known, of: 100).countText == text)
        }
        let wall = try wall(known: 14, of: 100)
        #expect(wall.sections.map(\.title) == ["Top 10", "11 to 25", "26 to 50", "51 to 100"] && wall.sections.map(wall.countText(in:)) == ["10 of 10", "4 of 15", "0 of 25", "0 of 50"])
        #expect(try self.wall(known: 2, of: 30).sections.map(\.places) == [0..<10, 10..<25, 25..<30])
        for (full, name, form) in [("Shadow Politoed", "Politoed", "Shadow"), ("Ninetales (Alolan)", "Ninetales", "Alolan"), ("Marowak (Alolan) (Shadow)", "Marowak", "Alolan Shadow"),
                                   ("Zacian (Crowned Sword)", "Zacian", "Crowned Sword"), ("Tapu Fini", "Tapu Fini", nil)] as [(String, String, String?)] {
            #expect(SplitName(full).name == name && SplitName(full).form == form)
        }
        #expect(WallState.knownGloss == "Known only after each of its counts was right on two different days. A missed count undoes it.")
        #expect(WallState.invitation == "Color in the top 100")
        #expect(WallState.invitationDetail == "Learn how fast each one charges. A tile fills only after right counts on two different days.")
        #expect(WallState.rematchNote == "A rematch fills no tiles. Misses still count.")
        #expect(WallState.Standing.allCases.map(\.text) == ["Not met", "Met", "Known"])
        #expect(wall.allText == "All 100" && wall.tallyText == "14 known, 0 met, 86 not met" && !wall.isUnlit)
        #expect(try self.wall(known: 0, of: 7).isUnlit)
        #expect(wall.spoken(2) == "Number 3, s2. . Known.")  // these have no types
    }
}
