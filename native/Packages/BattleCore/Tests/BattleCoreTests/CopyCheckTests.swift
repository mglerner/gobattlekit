@testable import BattleCore
import Foundation
import Testing

@Suite struct CopyCheckTests {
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

    private func copy(_ pokemon: OwnedPokemon) -> OwnedCopy { OwnedCopy(updatedAt: .distantPast, pokemon: pokemon) }
    private func ivs(_ a: Int, _ d: Int, _ s: Int) -> IVs { IVs(a, d, s)! }
    private func low(_ name: String, _ ivs: IVs) -> OwnedPokemon { OwnedPokemon(species: name, cp: 500, ivs: ivs, level: 15) }

    /// Without a CP nothing is claimed for certain, and nothing is taken for level 1.
    @Test func withoutCP() throws {
        let unknown = OwnedPokemon(species: "Azumarill", ivs: ivs(15, 0, 0))
        #expect(unknown.hasNoCP && unknown.level.isNaN && unknown.cpText == "CP not entered")
        #expect(low("Azumarill", ivs(1, 2, 3)).cpText == "500 CP")
        let engine = try engine()
        let copy = try #require(engine.check(unknown, among: []).first).copy
        let known = try #require(engine.check(low("Azumarill", ivs(15, 0, 0)), among: []).first).copy
        #expect(known.metCount == 1 && copy.metCount == 0 && copy.possibleCount == 1)
        #expect(copy.rank == known.rank && copy.stats == known.stats && copy.mayBePastCap)
        #expect(copy.sentence.hasPrefix("May meet Attack 101.32, if it still fits 1500 CP. Closest miss:"))
        #expect(copy.targets.filter { !$0.isMet && $0.outcome != .metIfUnderCap }.count == copy.targets.count - 1)

        let box = engine.box([self.copy(unknown)])
        #expect(box.hits.isEmpty && box.hitCopyCount == 0 && box.possible.map(\.id.rawValue) == ["azumarill"])
        #expect(box.possible[0].headline == "Your one copy may meet 1 of 4 targets, if it still fits 1500 CP.")
        #expect(box.possible[0].boxLine != nil && box.hitCopyCount == 0 && box.checkedCopies.count == 1)
        #expect(box[SpeciesID(rawValue: "azumarill")] != nil && box.pastCap.isEmpty)

        // Master has no cap that an Azumarill can be past.
        let own = UserTarget(updatedAt: .distantPast, species: "Azumarill", league: .master, name: "Any", spec: .object([]))
        let masterEngine = try self.engine(.master, user: [own])
        let master = try #require(masterEngine.check(unknown, among: []).first).copy
        #expect(!master.mayBePastCap && master.sentence == "Meets Any.")
    }

    @Test func comparisonWithTheBestCopy() throws {
        let engine = try engine()
        func compare(_ new: OwnedPokemon, _ others: [OwnedPokemon]) throws -> String? {
            let check = try #require(engine.check(new, among: others.map(copy)).first)
            return check.comparison
        }
        let attacker = low("Azumarill", ivs(15, 0, 0)), rankOne = low("Azumarill", ivs(0, 15, 15))
        #expect(try compare(attacker, []) == nil)
        #expect(try compare(attacker, [rankOne]) == "Meets more targets than your 0/15/15 at 500 CP: this one meets Attack 101.32.")
        #expect(try compare(rankOne, [attacker]) == "Meets fewer targets than your 15/0/0 at 500 CP, which meets Attack 101.32.")
        #expect(try compare(attacker, [rankOne, attacker]) == "You already have one with these IVs, at 500 CP, and none of your copies meets more targets.")
        #expect(try compare(rankOne, [rankOne]) == "You already have one with these IVs, at 500 CP.")
        #expect(try compare(rankOne, [OwnedPokemon(species: "Azumarill", ivs: ivs(0, 15, 15))]) == "You already have one with these IVs.")
        let worse = try compare(low("Marill", ivs(2, 14, 14)), [rankOne])
        let byRank = try #require(worse)
        #expect(byRank.hasPrefix("Worse IV rank than your 0/15/15 at 500 CP (") && byRank.hasSuffix("). Neither meets a target."), "\(byRank)")
        #expect(try compare(OwnedPokemon(species: "Azumarill", ivs: ivs(15, 0, 0)), [rankOne])
            == "Meets more targets than your 0/15/15 at 500 CP: this one meets Attack 101.32, if this one still fits 1500 CP.")
        // The one that loses is worse whether it is past the cap or not.
        #expect(try compare(OwnedPokemon(species: "Azumarill", ivs: ivs(0, 15, 15)), [attacker])
            == "Meets fewer targets than your 15/0/0 at 500 CP, which meets Attack 101.32.")
        let built = OwnedPokemon(species: "Azumarill", cp: 1700, ivs: ivs(15, 15, 15), level: 50)
        #expect(try compare(built, [rankOne]) == nil)
        #expect(try compare(rankOne, [built])?.contains("could not be checked") == true)
        // Ranks at two level caps are not compared.
        let buddy = OwnedPokemon(species: "Medicham", cp: 1431, ivs: ivs(0, 14, 14), level: 51)
        let own = UserTarget(updatedAt: .distantPast, species: "Medicham", league: .great, name: "Any", spec: .object([]))
        let any = try self.engine(user: [own], bundled: false)
        #expect(any.check(low("Medicham", ivs(0, 15, 14)), among: [copy(buddy)]).first?.comparison
            == "IV rank not compared with your 0/14/14 at 1431 CP: that one counts as a best buddy, up to level 51. Both meet the same targets.")
        // The Pokemon page orders by build, so no copy is called the best or worse here.
        for new in [attacker, rankOne, low("Azumarill", ivs(7, 7, 7))] {
            let text = try #require(try compare(new, [low("Azumarill", ivs(1, 14, 11)), attacker]))
            for word in ["best copy", "Better than", "Worse than"] { #expect(!text.contains(word)) }
        }
        // Medicham has nothing to do with it.
        #expect(try compare(attacker, [low("Medicham", ivs(0, 15, 15))]) == nil)
    }

    /// The CP limit against the matcher itself: at every level, the copy fits exactly if its CP is within it.
    @Test func evolutionLimit() throws {
        let engine = try engine()
        for (name, final) in [("Marill", "azumarill"), ("Tinkatink", "tinkaton"), ("Quagsire (Shadow)", nil), ("Mankey", "annihilape")] {
            let id = try #require(species.id(named: name)), base = try #require(species[id]).base
            for spread in [ivs(0, 15, 15), ivs(15, 0, 0), ivs(7, 8, 9)] {
                let check = try #require(engine.check(OwnedPokemon(species: name, ivs: spread), among: []).first)
                guard let final else { #expect(check.limit == nil); continue }
                #expect(check.id.rawValue == final)
                let limit = try #require(check.limit)
                for cpm in CPMultiplier.table where cpm.level <= 50 {
                    let cp = IVMath.cp(base, spread, at: cpm)
                    let fits = engine.checker.stats(of: check.id, spread, from: cpm.level) != nil
                    #expect(fits == (cp <= limit.cp), "\(name) \(cpm.level)")
                }
            }
        }
        let check = try #require(engine.check(OwnedPokemon(species: "Marill", ivs: ivs(0, 15, 15)), among: []).first)
        #expect(check.limit?.text == "Fits as Azumarill if this Marill's CP is \(check.limit!.cp) or less.")
        // At level 50 and under 1500 there is no CP that is too much.
        let meditite = try #require(engine.check(OwnedPokemon(species: "Meditite", ivs: ivs(0, 0, 0)), among: []).first)
        #expect(meditite.limit == nil)
    }

    /// A pre-evolution is never told to power up to its own cap, which would put it over the cap once evolved.
    @Test func evolvesFirst() throws {
        let engine = try engine()
        func advice(_ pokemon: OwnedPokemon, _ id: String, _ engine: VerdictEngine, hasBuilds: Bool = false) -> PowerUpAdvice {
            engine.powerUpAdvice(for: pokemon, as: SpeciesID(rawValue: id), hasBuilds: hasBuilds)
        }
        let mankey = low("Mankey", ivs(5, 15, 15))
        guard case .evolveFirst(let text) = advice(mankey, "mankey", engine) else { Issue.record("no advice"); return }
        let built = try #require(engine.checker.stats(of: SpeciesID(rawValue: "annihilape"), ivs(5, 15, 15)))
        #expect(text == "Evolve first: as Annihilape it fits Great League up to level \(levelText(built.level)), at \(built.cp) CP.")
        #expect(advice(mankey, "primeape", engine) == .evolveFirst(text))
        let high = OwnedPokemon(species: "Mankey", cp: 1200, ivs: ivs(5, 15, 15), level: 48)
        #expect(advice(high, "mankey", engine) == .evolveFirst("As Annihilape it is already too high for Great League."))
        // Without a CP, whether it fits depends on that.
        guard case .evolveFirst(let unknown) = advice(OwnedPokemon(species: "Mankey", ivs: ivs(5, 15, 15)), "mankey", engine) else { Issue.record("no advice"); return }
        #expect(unknown.hasPrefix(text + " Fits as Annihilape if this Mankey's CP is "))
        // Several final forms, and none.
        #expect(advice(low("Eevee", ivs(1, 2, 3)), "eevee", engine) == .evolveFirst("Evolve first: power-up advice is for the final form."))
        for final in ["annihilape", "medicham", "charizard", "azumarill"] {
            #expect(advice(low(try #require(species[SpeciesID(rawValue: final)]).name, ivs(1, 2, 3)), final, engine) == .asItIs, "\(final)")
        }
        // Some are played as they are.
        #expect(!engine.targets(for: SpeciesID(rawValue: "charjabug")).isEmpty)
        #expect(advice(low("Charjabug", ivs(1, 2, 3)), "charjabug", engine) == .ifKept(as: "Charjabug"))
        #expect(advice(mankey, "mankey", engine, hasBuilds: true) == .ifKept(as: "Mankey"))
    }

    @Test func pastTheCapIsCounted() throws {
        let built = copy(OwnedPokemon(species: "Azumarill", cp: 1700, ivs: ivs(15, 15, 15), level: 50))
        let buddy = copy(OwnedPokemon(species: "Medicham", cp: 1431, ivs: ivs(0, 14, 14), level: 51))
        let box = try engine().box([built, buddy, copy(low("Azumarill", ivs(0, 15, 15)))])
        #expect(box.pastCap == [built.id] && box.copyCount == 3)
        #expect(try engine(.ultra).box([built]).pastCap.isEmpty)
    }

    @Test func neighborsOfACP() throws {
        let base = try #require(species[SpeciesID(rawValue: "azumarill")]).base, spread = ivs(0, 15, 15)
        let all = CPMultiplier.table.map { IVMath.cp(base, spread, at: $0) }
        let cp = try #require((500...1500).first { !all.contains($0) })
        #expect(IVMath.level(forCP: cp, base, spread) == nil)
        let (below, above) = IVMath.neighbors(ofCP: cp, base, spread)
        #expect(below! < cp && above! > cp && all.contains(below!) && all.contains(above!))
        #expect(IVMath.neighbors(ofCP: 9999, base, spread).above == nil)
    }
}
