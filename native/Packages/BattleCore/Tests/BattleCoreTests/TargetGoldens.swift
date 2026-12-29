@testable import BattleCore
import Foundation
import Testing

// What the target tests share. Their goldens come from tools/golden/generate_target_goldens.py, whose oracle
// is the Python app: always 5/6 for shadow defense, and level 51 unless the golden says 50.

/// A target as Python has it, with every field present.
struct GoldenSpec: Decodable {
    let attack, defense, stamina: Double
    let ivs: [[Int]]?
    let onlytop: Int?
    let `class`, source, desc: String?

    /// Built without the code under test.
    var target: Target {
        Target(attack: attack, defense: defense, stamina: stamina, ivs: ivs?.map { IVs($0) }, onlyTop: onlytop,
               targetClass: `class`.flatMap(TargetClass.init), source: source, summary: desc)
    }
}

extension TargetChecker {
    /// The rules of the Python app, for a golden made at some level cap.
    static func python(_ species: SpeciesTable, _ league: String, maxLevel: Double) throws -> TargetChecker {
        TargetChecker(species: species, league: try #require(League(rawValue: league)), maxLevel: maxLevel,
                      shadowDefense: .legacyFiveSixths)
    }
}

struct GoldenSearch: Decodable, Equatable {
    let string: String
    let qualifying, matched: Int
    let bars: [[Int]]

    init(_ search: SearchString) {
        string = search.text
        qualifying = search.qualifyingCount
        matched = search.matchedCount
        bars = [search.attackBars, search.defenseBars, search.staminaBars]
    }
}
