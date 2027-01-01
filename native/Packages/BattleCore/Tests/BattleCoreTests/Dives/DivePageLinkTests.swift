@testable import BattleCore
import Foundation
import Testing

/// The link to a dive page with the player's copies: the format of gopvpsim's docs/mons_hash_format.md.
@Suite struct DivePageLinkTests {
    private static let table = SpeciesTable(gamemaster: try! Data(contentsOf: URL(filePath: #filePath).deletingLastPathComponent()
        .appending(path: "../../../../../App/Resources/gamemaster.json").standardized))!
    private var table: SpeciesTable { Self.table }

    private func id(_ raw: String) -> SpeciesID { SpeciesID(rawValue: raw) }

    private func copy(_ name: String, _ a: Int, _ d: Int, _ s: Int, level: Double = 20, lucky: Bool = false) -> OwnedPokemon {
        let shadow = name.hasSuffix(" (Shadow)")
        return OwnedPokemon(name: shadow ? String(name.dropLast(9)) : name, form: "", cp: 10, ivs: IVs(a, d, s)!, level: level,
                            isShadow: shadow, isLucky: lucky, gender: nil)
    }

    private func link(_ page: String, _ species: String, _ copies: [OwnedPokemon]) -> DivePageLink {
        DivePageLink(page: page, species: id(species), copies: copies, table: table)
    }

    /// The example of the contract.
    @Test func theContractsExample() {
        let link = link("shadow-golisopod-ultra-league", "golisopod_shadow", [
            copy("Golisopod (Shadow)", 4, 13, 15, level: 29.5, lucky: true),
            copy("Wimpod (Shadow)", 0, 15, 14, level: .nan),
        ])
        #expect(link.url.absoluteString
            == "https://pogodives.com/shadow-golisopod-ultra-league/#mons=golisopod_shadow:4/13/15:29.5:l,wimpod_shadow:0/15/14")
        #expect(link.copyCount == 2)
        #expect(link.url.query() == nil)
    }

    @Test func levels() {
        func fragment(_ level: Double) -> String? { link("p", "sableye", [copy("Sableye", 1, 2, 3, level: level)]).url.fragment() }
        #expect(fragment(29) == "mons=sableye:1/2/3:29")
        #expect(fragment(1.5) == "mons=sableye:1/2/3:1.5")
        #expect(fragment(51) == "mons=sableye:1/2/3:51")
        for unusable in [0, 0.5, 51.5, 20.25, .infinity, .nan] { #expect(fragment(unusable) == "mons=sableye:1/2/3") }
    }

    /// A shadow page takes no plain copy, a plain one no shadow.
    @Test func shadowsApart() {
        let copies = [copy("Golisopod", 1, 1, 1), copy("Golisopod (Shadow)", 2, 2, 2), copy("Wimpod", 3, 3, 3), copy("Wimpod (Shadow)", 4, 4, 4)]
        #expect(link("p", "golisopod", copies).url.fragment() == "mons=golisopod:1/1/1:20,wimpod:3/3/3:20")
        #expect(link("p", "golisopod_shadow", copies).url.fragment() == "mons=golisopod_shadow:2/2/2:20,wimpod_shadow:4/4/4:20")
    }

    /// A Mega page takes the plain Pokemon and nothing else.
    @Test func megaPage() {
        let copies = [copy("Sableye", 1, 14, 14), copy("Sableye (Shadow)", 2, 2, 2), copy("Medicham", 3, 3, 3)]
        let link = link("mega-sableye-great-league", "sableye_mega", copies)
        #expect(link.url.fragment() == "mons=sableye:1/14/14:20")
        #expect(link.note == "Its page opens in your browser with your copy in its list. The copy stays in the address; the site is not sent it.")
    }

    /// The page of a middle form reads nothing earlier (a gap that the contract names), that of a final form does.
    @Test func middleForms() {
        let copies = [copy("Squirtle", 1, 1, 1), copy("Wartortle", 2, 2, 2), copy("Blastoise", 3, 3, 3)]
        #expect(link("p", "wartortle", copies).url.fragment() == "mons=squirtle:1/1/1:20,wartortle:2/2/2:20")
        #expect(link("p", "squirtle", copies).url.fragment() == "mons=squirtle:1/1/1:20")
        #expect(link("p", "blastoise", copies).url.fragment() == "mons=squirtle:1/1/1:20,wartortle:2/2/2:20,blastoise:3/3/3:20")
    }

    @Test func noCopiesAndTooMany() {
        let none = link("azumarill-great-league", "azumarill", [copy("Medicham", 1, 1, 1)])
        #expect(none.url.absoluteString == "https://pogodives.com/azumarill-great-league/")
        #expect(none.note == "Its page opens in your browser.")
        let many = link("p", "azumarill", Array(repeating: copy("Marill", 1, 1, 1), count: 250))
        #expect(many.copyCount == 200)
        #expect(many.url.fragment()?.split(separator: ",").count == 200)
        #expect(many.note == "Its page opens in your browser with 200 of your Pokemon in its list. They stay in the address; the site is not sent them.")
    }
}
