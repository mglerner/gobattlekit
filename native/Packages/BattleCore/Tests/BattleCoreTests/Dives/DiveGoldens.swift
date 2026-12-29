import BattleCore
import Foundation

// Goldens/dives comes from tools/golden/generate_dive_goldens.py: files published by pogodives.com, and what
// gopvpsim's Python reader and the site's own JavaScript both say about them.

func diveGolden<T: Decodable>(_ name: String, as type: T.Type = T.self) throws -> T {
    try golden("dives/\(name)")
}

func diveData(_ file: String) throws -> Data {
    try Data(contentsOf: Bundle.module.resourceURL!.appending(path: "Goldens/dives/\(file)"))
}

func dive(_ file: String) throws -> DiveCore { try DiveCore(diveData(file)) }

enum Fixture {
    static let azumarill = "Azumarill_great.m0.core.8b5d459d.pgdx"
    static let azumarillBestBuddy = "Azumarill_great.m0.l51.core.c6871d72.pgdx"
    static let talonflame = "Talonflame_ultra_shadow.m0.core.32d72147.pgdx"
    static let hydreigonCup = "Hydreigon_great_euic2027_shadow.m1.core.bfa5e143.pgdx"
    static let minior = "Minior_Core_only_great.m0.core.75c821b2.pgdx"
    static let all = [azumarill, azumarillBestBuddy, talonflame, hydreigonCup, minior]
}

/// A small made-up file that can be read.
func madeUpDive(_ name: String) throws -> DiveCore {
    let files: [MadeUpFile] = try diveGolden("refusals")
    return try DiveCore(files.first { $0.name == name }!.data)
}

/// Not all are broken.
struct MadeUpFile: Decodable {
    let name: String
    let data: Data
    let stricter: Bool
    let python, js: String?
}
