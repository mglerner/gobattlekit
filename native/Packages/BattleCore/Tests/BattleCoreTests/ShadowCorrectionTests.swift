@testable import BattleCore
import Foundation
import Testing

@Suite struct ShadowCorrectionTests {
    private func mon(_ name: String = "Sableye", _ ivs: (Int, Int, Int) = (15, 6, 10), cp: Int = 804, level: Double = 20, form: String = "Normal",
                     shadow: Bool = false, gender: OwnedPokemon.Gender? = nil) -> OwnedPokemon {
        OwnedPokemon(name: name, form: form, cp: cp, ivs: IVs(ivs.0, ivs.1, ivs.2)!, level: level, isShadow: shadow, isLucky: false, gender: gender)
    }

    private func data(_ rows: OwnedPokemon...) -> UserData {
        var data = UserData()
        data.replaceImported(with: rows)
        return data
    }

    private func shadows(_ data: UserData) -> [Bool] { data.imported.map(\.pokemon.isShadow) }
    private func states(_ data: UserData) -> [ShadowCorrection.State] { data.shadowCorrections.map { data.correctionStates[$0.id]! } }

    @Test func isAppliedToEveryImport() throws {
        var data = data(mon(), mon(cp: 805), mon("Azumarill"))
        try data.correctShadow(data.imported[0].uid)
        #expect(shadows(data) == [true, false, false] && data.imported.map(\.isCorrected) == [true, false, false])
        #expect(data.imported[0].pokemon.species == "Sableye (Shadow)")
        for _ in 0..<2 {
            data.replaceImported(with: [mon("Azumarill"), mon(cp: 805), mon()])
            #expect(shadows(data) == [false, false, true] && data.imported[2].isCorrected && states(data) == [.applied])
        }
        // Removed, the file's own value is back.
        data.removeCorrection(data.shadowCorrections[0].id)
        #expect(shadows(data) == [false, false, false] && !data.imported[2].isCorrected && data.shadowCorrections.isEmpty)
    }

    @Test func bothWaysAndTakenBack() throws {
        var data = data(mon(shadow: true), mon("Sableye (Shadow)", (1, 2, 3)))  // as in a file of the old app
        try data.correctShadow(data.imported[0].uid)
        try data.correctShadow(data.imported[1].uid)
        #expect(data.imported.map(\.pokemon.species) == ["Sableye", "Sableye"] && data.shadowCorrections.count == 2)
        let all = data.shadowCorrections
        // The same button again takes it back.
        try data.correctShadow(data.imported[0].uid)
        #expect(data.imported.map(\.pokemon.species) == ["Sableye (Shadow)", "Sableye"] && data.shadowCorrections.map(\.id) == [all[1].id])
        data.restoreCorrections(all)
        #expect(data.imported.map(\.pokemon.species) == ["Sableye", "Sableye"])
        data.restoreCorrections([])
        #expect(data.imported.map(\.pokemon.species) == ["Sableye (Shadow)", "Sableye (Shadow)"])
        #expect(throws: UserDataError.noSuchRecord) { try data.correctShadow(UUID()) }
    }

    /// Two with equal numbers: one correction changes one.
    @Test func twins() throws {
        var two = data(mon(), mon())
        try two.correctShadow(two.imported[1].uid)
        #expect(shadows(two) == [false, true])  // the one that was tapped
        two.replaceImported(with: [mon(), mon()])
        #expect(shadows(two).count { $0 } == 1)
        // The file gets that one right: the other stays as it is.
        two.replaceImported(with: [mon(), mon(shadow: true)])
        #expect(shadows(two) == [false, true] && states(two) == [.inFile] && two.imported.allSatisfy { !$0.isCorrected })
        two.replaceImported(with: [mon(), mon()])
        #expect(shadows(two).count { $0 } == 1 && states(two) == [.applied])
        // Both corrected.
        try two.correctShadow(two.imported.first { !$0.pokemon.isShadow }!.uid)
        #expect(shadows(two) == [true, true] && two.shadowCorrections.count == 2)
        two.replaceImported(with: [mon(), mon(), mon()])
        #expect(shadows(two).count { $0 } == 2)
        two.replaceImported(with: [mon(shadow: true), mon(), mon()])
        #expect(shadows(two).count { $0 } == 2 && Set(states(two).map { "\($0)" }) == ["applied", "inFile"])
        two.replaceImported(with: [mon()])
        #expect(shadows(two) == [true] && states(two) == [.applied, .noCopy])
    }

    /// A shadow and a plain one with equal numbers: the correction of the plain one leaves the shadow alone, and the other way round.
    @Test func plainBesideItsShadow() throws {
        let rows = [mon(shadow: true), mon()]
        var data = UserData()
        data.replaceImported(with: rows)
        try data.correctShadow(data.imported[1].uid)
        #expect(shadows(data) == [true, true])
        data.replaceImported(with: rows)
        #expect(shadows(data) == [true, true] && states(data) == [.applied])
        // Of the one that was a shadow all along: they are alike, so there is one shadow less, as in the file.
        try data.correctShadow(data.imported[0].uid)
        #expect(shadows(data) == [true, false] && data.shadowCorrections.isEmpty)
        try data.correctShadow(data.imported[0].uid)
        #expect(shadows(data) == [false, false])
        data.replaceImported(with: rows)
        #expect(shadows(data) == [false, false])
    }

    /// The one with the same gender, if there is one.
    @Test func theLikelierTwin() throws {
        var data = data(mon(gender: .male), mon(gender: .female))
        try data.correctShadow(data.imported[1].uid)
        data.replaceImported(with: [mon(gender: .male), mon(gender: .female)])
        #expect(shadows(data) == [false, true])
        // Its gender was read anew.
        data.replaceImported(with: [mon()])
        #expect(shadows(data) == [true])
    }

    @Test func withoutACopy() throws {
        var data = data(mon())
        try data.correctShadow(data.imported[0].uid)
        for other in [mon(cp: 900, level: 23), mon("Azumarill"), mon(form: "Alola"), mon("Sableye", (15, 6, 11))] {
            data.replaceImported(with: [other])
            #expect(shadows(data) == [false] && states(data) == [.noCopy])
        }
        data.clearImported()
        #expect(data.shadowCorrections.count == 1 && states(data) == [.noCopy])
        data.replaceImported(with: [mon()])
        #expect(shadows(data) == [true])
    }

    /// It moves to the shadow species everywhere, and counts for no Mega.
    @Test func changesTheSpecies() throws {
        let species = try gopvpsimSpecies(), bundled = try #require(BundledTargets(species: species))
        let engine = VerdictEngine(species: species, dex: try #require(DexNumbers(gamemaster: goldenData("gopvpsim_gamemaster"), species: species)), league: .great, bestBuddy: false, sources: [TargetSource(bundled)])
        func id(_ raw: String) -> SpeciesID { SpeciesID(rawValue: raw) }
        var data = data(mon())
        func count(_ raw: String) -> Int { engine.copies(of: id(raw), in: data.imported).count }
        #expect(count("sableye_mega") == 1 && count("sableye") == 1 && count("sableye_shadow") == 0)
        #expect(species.opposite(of: data.imported[0].pokemon)?.name == "Sableye (Shadow)")
        try data.correctShadow(data.imported[0].uid)
        #expect(count("sableye_mega") == 0 && count("sableye") == 0 && count("sableye_shadow") == 1)
        #expect(species.opposite(of: data.imported[0].pokemon)?.name == "Sableye")
        #expect(species.opposite(of: mon("Nobody")) == nil)
    }

    @Test func words() throws {
        #expect(ShadowCorrection.offer(for: mon()) == "This one is a shadow" && ShadowCorrection.offer(for: mon(shadow: true)) == "This one is not a shadow")
        let shadow = try #require(gopvpsimSpecies()[SpeciesID(rawValue: "sableye_shadow")])
        #expect(ShadowCorrection.notice(mon(), as: shadow) == "15/6/10, 804 CP, counts as Sableye (Shadow) now.")
        var data = data(mon("Corsola", form: "Galar"))
        try data.correctShadow(data.imported[0].uid)
        let correction = data.shadowCorrections[0]
        #expect(correction.title == "Corsola (Galarian) 15/6/10, 804 CP, level 20")
        #expect(correction.detail(.applied) == "Is a shadow. The file has it the other way round.")
        #expect(correction.detail(.noCopy) == "Is a shadow. The last import has no copy with this CP, level and IVs.")
        #expect(ShadowCorrection.summary([ShadowCorrection.State]()) == nil)
        #expect(ShadowCorrection.summary([.applied])! == ("1 correction of yours applied", "They say what is a shadow and what is not."))
        #expect(ShadowCorrection.summary([.applied, .applied, .inFile, .noCopy])!
            == ("2 corrections of yours applied", "They say what is a shadow and what is not. The file has 1 right by now. 1 found no copy with the same CP, level and IVs."))
        #expect(ShadowCorrection.summary([.noCopy])!.title == "No correction of yours applied")
    }
}
