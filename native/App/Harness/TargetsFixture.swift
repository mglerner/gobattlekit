#if DEBUG
import BattleCore
import Foundation

/// Made-up targets of the user's own, with fixed uids so that `-route target:mine/UID` can name them: one that
/// lists IVs, one with everything, one marked as simulated, one that cannot be read, one for a species that does
/// not exist, and one in another league.
func targetsFixture() throws -> [UserTarget] {
    func target(_ number: Int, _ species: String, _ league: String, _ name: String, _ spec: String) -> [String: Any] {
        ["uid": "00000000-0000-0000-0000-00000000000\(number)", "updatedAt": 0, "species": species, "league": league,
         "name": name, "spec": spec]
    }
    let targets = [
        target(1, "Medicham", "great", "The three I want", #"{"attack": 0, "defense": 0, "stamina": 0, "ivs": [[7,15,13],[5,15,14],[9,15,10]], "desc": "From my notes on the mirror."}"#),
        target(2, "Azumarill", "great", "Bulk with a top rank", #"{"attack": 90, "defense": 134, "stamina": 180, "onlytop": 200}"#),
        target(3, "Quagsire (Shadow)", "great", "From a deep dive", #"{"attack": 0, "defense": 80, "stamina": 0, "class": "generated", "source": "pogodives.com"}"#),
        target(4, "Lapras", "great", "Damaged", #"{"attack": "lots"}"#),
        target(5, "Missingno", "great", "Old name", #"{"attack": 100, "defense": 0, "stamina": 0}"#),
        target(6, "Florges", "ultra", "Mostly HP", #"{"attack": 0, "defense": 0, "stamina": 160}"#),
    ]
    return try JSONDecoder().decode([UserTarget].self, from: JSONSerialization.data(withJSONObject: targets))
}
#endif
