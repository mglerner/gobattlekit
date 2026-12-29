import BattleCore
import Foundation
import Testing

@Suite struct DiveComparisonTests {
    struct Golden: Decodable {
        struct Record: Decodable {
            let file, play: String
            let ivs: [Int]
            let by_mode: [String: [Int]]
        }
        struct Side: Decodable { let file: String; let ivs: [Int] }
        struct Change: Decodable {
            let opponent, shields: String
            let from, to: Int
            let by_mode: [String: [Int]]
            let holds: Bool
        }
        struct Setting: Decodable {
            let setting: DiveSetting
            init(from decoder: any Decoder) throws {
                var list = try decoder.unkeyedContainer()
                setting = DiveSetting(opponentIVs: .init(rawValue: try list.decode(String.self)),
                                      baits: try list.decode(Bool.self))
            }
        }
        struct Comparison: Decodable {
            let a, b: Side
            let play: String
            let setting: Setting
            let changes: [Change]
            let not_compared: [String]
        }
        let records: [Record]
        let comparisons: [Comparison]
    }

    /// gopvpsim's name for a play and setting together.
    private func mode(_ play: DivePlay, _ setting: DiveSetting) -> String {
        setting.opponentIVs.rawValue + (setting.baits ? "" : ":nobait") + (play == .pogodives ? ":pogodives" : "")
    }

    private func cores() throws -> [String: DiveCore] {
        try Dictionary(uniqueKeysWithValues: Fixture.all.map { ($0, try dive($0)) })
    }

    @Test func records() throws {
        let golden: Golden = try diveGolden("comparisons"), cores = try cores()
        #expect(golden.records.count == 60)
        for want in golden.records {
            let play = DivePlay(rawValue: want.play)
            let result = DiveCopyResult(DiveCopy(id: "a", ivs: IVs(want.ivs)), in: cores[want.file]!, play: play)
            #expect(result.settings.count == 4)
            for setting in result.settings {
                let record = try #require(result.record(in: setting))
                #expect([record.wins, record.ties, record.losses] == want.by_mode[mode(play, setting)])
            }
        }
    }

    @Test func differences() throws {
        let golden: Golden = try diveGolden("comparisons"), cores = try cores()
        #expect(golden.comparisons.count == 57)
        for want in golden.comparisons {
            let play = DivePlay(rawValue: want.play), setting = want.setting.setting
            let a = DiveCopyResult(DiveCopy(id: "a", ivs: IVs(want.a.ivs)), in: cores[want.a.file]!, play: play)
            let b = DiveCopyResult(DiveCopy(id: "b", ivs: IVs(want.b.ivs)), in: cores[want.b.file]!, play: play)
            let differences = try a.differences(to: b, in: setting)

            #expect(differences.notCompared == want.not_compared.sorted())
            let byID = Dictionary(uniqueKeysWithValues: differences.changes.map { ($0.id, $0) })
            #expect(byID.count == want.changes.count)
            for change in want.changes {
                let shields = change.shields.split(separator: "v").compactMap { Int($0) }
                let matchup = DiveMatchup(opponent: change.opponent,
                                          shields: DiveShields(own: shields[0], opponent: shields[1]))
                let got = try #require(byID[matchup], "\(matchup)")
                #expect(got.from.rawValue == change.from)
                #expect(got.to.rawValue == change.to)
                #expect(a.outcome(matchup, in: setting) == got.from)
                #expect(b.outcome(matchup, in: setting) == got.to)
                #expect(got.holdsInEverySetting == change.holds, "\(matchup)")
                #expect(Dictionary(uniqueKeysWithValues: got.bySetting.map {
                    (mode(play, $0.setting), [$0.from.rawValue, $0.to.rawValue])
                }) == change.by_mode)
            }
            // By opponent, then own shields, then the opponent's.
            let order = differences.changes.map(\.matchup)
            #expect(order == order.sorted {
                ($0.opponent, $0.shields.label) < ($1.opponent, $1.shields.label)
            })
        }
    }

    @Test func azumarill() throws {
        let core = try dive(Fixture.azumarill)
        let copies = [DiveCopy(id: "low", ivs: IVs([0, 11, 15]), level: 20),
                      DiveCopy(id: "high", ivs: IVs([15, 15, 15]))]
        let comparison = try #require(DiveComparison(copies, in: core, play: core.defaultPlay))
        let record = try #require(comparison.copies[0].record(in: .standard))
        #expect(record.wins == 327)
        #expect(record.ties == 0)
        #expect(record.total == 603)
        #expect(comparison.rankOne?.copy.ivs == IVs([0, 15, 15]))
        #expect(comparison.rankOne?.readiness == .ready)

        let pairs = comparison.pairs()
        #expect(pairs.map { [$0.first, $0.second] } == [[0, 1]])
        let lowToHigh = try comparison.copies[0].differences(to: comparison.copies[1])
        #expect(pairs[0].differences == lowToHigh)
        let fromRankOne = comparison.differencesFromRankOne()
        #expect(fromRankOne.count == 2)
        let rankOneToHigh = try comparison.rankOne?.differences(to: comparison.copies[1])
        #expect(fromRankOne[1] == rankOneToHigh)
    }

    /// Outcomes only describe a copy that can be at the dive's level.
    @Test func levels() throws {
        let core = try dive(Fixture.azumarill), ivs = IVs([0, 11, 15])
        #expect(core.spread(ivs)?.level == 46.5)
        func readiness(_ level: Double?) -> DiveCopyResult.Readiness {
            let result = DiveCopyResult(DiveCopy(id: "a", ivs: ivs, level: level), in: core, play: .pvpoke)
            #expect((result.record(in: .standard) == nil) == (level == 47))
            return result.readiness
        }
        #expect(readiness(46.5) == .ready)
        #expect(readiness(20) == .powerUp(from: 20, to: 46.5))
        #expect(readiness(47) == .tooHigh(level: 47, target: 46.5))
        #expect(readiness(nil) == .unknownLevel(target: 46.5))
        #expect(readiness(.nan) == .unknownLevel(target: 46.5))

        let copies = [DiveCopy(id: "a", ivs: ivs), DiveCopy(id: "b", ivs: ivs, level: 47), DiveCopy(id: "c", ivs: ivs)]
        let comparison = try #require(DiveComparison(copies, in: core, play: .pvpoke))
        #expect(comparison.pairs().map { [$0.first, $0.second] } == [[0, 2]])
        #expect(comparison.pairs()[0].differences.changes.isEmpty)
        #expect(comparison.differencesFromRankOne().map { $0 == nil } == [false, true, false])
        #expect(throws: DiveMismatch.noResults(copyID: "b")) {
            try comparison.copies[0].differences(to: comparison.copies[1])
        }
    }

    /// Files are joined on the opponent's name, whatever its position.
    @Test func opponentsInAnotherOrder() throws {
        let good = try madeUpDive("good"), swapped = try madeUpDive("opponents swapped")
        #expect(good.opponents.map(\.name) == ["One", "Two"])
        #expect(swapped.opponents.map(\.name) == ["Two", "One"])
        func result(_ ivs: IVs, _ core: DiveCore) -> DiveCopyResult {
            DiveCopyResult(DiveCopy(id: "a", ivs: ivs), in: core, play: .pvpoke)
        }
        var changes = 0
        for a in good.spreads.map(\.ivs) {
            for b in good.spreads.map(\.ivs) {
                let same = try result(a, good).differences(to: result(b, good))
                let across = try result(a, good).differences(to: result(b, swapped))
                #expect(across == same)
                changes += same.changes.count
            }
        }
        #expect(changes > 20)

        let otherMoves = try madeUpDive("opponent with other moves"), ivs = good.spreads[0].ivs
        #expect(throws: DiveMismatch.differentOpponent("Two")) {
            try result(ivs, good).differences(to: result(ivs, otherMoves))
        }
    }

    @Test func whatCannotBeCompared() throws {
        let great = try dive(Fixture.azumarill), ivs = IVs([0, 15, 15])
        func result(_ file: String, _ play: DivePlay = .pvpoke) throws -> DiveCopyResult {
            DiveCopyResult(DiveCopy(id: "a", ivs: ivs), in: try dive(file), play: play)
        }
        let azumarill = try result(Fixture.azumarill)
        for other in try [result(Fixture.talonflame), result(Fixture.hydreigonCup),
                          result(Fixture.azumarill, .pogodives)] {
            #expect(throws: DiveMismatch.differentDives) { try azumarill.differences(to: other) }
        }
        let unknown = DiveSetting(opponentIVs: .init(rawValue: "other"), baits: true)
        #expect(throws: DiveMismatch.missingSetting(unknown)) { try azumarill.differences(to: azumarill, in: unknown) }
        #expect(azumarill.record(in: unknown) == nil)

        let copies = (1...7).map { DiveCopy(id: "\($0)", ivs: ivs) }
        #expect(DiveComparison(copies.dropLast(), in: great, play: .pvpoke) != nil)
        #expect(DiveComparison(copies, in: great, play: .pvpoke) == nil)
        #expect(DiveComparison([copies[0], copies[0]], in: great, play: .pvpoke) == nil)
        #expect(DiveComparison(copies.dropLast(), in: great, play: .init(rawValue: "other")) == nil)

        // An IV floor.
        let missing = DiveCopyResult(DiveCopy(id: "a", ivs: IVs([1, 1, 1])), in: try madeUpDive("good"),
                                     play: .pvpoke)
        #expect(missing.readiness == .notInDive)
        #expect(missing.record(in: .standard) == nil)
        #expect(throws: DiveMismatch.differentDives) { try azumarill.differences(to: missing) }
    }
}
