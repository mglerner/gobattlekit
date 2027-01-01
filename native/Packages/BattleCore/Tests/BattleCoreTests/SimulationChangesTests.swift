@testable import BattleCore
import Foundation
import Testing

@Suite struct SimulationChangesTests {
    private static let gamemaster = """
        {"pokemon":[
        {"speciesId":"medicham","dex":308,"defaultIVs":{"cp1500":[49,7,15,14],"cp2500":[50,15,15,15],"cp2500l40":[40,15,15,15]},"baseStats":{"atk":121,"def":152,"hp":155},"types":["fighting","psychic"],"fastMoves":["COUNTER","PSYCHO_CUT"],"chargedMoves":["ICE_PUNCH","PSYCHIC"],"eliteMoves":[],"released":true},
        {"speciesId":"cramorant","baseStats":{"atk":1,"def":2,"hp":3},"fastMoves":["PECK"],"chargedMoves":["SURF"],"formChange":{"alternativeFormId":"variable"}},
        {"speciesId":"cramorant_gorging","baseStats":{"atk":1,"def":2,"hp":3},"fastMoves":["PECK"],"chargedMoves":["SURF"],"formChange":{"moveId":"GULP","alternativeFormId":"cramorant"}}],
        "moves":[
        {"moveId":"COUNTER","power":8,"energyGain":7,"archetype":"Fast"},{"moveId":"PSYCHO_CUT","power":3,"energyGain":9},
        {"moveId":"ICE_PUNCH","power":55,"energy":40},{"moveId":"PSYCHIC","power":75,"energy":55,"buffs":[0,-1]},
        {"moveId":"PECK","power":6},{"moveId":"SURF","power":65},{"moveId":"GULP","power":80}]}
        """
    private let medicham = SpeciesID(rawValue: "medicham")
    private let used = DiveMoveset(label: "COUNTER / ICE_PUNCH, PSYCHIC")

    private func affects(_ id: String = "medicham", _ moves: String = "COUNTER / ICE_PUNCH, PSYCHIC",
                         in league: League = .great, replacing old: String, with new: String) throws -> Bool {
        let after = Self.gamemaster.replacing(old, with: new)
        #expect(after != Self.gamemaster)
        return try #require(SimulationChanges(from: Data(Self.gamemaster.utf8), to: Data(after.utf8)))
            .affects(SpeciesID(rawValue: id), DiveMoveset(label: moves), in: league)
    }

    @Test func whatCounts() throws {
        #expect(try affects(replacing: #""atk":121"#, with: #""atk":122"#))
        #expect(try affects(replacing: #"["fighting","psychic"]"#, with: #"["fighting"]"#))
        #expect(try affects(replacing: #""power":8,"#, with: #""power":7,"#))
        #expect(try affects(replacing: #""buffs":[0,-1]"#, with: #""buffs":[0,-2]"#))
        // A field that nobody has heard of, in the species or in a used move.
        #expect(try affects(replacing: #""dex":308,"#, with: #""dex":308,"aura":1,"#))
        #expect(try affects(replacing: #""energy":40"#, with: #""energy":40,"chance":0.5"#))
        // A used move is no longer among its moves, or is gone, or the species is.
        #expect(try affects(replacing: #""chargedMoves":["ICE_PUNCH","PSYCHIC"]"#, with: #""chargedMoves":["ICE_PUNCH"]"#))
        #expect(try affects(replacing: #""moveId":"ICE_PUNCH""#, with: #""moveId":"COLD_PUNCH""#))
        #expect(try affects(replacing: #""speciesId":"medicham""#, with: #""speciesId":"medicham_old""#))
    }

    @Test func whatDoesNot() throws {
        #expect(try !affects(replacing: #""dex":308"#, with: #""dex":309"#))
        #expect(try !affects(replacing: #""released":true"#, with: #""released":false"#))
        #expect(try !affects(replacing: #""archetype":"Fast""#, with: #""archetype":"Slow""#))
        // Another species, a move it does not use, a new move in its movepool, a used one now in another list.
        #expect(try !affects(replacing: #""atk":1,"#, with: #""atk":9,"#))
        #expect(try !affects(replacing: #""power":3,"#, with: #""power":4,"#))
        #expect(try !affects(replacing: #"["COUNTER","PSYCHO_CUT"]"#, with: #"["COUNTER","PSYCHO_CUT","POUND"]"#))
        #expect(try !affects(replacing: #""chargedMoves":["ICE_PUNCH","PSYCHIC"],"eliteMoves":[]"#,
                             with: #""chargedMoves":["ICE_PUNCH"],"eliteMoves":["PSYCHIC"]"#))
    }

    /// As when PvPoke gave Mimikyu other IVs in Great League alone: an opponent has those of the league.
    @Test func defaultIVsOfTheLeagueAlone() throws {
        for (old, new, changed) in [("[49,7,15,14]", "[49.5,6,15,14]", League.great), (#""cp2500":[50,15,15,15]"#, #""cp2500":[50,14,15,15]"#, .ultra)] {
            for league in [League.great, .ultra] { #expect(try affects(in: league, replacing: old, with: new) == (league == changed)) }
        }
        for league in [League.great, .ultra] { #expect(try !affects(in: league, replacing: "[40,15,15,15]", with: "[40,14,15,15]")) }
        #expect(try affects(replacing: #""cp1500":[49,7,15,14],"#, with: ""))
    }

    /// What it turns into in battle, and the move that this brings.
    @Test func forms() throws {
        #expect(try affects("cramorant", "PECK / SURF", replacing: #""power":80"#, with: #""power":81"#))
        #expect(try affects("cramorant", "PECK / SURF", replacing: #"{"speciesId":"cramorant_gorging","baseStats":{"atk":1,"#,
                            with: #"{"speciesId":"cramorant_gorging","baseStats":{"atk":5,"#))
        #expect(try !affects(replacing: #""power":80"#, with: #""power":81"#))
    }

    @Test func notAGamemaster() {
        #expect(SimulationChanges(from: Data(Self.gamemaster.utf8), to: Data("[]".utf8)) == nil)
        let same = SimulationChanges(from: Data(Self.gamemaster.utf8), to: Data(Self.gamemaster.utf8))
        #expect(same?.affects(medicham, used, in: .great) == false)
    }
}
