import BattleCore
import Foundation
import Testing

@Suite struct ImportTests {
    struct CSVCase: Decodable {
        struct Mon: Decodable {
            let name, form, level, gender, species: String
            let cp, atk_iv, def_iv, sta_iv: Int
            let is_shadow, lucky: Bool
        }
        let name, text: String
        /// Set where Python's parse_csv raises; `mons` is then what it returns without the torn row.
        let python_raises: String?
        let mons: [Mon]
        let skipped: Int
    }

    /// Swift's == ignores Unicode normalization, Python's does not, so strings are compared by scalar.
    private func scalars(_ text: String) -> [Unicode.Scalar] { Array(text.unicodeScalars) }

    @Test func parseCSV() throws {
        let cases: [CSVCase] = try golden("parse_csv")
        #expect(cases.count > 30)
        #expect(cases.filter { $0.python_raises != nil }.count == 3)
        for c in cases {
            let parsed = try #require(PokeGenieCSV(Data(c.text.utf8)), "\(c.name)")
            #expect(parsed.skippedRows == c.skipped, "\(c.name)")
            #expect(parsed.pokemon.count == c.mons.count, "\(c.name)")
            for (mon, want) in zip(parsed.pokemon, c.mons) {
                let label: Comment = "\(c.name): \(want.name)"
                #expect(scalars(mon.name) == scalars(want.name), label)
                #expect(scalars(mon.form) == scalars(want.form), label)
                #expect(scalars(mon.species) == scalars(want.species), label)
                #expect(mon.cp == want.cp, label)
                #expect(mon.ivs == IVs([want.atk_iv, want.def_iv, want.sta_iv]), label)
                #expect(mon.isShadow == want.is_shadow, label)
                #expect(mon.isLucky == want.lucky, label)
                #expect(mon.gender?.rawValue ?? "" == want.gender, label)
                // Written as Python's repr, because it may be nan or inf.
                let level = try #require(Double(want.level))
                #expect(mon.level == level && mon.level.sign == level.sign || mon.level.isNaN && level.isNaN, label)
            }
        }
    }

    @Test func invalidUTF8IsNil() {
        #expect(PokeGenieCSV(Data([0x4E, 0xFF, 0x0A])) == nil)
    }

    @Test func numberTooBigForIntIsSkipped() throws {
        // Python keeps this row, with an arbitrary-precision CP.
        let text = """
            Name,Form,CP,Atk IV,Def IV,Sta IV,Level Min,Shadow/Purified,Lucky
            X,,99999999999999999999,1,2,3,20,0,0
            """
        let parsed = try #require(PokeGenieCSV(Data(text.utf8)))
        #expect(parsed.pokemon.isEmpty && parsed.skippedRows == 1)
    }

    @Test func speciesIndexLastDuplicateWins() throws {
        struct Case: Decodable { let name: String; let gamemaster: String?; let index: [String: [Int]] }
        let cases: [Case] = try golden("species_index")
        #expect(cases.count == 2)
        for c in cases {
            let data = try c.gamemaster.map { Data($0.utf8) } ?? goldenData("frozen_gamemaster")
            #expect(speciesIndex(gamemaster: data) == c.index.mapValues { BaseStats($0) }, "\(c.name)")
        }
    }

    @Test func badGamemasterIsNil() {
        #expect(speciesIndex(gamemaster: Data()) == nil)
        #expect(speciesIndex(gamemaster: Data(#"{"pokemon":[{"speciesName":"X"}]}"#.utf8)) == nil)
    }
}
