import BattleCore
import Foundation
import Testing

// The quiz_* goldens come from tools/golden/generate_quiz_goldens.py.

func quizMoves() throws -> Moves {
    try #require(Moves(gamemaster: goldenData("quiz_gamemaster")))
}

func quizRankings(_ league: String, order: Rankings.Order = .pvpoke) throws -> Rankings {
    try #require(Rankings(goldenData("quiz_rankings_\(league)"), species: gopvpsimSpecies(), order: order))
}

@Suite struct MovesTests {
    @Test func moves() throws {
        struct Case: Decodable {
            let name: String
            let gamemaster: String?
            let skipped: Int
            // Values are arrays of mixed type.
            struct Move: Decodable, Equatable {
                let name: String
                let numbers: [Int]
                init(_ name: String, _ numbers: Int...) { (self.name, self.numbers) = (name, numbers) }
                init(from decoder: any Decoder) throws {
                    var list = try decoder.unkeyedContainer()
                    name = try list.decode(String.self)
                    var numbers: [Int] = []
                    while !list.isAtEnd { numbers.append(try list.decode(Int.self)) }
                    self.numbers = numbers
                }
            }
            let fast, charged: [String: Move]
        }
        let cases: [Case] = try golden("quiz_moves")
        #expect(try #require(cases.first).fast.count == 99)
        for c in cases {
            let data = try c.gamemaster.map { Data($0.utf8) } ?? goldenData("quiz_gamemaster")
            let moves = try #require(Moves(gamemaster: data), "\(c.name)")
            #expect(moves.fast.mapValues { Case.Move($0.name, $0.energyGain, $0.turns) } == c.fast, "\(c.name)")
            #expect(moves.charged.mapValues { Case.Move($0.name, $0.energy) } == c.charged, "\(c.name)")
            #expect(moves.skipped == c.skipped, "\(c.name)")
            #expect(moves.fast.allSatisfy { $0.key == $0.value.id })
            #expect(moves.charged.allSatisfy { $0.key == $0.value.id })
        }
    }

    /// Where the Python app would keep the entry and fail, or guess, later.
    @Test func wrongTypesAndMissingNamesAreSkipped() throws {
        let moves = try #require(Moves(gamemaster: Data("""
            {"moves": [
              {"moveId": "GOOD", "name": "Good", "energyGain": 3, "turns": 1},
              {"moveId": "TEXT", "name": "Text", "energyGain": "3", "turns": 1},
              {"moveId": "NO_NAME", "energyGain": 3, "turns": 1},
              {"moveId": "NO_TURNS", "name": "No turns", "energyGain": 3},
              {"moveId": "ZERO_TURNS", "name": "Zero turns", "energyGain": 3, "turns": 0},
              "text", null, 7]}
            """.utf8)))
        #expect(Array(moves.fast.keys) == ["GOOD"])
        #expect(moves.charged.isEmpty)
        #expect(moves.skipped == 7)
    }

    @Test(arguments: ["", "{}", "[]", #"{"moves": 3}"#])
    func notAGamemaster(_ text: String) {
        #expect(Moves(gamemaster: Data(text.utf8)) == nil)
    }

    /// Of all moves, only these can never be charged.
    @Test func movesWithoutEnergy() throws {
        let free = try quizMoves().charged.values.filter { $0.energy == 0 }.map(\.id)
        #expect(free.sorted() == ["GULP_MISSILE_ARROKUDA", "GULP_MISSILE_PIKACHU", "TRANSFORM"])
    }

    @Test func charging() throws {
        struct Table: Decodable {
            struct Row: Decodable { let first: [String]; let sequence: [[Int]?] }
            let charged: [String]
            let fast: [String: Row]
        }
        struct Golden: Decodable { let snapshot, grid: Table }
        let expected: Golden = try golden("quiz_charging")
        let moves = try quizMoves()
        #expect(expected.snapshot.fast.count == moves.fast.count)
        #expect(expected.snapshot.charged.count == moves.charged.count)

        func check(_ table: Table, fast: (String) throws -> FastMove, charged: (String) throws -> ChargedMove) throws {
            for (fastID, row) in table.fast {
                #expect(row.first.count == table.charged.count && row.sequence.count == table.charged.count)
                for (i, chargedID) in table.charged.enumerated() {
                    let sequence = try charged(chargedID).fastMovesNeeded(with: fast(fastID))
                    #expect(sequence == row.sequence[i], "\(fastID) \(chargedID)")
                    #expect(sequence.map { pythonText(.first($0[0])) } ?? "None" == row.first[i],
                            "\(fastID) \(chargedID)")
                }
            }
        }
        try check(expected.snapshot, fast: { try #require(moves.fast[$0]) }, charged: { try #require(moves.charged[$0]) })
        try check(expected.grid, fast: { FastMove(id: $0, name: $0, energyGain: try #require(Int($0)), turns: 1) },
                  charged: { ChargedMove(id: $0, name: $0, energy: try #require(Int($0))) })
    }

    @Test func otherNumbersOfCharges() throws {
        let moves = try quizMoves()
        let (bubble, mudShot) = (try #require(moves.fast["BUBBLE"]), try #require(moves.fast["MUD_SHOT"]))
        let iceBeam = try #require(moves.charged["ICE_BEAM"])
        #expect(iceBeam.fastMovesNeeded(with: bubble, charges: 1) == [5])
        let many = try #require(iceBeam.fastMovesNeeded(with: mudShot, charges: 6))
        #expect(many.count == 6)
        #expect(0..<mudShot.energyGain ~= many.reduce(0, +) * mudShot.energyGain - 6 * iceBeam.energy)
    }

    private func pythonText(_ answer: MoveCountAnswer) -> String {
        switch answer {
        case .count(let count): "\(count)"
        case .more: "more"
        case .sequence(let counts): "\(counts)"
        }
    }
}

@Suite struct RankingsTests {
    /// The rankings files are committed in PvPoke's order, which this pins.
    @Test(arguments: [
        ("great", ["melmetal", "mimikyu", "cramorant", "quagsire_shadow", "quagsire"]),
        ("ultra", ["tinkaton", "corviknight", "clefable", "zygarde_complete", "corviknight_shadow"]),
        ("master", ["palkia_origin", "zacian_crowned_sword", "kyurem_white", "metagross", "kyogre"]),
    ])
    func pvpokeOrder(league: String, first: [String]) throws {
        struct Entry: Decodable { let speciesId: String }
        let file: [Entry] = try golden("quiz_rankings_\(league)")
        let top = try quizRankings(league).top.map(\.id.rawValue)
        #expect(Array(top.prefix(5)) == first)
        #expect(top == file.prefix(100).map(\.speciesId))
        #expect(try top != quizRankings(league, order: .legacyRating).top.map(\.id.rawValue))
    }

    @Test func legacyTopHundred() throws {
        struct Case: Decodable { let name: String; let entries: String?; let top: [String] }
        let cases: [Case] = try golden("quiz_top100")
        #expect(cases.count == 6)
        for c in cases {
            let data = try c.entries.map { Data($0.utf8) } ?? goldenData("quiz_rankings_\(c.name)")
            let rankings = try #require(Rankings(data, species: gopvpsimSpecies(), order: .legacyRating), "\(c.name)")
            #expect(rankings.top.map(\.id.rawValue) == c.top, "\(c.name)")
            #expect(rankings.skipped == (c.name == "malformed" ? 7 : 0), "\(c.name)")
        }
        let bare = try #require(Rankings(Data(#"[{"speciesId": "x", "rating": 1}]"#.utf8), species: gopvpsimSpecies()))
        #expect(bare.top.map(\.name) == ["x"] && bare.top[0].moveset.isEmpty)
        #expect(try Rankings(Data("{}".utf8), species: gopvpsimSpecies()) == nil)
    }

    /// Two species have the name of another form in the rankings files.
    @Test func namesComeFromTheGamemaster() throws {
        let text = """
            [{"speciesId": "mimikyu", "speciesName": "Mimikyu (Busted)", "rating": 3},
             {"speciesId": "aegislash_shield", "speciesName": "Aegislash (Blade)", "rating": 2},
             {"speciesId": "newmon", "speciesName": "Newmon", "rating": 1}]
            """
        let rankings = try #require(Rankings(Data(text.utf8), species: gopvpsimSpecies()))
        #expect(rankings.top.map(\.name) == ["Mimikyu", "Aegislash (Shield)", "Newmon"])

        // Those are the only two, and nothing ranked is missing from the gamemaster.
        struct Entry: Decodable { let speciesId, speciesName: String }
        let species = try gopvpsimSpecies()
        var renamed: Set<String> = []
        for league in ["great", "ultra", "master"] {
            let entries: [Entry] = try golden("quiz_rankings_\(league)")
            #expect(entries.count > 400)
            for entry in entries {
                let name = try #require(species[SpeciesID(rawValue: entry.speciesId)], "\(entry.speciesId)").name
                if name != entry.speciesName { renamed.insert(entry.speciesId) }
            }
        }
        #expect(renamed == ["mimikyu", "aegislash_shield"])
    }
}

@Suite struct TimingAndTypeTests {
    @Test func timingTable() throws {
        struct Golden: Decodable {
            struct Row: Decodable {
                let yours, theirs: Int
                let pattern: [Int]?
                init(from decoder: any Decoder) throws {
                    var list = try decoder.unkeyedContainer()
                    yours = try list.decode(Int.self)
                    theirs = try list.decode(Int.self)
                    pattern = try list.decode([Int]?.self)
                }
            }
            struct Pattern: Decodable { let pattern: [Int]?; let text: String }
            let table: [Row]
            let patterns: [Pattern]
        }
        let expected: Golden = try golden("quiz_timing")
        #expect(expected.table.count == 25)
        for row in expected.table {
            let best = ChargeTiming.best(yourTurns: row.yours, theirTurns: row.theirs)
            #expect(best == ChargeTiming(python: row.pattern), "\(row.yours) \(row.theirs)")
        }
        #expect(ChargeTiming.all == expected.patterns.map { ChargeTiming(python: $0.pattern) })
        for case (.pattern(let pattern), let python) in zip(ChargeTiming.all, expected.patterns) {
            #expect(pattern.moments().map(String.init).joined(separator: ", ") + ", ..." == python.text)
        }
    }

    @Test func typeChart() throws {
        struct Golden: Decodable { let types: [String]; let table: [[Double]] }
        let expected: Golden = try golden("quiz_types")
        #expect(PokemonType.allCases.map(\.rawValue) == expected.types)
        let values: [Effectiveness: Double] = [
            .superEffective: 2, .neutral: 1, .notVeryEffective: 0.5, .doubleResisted: 0,
        ]
        #expect(PokemonType.allCases.map { attacker in
            PokemonType.allCases.map { values[attacker.effectiveness(against: $0)]! }
        } == expected.table)
    }
}

extension ChargeTiming {
    init(python: [Int]?) { self = python.map { .pattern(TimingPattern(start: $0[0], step: $0[1])) } ?? .doesNotMatter }
}
