import BattleCore
import CryptoKit
import Foundation
import Testing

@Suite struct DiveCoreTests {
    struct Decoded: Decodable {
        struct Mode: Decodable, Equatable {
            let play, opponentIVs: String
            let baits: Bool
            init(from decoder: any Decoder) throws {
                var list = try decoder.unkeyedContainer()
                play = try list.decode(String.self)
                opponentIVs = try list.decode(String.self)
                baits = try list.decode(Bool.self)
            }
        }
        struct Opponent: Decodable {
            struct Spread: Decodable {
                let ivs: [Int]
                let level, raw_atk, atk, def: Double
                let cp, hp: Int
            }
            struct Moves: Decodable {
                let fast: String, charged: [String]
                init(from decoder: any Decoder) throws {
                    var list = try decoder.unkeyedContainer()
                    fast = try list.decode(String.self)
                    charged = try list.decode([String].self)
                }
            }
            let name, species: String
            let shadow, form_change: Bool
            let moveset: Moves
            let by_iv_setting: [String: Spread]
        }
        let league, species, moveset_label, variant, default_play, spreads_sha256, outcomes_sha256: String
        let cup: String?
        let shadow, form_change: Bool
        let moveset_index, n_spreads, row_step: Int
        let modes: [Mode]
        let scenarios: [String]
        let rank_one: [Int]
        let opponents: [Opponent]
    }

    /// The hashes are over the exact bits of every spread's stats, and over the outcomes of every 7th spread
    /// under every mode.
    @Test(arguments: Fixture.all)
    func agreesWithPython(file: String) throws {
        let want = try #require(try diveGolden("decoded", as: [String: Decoded].self)[file])
        let core = try dive(file)

        #expect(core.league.rawValue == want.league)
        #expect(core.cup == want.cup)
        #expect(core.species == want.species)
        #expect(core.isShadow == want.shadow)
        #expect(core.changesForm == want.form_change)
        #expect(core.movesetIndex == want.moveset_index)
        #expect("\(core.moveset.fast) / \(core.moveset.charged.joined(separator: ", "))" == want.moveset_label)
        #expect(core.levelCap.rawValue == want.variant)
        #expect(core.defaultPlay.rawValue == want.default_play)
        #expect(core.shields.map(\.label) == want.scenarios)
        #expect(core.rankOne == IVs(want.rank_one))
        #expect(core.spread(IVs(want.rank_one))?.rank == 1)
        #expect(core.spreads.count == want.n_spreads)
        #expect(core.plays == [.pvpoke, .pogodives])

        #expect(core.opponents.count == want.opponents.count)
        for (opponent, want) in zip(core.opponents, want.opponents) {
            #expect(opponent.name == want.name)
            #expect(opponent.species == want.species)
            #expect(opponent.isShadow == want.shadow)
            #expect(opponent.changesForm == want.form_change)
            #expect(opponent.moveset.fast == want.moveset.fast)
            #expect(opponent.moveset.charged == want.moveset.charged)
            #expect(opponent.spreads.count == want.by_iv_setting.count)
            for (setting, want) in want.by_iv_setting {
                let spread = try #require(opponent.spreads[DiveOpponentIVs(rawValue: setting)])
                #expect(spread.ivs == IVs(want.ivs))
                #expect(spread.level == want.level)
                #expect(spread.cp == want.cp)
                #expect(spread.stats == StatTriple(attack: want.atk, defense: want.def, stamina: want.hp))
                #expect(spread.unshadowedAttack == want.raw_atk)
            }
        }

        var stats = SHA256()
        for ivs in IVs.all {
            let spread = try #require(core.spread(ivs))
            #expect(spread.ivs == ivs)
            stats.update(littleEndian: UInt8(spread.level * 2))
            stats.update(littleEndian: UInt16(spread.cp))
            stats.update(littleEndian: UInt16(spread.stats.stamina))
            stats.update(littleEndian: spread.stats.attack.bitPattern)
            stats.update(littleEndian: spread.stats.defense.bitPattern)
            stats.update(littleEndian: spread.unshadowedAttack.bitPattern)
            stats.update(littleEndian: UInt16(spread.rank))
        }
        #expect(stats.finalize().hex == want.spreads_sha256)

        var outcomes = SHA256()
        for mode in want.modes {
            let setting = DiveSetting(opponentIVs: .init(rawValue: mode.opponentIVs), baits: mode.baits)
            let play = DivePlay(rawValue: mode.play)
            #expect(core.settings(for: play).contains(setting))
            for ivs in stride(from: 0, to: IVs.all.count, by: want.row_step).map({ IVs.all[$0] }) {
                let row = try #require(core.outcomes(of: ivs, play: play, setting: setting))
                outcomes.update(data: row.map { UInt8($0.rawValue) })
            }
        }
        #expect(outcomes.finalize().hex == want.outcomes_sha256)
    }

    /// The app's own ranks and stats are those of the files, so a copy shows the same numbers everywhere.
    @Test(arguments: Fixture.all)
    func agreesWithIVMath(file: String) throws {
        let core = try dive(file), table = try gopvpsimSpecies()
        let species = try #require(table.id(species: core.species, shadow: core.isShadow).flatMap { table[$0] })
        let maxLevel = core.levelCap == .bestBuddy ? League.bestBuddyMaxLevel : core.league.maxLevel
        for ivs in [[0, 11, 15], [15, 15, 15], [1, 2, 3]].map(IVs.init) {
            let mine = IVMath.comparisonStats(species: species.id, species.base, ivs, maxLevel: maxLevel,
                                              maxCP: core.league.maxCP, shadow: core.isShadow)
            let spread = core.spread(ivs)
            #expect(mine?.stats == spread?.stats)
            #expect(mine?.level == spread?.level)
        }
    }

    @Test func decodesOffTheCallersActor() async throws {
        let core = try await DiveCore.decode(diveData(Fixture.minior))
        #expect(core.species == "Minior (Core only)")
    }

    /// Five spreads, so the last bits of each row are padding, and rows out of IV order.
    @Test func smallFile() throws {
        let core = try madeUpDive("good")
        #expect(core.spreads.map(\.ivs) == [[3, 1, 0], [0, 15, 15], [1, 9, 4], [15, 15, 15], [2, 4, 7]].map(IVs.init))
        #expect(core.spread(IVs([1, 9, 4]))?.cp == 1498)
        #expect(core.spread(IVs([1, 9, 5])) == nil)
        #expect(core.outcomes(of: IVs([1, 9, 5]), play: .pvpoke, setting: .standard) == nil)
        // The scores against the first opponent were 500, 600, 400, 500 and 501.
        #expect(core.spreads.map { core.outcomes(of: $0.ivs, play: .pvpoke, setting: .standard)?.first }
            == [.tie, .win, .loss, .tie, .win])
        #expect(core.plays == [.pvpoke])
        #expect(core.outcomes(of: IVs([1, 9, 4]), play: .pogodives, setting: .standard) == nil)
        #expect(core.outcomes(of: IVs([1, 9, 4]), play: .pvpoke,
                              setting: DiveSetting(opponentIVs: .rankOne, baits: false)) == nil)
    }
}

@Suite struct PgdxRefusalTests {
    /// Every made-up file the oracles refuse is refused, and for the right reason.
    @Test func madeUpFiles() throws {
        let shape: (String, [Int], [Int]) -> PgdxError = { .badSection($0, "shape \($1), not \($2)") }
        let expected: [String: PgdxError] = [
            "bad magic": .notPgdx,
            "container version 2": .unsupportedContainer(2),
            "header length too long": .badHeader("too long"),
            "header size wrong": .badHeader("damaged"),
            "header size huge": .badHeader("damaged"),
            "header checksum wrong": .badHeader("damaged"),
            "header stream damaged": .badHeader("damaged"),
            "padding after the header": .nonZeroPadding,
            "padding at the end": .nonZeroPadding,
            "total length wrong": .truncated,
            "byte appended": .truncated,
            "last byte missing": .truncated,
            "empty": .notPgdx,
            "section past the end": .badSection("spread.atk_iv", "out of bounds"),
            "section offset huge": .badSection("spread.atk_iv", "out of bounds"),
            "section size huge": .badSection("spread.atk_iv", "out of bounds"),
            "section offset negative": .badSection("spread.atk_iv", "out of bounds"),
            "raw size wrong": .badSection("spread.atk_iv", "damaged"),
            "raw size huge": .badSection("spread.atk_iv", "damaged"),
            "section checksum wrong": .badSection("spread.atk_iv", "damaged"),
            "sections swapped": .nonZeroPadding,
            "data length wrong": .badHeader("wrong data length"),
            "scores format": .unsupportedFormat("pgdx-scores", version: 2),
            "format version 1": .unsupportedFormat("pgdx-core", version: 1),
            "format version 3": .unsupportedFormat("pgdx-core", version: 3),
            "missing sp_rank": .missingSections(["spread.sp_rank"]),
            "missing ref_scores": .missingSections(["ref_scores"]),
            "unknown dtype": .badSection("spread.cp", "dtype u64"),
            "n_spreads too big": shape("spread.atk_iv", [5], [6]),
            "column shape wrong": shape("spread.hp", [4], [5]),
            "n_opponents too big": .inconsistent("counts"),
            "outcomes too short": .badSection("outcomes", "wrong length"),
            "padding bits": .badSection("outcomes", "non-zero padding bits"),
            "win and loss at once": .inconsistent("a win that is also a loss"),
            // The oracles read these.
            "IV of 16": .inconsistent("IVs of row 0"),
            "IVs repeated": .inconsistent("IVs of row 1"),
            "reference row past the end": .inconsistent("reference sp_rank_1"),
            "reference row of other IVs": .inconsistent("reference sp_rank_1"),
            "opponent repeated": .inconsistent("repeated opponent, scenario or mode"),
            "opponent names disagree": .inconsistent("counts"),
            "opponent table short": .inconsistent("counts"),
            "opponent IVs missing": .inconsistent("opponent One"),
            "modes out of order": .inconsistent("indices"),
            "unknown league": .inconsistent("league mini"),
        ]
        let files: [MadeUpFile] = try diveGolden("refusals")
        #expect(Set(files.map(\.name))
            == Set(expected.keys).union(["good", "opponents swapped", "opponent with other moves", "no section table"]))
        for file in files {
            var error: PgdxError?
            do throws(PgdxError) { _ = try DiveCore(file.data) } catch let refusal { error = refusal }
            if file.name == "no section table" {  // the message is Foundation's
                guard case .badHeader = error else { Issue.record("\(file.name): \(error as Any)"); continue }
            } else {
                #expect(error == expected[file.name], "\(file.name)")
            }
            if file.python != nil || file.js != nil { #expect(error != nil, "\(file.name)") }
        }
    }

    /// Cut anywhere, or with any one byte changed, a real file is refused and nothing crashes.
    @Test func damagedRealFile() throws {
        let good = try diveData(Fixture.talonflame)
        #expect(throws: Never.self) { try DiveCore(good) }
        for length in Array(0..<64) + Array(stride(from: 64, to: good.count, by: 211)) {
            #expect(throws: PgdxError.self, "cut to \(length)") { try DiveCore(good.prefix(length)) }
        }
        for offset in Array(0..<64) + Array(stride(from: 64, to: good.count, by: 397)) + Array(good.indices.suffix(8)) {
            var bad = good
            bad[offset] ^= 0x10
            #expect(throws: PgdxError.self, "byte \(offset)") { try DiveCore(bad) }
        }
    }

    @Test func mustBeTheFileInTheManifest() throws {
        let manifest = try DiveManifest(goldenData("dives/manifest"))
        let file = try #require(manifest.files.first { $0.name == Fixture.azumarill })
        #expect(throws: Never.self) { try DiveCore(diveData(Fixture.azumarill), publishedAs: file) }
        // The quick look at the header says the same as the whole file, and refuses another one.
        #expect(try DiveCore.opponents(in: diveData(Fixture.azumarill), publishedAs: file) == dive(Fixture.azumarill).opponents)
        #expect(throws: PgdxError.notAsPublished) { try DiveCore.opponents(in: diveData(Fixture.azumarillBestBuddy), publishedAs: file) }
        #expect(throws: PgdxError.notAsPublished) {
            try DiveCore(diveData(Fixture.azumarillBestBuddy), publishedAs: file)
        }
        // The same size, but another file.
        let text = String(decoding: try goldenData("dives/manifest"), as: UTF8.self)
        let other = try DiveManifest(Data(text.replacing("\(file.headerCRC)", with: "1").utf8))
        let listed = try #require(other.files.first { $0.name == file.name })
        #expect(listed.byteCount == file.byteCount)
        #expect(throws: PgdxError.notAsPublished) {
            try DiveCore(diveData(Fixture.azumarill), publishedAs: listed)
        }
    }
}

extension SHA256 {
    fileprivate mutating func update<T: FixedWidthInteger>(littleEndian value: T) {
        withUnsafeBytes(of: value.littleEndian) { update(bufferPointer: $0) }
    }
}

extension SHA256Digest {
    fileprivate var hex: String { map { String(format: "%02x", $0) }.joined() }
}
