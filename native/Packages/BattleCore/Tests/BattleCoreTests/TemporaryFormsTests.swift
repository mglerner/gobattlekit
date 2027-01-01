@testable import BattleCore
import Foundation
import Testing

/// Mega and Primal forms: who can take them, and with what CP.
@Suite struct TemporaryFormsTests {
    private static let gamemaster = try! Data(contentsOf: URL(filePath: #filePath).deletingLastPathComponent()
        .appending(path: "../../../../App/Resources/gamemaster.json").standardized)
    private static let table = SpeciesTable(gamemaster: gamemaster)!
    private var species: SpeciesTable { Self.table }

    private func id(_ raw: String) -> SpeciesID { SpeciesID(rawValue: raw) }
    private func ivs(_ a: Int, _ d: Int, _ s: Int) -> IVs { IVs(a, d, s)! }

    private func engine(_ league: League = .great, user: [UserTarget] = [], bundled: Bool = true,
                        rule: FormOverLimit = .rule) throws -> VerdictEngine {
        let dex = try #require(DexNumbers(gamemaster: Self.gamemaster, species: species))
        return VerdictEngine(species: species, dex: dex, league: league, bestBuddy: false,
                             sources: (bundled ? [TargetSource(try #require(BundledTargets(species: species)))] : []) + [TargetSource(user: user, species: species)], formOverLimit: rule)
    }

    /// With the CP that the game shows for it now.
    private func copy(_ name: String, _ ivs: IVs, level: Double) throws -> OwnedCopy {
        let base = try #require(species.id(named: name).flatMap { species[$0] }).base
        let known = try #require(CPMultiplier.table.first { $0.level == level })
        return OwnedCopy(updatedAt: .distantPast, pokemon: OwnedPokemon(species: name, cp: IVMath.cp(base, ivs, at: known), ivs: ivs, level: level))
    }

    /// Every entry that the gamemaster calls a Mega has a base with the same number, by its id. There is no exception today.
    @Test func everyMegaHasItsBase() throws {
        struct File: Decodable {
            struct Entry: Decodable { let speciesId: String; let dex: Int; let tags: [String]? }
            let pokemon: [Entry]
        }
        let exceptions: Set<String> = []
        let entries = try JSONDecoder().decode(File.self, from: Self.gamemaster).pokemon
        let dex = Dictionary(entries.map { ($0.speciesId, $0.dex) }, uniquingKeysWith: { first, _ in first })
        var count = 0
        for entry in entries {
            let form = species[id(entry.speciesId)]?.temporary, isMega = entry.tags?.contains("mega") == true
            #expect(id(entry.speciesId).isTemporaryForm == isMega, "\(entry.speciesId)")
            guard isMega else { #expect(form == nil, "\(entry.speciesId)"); continue }
            count += 1
            if exceptions.contains(entry.speciesId) { continue }
            let base = try #require(form?.base, "\(entry.speciesId)")
            #expect(dex[base.rawValue] == entry.dex && species[base]?.isShadow == false && !base.isTemporaryForm, "\(entry.speciesId)")
            // `Gloss.form` says that it raises the CP.
            let level = CPMultiplier.table[38], spread = ivs(7, 8, 9)
            #expect(IVMath.cp(species[id(entry.speciesId)]!.base, spread, at: level) > IVMath.cp(species[base]!.base, spread, at: level), "\(entry.speciesId)")
        }
        #expect(count == 64)
        #expect(species[id("charizard_mega_y")]?.temporary?.base == id("charizard"))
        #expect(species[id("kyogre_primal")]?.temporary?.base == id("kyogre") && species[id("kyogre_primal")]?.temporary?.isPrimal == true)
        #expect(id("absol_mega_z").baseOfTemporaryForm == id("absol") && id("meganium").baseOfTemporaryForm == nil)
    }

    @Test func whoCanTakeThem() throws {
        let engine = try engine()
        func forms(_ raw: String) -> [String] { engine.temporaryForms(of: id(raw)).map(\.id.rawValue) }
        #expect(forms("sableye") == ["sableye_mega"] && forms("sableye_shadow") == [] && forms("sableye_mega") == [])
        #expect(forms("charmander") == ["charizard_mega_x", "charizard_mega_y"] && forms("charizard") == forms("charmander"))
        #expect(forms("charmander_shadow") == [] && forms("charizard_shadow") == [])
        #expect(engine.earlier(than: id("charizard_mega_x")) == [id("charmander"), id("charmeleon"), id("charizard")])
        // The gamemaster gives Galarian Slowpoke as the parent of Slowbro (Mega). A regional form is not the base.
        #expect(forms("slowpoke") == ["slowbro_mega"] && forms("slowpoke_galarian") == [] && forms("slowbro_galarian") == [])
        #expect(forms("raichu_alolan") == [] && forms("mewtwo_armored") == [])
        #expect(forms("ralts") == ["gallade_mega", "gardevoir_mega"])

        let owned = try ["Sableye", "Sableye (Shadow)", "Inkay", "Malamar", "Malamar (Shadow)"].map { try copy($0, ivs(4, 13, 15), level: 20) }
        func copies(_ raw: String) -> [String] { engine.copies(of: id(raw), in: owned).map(\.pokemon.species) }
        #expect(copies("sableye_mega") == ["Sableye"] && copies("sableye") == ["Sableye"])
        #expect(copies("malamar_mega") == ["Inkay", "Malamar"])
    }

    /// The same IVs and level, the form's stats and CP, and the league's limit on that CP, if nobody knew what the game does with one over it.
    @Test func cpIsOfTheForm() throws {
        let engine = try engine(rule: .notKnown), mega = try #require(species[id("sableye_mega")]), plain = try #require(species[id("sableye")])
        let low = try copy("Sableye", ivs(4, 13, 15), level: 20), high = try copy("Sableye", ivs(4, 15, 15), level: 45)
        #expect(high.pokemon.cp <= 1500)
        let page = try #require(engine.verdict(for: mega.id, copies: [low, high])), own = try #require(engine.verdict(for: plain.id, copies: [low, high]))
        let fits = try #require(page.copies.first { $0.id == low.id }), over = try #require(page.copies.first { $0.id == high.id })
        let built = try #require(IVMath.stats(mega.base, ivs(4, 13, 15), maxLevel: 50, maxCP: 1500, shadow: false))
        #expect(fits.stats == built && built.cp <= 1500 && built.level > 20)
        // The level cannot go down.
        let cp = IVMath.cp(mega.base, ivs(4, 15, 15), at: try #require(CPMultiplier.table.first { $0.level == 45 }))
        #expect(cp > 1500 && over.build == .overCP(cp) && over.targets.isEmpty)
        #expect(over.sentence == "\(cp) CP as Sableye (Mega), over 1500. Whether the game scales that down is not known.")
        #expect(page.headline.hasSuffix("1 is over 1500 CP as Sableye (Mega)."), "\(page.headline)")
        // On its own page the same copy fits.
        #expect(own.copies.allSatisfy { $0.stats != nil && $0.evolvesFrom == nil })
        #expect(fits.evolvesFrom == "Sableye" && fits.stillToEvolve == nil)
        let inkay = try #require(engine.verdict(for: id("malamar_mega"), copies: [try copy("Inkay", ivs(4, 13, 15), level: 10)]))
        #expect(inkay.copies[0].stillToEvolve == "Inkay")
        // A Pokemon that was scanned while it was one.
        let scanned = try #require(engine.verdict(for: mega.id, copies: [try copy("Sableye (Mega)", ivs(4, 13, 15), level: 20)]))
        #expect(scanned.copies[0].evolvesFrom == nil && scanned.copies[0].stats == built)
    }

    /// The app's rule: judged at the highest level under the limit. Of nothing but such a form.
    @Test func scaledDown() throws {
        #expect(FormOverLimit.rule == .scaledDown)
        let engine = try engine(), unknown = try self.engine(rule: .notKnown)
        let low = try copy("Sableye", ivs(4, 15, 15), level: 20), high = try copy("Sableye", ivs(4, 15, 15), level: 45)
        let page = try #require(engine.verdict(for: id("sableye_mega"), copies: [low, high]))
        let a = try #require(page.copies.first { $0.id == low.id }), b = try #require(page.copies.first { $0.id == high.id })
        #expect(a.build == b.build && a.targets == b.targets && !b.targets.isEmpty && a.scaledNote == nil && !page.hasFormOverLimit)
        #expect(b.scaledNote == "It is level 45 and plays at level \(levelText(b.stats!.level))." && b.diveCopy.level == b.stats?.level)
        #expect(b.sentence.hasSuffix(b.scaledNote!) && a.diveCopy.level == 20)
        // It is level 29 at 1496 CP in the dive, and the CP of the plain one there is 1129.
        let known = try #require(engine.checker.stats(of: id("sableye_mega"), ivs(4, 13, 15)))
        #expect(known.level == 29 && known.cp == 1496)
        // A best buddy at level 51 plays at the same level as any other, and its rank is of the same list.
        let buddy = try #require(engine.verdict(for: id("sableye_mega"), copies: [copy("Sableye", ivs(4, 15, 15), level: 51)])).copies[0]
        #expect(buddy.build == a.build && buddy.bestBuddyNote == nil && buddy.scaledNote?.hasPrefix("It is level 51 ") == true)
        // Without a CP it fits all the same.
        let typed = OwnedPokemon(species: "Sableye", ivs: ivs(4, 15, 15)), check = try #require(engine.check(typed, among: []).last)
        #expect(check.id == id("sableye_mega") && !check.copy.mayBePastCap && check.copy.possibleCount == 0 && check.limit == nil)
        #expect(engine.check(high.pokemon, among: []).allSatisfy { $0.limit == nil })
        let plain = try copy("Azumarill", ivs(15, 15, 15), level: 50)
        #expect(engine.verdict(for: id("azumarill"), copies: [plain])?.copies[0].build == unknown.verdict(for: id("azumarill"), copies: [plain])?.copies[0].build)
        if case .fits = engine.verdict(for: id("azumarill"), copies: [plain])?.copies[0].build { Issue.record("an Azumarill was scaled down") }
    }

    /// The highest CP that a Sableye may show, against the matcher at every level.
    @Test func checkSaysBoth() throws {
        let engine = try engine(rule: .notKnown), spread = ivs(4, 13, 15)
        let checks = try engine.check(copy("Sableye", spread, level: 20).pokemon, among: [])
        #expect(checks.map(\.id.rawValue) == ["sableye", "sableye_mega"] && checks[0].limit == nil)
        let limit = try #require(checks[1].limit)
        #expect(limit.text == "Fits as Sableye (Mega) if this Sableye's CP is \(limit.cp) or less. Whether the game scales a higher one down is not known.")
        for level in CPMultiplier.table where level.level <= 50 {
            let fits = engine.checker.stats(of: id("sableye_mega"), spread, from: level.level) != nil
            #expect(fits == (IVMath.cp(species[id("sableye")]!.base, spread, at: level) <= limit.cp), "\(level.level)")
        }
        #expect(try engine.check(copy("Sableye (Shadow)", spread, level: 20).pokemon, among: []).map(\.id.rawValue) == ["sableye_shadow"])
    }

    /// One copy is one Pokemon of the Box, whatever it is checked as.
    @Test func boxCountsACopyOnce() throws {
        let low = try copy("Sableye", ivs(4, 13, 15), level: 20), high = try copy("Sableye", ivs(4, 15, 15), level: 45)
        let shadow = try copy("Sableye (Shadow)", ivs(4, 13, 15), level: 20)
        let box = try engine().box([low, high, shadow])
        #expect(Set(box.all.map(\.id.rawValue)) == ["sableye", "sableye_mega", "sableye_shadow"])
        #expect(box[id("sableye_mega")]?.copies.count == 2 && box[id("sableye")]?.copies.count == 2)
        // The one that is over the limit as a Mega is checked as itself.
        #expect(box.copyCount == 3 && box.checkedCopies.count == 3 && box.pastCap.isEmpty)
        #expect(box.countText() == "3 Pokemon in your Box, all checked against targets" && box.hitCopyCount <= 3)

        func any(_ name: String) -> UserTarget { UserTarget(updatedAt: .distantPast, species: name, league: .great, name: "Any", spec: .object([])) }
        let both = try engine(user: [any("Sableye"), any("Sableye (Mega)")], bundled: false).box([low, high])
        #expect(both.hits.count == 2 && both.hitFigure == "2 of 2")
        // With targets for the Mega alone, a Sableye still has its own row, and none is "over 1500 CP": it fits as it is.
        let mega = try engine(user: [any("Sableye (Mega)")], bundled: false, rule: .notKnown).box([low, high])
        #expect(mega.hits.map(\.id.rawValue) == ["sableye_mega"] && mega.withoutTargets.map(\.id.rawValue) == ["sableye"])
        #expect(mega.countText() == "2 Pokemon in your Box. Not checked: 1 without targets" && mega.hitFigure == "1 of 1")
        // Too high as both, but not "once evolved".
        let fifty = try copy("Medicham", ivs(15, 15, 15), level: 50)
        let past = try engine(user: [any("Medicham"), any("Medicham (Mega)")], bundled: false, rule: .notKnown).box([fifty])
        #expect(past.countText() == "1 Pokemon in your Box. Not checked: 1 over 1500 CP")
        // As the game has it, that one is too high as itself only.
        let lowered = try engine(user: [any("Medicham"), any("Medicham (Mega)")], bundled: false).box([fifty])
        #expect(lowered.countText() == "1 Pokemon in your Box" && lowered.pastCap.isEmpty && lowered.hits.map(\.id.rawValue) == ["medicham_mega"])
        // Without targets for the Mega, only the page lists it, as for an evolution without targets.
        #expect(try engine(bundled: false).box([low]).all.map(\.id.rawValue) == ["sableye"])
    }

    // MARK: Words

    @Test func neverEvolvesIntoOne() throws {
        let mega = try #require(species[id("sableye_mega")]), charizard = try #require(species[id("charizard_mega_x")])
        let kyogre = try #require(species[id("kyogre_primal")]), medicham = try #require(species[id("medicham")])
        #expect(mega.noCopies == ("You have no Sableye that can Mega Evolve", "A shadow cannot."))
        #expect(charizard.noCopies == ("You have no Charizard that can Mega Evolve", "Nor anything that evolves into one. A shadow cannot."))
        #expect(kyogre.noCopies.headline == "You have no Kyogre that can undergo Primal Reversion")
        #expect(medicham.noCopies == ("You have no Medicham yet", "Nor anything that evolves into it."))
        #expect(TargetTally("x", [], of: mega).sentence == "You have no Sableye in your box that can Mega Evolve.")
        #expect(TargetTally("x", [], of: charizard).sentence == "You have no Charizard in your box that can Mega Evolve, nor anything that evolves into one.")
        let high = try copy("Sableye", ivs(4, 15, 15), level: 45), gloss = "A Mega Evolution keeps IVs and level and raises CP. The CP that a copy has now is what the game shows; every other CP here is as Sableye (Mega)."
        func form(_ species: Species, _ copies: [OwnedCopy] = [], _ rule: FormOverLimit = .rule) throws -> String? { Gloss.form(try #require(engine(rule: rule).verdict(for: species.id, copies: copies))) }
        #expect(try form(mega) == gloss && form(mega, [high], .notKnown) == gloss + " Builds and wins here are for one of 1500 CP or less.")
        #expect(try form(mega, [high]) == gloss + " In the Mega leagues the game lowers a CP over the limit for the battle; this app assumes to the highest level that fits.")
        #expect(try form(kyogre)?.hasPrefix("A Primal Reversion keeps") == true && form(medicham) == nil)
        #expect(mega.temporary?.linkText(from: id("sableye")) == "Its Mega Evolution, which has builds in this league")
        #expect(charizard.temporary?.linkText(from: id("charmander")) == "The Mega Evolution of Charizard, which has builds in this league")
    }

    /// The answer of the page and its rows, with the builds.
    @Test func cpSaysWhatItIsOf() throws {
        let engine = try engine(rule: .notKnown)
        func page(_ owned: [OwnedCopy], as raw: String = "sableye_mega", _ engine: VerdictEngine = engine) throws -> (BuildAnswer, BuildWords, BuildRecommendation) {
            let verdict = try #require(engine.verdict(for: id(raw), copies: owned))
            let recommendation = try #require(BuildRecommendation(
                verdict.copies.map(\.diveCopy), as: id(raw), in: .great, preset: .allShields, builds: bundledBuilds.builds(for: id(raw), in: .great),
                vintage: bundledBuilds.vintage, species: species))
            let checks = Dictionary(uniqueKeysWithValues: verdict.copies.map { ($0.id.uuidString, $0) }), name = verdict.species.name
            return (try #require(BuildAnswer(recommendation, species: name, league: .great, checks: checks)),
                    BuildWords(recommendation, species: name, league: .great, checks: checks), recommendation)
        }
        let regions = try #require(bundledBuilds.builds(for: id("sableye_mega"), in: .great)?.presets[.allShields])
        let good = try #require(IVs.all.first { regions.placement(of: $0).tier == .primary })
        let low = try copy("Sableye", good, level: 20), high = try copy("Sableye", ivs(4, 15, 15), level: 45), high2 = try copy("Sableye", ivs(5, 15, 15), level: 45)
        let built = try #require(engine.checker.stats(of: id("sableye_mega"), good))
        let (answer, words, recommendation) = try page([low, high])
        #expect(answer.headline == "The one copy that fits: \(good.text).")
        #expect(words.levelFact(recommendation.verdicts[0]) == "Level 20 to \(levelText(built.level)), for \(built.cp) CP as Sableye (Mega).")
        #expect(try page([copy("Sableye", good, level: built.level)]).0.headline == "Your one copy: \(good.text).")
        let one = try page([high]).0, two = try page([high, high2]).0
        #expect(one.headline == "Your one copy, 4/15/15, is over 1500 CP as Sableye (Mega).")
        #expect(one.details[0].hasPrefix("It would have ") && one.details[0].hasSuffix(" CP as Sableye (Mega), over 1500. Whether the game scales that down is not known."))
        #expect(two.headline == "Your 2 copies are all over 1500 CP as Sableye (Mega)." && two.details == ["Whether the game scales that down is not known."])
        // As the game has it, it is a copy like any other, at the level that it plays at.
        let scaled = try page([high], self.engine()), stats = try #require(engine.checker.stats(of: id("sableye_mega"), ivs(4, 15, 15)))
        #expect(scaled.2.verdicts[0].place == 1 && scaled.2.verdicts[0].isReady)
        #expect(scaled.0[.cost]!.value == "None: level 45, plays at \(levelText(stats.level))")
        #expect(scaled.1.levelFact(scaled.2.verdicts[0]) == "Level 45, plays at level \(levelText(stats.level)): \(stats.cp) CP as Sableye (Mega).")
        #expect(!scaled.0.spoken.contains("not known"))
        let typed = OwnedCopy(updatedAt: .distantPast, pokemon: OwnedPokemon(species: "Sableye", ivs: good)), unknown = try page([typed], self.engine())
        #expect(unknown.0.headline == "Your one copy: \(good.text).")
        #expect(unknown.1.text(.levelUnknown, about: unknown.2.verdicts[0]) == "Its level is unknown. It plays at level \(levelText(built.level)) at most.")
        #expect(unknown.1.placeOnPage(unknown.2.verdicts[0]) == "Would be your only Sableye (Mega)." && unknown.1.placeFigure(unknown.2.verdicts[0])?.doubt == nil)
        // Nothing of this on its own page.
        #expect(try !page([low, high], as: "sableye").0.spoken.contains("(Mega)"))
    }

    /// The game's search finds the Sableye, which is what one looks for.
    @Test func searchNotesAreOfTheBase() throws {
        let string = try #require(SearchString(species: species[id("sableye_mega")]!, dex: 302, qualifying: [ivs(4, 13, 15)]))
        #expect(string.text.hasPrefix("+sableye&"))
        #expect(species.searchNotes(for: species[id("sableye_mega")]!, string) == ["This string also finds shadow Sableye, whose stats differ."])
    }
}
