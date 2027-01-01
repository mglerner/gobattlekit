@testable import BattleCore
import Foundation
import Testing

/// The files in App/Resources/Averages, written by tools/bundle_averages.py.
@Suite struct DiveAveragesTests {
    private static let resources = URL(filePath: #filePath).deletingLastPathComponent()
        .appending(path: "../../../../../App/Resources").standardized
    private static let dives = resources.appending(path: "Dives"), averages = resources.appending(path: "Averages")

    private static func manifest() throws -> DiveManifest {
        try DiveManifest(Data(contentsOf: dives.appending(path: "dives_manifest.json")))
    }

    private static func file(_ prefix: String) throws -> DiveFile {
        try #require(manifest().files.first { $0.name.hasPrefix(prefix + ".") }, "\(prefix)")
    }

    /// Of tools/golden/generate_average_goldens.py.
    private struct Golden: Decodable {
        struct Play: Decodable {
            /// Sum of the scores, and wins.
            let scenarios: [[Int]]
            let mean: String
        }
        struct Spread: Decodable {
            let ivs: [Int]
            let plays: [String: Play]
        }
        let file: String
        let opponents: Int
        let scenarios: [String]
        let spreads: [Spread]
    }

    @Test func goldens() throws {
        let manifest = try Self.manifest(), goldens: [Golden] = try golden("dive_averages")
        #expect(goldens.count == 8)
        for golden in goldens {
            let file = try #require(manifest.files.first { $0.name == golden.file }, "\(golden.file)")
            let averages = try #require(try DiveAverages.read(for: file, in: Self.averages), "\(golden.file)")
            let core = try DiveCore(Data(contentsOf: Self.dives.appending(path: file.name)), publishedAs: file)
            #expect(averages.opponents == golden.opponents && averages.shields.map(\.label) == golden.scenarios)
            #expect(Set(averages.plays) == [.pogodives, .pvpoke] && averages.shields == core.shields)
            for spread in golden.spreads {
                let ivs = IVs(spread.ivs)
                for (name, expected) in spread.plays {
                    let play = DivePlay(rawValue: name), label: Comment = "\(golden.file) \(ivs) \(name)"
                    for (shields, cell) in zip(averages.shields, expected.scenarios) {
                        let mean = averages.mean(of: ivs, shields: shields, play: play)
                        #expect(mean?.sum == cell[0] && mean?.battles == golden.opponents, label)
                    }
                    let outcomes = try #require(core.outcomes(of: ivs, play: play, setting: .standard))
                    for preset in BuildPreset.allCases {
                        let counted = averages.shields.indices.filter { preset.counts(averages.shields[$0]) }
                        let sum = counted.reduce(0) { $0 + expected.scenarios[$1][0] }
                        let mean = averages.mean(of: ivs, preset, play: play)
                        #expect(mean?.sum == sum && mean?.battles == counted.count * golden.opponents, label)
                        // The wins that CORE has are of the same battles.
                        let wins = outcomes.enumerated().count { $1 == .win && preset.counts(core.shields[$0 % core.shields.count]) }
                        #expect(wins == counted.reduce(0) { $0 + expected.scenarios[$1][1] }, label)
                    }
                    let mean = try #require(averages.mean(of: ivs, .allShields, play: play))
                    #expect(String(format: "%.1f", mean.value) == expected.mean, label)
                }
            }
        }
    }

    /// The battles that a mean is over are those that a recommendation counts wins in.
    @Test func sameBattlesAsTheWins() throws {
        let file = try Self.file("Sableye_Mega_great.m0"), table = try gopvpsimSpecies()
        let averages = try #require(try DiveAverages.read(for: file, in: Self.averages))
        let core = try DiveCore(Data(contentsOf: Self.dives.appending(path: file.name)), publishedAs: file)
        let id = SpeciesID(rawValue: "sableye_mega"), ivs = IVs([1, 14, 14])
        for preset in BuildPreset.allCases {
            let result = try #require(BuildRecommendation([DiveCopy(id: "a", ivs: ivs)], as: id, in: .great, preset: preset,
                                                          builds: bundledBuilds.builds(for: id, in: .great), vintage: bundledBuilds.vintage,
                                                          dive: core, species: table))
            #expect(result.verdicts[0].record?.total == averages.mean(of: ivs, preset)?.battles, "\(preset)")
            // The place among all spreads.
            let ranks = try #require(averages.ranks(preset)), sums = IVs.all.map { averages.mean(of: $0, preset)!.sum }
            for ivs in stride(from: 0, to: 4096, by: 65).map({ IVs.all[$0] }) {
                let mean = averages.mean(of: ivs, preset)!
                #expect(ranks.rank(of: mean) == 1 + sums.count { $0 > mean.sum })
            }
            #expect(sums.max().map { most in ranks.rank(of: DiveMean(sum: most, battles: 1)) } == 1)
        }
    }

    /// Every dive has its averages or is listed as one without, and they agree with its wins, ties and losses.
    @Test func everyDive() throws {
        let files = try Self.manifest().files
        let without = try JSONDecoder().decode([String].self, from: Data(contentsOf: Self.averages.appending(path: "without_averages.json")))
        var names: Set<String> = ["without_averages.json"], allWon = 0, allLost = 0
        for file in files {
            guard let averages = try DiveAverages.read(for: file, in: Self.averages) else {
                #expect(without.contains(file.name), "\(file.name)")
                continue
            }
            #expect(!without.contains(file.name), "\(file.name)")
            names.insert(DiveAverages.fileName(for: file))
            let core = try DiveCore(Data(contentsOf: Self.dives.appending(path: file.name)), publishedAs: file)
            let page = try #require(buildPages.first {
                $0.league == file.league && $0.builds.diveSpecies == file.species && $0.builds.isShadow == file.isShadow
            }, "\(file.name)")
            #expect(averages.simulatedDate == page.builds.simulatedDate && averages.opponents == core.opponents.count
                    && averages.shields == core.shields, "\(file.name)")
            // Each 65th spread has all values of each IV and both ends of the table.
            for ivs in stride(from: 0, to: IVs.all.count, by: 65).map({ IVs.all[$0] }) {
                for play in averages.plays {
                    let outcomes = try #require(core.outcomes(of: ivs, play: play, setting: .standard))
                    for (s, shields) in core.shields.enumerated() {
                        var wins = 0, ties = 0, losses = 0
                        for cell in stride(from: s, to: outcomes.count, by: core.shields.count) {
                            switch outcomes[cell] {
                            case .win: wins += 1
                            case .tie: ties += 1
                            case .loss: losses += 1
                            }
                        }
                        let mean = try #require(averages.mean(of: ivs, shields: shields, play: play))
                        let possible = 501 * wins + 500 * ties...1000 * wins + 500 * ties + 499 * losses
                        if !possible.contains(mean.sum) || mean.battles != wins + ties + losses {
                            Issue.record("\(file.name) \(ivs) \(shields.label) \(play.rawValue)")
                        }
                        if wins == mean.battles { allWon += 1; #expect(mean.value > 500, "\(file.name)") }
                        if losses == mean.battles { allLost += 1; #expect(mean.value < 500, "\(file.name)") }
                    }
                }
            }
        }
        #expect(allWon > 0 && allLost > 0)
        #expect(Set(without).isSubset(of: files.map(\.name)))
        #expect(try Set(FileManager.default.contentsOfDirectory(atPath: Self.averages.path)).subtracting([".DS_Store"]) == names)
    }

    @Test func refusals() throws {
        let file = try Self.file("Sableye_great.m0"), shadow = try Self.file("Sableye_great_shadow.m0")
        let url = Self.averages.appending(path: DiveAverages.fileName(for: file)), data = try Data(contentsOf: url)
        #expect(throws: PgdxError.otherDive) { try DiveAverages(data, for: shadow) }
        // The same dive, simulated or published anew.
        let list = try String(contentsOf: Self.dives.appending(path: "dives_manifest.json"), encoding: .utf8)
        for (old, new) in [("\"header_crc32\": \(file.headerCRC)", "\"header_crc32\": 1"), (file.stamps.engineHash, "other"),
                           (file.stamps.gamemasterHash, "other")] {
            let changed = try #require(DiveManifest(Data(list.replacing(old, with: new).utf8)).files.first { $0.name == file.name })
            #expect(changed != file)
            #expect(throws: PgdxError.otherDive) { try DiveAverages(data, for: changed) }
        }
        let core = try Data(contentsOf: Self.dives.appending(path: file.name))
        #expect(throws: PgdxError.unsupportedFormat("pgdx-core", version: 2)) { try DiveAverages(core, for: file) }
        #expect(throws: PgdxError.truncated) { try DiveAverages(data.dropLast(9), for: file) }
        var damaged = data
        damaged[data.count - 100] ^= 1
        #expect(throws: PgdxError.self) { try DiveAverages(damaged, for: file) }
        // A folder without them.
        #expect(try DiveAverages.read(for: file, in: Self.dives) == nil)

        let averages = try DiveAverages(data, for: file)
        #expect(averages.mean(of: IVs.all[0], shields: DiveShields(own: 3, opponent: 0)) == nil)
        #expect(averages.mean(of: IVs.all[0], .allShields, play: DivePlay(rawValue: "other")) == nil)
    }
}
