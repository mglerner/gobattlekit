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

    /// The one line on targets beside the comparison by score, and only where it is true.
    @Test func theOnlyOneThatMeets() throws {
        let engine = try engine()
        func only(_ new: OwnedPokemon, _ others: [OwnedPokemon]) throws -> String? { try #require(engine.check(new, among: others.map(copy)).first).onlyOne }
        let attacker = low("Azumarill", ivs(15, 0, 0)), rankOne = low("Azumarill", ivs(0, 15, 15))
        #expect(try only(attacker, []) == nil && only(attacker, [attacker]) == nil && only(rankOne, [attacker]) == nil)
        #expect(try only(attacker, [rankOne]) == "Of your copies, only this one meets Attack 101.32.")
        #expect(try only(OwnedPokemon(species: "Azumarill", ivs: ivs(15, 0, 0)), [rankOne]) == "Of your copies, only this one meets Attack 101.32, if it still fits 1500 CP.")
        // Another that may meet it takes the claim away, and one that was not checked is not counted as one that misses.
        #expect(try only(attacker, [OwnedPokemon(species: "Azumarill", ivs: ivs(15, 0, 0))]) == nil)
        #expect(try only(attacker, [OwnedPokemon(species: "Azumarill", cp: 1200, ivs: ivs(15, 0, 0), level: .nan)]) == "Of your checked copies, only this one meets Attack 101.32.")
        #expect(try only(attacker, [low("Medicham", ivs(0, 15, 15))]) == nil)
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

    /// What a pre-evolution costs is for keeping it as it is, and beside it stands up to what level it fits once evolved: its own cap would put it
    /// over that.
    @Test func evolvesFirst() throws {
        let engine = try engine()
        func advice(_ pokemon: OwnedPokemon, _ id: String, _ engine: VerdictEngine, hasBuilds: Bool = false) -> PowerUpAdvice {
            engine.powerUpAdvice(for: pokemon, as: SpeciesID(rawValue: id), hasBuilds: hasBuilds)
        }
        let mankey = low("Mankey", ivs(5, 15, 15))
        guard case .ifKept("Mankey", let text?) = advice(mankey, "mankey", engine) else { Issue.record("no advice"); return }
        let built = try #require(engine.checker.stats(of: SpeciesID(rawValue: "annihilape"), ivs(5, 15, 15)))
        #expect(text == "As Annihilape it fits up to level \(levelText(built.level)).")
        #expect(advice(mankey, "primeape", engine) == .ifKept(as: "Primeape", final: text))
        let high = OwnedPokemon(species: "Mankey", cp: 1200, ivs: ivs(5, 15, 15), level: 48)
        #expect(advice(high, "mankey", engine) == .ifKept(as: "Mankey", final: "As Annihilape it is already too high for Great League."))
        // Without a CP, whether it fits depends on that.
        guard case .ifKept("Mankey", let unknown?) = advice(OwnedPokemon(species: "Mankey", ivs: ivs(5, 15, 15)), "mankey", engine) else { Issue.record("no advice"); return }
        #expect(unknown.hasPrefix(text + " Fits as Annihilape if this Mankey's CP is "))
        // Several final forms, and none.
        #expect(advice(low("Eevee", ivs(1, 2, 3)), "eevee", engine) == .ifKept(as: "Eevee", final: nil))
        for final in ["annihilape", "medicham", "charizard", "azumarill"] {
            #expect(advice(low(try #require(species[SpeciesID(rawValue: final)]).name, ivs(1, 2, 3)), final, engine) == .asItIs, "\(final)")
        }
        // Some are played as they are.
        #expect(!engine.targets(for: SpeciesID(rawValue: "charjabug")).isEmpty)
        #expect(advice(low("Charjabug", ivs(1, 2, 3)), "charjabug", engine) == .ifKept(as: "Charjabug", final: nil))
        #expect(advice(mankey, "mankey", engine, hasBuilds: true) == .ifKept(as: "Mankey", final: nil))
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
