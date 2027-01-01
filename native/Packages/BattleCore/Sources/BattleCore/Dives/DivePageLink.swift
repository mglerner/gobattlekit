import Foundation

/// A link to a Pokemon's dive page at pogodives.com that opens with the player's own copies in its list.
///
/// The format is the contract of gopvpsim's docs/mons_hash_format.md: `#mons=<id>:<atk>/<def>/<sta>[:<level>][:l],...`, each
/// copy with the PvPoke id of what it is now. It is in the fragment, the part of an address that a browser keeps to itself.
public struct DivePageLink: Hashable, Sendable {
    /// The page leaves out what is past this.
    public static let maxCopies = 200

    public let url: URL
    public let copyCount: Int

    /// Under the button.
    public var note: String {
        switch copyCount {
        case 0: "Its page opens in your browser."
        case 1: "Its page opens in your browser with your copy in its list. The copy stays in the address; the site is not sent it."
        default: "Its page opens in your browser with \(copyCount) of your Pokemon in its list. They stay in the address; the site is not sent them."
        }
    }

    /// - Parameters:
    ///   - page: The page's folder, `SpeciesBuilds.page`. Its first moveset opens; the page keeps the copies when the reader
    ///     goes to another.
    ///   - species: Whose page it is.
    ///   - copies: Those that the page does not take are left out, and so are all after the first `maxCopies`.
    public init(page: String, species id: SpeciesID, copies: [OwnedPokemon], table: SpeciesTable) {
        let entries = Array(copies.lazy.compactMap { copy -> String? in
            guard let own = table.id(named: copy.species), Self.takes(own, onPageOf: id, table: table) else { return nil }
            return "\(own.rawValue):\(copy.ivs.attack)/\(copy.ivs.defense)/\(copy.ivs.stamina)" + Self.level(copy.level) + (copy.isLucky ? ":l" : "")
        }.prefix(Self.maxCopies))
        copyCount = entries.count
        url = URL(string: "https://pogodives.com/\(page)/" + (entries.isEmpty ? "" : "#mons=" + entries.joined(separator: ",")))!
    }

    /// Whether the page of `page` reads a copy that is `copy` now: itself, on the page of a Mega or Primal form only its base
    /// (nothing earlier: the site skips those), and on any other page what evolves into it. None reads a shadow for a plain
    /// Pokemon or the other way round.
    static func takes(_ copy: SpeciesID, onPageOf page: SpeciesID, table: SpeciesTable) -> Bool {
        if copy == page { return true }
        if let base = page.baseOfTemporaryForm { return copy == base }
        guard let own = table[copy], let shown = table[page], own.isShadow == shown.isShadow, !copy.isTemporaryForm else { return false }
        return table.evolution.lines.values.contains { line in
            guard let place = line.firstIndex(of: page), let earlier = line.firstIndex(of: copy) else { return false }
            return earlier < place
        }
    }

    /// ":29.5", or nothing for a level that the file did not have: the page then takes the copy's highest level.
    private static func level(_ level: Double) -> String {
        guard level.isFinite, level >= 1, level <= 51, (level * 2).rounded() == level * 2 else { return "" }
        return ":" + (level == level.rounded() ? String(Int(level)) : String(level))
    }
}
