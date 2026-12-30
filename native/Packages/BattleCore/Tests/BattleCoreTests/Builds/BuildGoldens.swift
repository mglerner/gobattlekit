@testable import BattleCore
import Foundation

// Goldens/build_groups.json comes from tools/golden/generate_build_goldens.py: how the site's own JavaScript
// groups spreads, and how many matchups the published .pgdx files say they win.

struct BuildGoldens: Decodable {
    struct Page: Decodable {
        struct Groups: Decodable {
            let names: [String]
            /// One digit per spread: a position in `names`.
            let groups: String

            var headings: [String] { groups.utf8.map { names[Int($0) - 48] } }
        }
        struct Copy: Decodable {
            let ivs: [Int]
            let rank: Int
            let wins: [String: Int]
        }
        let league: String
        let presets: [String: Groups]
        let copies: [Copy]
    }
    let pages: [String: Page]
    let hashes: [String: [String: String]]
}

/// The bundled builds, decoded once.
let bundledBuilds = BundledBuilds()!

struct BuildPage: Sendable {
    let id: SpeciesID
    let league: League
    let builds: SpeciesBuilds
}

let buildPages: [BuildPage] = League.allCases.flatMap { league in
    bundledBuilds.species(in: league).flatMap { id in
        bundledBuilds.all(for: id, in: league).map { BuildPage(id: id, league: league, builds: $0) }
    }
}

func buildPage(_ name: String) -> BuildPage { buildPages.first { $0.builds.page == name }! }
