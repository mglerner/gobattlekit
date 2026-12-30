@testable import BattleCore
import Foundation
import Testing

@Suite struct BundledBuildsTests {
    /// Every spread of every page and preset is where the site's own code puts it.
    @Test func groupsLikeTheSite() throws {
        let expected: BuildGoldens = try golden("build_groups")
        #expect(expected.pages.count == 8 && expected.hashes.count == 147)
        #expect(Set(buildPages.map(\.builds.page)) == Set(expected.hashes.keys))
        for (name, page) in expected.pages {
            let found = buildPage(name)
            #expect(found.league.rawValue == page.league)
            for (key, groups) in page.presets {
                let preset = try #require(BuildPreset(rawValue: key).flatMap { found.builds.presets[$0] })
                #expect(IVs.all.map { preset.placement(of: $0).heading } == groups.headings, "\(name) \(key)")
            }
        }
        for page in buildPages {
            let hashes = try #require(expected.hashes[page.builds.page])
            #expect(Set(page.builds.presets.keys.map(\.rawValue)) == Set(hashes.keys))
            for (preset, builds) in page.builds.presets {
                var names: [String] = [], digits: [UInt8] = []
                for ivs in IVs.all {
                    let heading = builds.placement(of: ivs).heading
                    if !names.contains(heading) { names.append(heading) }
                    digits.append(48 + UInt8(names.firstIndex(of: heading)!))
                }
                let text = names.joined(separator: "\n") + "\n" + String(decoding: digits, as: UTF8.self)
                #expect(sha256(Data(text.utf8)) == hashes[preset.rawValue], "\(page.builds.page) \(preset)")
            }
        }
    }

    @Test func everyPage() throws {
        let table = try gopvpsimSpecies()
        #expect(bundledBuilds.unreadable == 0)
        #expect(bundledBuilds.species(in: .great).count == 68 && bundledBuilds.species(in: .ultra).count == 77)
        #expect(bundledBuilds.species(in: .master).isEmpty)
        for page in buildPages {
            let label: Comment = "\(page.builds.page)"
            let builds = page.builds
            #expect(table.id(species: builds.diveSpecies, shadow: builds.isShadow) == page.id, label)
            #expect(Set(builds.presets.keys) == Set(BuildPreset.allCases), label)
            #expect(!builds.moveset.fast.isEmpty && !builds.moveset.charged.isEmpty, label)
            for preset in builds.presets.values {
                let primary = try #require(preset[.primary])
                #expect(preset.builds.first == primary, label)
                #expect(preset.decisionMatchups <= builds.decisionMatchups, label)
                if let wide = preset[.wide]?.region.spreads {
                    #expect(IVs.all.allSatisfy { !primary.region.spreads.contains($0) || wide.contains($0) }, label)
                }
                for build in preset.builds {
                    #expect(build.region.spreads.contains(build.best.ivs), label)
                    #expect(build.guaranteedInPreset <= min(build.region.guaranteed, preset.decisionMatchups), label)
                    #expect(build.region.reachability.qualifying == build.region.spreads.count, label)
                    #expect(build.region.reachability.total == 4096)
                }
                // The one text that says whether the rule can be taken at its word.
                for region in preset.builds.map(\.region) where !region.rule.hasPrefix("no two- or") {
                    #expect((region.ruleCaveat == nil) == region.notes.contains { $0.hasPrefix("The rule fits exactly") },
                            label)
                }
            }
        }
    }

    @Test func vintage() throws {
        struct Provenance: Decodable {
            struct Stamps: Decodable { let engine_hash, gamemaster_hash: String }
            let stamps: Stamps
        }
        let vintage = bundledBuilds.vintage
        let dives: Provenance = try diveGolden("provenance")
        #expect(vintage.stamps == DiveStamps(engineHash: dives.stamps.engine_hash,
                                             gamemasterHash: dives.stamps.gamemaster_hash))
        #expect(vintage.stamps == (try dive(Fixture.azumarill)).stamps)
        #expect(vintage.rankingsDate == "2026-12-19" && vintage.renderedDate == "2026-12-20")
        #expect(vintage.levelCap == League.great.maxLevel)
        #expect(vintage.gopvpsimCommit.count == 40)
    }

    /// gopvpsim rounds 99.5% and more to "100%" beside nonzero counts; the app must not repeat that.
    @Test func noInexactRuleIsSaidToCoverEverything() throws {
        var seen = 0
        for page in buildPages {
            for preset in page.builds.presets.values {
                for region in preset.builds.map(\.region) + preset.families {
                    guard let caveat = region.ruleCaveat else { continue }
                    #expect(!caveat.hasPrefix("100%"))
                    if caveat.hasPrefix("over 99% of the same spreads (") { seen += 1 }
                }
            }
        }
        #expect(seen > 0)
    }

    @Test func texts() throws {
        let builds = try #require(buildPage("azumarill-great-league").builds.presets[.evenShields])
        #expect(builds.label == "Even shields (0v0, 1v1, 2v2)")
        #expect(builds.decisionMatchups == 37)
        let primary = try #require(builds[.primary])
        #expect(primary.region.name == "Build 1 (primary)")
        #expect(primary.region.rule.hasPrefix("Def >= 130.20 and HP >= 186"))
        #expect(primary.region.ruleCaveat?.hasPrefix("99% of the same spreads") == true)
        #expect(primary.region.reachability.qualifying == 1027)
        #expect(primary.guaranteedInPreset == 18 && primary.region.guaranteed == 33)
        #expect(primary.best == .init(ivs: IVs(0, 11, 15)!, wins: 117, total: 201))
        let stairs = try #require(buildPage("altaria-great-league").builds.presets[.allShields]?[.primary]?.region)
        #expect(stairs.steps.count == 8 && stairs.steps.first == .init(stamina: 133, defense: 156))
    }

    @Test func miniorHasTwoPages() {
        let id = SpeciesID(rawValue: "minior_core")
        #expect(bundledBuilds.all(for: id, in: .great).map(\.diveSpecies) == ["Minior (Core)", "Minior (Core only)"])
        #expect(bundledBuilds.builds(for: id, in: .great)?.diveSpecies == "Minior (Core)")
    }

    // MARK: What a Pokemon can be built as

    @Test func buildable() throws {
        let table = try gopvpsimSpecies()
        func names(_ id: String, _ league: League) -> [String] {
            bundledBuilds.buildable(from: SpeciesID(rawValue: id), in: league, species: table).map(\.rawValue)
        }
        #expect(names("azumarill", .great) == ["azumarill"])
        #expect(names("squirtle", .great) == ["blastoise", "wartortle"])
        #expect(names("wartortle", .great) == ["wartortle", "blastoise"])
        #expect(names("swablu_shadow", .great) == ["altaria_shadow"])
        #expect(names("magikarp", .great) == [])
        // The gamemaster has Munchlax become both.
        #expect(names("snorlax_shadow", .ultra) == ["snorlax_shadow"] && names("munchlax", .ultra) == ["snorlax"])
    }

    /// Whatever the gamemaster's families say, no Mega is offered to anything but itself.
    @Test func megasAreNeverOffered() throws {
        let families = Data("""
        {"pokemon":[
         {"speciesId":"sableye","speciesName":"Sableye","baseStats":{"atk":141,"def":136,"hp":137},
          "family":{"id":"F","evolutions":["sableye_mega"]}},
         {"speciesId":"sableye_mega","speciesName":"Sableye (Mega)","baseStats":{"atk":151,"def":216,"hp":137},
          "family":{"id":"F","parent":"sableye"}}]}
        """.utf8)
        let mega = SpeciesID(rawValue: "sableye_mega"), sableye = SpeciesID(rawValue: "sableye")
        let table = try #require(SpeciesTable(gamemaster: families))
        #expect(table.evolution.finalForms(of: sableye) == [mega])
        #expect(!bundledBuilds.all(for: mega, in: .great).isEmpty)
        #expect(bundledBuilds.buildable(from: sableye, in: .great, species: table) == [sableye])
        #expect(bundledBuilds.buildable(from: mega, in: .great, species: table) == [mega])

        struct Gamemaster: Decodable {
            struct Entry: Decodable { let speciesId, speciesName: String }
            let pokemon: [Entry]
        }
        for entry in try golden("gopvpsim_gamemaster", as: Gamemaster.self).pokemon {
            let isTemporary = entry.speciesName.contains("(Mega") || entry.speciesName.contains("(Primal")
            #expect(SpeciesID(rawValue: entry.speciesId).isTemporaryForm == isTemporary, "\(entry.speciesId)")
        }
    }

    // MARK: Damaged files

    static func file(_ change: (inout [String: Any]) -> Void) throws -> Data {
        let url = try #require(resourceURL)
        var json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        change(&json)
        return try JSONSerialization.data(withJSONObject: json)
    }

    /// The test bundle and the package's bundle sit side by side.
    static var resourceURL: URL? {
        let bundles = Bundle.module.bundleURL.deletingLastPathComponent()
        return Bundle(url: bundles.appending(path: "BattleCore_BattleCore.bundle"))?
            .url(forResource: "bundled_builds", withExtension: "json")
    }

    @Test func truncated() throws {
        let whole = try Self.file { _ in }
        #expect(BundledBuilds(whole) != nil)
        for length in [0, 1, 100, whole.count / 2, whole.count - 1] {
            #expect(BundledBuilds(whole.prefix(length)) == nil, "\(length)")
        }
        #expect(BundledBuilds(try Self.file { $0["version"] = 2 }) == nil)
        #expect(BundledBuilds(try Self.file { $0["format"] = "x" }) == nil)
        #expect(BundledBuilds(Data("[]".utf8)) == nil)
    }

    /// Changes Azumarill's Great League page.
    static func azumarill(_ change: (inout [String: Any]) -> Void) throws -> BundledBuilds {
        try #require(BundledBuilds(file {
            var leagues = $0["leagues"] as! [String: Any], great = leagues["great"] as! [String: Any]
            var pages = great["azumarill"] as! [[String: Any]]
            change(&pages[0])
            great["azumarill"] = pages
            leagues["great"] = great
            leagues["mini"] = ["pikachu": []]
            $0["leagues"] = leagues
            $0["new key"] = 1
        }))
    }

    /// Damage costs the page or preset it is in and is counted. Nothing is placed by a region that is wrong.
    @Test func damaged() throws {
        let id = SpeciesID(rawValue: "azumarill")
        func changingBuild(_ change: (inout [String: Any]) -> Void) throws -> BundledBuilds {
            try Self.azumarill {
                var presets = $0["presets"] as! [String: Any], flat = presets["flat"] as! [String: Any]
                var builds = flat["builds"] as! [[String: Any]]
                change(&builds[1])
                flat["builds"] = builds
                presets["flat"] = flat
                $0["presets"] = presets
            }
        }
        // 1 is the unknown league.
        let same = try Self.azumarill { _ in }
        #expect(same.unreadable == 1 && same.builds(for: id, in: .great) == bundledBuilds.builds(for: id, in: .great))
        let noMoveset = try Self.azumarill { $0["moveset"] = 5 }
        #expect(noMoveset.unreadable == 2 && noMoveset.builds(for: id, in: .great) == nil)
        #expect(noMoveset.species(in: .great).count == 67)

        let changes: [(inout [String: Any]) -> Void] = [
            { $0["role"] = "sideways" }, { $0["role"] = "primary" }, { $0["mask"] = 99 }, { $0["mask"] = -1 },
            { $0["size"] = 1 }, { $0["rule"] = nil }, { $0["best"] = [4096, 1, 1] }, { $0["steps"] = [[1]] },
        ]
        for change in changes {
            let damaged = try changingBuild(change)
            #expect(damaged.unreadable == 2)
            #expect(damaged.builds(for: id, in: .great).map { Set($0.presets.keys) } == [.evenShields, .oneShield])
        }
        let badMasks = try Self.azumarill { $0["masks"] = ["!", "AAAA"] }
        #expect(badMasks.unreadable == 4 && badMasks.builds(for: id, in: .great) == nil)
    }
}
