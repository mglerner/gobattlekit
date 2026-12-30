import BattleCore
import Foundation

/// Finds species by name however it is typed: "flabebe", "farfetchd", "ho oh", "alolan ninetales shadow".
struct SearchIndex: Sendable {
    /// A name or a query, ready to compare.
    struct Name: Hashable, Sendable {
        let words: [String]
        var joined: String { words.joined() }

        init(_ text: String) {
            words = text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
                .replacing("\u{2640}", with: " female").replacing("\u{2642}", with: " male")
                .filter { !"'\u{2019}.".contains($0) }
                .split { !$0.isLetter && !$0.isNumber }.map(String.init)
        }

        /// How well a query fits, less is better; nil if it does not. Every word must start one of the name's words,
        /// or the query must be a piece of the name without its spaces.
        func score(_ query: Name) -> Int? {
            guard !query.words.isEmpty else { return nil }
            let (all, wanted) = (joined, query.joined)
            if all == wanted { return 0 }
            if all.hasPrefix(wanted) { return 1 }
            if query.words.allSatisfy({ word in words.contains { $0.hasPrefix(word) } }) { return 2 }
            return wanted.count >= 3 && all.contains(wanted) ? 3 : nil
        }
    }

    private let entries: [(species: Species, name: Name)]

    init(_ species: SpeciesTable) { entries = species.all.map { ($0, Name($0.name)) } }

    /// Best first, then by name.
    func species(_ query: Name) -> [Species] {
        entries.compactMap { entry in entry.name.score(query).map { ($0, entry.species) } }
            .enumerated().sorted { ($0.element.0, $0.offset) < ($1.element.0, $1.offset) }.map(\.element.1)
    }
}

/// What is typed: words, and IVs such as "7/15/13" or the start of them, which only copies have.
struct SearchQuery: Hashable, Sendable {
    let name: SearchIndex.Name
    let ivs: String?

    init(_ text: String) {
        let parts = text.split(whereSeparator: \.isWhitespace)
        ivs = parts.last { $0.contains("/") }.map(String.init)
        name = SearchIndex.Name(parts.filter { !$0.contains("/") }.joined(separator: " "))
    }

    var isEmpty: Bool { name.words.isEmpty && ivs == nil }
}

/// The last things looked for, newest first. In a file of its own, which may be lost.
struct RecentSearches: Sendable {
    private static let count = 8
    private let url: URL

    init(folder: URL) { url = folder.appending(path: "recent-searches.json") }

    func load() -> [String] { (try? JSONDecoder().decode([String].self, from: Data(contentsOf: url))) ?? [] }

    func save(_ searches: [String]) {
        try? FileCache.makeFolder(url.deletingLastPathComponent())
        try? JSONEncoder().encode(searches).write(to: url, options: .atomic)
    }

    static func adding(_ text: String, to searches: [String]) -> [String] {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return searches }
        return Array(([text] + searches.filter { $0.caseInsensitiveCompare(text) != .orderedSame }).prefix(count))
    }
}
