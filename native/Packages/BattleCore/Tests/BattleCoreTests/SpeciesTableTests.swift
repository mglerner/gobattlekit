import BattleCore
import Foundation
import Testing

// The gopvpsim_* goldens come from tools/golden/generate_gopvpsim_goldens.py.

@Suite struct SpeciesTableTests {
    @Test func speciesIDs() throws {
        struct Golden: Decodable {
            struct Pair: Decodable { let species: String; let shadow: Bool; let id: String }
            let names: [String: String]
            let pgdx_pairs: [Pair]
        }
        let expected: Golden = try golden("gopvpsim_species_ids")
        let index = try gopvpsimSpecies()
        #expect(expected.names.count > 1700)
        #expect(expected.pgdx_pairs.count > 100)

        // The Python app's index keeps the last entry of a name, duplicates included.
        let pythonIndex = try #require(speciesIndex(gamemaster: goldenData("gopvpsim_gamemaster")))
        #expect(pythonIndex.count == expected.names.count)
        for (name, id) in expected.names {
            let species = try #require(index.id(named: name).flatMap { index[$0] }, "\(name)")
            #expect(species.id.rawValue == id)
            #expect(species.name == name)
            #expect(species.base == pythonIndex[name], "\(name)")
            // To gopvpsim's form of the name and back.
            #expect(species.isShadow == id.hasSuffix("_shadow"), "\(name)")
            #expect(index.id(species: species.unshadowedName, shadow: species.isShadow) == species.id)
        }
        for pair in expected.pgdx_pairs {
            let id = index.id(species: pair.species, shadow: pair.shadow)
            #expect(id?.rawValue == pair.id, "\(pair.species) \(pair.shadow)")
        }
    }

    @Test func duplicatesAndUnknownNamesHaveNoID() throws {
        let index = try gopvpsimSpecies()
        #expect(index.id(named: "Swalot") == SpeciesID(rawValue: "swalot"))
        #expect(index[SpeciesID(rawValue: "swalotm")] == nil)
        #expect(index.id(named: "Nobody") == nil)
        #expect(index.id(species: "Azumarill", shadow: true) == nil)
        #expect(SpeciesTable(gamemaster: Data()) == nil)
    }

    /// From a PokeGenie row to an id, by way of the display name.
    @Test func pokeGenieRowToID() throws {
        let text = """
            Name,Form,CP,Atk IV,Def IV,Sta IV,Level Min,Shadow/Purified,Lucky
            Weezing,Galar,100,1,2,3,20,1,0
            """
        let mon = try #require(PokeGenieCSV(Data(text.utf8))?.pokemon.first)
        #expect(try gopvpsimSpecies().id(named: mon.species) == SpeciesID(rawValue: "weezing_galarian_shadow"))
    }

    /// The whole gamemaster, then small made-up families. gopvpsim uses names as keys, so names are compared.
    @Test func evolutionLines() throws {
        struct Case: Decodable {
            let name: String
            let gamemaster: String?
            let ids: [String: String]
            let lines, finals: [String: [String]]
        }
        let cases: [Case] = try golden("gopvpsim_evolution")
        #expect(cases.count > 20)
        #expect(try #require(cases.first).lines.count > 600)
        for c in cases {
            let data = try c.gamemaster.map { Data($0.utf8) } ?? goldenData("gopvpsim_gamemaster")
            let index = try #require(SpeciesTable(gamemaster: data), "\(c.name)")
            func names(_ ids: [SpeciesID]) throws -> [String] { try ids.map { try #require(index[$0]).name } }

            #expect(index.evolution.lines.count == c.lines.count, "\(c.name)")
            for (name, id) in c.ids {
                let label: Comment = "\(c.name): \(name)"
                let found = try #require(index.id(named: name), label)
                #expect(found.rawValue == id, label)
                #expect(try index.evolution.lines[found].map(names) == c.lines[name], label)
                #expect(try names(index.evolution.finalForms(of: found)) == c.finals[name], label)
            }
        }
    }

    @Test func unknownSpeciesIsItsOwnFinalForm() throws {
        let nobody = SpeciesID(rawValue: "nobody")
        #expect(try gopvpsimSpecies().evolution.finalForms(of: nobody) == [nobody])
    }
}
