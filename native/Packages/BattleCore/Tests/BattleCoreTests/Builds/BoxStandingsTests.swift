@testable import BattleCore
import Foundation
import Testing

@Suite struct BoxStandingsTests {
    private static let table = try! gopvpsimSpecies()

    private func engine(_ league: League, showsSimulated: Bool = true) throws -> VerdictEngine {
        let dex = try #require(DexNumbers(gamemaster: goldenData("gopvpsim_gamemaster"), species: Self.table))
        let source = TargetSource(try #require(BundledTargets(species: Self.table)))
        return VerdictEngine(species: Self.table, dex: dex, league: league, bestBuddy: false, sources: [showsSimulated ? source : source.droppingGenerated()])
    }

    /// - Parameter level: Nil for a copy without a CP.
    private func copy(_ id: String, _ ivs: IVs, level: Double? = 1) -> OwnedCopy {
        let species = Self.table[SpeciesID(rawValue: id)]!
        let known = level.flatMap { level in CPMultiplier.table.first { $0.level == level } }
        return OwnedCopy(updatedAt: .distantPast, pokemon: OwnedPokemon(
            species: species.name, cp: known.map { IVMath.cp(species.base, ivs, at: $0) } ?? 0, ivs: ivs, level: level ?? .nan))
    }

    private func spread(_ tier: BuildTier, of id: String, _ league: League = .great, skip: Int = 0) throws -> IVs {
        let builds = try #require(bundledBuilds.builds(for: SpeciesID(rawValue: id), in: league)?.presets[.allShields])
        return try #require(IVs.all.lazy.filter { builds.placement(of: $0).tier == tier }.dropFirst(skip).first)
    }

    private func standings(_ copies: [OwnedCopy], _ league: League = .great, _ preset: BuildPreset = .allShields,
                           showsSimulated: Bool = true, held: Set<String> = []) throws -> BoxStandings {
        BoxStandings(try engine(league, showsSimulated: showsSimulated).box(copies), preset: preset,
                     builds: { bundledBuilds.builds(for: $0, in: league) }, isWithheld: { held.contains($0.rawValue) })
    }

    @Test func groups() throws {
        let inBuild = copy("medicham", try spread(.primary, of: "medicham")), wide = copy("azumarill", try spread(.wide, of: "azumarill"))
        let both = try standings([inBuild, wide])
        #expect(both[.inBuild].map(\.id.rawValue).contains("medicham"))
        #expect(both[.notInBuild].map(\.id.rawValue).contains("azumarill"))  // Build 1 wide is not a build
        #expect(both.unsureText == nil)

        let held = try standings([inBuild], held: ["medicham"])
        #expect(held[.withheld].map(\.id.rawValue) == ["medicham"] && held[.inBuild].isEmpty)

        let tooHigh = try standings([copy("medicham", try spread(.primary, of: "medicham"), level: 51)])
        #expect(tooHigh[.noneFits].map(\.id.rawValue) == ["medicham"] && tooHigh.figure == "0 of 1")
    }

    /// The same groups by the builds of Ultra League, where Medicham and Azumarill have none.
    @Test func groupsInUltra() throws {
        let copies = [copy("talonflame", try spread(.primary, of: "talonflame", .ultra)), copy("virizion", try spread(.wide, of: "virizion", .ultra)),
                      copy("cresselia", IVs(15, 15, 15)!, level: 50), copy("medicham", try spread(.primary, of: "medicham"))]
        let all = try standings(copies, .ultra)
        #expect(all[.inBuild].map(\.id.rawValue) == ["talonflame"] && all[.notInBuild].map(\.id.rawValue) == ["virizion"])
        #expect(all[.noneFits].map(\.id.rawValue) == ["cresselia"] && all[.nothing].map(\.id.rawValue) == ["medicham"])
        #expect(all.figure == "1 of 3" && all.figureText == "species has a copy in a build" && all.restText == "1 more species has no builds")
        // The build of one league is not the build of the other.
        #expect(try standings([copies[3]], .great)[.inBuild].count == 1)
        for standing in BuildStanding.allCases {
            let note = standing.note(in: .ultra, isFirst: true)
            #expect(!note.contains("1500") && !note.contains("Great"))
        }
    }

    @Test func words() throws {
        let one = try standings([copy("medicham", try spread(.primary, of: "medicham"))])
        #expect(one.figure == "1 of 1" && one.figureText == "species has a copy in a build" && one.restText == nil)
        let none = try standings([copy("medicham", try spread(.outside, of: "medicham"))])
        #expect(none.figure == "0 of 1" && none.figureText == "species have a copy in a build")
        #expect(one.wholeBoxText == "In your whole Box, 1 of 1 species has a copy in a build.")
        let unknown = try standings([copy("medicham", try spread(.primary, of: "medicham"), level: nil)])
        #expect(unknown.inBuild == 1 && unknown.unsureText == "1 only if it still fits: level unknown")
        let empty = try standings([])
        #expect(empty.groups.isEmpty && empty.figure == nil && empty.figureText == nil)
        // All held back, and Master League: no figure and no words for one.
        let held = try standings([copy("medicham", try spread(.primary, of: "medicham"))], held: ["medicham"])
        #expect(held.figure == nil && held.figureText == nil)
        let master = try standings([copy("dialga", IVs(15, 15, 15)!)], .master)
        #expect(!master.groups.isEmpty && master.figure == nil && master.figureText == nil)
        // The species that the figure leaves out are named.
        let mixed = [copy("medicham", try spread(.primary, of: "medicham")), copy("dialga", IVs(15, 15, 15)!), copy("azumarill", try spread(.primary, of: "azumarill"))]
        #expect(try standings(Array(mixed.prefix(2))).restText == "1 more species has no builds")
        #expect(try standings(mixed, held: ["azumarill"]).restText == "1 more species has no builds; 1 has builds that are not shown")
        #expect(try standings([mixed[0], mixed[2]], held: ["azumarill"]).restText == "1 more species has builds that are not shown")
        for standing in BuildStanding.allCases {
            #expect(!standing.note(in: .great).isEmpty && !standing.note(in: .great).lowercased().contains("meet"))  // said of targets only
            #expect(!standing.note(in: .great, isFirst: true).lowercased().contains("meet"))
        }
        #expect(BuildStanding.inBuild.note(in: .great, isFirst: true)
                == "A build: IVs that share a set of simulated wins. A target: a stat goal; strict ones are met by very few IVs.")
        #expect(BuildStanding.noneFits.note(in: .ultra) == "Every copy is over 2500 CP or above level 50.")
    }

    /// The same answer as `BuildRecommendation`, which the page of a species shows, for every species and preset.
    @Test(arguments: League.allCases, BuildPreset.allCases) func agreesWithThePage(league: League, preset: BuildPreset) throws {
        var random = SystemRandomNumberGenerator()
        let ids = buildPages.filter { $0.league == league }.map(\.id) + [SpeciesID(rawValue: "gyarados")]
        let copies = ids.flatMap { id in
            (0..<Int.random(in: 1...3, using: &random)).map { _ in
                copy(id.rawValue, IVs.all.randomElement(using: &random)!, level: [1, 20, 30, 51, nil].randomElement(using: &random)!)
            }
        }
        let box = try engine(league).box(copies)
        let standings = BoxStandings(box, preset: preset, builds: { bundledBuilds.builds(for: $0, in: league) }, isWithheld: { _ in false })
        #expect(standings.groups.flatMap(\.species).count == box.all.count)
        for group in standings.groups {
            for verdict in group.species {
                let page = try #require(BuildRecommendation(
                    verdict.copies.map(\.diveCopy), as: verdict.id, in: league, preset: preset,
                    builds: bundledBuilds.builds(for: verdict.id, in: league), vintage: bundledBuilds.vintage, species: Self.table))
                let hasBuilds = page.verdicts.contains { $0.placement != nil }
                let expected: [BuildStanding] = !hasBuilds ? [.targetsOnly, .switchedOff, .nothing]
                    : page.best.isEmpty ? [.noneFits] : page.verdicts.contains { $0.place != nil && $0.placement!.tier.isBuild } ? [.inBuild] : [.notInBuild]
                #expect(expected.contains(group.standing), "\(verdict.id.rawValue) \(verdict.copies.map(\.ivText))")
                #expect((group.standing == .targetsOnly) == (!hasBuilds && !verdict.targets.isEmpty))
            }
        }
    }
}
