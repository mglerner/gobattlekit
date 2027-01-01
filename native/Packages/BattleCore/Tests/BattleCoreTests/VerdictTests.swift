@testable import BattleCore
import Foundation
import Testing

@Suite struct VerdictTests {
    private let species: SpeciesTable
    private let bundled: BundledTargets

    init() throws {
        species = try gopvpsimSpecies()
        bundled = try #require(BundledTargets(species: species))
    }

    private func engine(_ league: League = .great, bestBuddy: Bool = false, user: [UserTarget] = [],
                        bundled useBundled: Bool = true) throws -> VerdictEngine {
        let dex = try #require(DexNumbers(gamemaster: goldenData("gopvpsim_gamemaster"), species: species))
        return VerdictEngine(species: species, dex: dex, league: league, bestBuddy: bestBuddy,
                             sources: (useBundled ? [TargetSource(bundled)] : []) + [TargetSource(user: user, species: species)])
    }

    private func copy(_ name: String, _ ivs: [Int], level: Double = 15, cp: Int = 500,
                      gender: OwnedPokemon.Gender? = nil) -> OwnedCopy {
        OwnedCopy(updatedAt: .distantPast, pokemon: OwnedPokemon(species: name, cp: cp, ivs: IVs(ivs), level: level, gender: gender))
    }

    private func target(_ species: String, _ name: String, league: League = .great, _ json: String) -> UserTarget {
        UserTarget(updatedAt: .distantPast, species: species, league: league, name: name, spec: RawJSON(json)!)
    }

    /// Every species with targets and some without, pre-evolutions, high levels and bad ones.
    private var manyCopies: [OwnedCopy] {
        var state: UInt64 = 7
        func next(_ limit: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int(state >> 33) % limit
        }
        let lines = bundled.targets.entries.compactMap(\.id).flatMap { species.evolution.lines[$0] ?? [$0] }
        return (0..<400).map { _ in
            let id = lines[next(lines.count)]
            let level = [1, 8.5, 15, 20, 24.5, 30, 40, 50, 50.5, 51, 15.25, .nan][next(12)]
            return copy(species[id]!.name, [next(16), next(16), next(16)], level: level,
                        gender: [nil, .male, .female][next(3)])
        }
    }

    /// The explanations may not disagree with the matcher that the Python goldens check. Python knows nothing of Mega forms but what the
    /// gamemaster's families say, so they are left out here: see `TemporaryFormsTests`.
    @Test(arguments: League.allCases, [false, true]) func agreesWithTheChecker(league: League, bestBuddy: Bool) throws {
        let engine = try engine(league, bestBuddy: bestBuddy)
        let copies = manyCopies
        // Those above the level cap already are best buddies, which the matcher checks at its own cap of 51.
        let isAbove = { (copy: OwnedCopy) in copy.pokemon.level > engine.checker.maxLevel }
        let buddies = TargetChecker(species: species, league: league, maxLevel: League.bestBuddyMaxLevel)
        let hits = engine.checker.hits(for: copies.filter { !isAbove($0) }.map(\.pokemon), targets: bundled.targets)
            .merging(buddies.hits(for: copies.filter(isAbove).map(\.pokemon), targets: bundled.targets), uniquingKeysWith: +)
            .filter { !$0.key.isTemporaryForm }
        let found = engine.box(copies).hits.filter { !$0.id.isTemporaryForm }
        #expect(Set(found.map(\.id)) == Set(hits.keys))
        for verdict in found {
            let expected = hits[verdict.id]!
            let found = verdict.copies.filter { $0.metCount > 0 }
            #expect(found.count == expected.count)
            for hit in expected {
                let copy = try #require(found.first { $0.copy.pokemon == hit.pokemon })
                #expect(copy.stats == hit.stats)
                #expect(copy.targets.filter(\.isMet).map { $0.id.split(separator: ".", maxSplits: 1).last.map(String.init) } == hit.matched)
            }
        }
    }

    /// A row of the box counts the copies that the page of its species lists.
    @Test(arguments: League.allCases) func rowsAndPagesListTheSame(league: League) throws {
        let engine = try engine(league), copies = manyCopies
        let box = engine.box(copies)
        for row in box.all {
            #expect(Set(row.copies.map(\.id)) == Set(engine.copies(of: row.id, in: copies).map(\.id)), "\(row.id)")
        }
        let squirtle = copy("Squirtle", [1, 2, 3])
        #expect(engine.copies(of: SpeciesID(rawValue: "wartortle"), in: [squirtle]).count == 1)
    }

    @Test func everyCopyHasAPlace() throws {
        let copies = manyCopies + [copy("Missingno", [1, 2, 3])]
        let box = try engine().box(copies)
        let shown = (box.hits + box.misses + box.withoutTargets).flatMap(\.copies).map(\.id) + box.unrecognized.map(\.id)
        #expect(Set(shown) == Set(copies.map(\.id)))
        #expect(box.unrecognized.count == 1 && box.copyCount == copies.count)
        for verdict in box.hits + box.misses {
            for copy in verdict.copies where copy.stats != nil {
                for target in copy.targets {
                    // Every miss of these targets is explained.
                    if case .missed(let reasons) = target.outcome { #expect(!reasons.isEmpty) }
                    #expect(target.outcome != .unreadable)
                }
            }
        }
    }

    @Test func sentences() throws {
        let engine = try engine(user: [
            target("Medicham", "Listed", #"{"ivs": [[5, 15, 15]]}"#),
            target("Medicham", "Top", #"{"onlytop": 5}"#),
        ], bundled: false)
        func sentence(_ ivs: [Int], level: Double = 15) throws -> String {
            try #require(engine.verdict(for: SpeciesID(rawValue: "medicham"), copies: [copy("Medicham", ivs, level: level)])).copies[0].sentence
        }
        #expect(try sentence([5, 15, 15]) == "Meets all 2 targets.")
        #expect(try sentence([15, 0, 0]).hasPrefix("Misses both targets. "))
        // This spread is over 1500 CP there, whoever's buddy it is.
        #expect(try sentence([5, 15, 15], level: 50.5).hasSuffix(" CP, limit 1500."))
        #expect(try sentence([0, 14, 14], level: 50.5).hasPrefix("Misses both targets. "))
        #expect(try sentence([0, 14, 14], level: 50.5).hasSuffix(" At level 50.5 it must be a best buddy, so it counts up to level 51."))
        #expect(try sentence([5, 15, 15], level: .nan) == "Its level could not be read, so it was not checked.")

        let azumarill = try self.engine(bundled: true)
        let box = azumarill.box([copy("Azumarill", [0, 15, 15]), copy("Marill", [15, 0, 0])])
        let verdict = try #require(box[SpeciesID(rawValue: "azumarill")])
        #expect(verdict.copies.map(\.sentence) == [
            "Meets Attack 101.32. Closest miss: Defense 136.99, short by 15.72 defense.",
            "Misses all 4 targets. Closest: Defense 136.99, short by 0.42 defense.",
        ])
        #expect(verdict.copies.contains { $0.evolvesFrom == "Marill" })
        #expect(verdict.headline == "Targets: met by 1 of 2 copies (15/0/0)." && verdict.reach == .some(0.5))
    }

    /// The line and the mark beside it in the Box: which copy, never full if a target is missed, and no word about copies that were not
    /// checked but that they were not.
    @Test func countsInTheBox() throws {
        let engine = try engine(), id = SpeciesID(rawValue: "azumarill")
        func verdict(_ copies: [OwnedCopy]) throws -> SpeciesVerdict { try #require(engine.verdict(for: id, copies: copies)) }
        let one = try verdict([copy("Azumarill", [15, 0, 0])])
        #expect(one.headline == "Your one copy meets 1 of 4 targets." && one.reach == .some(0.25))
        let none = try verdict([copy("Azumarill", [0, 0, 0])])
        #expect(none.headline == "Your one copy misses all 4 targets." && none.reach == .none)
        let high = copy("Azumarill", [15, 15, 15], level: 50), high2 = copy("Azumarill", [14, 15, 15], level: 50)
        #expect(try verdict([high]).headline == "Targets not checked: over 1500 CP." && verdict([high]).reach == .unchecked)
        #expect(try verdict([high, high2]).headline == "Targets not checked: all 2 are over 1500 CP." && verdict([high, high2]).reach == .unchecked)
        #expect(try verdict([high, copy("Azumarill", [0, 0, 0], level: .nan)]).headline == "Targets not checked: 1 is over 1500 CP, 1 has no known level.")
        #expect(try verdict([copy("Marill", [15, 15, 15], level: 50)]).headline == "Targets not checked: over 1500 CP as Azumarill.")
        #expect(try verdict([high, copy("Azumarill", [15, 0, 0])]).headline == "Targets: met by the one copy that fits (15/0/0). 1 is over 1500 CP.")
        #expect(try verdict([high, copy("Azumarill", [0, 0, 0])]).headline == "Targets: not met by the one copy that fits. 1 is over 1500 CP.")
        // Without a CP, nobody knows that it fits.
        let may = OwnedCopy(updatedAt: .distantPast, pokemon: OwnedPokemon(species: "Azumarill", ivs: IVs(15, 0, 0)!))
        #expect(try verdict([high, may, copy("Azumarill", [0, 0, 0])]).headline
                == "Targets: met by none of the 2 copies that were checked. 1 may, if it still fits 1500 CP. 1 is over 1500 CP.")
        let mixed = try verdict([high, copy("Azumarill", [15, 0, 0]), copy("Azumarill", [0, 0, 0])])
        #expect(mixed.headline == "Targets: met by 1 of the 2 copies that fit (15/0/0). 1 is over 1500 CP." && mixed.reach == .some(1.0 / 3))
        #expect(mixed.outdatedNote == nil)
        let five = try verdict((0..<5).map { copy("Azumarill", [15, 0, $0]) })
        if five.hitCount == 5 { #expect(five.headline.hasSuffix(" and 3 more).") && five.reach != .all) }

        // Full only if no copy misses anything.
        let own = try self.engine(user: [target("Gyarados", "Mine", #"{"attack": 1}"#)], bundled: false)
        #expect(own.verdict(for: SpeciesID(rawValue: "gyarados"), copies: [copy("Gyarados", [0, 0, 0]), copy("Gyarados", [1, 0, 0])])?.reach == .all)
        #expect(own.verdict(for: SpeciesID(rawValue: "gyarados"), copies: [copy("Gyarados", [0, 0, 0]), copy("Gyarados", [15, 15, 15], level: 50)])?.reach == .some(0.5))
    }

    /// Of the whole Box, only those that could meet a target are counted.
    @Test func boxFigureCountsOnlyCheckedCopies() throws {
        let box = try engine().box([copy("Azumarill", [15, 0, 0]), copy("Azumarill", [0, 0, 0]), copy("Azumarill", [15, 15, 15], level: 50),
                                    copy("Gyarados", [0, 15, 15]), copy("Missingno", [1, 2, 3])])
        #expect(box.copyCount == 5 && box.hitFigure == "1 of 2" && box.hitText == "checked Pokemon meets a target")
        let nothing = try engine().box([copy("Gyarados", [0, 15, 15])])
        #expect(nothing.hitFigure == "None" && nothing.hitText == "of your Pokemon was checked against a target")
    }

    /// Under the figure of the Box, and of an import, which is only some of it.
    @Test func boxWords() throws {
        let hit = copy("Azumarill", [15, 0, 0]), hit2 = copy("Azumarill", [15, 0, 1]), miss = copy("Azumarill", [0, 0, 0])
        let high = copy("Azumarill", [15, 15, 15], level: 50), untargeted = copy("Gyarados", [0, 15, 15]), unknown = copy("Missingno", [1, 2, 3])
        let box = try engine().box([hit, hit2, miss, high, untargeted, unknown])
        func text(_ copies: OwnedCopy...) -> String { box.hitText(among: Set(copies.map(\.id))) }
        #expect(text(hit, hit2, miss, high, untargeted, unknown) == "2 of the 3 checked meet a target")
        // Not the hit that is no part of the import.
        #expect(text(hit, miss, high) == "1 of the 2 checked meets a target")
        #expect(text(miss) == "0 of the 1 checked meet a target")
        #expect(text(high, untargeted, unknown) == "None of these was checked against a target" && text() == text(high))
        // Two species with targets from one copy are one that meets a target.
        let both = try engine(user: [target("Marill", "Mine", #"{"stamina": 1}"#)]).box([copy("Marill", [15, 0, 0])])
        #expect(both.hits.count == 2 && both.hitText(among: both.checkedCopies) == "1 of the 1 checked meets a target")

        #expect(box.countText() == "6 Pokemon in your Box. Not checked: 1 over 1500 CP, 1 without targets, 1 not recognized")
        #expect(box.hitFigure == "2 of 3")  // and 3 not checked are the 6
        #expect(try engine().box([hit, untargeted]).countText() == "2 Pokemon in your Box. Not checked: 1 without targets")
        #expect(try engine().box([hit, miss]).countText() == "2 Pokemon in your Box, all checked against targets")
        // One reason for each, and they add up.
        let every = try engine().box([hit, high, copy("Marill", [15, 15, 15], level: 50), copy("Azumarill", [1, 1, 1], level: .nan), untargeted, unknown])
        #expect(every.countText() == "6 Pokemon in your Box. Not checked: 2 over 1500 CP (1 once evolved), 1 without a known level, 1 without targets, 1 not recognized")
        #expect(box.countText { "<\($0)>" } == "<6> Pokemon in your Box. Not checked: <1> over 1500 CP, <1> without targets, <1> not recognized")
        #expect(BoxVerdict.outdatedText == "Some targets may be out of date")
    }

    /// Most species with builds in Ultra League have no targets there. A copy of what evolves into one is listed with it all the same.
    @Test(arguments: [League.great, .ultra]) func speciesWithBuildsAreInTheBox(league: League) throws {
        let dex = try #require(DexNumbers(gamemaster: goldenData("gopvpsim_gamemaster"), species: species))
        let withBuilds = Set(bundledBuilds.species(in: league))
        func engine(_ builds: Set<SpeciesID>) -> VerdictEngine {
            VerdictEngine(species: species, dex: dex, league: league, bestBuddy: false, sources: [TargetSource(bundled)], speciesWithBuilds: builds)
        }
        let with = engine(withBuilds), without = engine([])
        var added = 0
        for one in species.all where !one.id.isTemporaryForm {
            let copy = copy(one.name, [1, 14, 14], level: 10), now = with.builds(of: copy.pokemon), before = without.builds(of: copy.pokemon)
            // What the targets give stays, and every page with builds that lists the copy has a row.
            let pages = withBuilds.filter { !with.copies(of: $0, in: [copy]).isEmpty }
            #expect(Set(now) == Set(before.filter { $0 != one.id || pages.isEmpty || !with.targets(for: $0).isEmpty }).union(pages), "\(one.name): \(now)")
            #expect(Set(now).count == now.count && now.allSatisfy { species[$0]?.isShadow == one.isShadow })
            added += Set(now).subtracting(before).count
        }
        #expect(league == .great || added > 50)
        if league == .ultra {
            let box = with.box([copy("Tadbulb", [1, 14, 14], level: 10)])
            #expect(box.all.map(\.id.rawValue) == ["bellibolt"] && box.countText() == "1 Pokemon in your Box. Not checked: 1 without targets")
            #expect(without.box([copy("Tadbulb", [1, 14, 14], level: 10)]).all.map(\.id.rawValue) == ["tadbulb"])
        }
    }

    /// The row of the Box says so when what its copies meet may not hold anymore, and only then.
    @Test func outdatedInTheBox() throws {
        let medicham = SpeciesID(rawValue: "medicham"), dex = try #require(DexNumbers(gamemaster: goldenData("gopvpsim_gamemaster"), species: species))
        func row(_ copies: [OwnedCopy], changed: Set<SpeciesID> = [medicham], own: [UserTarget] = []) throws -> SpeciesVerdict {
            let engine = VerdictEngine(species: species, dex: dex, league: .great, bestBuddy: false,
                                       sources: [TargetSource(bundled, changed: changed), TargetSource(user: own, species: species)])
            return try #require(engine.box(copies)[medicham])
        }
        let good = copy("Medicham", [7, 15, 13]), bad = copy("Medicham", [0, 0, 0])
        #expect(try row([good]).notedHeadline == "Your one copy meets 2 of 4 targets. Those targets may be out of date.")
        #expect(try row([good, bad]).notedHeadline == "Targets: met by 1 of 2 copies (7/15/13). Those targets may be out of date.")
        let any = target("Medicham", "Any", "{}")
        #expect(try row([good], own: [any]).notedHeadline == "Your one copy meets 3 of 5 targets. Some of those targets may be out of date.")
        // Nothing outdated is said to be met, or nothing is outdated.
        #expect(try row([bad]).notedHeadline == "Your one copy misses all 4 targets.")
        #expect(try row([bad], own: [any]).notedHeadline == "Your one copy meets 1 of 5 targets.")
        #expect(try row([good], changed: []).notedHeadline == "Your one copy meets 2 of 4 targets.")
        // One target, by its label: moves have changed since.
        let bax = try #require(engine(.ultra).box([copy("Baxcalibur", [3, 10, 6])])[SpeciesID(rawValue: "baxcalibur")])
        #expect(bax.notedHeadline == "Your one copy meets 1 of 2 targets. That target may be out of date.")
    }

    @Test func gaps() {
        #expect(Shortfall.below(.defense, by: 0.4249).text == "0.42 defense")
        #expect(Shortfall.below(.attack, by: 0.00421).text == "0.0042 attack")
        #expect(Shortfall.below(.attack, by: 0.00001).text == "less than 0.0001 attack")
        #expect(Shortfall.below(.hp, by: 3).text == "3 HP")
        #expect(Shortfall.notListed(count: 1).text == "not the one listed IV spread")
    }

    /// A user's own target, and a bundled one for its evolution, both count.
    @Test func sourcesAreCheckedApart() throws {
        let engine = try engine(user: [target("Marill", "Mine", #"{"stamina": 1}"#)])
        let box = engine.box([copy("Marill", [15, 0, 0])])
        #expect(Set(box.hits.map(\.id.rawValue)) == ["marill", "azumarill"])
        #expect(box.hitCopyCount == 1)
    }

    @Test func overTheCapIsShown() throws {
        let verdict = try #require(engine().verdict(for: SpeciesID(rawValue: "azumarill"),
                                                    copies: [copy("Azumarill", [15, 15, 15], level: 50)]))
        guard case .overCP(let cp) = verdict.copies[0].build else { Issue.record("\(verdict.copies[0].build)"); return }
        #expect(cp > 1500)
        #expect(verdict.copies[0].sentence == "Too high: \(cp) CP, limit 1500.")
        #expect(verdict.copies[0].targets.isEmpty)
    }

    @Test func bestBuddyLevels() throws {
        let copies = [copy("Medicham", [0, 14, 14], level: 51)], own = [target("Medicham", "Mine", #"{"stamina": 1}"#)]
        for setting in [false, true] {
            let box = try engine(bestBuddy: setting, user: own).box(copies)
            #expect(box.hits.count == 1 && box.pastCap.isEmpty)
            let copy = try #require(box.hits.first?.copies.first)
            // With the setting on, every copy is checked like that, so there is nothing to say.
            #expect(copy.isBestBuddy == !setting && (copy.bestBuddyNote == nil) == setting)
            #expect(copy.maxLevel == 51 && copy.stats?.level == 51)
        }
    }

    /// With the setting off, a copy above level 50 gets the same verdict as with it on; one at 50 stays at 50.
    @Test func bestBuddyLevelIsCheckedAt51() throws {
        let off = try engine(), on = try engine(bestBuddy: true), id = SpeciesID(rawValue: "medicham")
        for spread in [[0, 14, 14], [1, 14, 14], [2, 15, 14]] {
            func verdict(_ engine: VerdictEngine, _ level: Double) throws -> CopyVerdict {
                try #require(engine.verdict(for: id, copies: [copy("Medicham", spread, level: level)])?.copies.first)
            }
            for level in [50.5, 51] {
                let a = try verdict(off, level), b = try verdict(on, level)
                #expect(a.stats == b.stats && a.rank == b.rank && a.targets == b.targets && a.stats?.level == 51)
                #expect(a.sentence == b.sentence + " At level \(levelText(level)) it must be a best buddy, so it counts up to level 51.")
                #expect(a.shortSentence.hasSuffix("up to level 51.") && b.bestBuddyNote == nil)
            }
            let normal = try verdict(off, 50)
            #expect(!normal.isBestBuddy && normal.stats?.level == 50 && normal.bestBuddyNote == nil)
            // 51.5 is no level.
            #expect(try verdict(off, 51.5).build == .unknownLevel)
        }
        // Over the CP cap is still over, and Master has nothing above its cap.
        let over = try #require(off.verdict(for: SpeciesID(rawValue: "azumarill"), copies: [copy("Azumarill", [15, 15, 15], level: 51)])?.copies.first)
        #expect(over.sentence.hasSuffix(" CP, limit 1500."))
        let florges = try #require(engine(.master).verdict(for: SpeciesID(rawValue: "florges"), copies: [copy("Florges", [15, 15, 15], level: 51)])?.copies.first)
        #expect(!florges.isBestBuddy)
        // The ruler reaches as far as the copy does.
        let page = try #require(off.verdict(for: id, copies: [copy("Medicham", [0, 14, 14], level: 51)]))
        let stats = try #require(page.copies.first?.stats?.stats)
        for line in page.lines { #expect(line.range.contains(line.stat.value(in: stats))) }
    }

    /// With simulated targets off, nobody says that there are none.
    @Test func switchedOffIsNotNone() throws {
        let dex = try #require(DexNumbers(gamemaster: goldenData("gopvpsim_gamemaster"), species: species))
        func engine(_ league: League, _ sources: [TargetSource]) -> VerdictEngine {
            VerdictEngine(species: species, dex: dex, league: league, bestBuddy: false, sources: sources)
        }
        let copies = [copy("Medicham", [7, 15, 13]), copy("Gyarados", [0, 15, 15])]
        let all = TargetSource(bundled), medicham = SpeciesID(rawValue: "medicham")
        let off = engine(.great, [all.droppingGenerated().droppingGenerated()]), box = off.box(copies)
        #expect(box.switchedOff.map(\.id) == [medicham] && box.withoutTargets.map(\.id.rawValue) == ["gyarados"])
        #expect(box.hasSwitchedOff && box.all.count == 2 && box[medicham] != nil)
        let page = try #require(box[medicham])
        #expect(page.noTargets == "The 4 simulated targets for Medicham in Great League are switched off.")
        #expect(page.copies[0].sentence == page.noTargets && page.copies[0].shortSentence == page.noTargets)
        #expect(box.withoutTargets[0].noTargets == "There are no targets for Gyarados in Great League.")
        #expect(NoTargets.sentence("Medicham", .great, switchedOff: 1) == "The one simulated target for Medicham in Great League is switched off.")

        let on = engine(.great, [all]).box(copies)
        #expect(on.switchedOff.isEmpty && !on.hasSwitchedOff && on[medicham]?.noTargets == nil)
        #expect(!engine(.ultra, [all.droppingGenerated()]).box(copies).hasSwitchedOff)  // none are simulated there
    }

    /// What a copy meets may not hold anymore, and only a floor of that tier is called strict.
    @Test func outdatedAndStrict() throws {
        let bax = SpeciesID(rawValue: "baxcalibur"), page = try #require(engine(.ultra).verdict(for: bax, copies: [
            copy("Baxcalibur", [3, 10, 6]), copy("Baxcalibur", [15, 0, 0])]))
        #expect(page.copies[0].shortSentence == "Meets General Bulk. That target may be out of date.")
        #expect(page.copies[1].metCount == 0 && page.copies[1].outdatedNote == nil)
        #expect(page.copies[0].sentence.hasSuffix("That target may be out of date."))
        #expect(page.targets.map(page.rarity) == ["Only 1 of 4096 IV spreads meets it.", "1909 of 4096 IV spreads meet it."])

        let medicham = SpeciesID(rawValue: "medicham"), dex = try #require(DexNumbers(gamemaster: goldenData("gopvpsim_gamemaster"), species: species))
        func first(_ changed: Set<SpeciesID>) throws -> CopyVerdict {
            let engine = VerdictEngine(species: species, dex: dex, league: .great, bestBuddy: false,
                                       sources: [TargetSource(bundled, changed: changed), TargetSource(user: [target("Medicham", "Any", "{}")], species: species)])
            let page = try #require(engine.verdict(for: medicham, copies: [copy("Medicham", [7, 15, 13])]))
            #expect(page.targets.map(page.rarity).count { $0.hasPrefix("Strict: ") } == 4)
            #expect(page.rarity(of: page.targets.last!) == "4096 of 4096 IV spreads meet it.")
            return page.copies[0]
        }
        #expect(try first([]).outdatedNote == nil && first([bax]).outdatedNote == nil)
        #expect(try first([medicham]).shortSentence == "Meets Defense 139.48, Defense 138.23, and Any. Defense 139.48 and Defense 138.23 may be out of date.")
        #expect(!BundledTargets.Vintage.outdatedNote(date: "x", hasChanged: false).contains("may no longer hold"))
    }

    /// Not knowing is not missing.
    @Test func tallies() throws {
        let id = SpeciesID(rawValue: "azumarill"), engine = try engine()
        let met = copy("Azumarill", [15, 0, 0]), misses = copy("Azumarill", [0, 15, 15])
        let may = OwnedCopy(updatedAt: .distantPast, pokemon: OwnedPokemon(species: "Azumarill", ivs: IVs(15, 0, 0)!))
        let noLevel = copy("Azumarill", [15, 0, 0], level: .nan), high = copy("Azumarill", [15, 15, 15], level: 50)
        func tally(_ copies: OwnedCopy...) throws -> TargetTally {
            let page = try #require(engine.verdict(for: id, copies: copies))
            return TargetTally(try #require(page.targets.first { $0.name == "Attack 101.32" }).id, page.copies, of: page.species)
        }
        func fresh(_ copy: OwnedCopy) -> OwnedCopy { OwnedCopy(updatedAt: .distantPast, pokemon: copy.pokemon) }
        #expect(try tally().sentence == "You have none in your box, nor anything that evolves into it.")
        #expect(try tally(met).sentence == "Your one copy meets it.")
        #expect(try tally(misses).sentence == "Your one copy misses it.")
        #expect(try tally(may).sentence == "Your one copy may meet it, if it still fits 1500 CP.")
        #expect(try tally(noLevel).sentence == "Your one copy was not checked: no known level.")
        #expect(try tally(noLevel, high).sentence == "None of your 2 copies was checked. 1 is over 1500 CP. 1 has no known level.")
        #expect(try tally(misses, fresh(misses)).sentence == "None of your 2 copies meets it.")
        #expect(try tally(misses, high).sentence == "The one copy that was checked misses it. 1 is over 1500 CP.")
        #expect(try tally(misses, may).sentence == "None of your 2 copies is sure to meet it. 1 may, if it still fits 1500 CP.")
        #expect(try tally(met, may, misses, high, noLevel).sentence
                == "1 of your 5 copies meets it. 1 more may, if it still fits 1500 CP. 1 is over 1500 CP. 1 has no known level.")

        let many = try tally(met, may, misses, fresh(misses), fresh(misses), fresh(misses), high)
        let id2 = many.met[0].targets.first { $0.target.name == "Attack 101.32" }!.id
        #expect(many.closest(to: id2)?.id == may.id)
        let near = copy("Azumarill", [14, 0, 0]), far = copy("Azumarill", [0, 15, 15])
        #expect(try tally(met, far, near).closest(to: id2)?.id == near.id)
        #expect(try tally(high, noLevel).closest(to: id2) == nil)
        #expect(many.uncheckedSentence == "1 is over 1500 CP.")
    }

    @Test func coverage() throws {
        #expect(try League.allCases.map { try engine($0).speciesWithTargets.count } == [68, 2, 2])
    }

    @Test func search() throws {
        let engine = try engine()
        let id = SpeciesID(rawValue: "azumarill"), targets = engine.targets(for: id)
        guard case .found(let all) = engine.search(for: id, targets: targets),
              case .found(let one) = engine.search(for: id, targets: [targets[0]]) else { Issue.record("no string"); return }
        #expect(all.qualifyingCount >= one.qualifyingCount)
        #expect(SearchVerdict.honesty(one) == "This search finds \(one.matchedCount) IV spreads; \(one.qualifyingCount) meet the target.")
        #expect(engine.search(for: id, targets: []) == .nothingQualifies)
    }

    @Test func rulerLines() throws {
        let verdict = try #require(engine().verdict(for: SpeciesID(rawValue: "azumarill"), copies: []))
        #expect(verdict.lines.map(\.stat) == [.attack, .defense, .hp])
        #expect(verdict.lines[1].ticks.map(\.value) == [136.99, 137.82, 138.66])
        #expect(verdict.lines[2].ticks.isEmpty)
        #expect(verdict.lines[1].position(verdict.lines[1].range.upperBound) == 1)
    }

    /// A copy past one floor of a target that asks for more has not met it, and the ruler does not say so.
    @Test func rulerFollowsTheVerdict() throws {
        let engine = try engine(user: [target("Medicham", "Both", #"{"attack": 105, "defense": 139}"#), target("Medicham", "One", #"{"attack": 105}"#),
                                       target("Medicham", "Ranked", #"{"attack": 1, "onlytop": 1}"#)], bundled: false)
        let unknown = OwnedCopy(updatedAt: .distantPast, pokemon: OwnedPokemon(species: "Medicham", ivs: IVs(9, 9, 9)!))
        let page = try #require(engine.verdict(for: SpeciesID(rawValue: "medicham"), copies: [copy("Medicham", [15, 0, 0]), unknown]))
        let attack = page.lines[0], known = try #require(page.copies.first { $0.id != unknown.id }), stats = try #require(known.stats?.stats)
        #expect(attack.ticks.allSatisfy { $0.value <= stats.attack } && attack.ticks.count == 3)
        #expect(known.outcomes.filter { $0.value == .met }.keys.sorted() == ["user.One"])
        let spoken = attack.spoken(stats.attack, outcomes: known.outcomes)
        #expect(spoken.contains("Both, target missed") && spoken.contains("One, target met") && spoken.contains("Ranked, target missed"))
        let other = page.copies.first { $0.id == unknown.id }!
        #expect(attack.spoken(200, outcomes: other.outcomes).contains("One, target met if it still fits the CP limit"))
        #expect(attack.spoken(200, outcomes: [:]).contains("One, target not checked"))
    }

    @Test func whatATargetAsks() throws {
        let engine = try engine(user: [
            target("Medicham", "Floors", #"{"attack": 105.5, "stamina": 130}"#),
            target("Medicham", "Listed", #"{"ivs": [[5, 15, 15], [0, 1, 2]]}"#),
            target("Medicham", "Top", #"{"onlytop": 5}"#),
        ], bundled: false)
        let asks = engine.targets(for: SpeciesID(rawValue: "medicham")).map { ($0.name, $0.asks) }
        #expect(Dictionary(uniqueKeysWithValues: asks) == [
            "Floors": "Attack 105.50 or more; HP 130 or more.",
            "Listed": "IVs 5/15/15, 0/1/2.",
            "Top": "IV rank 5 or better.",
        ])
    }

    /// The count beside each target is the number of spreads that the checker lets through.
    @Test func spreadCounts() throws {
        let engine = try engine()
        for name in ["tinkaton", "azumarill"] {
            let id = SpeciesID(rawValue: name)
            let verdict = try #require(engine.verdict(for: id, copies: []))
            #expect(!verdict.targets.isEmpty && verdict.qualifyingCounts.count == verdict.targets.count)
            for target in verdict.targets {
                let spec = try #require(target.target)
                #expect(verdict.qualifyingCounts[target.id] == engine.checker.qualifying(anyOf: [spec], for: id).count)
            }
        }
    }

    @Test func shortSentences() throws {
        let verdict = try #require(engine().verdict(for: SpeciesID(rawValue: "azumarill"), copies: [
            copy("Azumarill", [0, 15, 15]), copy("Marill", [15, 0, 0]), copy("Azumarill", [15, 15, 15], level: 50)]))
        let texts = Dictionary(uniqueKeysWithValues: verdict.copies.map { ($0.ivText, $0.shortSentence) })
        #expect(texts["15/0/0"] == "Meets Attack 101.32.")
        #expect(texts["0/15/15"] == "Misses Defense 136.99, short by 0.42 defense.")
        #expect(texts["15/15/15"]?.hasSuffix(" CP, limit 1500.") == true)
    }

    @Test func headlines() throws {
        let id = SpeciesID(rawValue: "azumarill")
        let verdict = try #require(engine().verdict(for: id, copies: [
            copy("Azumarill", [15, 0, 0]), copy("Azumarill", [0, 0, 0]), copy("Azumarill", [15, 15, 15], level: 50),
            OwnedCopy(updatedAt: .distantPast, pokemon: OwnedPokemon(species: "Azumarill", ivs: IVs(15, 1, 0)!))]))
        let copies = Dictionary(uniqueKeysWithValues: verdict.copies.map { ($0.ivText, $0) })
        let met = try #require(copies["15/0/0"]), none = try #require(copies["0/0/0"])
        let count = met.targets.count
        #expect(met.headline == "Meets \(met.metCount) of \(count) targets.")
        #expect(none.headline == "Misses all \(count) targets.")
        #expect(copies["15/1/0"]?.headline.hasPrefix("May meet 1 of") == true)
        // A copy that was not checked says why, and no count.
        #expect(copies["15/15/15"]?.headline == copies["15/15/15"]?.sentence)

        for copy in verdict.copies {
            #expect(Set(copy.closestFirst.map(\.id)) == Set(copy.targets.map(\.id)))
        }
        #expect(met.closestFirst.first?.isMet == true)
        #expect(none.closestFirst.first?.id == none.closestMiss?.id)
        let own = try #require(engine(user: [target("Gyarados", "Mine", #"{"attack": 1}"#)], bundled: false)
            .verdict(for: SpeciesID(rawValue: "gyarados"), copies: [copy("Gyarados", [0, 0, 0])]))
        #expect(own.copies[0].headline == "Meets the one target.")
    }

    /// What a Pokemon page lists: the species, what evolves into it, and never the other of shadow and not.
    @Test func copiesOfASpecies() throws {
        let copies = ["Azumarill", "Marill", "Medicham", "Marill (Shadow)", "Missingno"].map { copy($0, [1, 2, 3]) }
        let engine = try engine()
        #expect(engine.copies(of: SpeciesID(rawValue: "azumarill"), in: copies).map(\.pokemon.species) == ["Azumarill", "Marill"])
        #expect(engine.copies(of: SpeciesID(rawValue: "marill"), in: copies).map(\.pokemon.species) == ["Marill"])
    }
}
