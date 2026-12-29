import Foundation

/// An entry of the old app's `{species: {league: {name: spec}}}` file.
public struct LegacyTarget: Codable, Equatable, Sendable {
    public let species: String
    /// "Great", "Ultra" or "Master", if the entry is as it should be. Nil if the species has no leagues.
    public let league: String?
    /// Nil if the league has no names.
    public let name: String?
    /// The spec; or whatever was there instead of the leagues or names.
    public let value: RawJSON

    init(species: String, league: String?, name: String?, value: RawJSON) {
        self.species = species
        self.league = league
        self.name = name
        self.value = value
    }

    init(_ target: UserTarget) {
        self.init(species: target.species, league: Self.label(target.league), name: target.name, value: target.spec)
    }

    private static func label(_ league: League) -> String { league.rawValue.capitalized }

    /// Where the entry is in the file.
    var key: String { RawJSON.array([species, league, name].map { $0.map(RawJSON.string) ?? .null }).text }

    /// Text that is equal for two entries exactly if they are at the same place with the same value.
    var canonical: String { key + value.canonical }

    /// Nil if the app would not find the entry: its name is missing or its league is not one the app has.
    var place: (league: League, name: String)? {
        guard let name, let league = League.allCases.first(where: { Self.label($0) == league }) else { return nil }
        return (league, name)
    }

    /// Every entry of a file, in file order. Nil if the file is not a JSON object. A place that should hold
    /// more entries but does not is one entry.
    static func entries(_ file: RawJSON) -> [LegacyTarget]? {
        file.members?.flatMap { species in
            species.value.members?.flatMap { league in
                league.value.members?.map { name in
                    LegacyTarget(species: species.key, league: league.key, name: name.key, value: name.value)
                } ?? [LegacyTarget(species: species.key, league: league.key, name: nil, value: league.value)]
            } ?? [LegacyTarget(species: species.key, league: nil, name: nil, value: species.value)]
        }
    }
}

/// The files of the Python app, as they are now. Only ever read.
struct LegacyFiles: Sendable {
    static let targets = "user_thresholds.json"
    static let export = "pokegenie_export.csv"
    static let manual = "user_generated.csv"
    static let preferences = "preferences.json"
    /// What the old app leaves when a write was interrupted (.tmp) or a file was damaged (.corrupt).
    static let sideFiles = [targets, preferences].flatMap { [$0 + ".corrupt", $0 + ".tmp"] }

    let folder: URL
    /// By name. Files that do not exist are absent, and so are those in `failed`.
    private(set) var contents: [String: Data] = [:]
    /// Files that exist but could not be read.
    private(set) var failed: [String] = []
    private(set) var hashes: [String: String] = [:]

    /// Nil if the old app was never used here.
    init?(documents: URL, files: any FileAccess) throws {
        folder = documents.appending(path: "gobattlekit_cache")
        guard try files.names(in: folder) != nil else { return nil }
        for name in [Self.targets, Self.export, Self.manual, Self.preferences] + Self.sideFiles {
            do {
                guard let data = try files.contents(of: folder.appending(path: name)) else { continue }
                contents[name] = data
                hashes[name] = sha256(data)
            } catch {
                failed.append(name)
            }
        }
    }

    /// The parts of a file of targets.
    static func targets(in data: Data) -> (entries: [LegacyTarget], replacedCharacters: Bool)? {
        var replaced = false
        guard let json = RawJSON(data, replacedCharacters: &replaced),
              let entries = LegacyTarget.entries(json) else { return nil }
        return (entries, replaced)
    }
}
