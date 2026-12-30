import Foundation

/// A link to pogodives.com's Meta Explorer that opens on the player's own copies.
///
/// The format is the "URL contract" of gopvpsim's docs/meta_report_page.md.
public struct MetaExplorerLink: Hashable, Sendable {
    public static let maxCopies = 6
    /// The page downloads a file for each Pokemon in the list, and works out every pair.
    public static let maxOpponents = 20

    public struct Pokemon: Hashable, Sendable {
        /// Without " (Shadow)", as .pgdx files name it.
        public let species: String
        public let isShadow: Bool

        public init(species: String, isShadow: Bool) { (self.species, self.isShadow) = (species, isShadow) }

        /// The page's id: "corsola_galarian", "quagsire_shadow". As `monIdFromSpecies` in its script.
        var slug: String {
            (species.replacing(" ", with: "_").filter { $0 != "(" && $0 != ")" } + (isShadow ? "_shadow" : "")).lowercased()
        }
    }

    public let url: URL
    /// How many opponents it lists.
    public let opponentCount: Int
    public let copyCount: Int

    /// - Parameters:
    ///   - opponents: The first `maxOpponents` are used, so put those that matter first. Repeats, as for a
    ///     second moveset, and the Pokemon itself are left out.
    ///   - copies: The first `maxCopies` are used.
    public init(league: League, pokemon: Pokemon, opponents: [Pokemon], copies: [IVs], play: DivePlay? = nil) {
        let mon = pokemon.slug
        var others: [String] = []
        for slug in opponents.lazy.map(\.slug) where slug != mon && !others.contains(slug) {
            if others.count == Self.maxOpponents { break }
            others.append(slug)
        }
        let ivs = copies.prefix(Self.maxCopies).map { "\($0.attack)-\($0.defense)-\($0.stamina)" }
        var query = "league=\(league.rawValue)&mons=\(([mon] + others).map(Self.escaped).joined(separator: ","))"
        if let play { query += "&play=\(Self.escaped(play.rawValue))" }
        query += "&mon=\(Self.escaped(mon))"
        if !ivs.isEmpty { query += "&ivs=\(ivs.joined(separator: ","))" }
        url = URL(string: "https://pogodives.com/meta/?" + query)!
        (opponentCount, copyCount) = (others.count, ivs.count)
    }

    /// What JavaScript's `encodeURIComponent` leaves, less the quote and parentheses.
    private static func escaped(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: .init(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.!~*"))!
    }
}
