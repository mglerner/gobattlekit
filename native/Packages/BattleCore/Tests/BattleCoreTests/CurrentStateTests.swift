@testable import BattleCore
import Foundation
import Testing

/// What a copy is called by to find it in the game.
@Suite struct CurrentStateTests {
    @Test func whatACopyIsNow() throws {
        let species = try gopvpsimSpecies(), dex = try #require(DexNumbers(gamemaster: goldenData("gopvpsim_gamemaster"), species: species))
        let engine = VerdictEngine(species: species, dex: dex, league: .great, bestBuddy: false, sources: [])
        func copy(_ id: String, _ name: String, cp: Int = 804, level: Double = 20, lucky: Bool = false) throws -> CopyVerdict {
            let plain = OwnedPokemon(species: name, cp: cp, ivs: IVs(15, 6, 10)!, level: level)
            let pokemon = OwnedPokemon(name: plain.name, form: "", cp: cp, ivs: plain.ivs, level: level, isShadow: plain.isShadow, isLucky: lucky, gender: nil)
            return try #require(engine.verdict(for: SpeciesID(rawValue: id), copies: [OwnedCopy(updatedAt: .distantPast, pokemon: pokemon)])?.copies.first)
        }
        #expect(try copy("sableye", "Sableye").now == "804 CP, level 20" && copy("sableye", "Sableye").nowLine == "Now 804 CP, level 20" && copy("sableye", "Sableye").nowShort == "804 CP")
        #expect(try copy("sableye", "Sableye", lucky: true).now == "804 CP, level 20, lucky")
        #expect(try copy("sableye_shadow", "Sableye (Shadow)").now == "804 CP, level 20, shadow")
        // On the page of another species, with its name.
        #expect(try copy("sableye_mega", "Sableye").now == "Sableye, 804 CP, level 20")
        #expect(try copy("azumarill", "Marill").nowShort == "Marill, 804 CP")
        #expect(try copy("quagsire_shadow", "Wooper (Shadow)").now == "Wooper (Shadow), 804 CP, level 20")
        #expect(try copy("sableye", "Sableye", level: .nan).now == "804 CP, level not known")
        let typed = try copy("sableye", "Sableye", cp: 0, level: .nan)
        #expect(typed.now == "CP and level not known" && typed.nowLine == typed.now && typed.nowShort == nil && typed.copy.pokemon.ivsNow == "15/6/10")
        #expect(try copy("sableye", "Sableye").copy.pokemon.ivsNow == "15/6/10 (804 CP now)")
    }
}
