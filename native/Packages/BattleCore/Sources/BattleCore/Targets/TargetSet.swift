import Foundation

/// Targets by species and league, in the order they were written: the bundled ones, or the user's.
///
/// Everything in the file is kept as it was, readable or not, and `json` gives it back. What cannot be read
/// matches nothing.
public struct TargetSet: Sendable {
    /// Where a set comes from, which decides what a target without a class counts as.
    public enum Origin: Sendable { case bundled, user }

    public enum Provenance: Sendable { case expert, generated, user }

    public struct Item: Hashable, Sendable {
        public let name: String
        public let json: RawJSON
        /// Nil if it cannot be read.
        public let target: Target?

        init(_ member: RawJSON.Member) {
            name = member.key
            json = member.value
            target = Target(stored: json)
        }

        /// Known even for a target that cannot be read otherwise.
        fileprivate var targetClass: TargetClass? { json["class"]?.string.flatMap(TargetClass.init) }

        /// The declared class if it is a known one.
        public func provenance(in origin: Origin) -> Provenance {
            switch targetClass {
            case .expert: .expert
            case .generated: .generated
            case nil: origin == .bundled ? .expert : .user
            }
        }
    }

    public struct Entry: Sendable {
        /// How the file names the species.
        public let key: String
        /// Nil if the gamemaster has no such species, for instance because PvPoke renamed it. Worth
        /// telling the user: these targets match nothing.
        public let id: SpeciesID?
        public let json: RawJSON
        private let leagues: [League: [Item]]

        init(key: String, id: SpeciesID?, json: RawJSON) {
            self.key = key
            self.id = id
            self.json = json
            var leagues: [League: [Item]] = [:]
            for league in League.allCases {
                leagues[league] = json[league.label]?.members?.map(Item.init)
            }
            self.leagues = leagues
        }

        /// Credit for all the targets of the species.
        public var sources: String? { json["sources"]?.string }

        /// Nil if the species has no such league, or something unreadable in its place.
        public func items(in league: League) -> [Item]? { leagues[league] }
    }

    public let entries: [Entry]
    private let positions: [SpeciesID: Int]

    init(_ entries: [Entry]) {
        self.entries = entries
        positions = Dictionary(entries.enumerated().compactMap { position, entry in entry.id.map { ($0, position) } },
                               uniquingKeysWith: { first, _ in first })
    }

    /// Reads the user's targets: `{species: {"Great": {name: target}}}`, with species as display names.
    /// Nil if the text is not a JSON object.
    public init?(stored text: String, species: SpeciesTable) {
        guard let members = RawJSON(text)?.members else { return nil }
        self.init(members.map { Entry(key: $0.key, id: species.id(named: $0.key), json: $0.value) })
    }

    public subscript(id: SpeciesID) -> Entry? { positions[id].map { entries[$0] } }

    /// What `init(stored:species:)` reads.
    public var json: RawJSON { .object(entries.map { .init(key: $0.key, value: $0.json) }) }

    public var hasGenerated: Bool {
        entries.contains { entry in
            (entry.json.members ?? []).contains { league in
                (league.value.members ?? []).contains { Item($0).targetClass == .generated }
            }
        }
    }

    /// The set without its generated targets, for a user who hides them. Match against this set too, so that
    /// matches and display agree.
    ///
    /// Leagues left empty go, and so do species left without a league. A pre-evolution that loses all its own
    /// targets this way is then checked against its evolutions instead.
    public func droppingGenerated() -> TargetSet {
        TargetSet(entries.compactMap { entry in
            guard let members = entry.json.members else { return nil }
            let kept = members.compactMap { league -> RawJSON.Member? in
                guard let targets = league.value.members else { return league }
                let kept = targets.filter { Item($0).targetClass != .generated }
                return kept.isEmpty ? nil : .init(key: league.key, value: .object(kept))
            }
            guard kept.contains(where: { $0.value.members != nil }) else { return nil }
            return Entry(key: entry.key, id: entry.id, json: .object(kept))
        })
    }
}

extension League {
    /// How targets files and shared targets name the league, such as "Great".
    public var label: String { rawValue.capitalized }
}

/// The targets that ship with the app, written by tools/golden/toml_to_targets_json.py.
public struct BundledTargets: Sendable {
    /// What a league's generated targets were computed from. If the app's gamemaster is another one, they may
    /// be out of date.
    public struct Vintage: Decodable, Hashable, Sendable {
        /// ISO date of the simulations.
        public let blobDate: String
        public let gamemasterHash: String
        public let engineHash: String
        public let levelCap: Double

        /// For pages that show these targets while the app works with other game data.
        /// - Parameters:
        ///   - date: `blobDate` as the reader writes dates.
        ///   - hasChanged: The species' own stats or types are different now.
        public static func outdatedNote(date: String, hasChanged: Bool) -> String {
            "The simulated targets were computed \(date), against older game data than the app now uses."
                + (hasChanged ? " Its stats or types have changed since, so they may no longer hold." : "")
        }

        enum CodingKeys: String, CodingKey {
            case blobDate = "blob_date", gamemasterHash = "gamemaster_hash", engineHash = "engine_hash"
            case levelCap = "level_cap"
        }
    }

    /// What to say about a target beyond its conditions. Not part of `Target`, which is what users share.
    public struct Label: Decodable, Hashable, Sendable {
        public enum Tier: String, Decodable, Sendable {
            /// One stat floor, at the strongest matchup anchors that any spread reaches or the next group
            /// below. Usually few spreads qualify, but not always: show `qualifying`.
            case strict
        }

        /// How many of the 4096 spreads meet the target at the league's `maxLevel`.
        public let qualifying: Int
        /// Nil for a target picked by a person.
        public let tier: Tier?
        /// When the target was written, such as "2026-06 or earlier", if it may be out of date since.
        public let dated: String?
        public var isPossiblyOutdated: Bool { dated != nil }
    }

    public let targets: TargetSet
    private let labels: [String: [String: [String: Label]]]
    /// Only for leagues with generated targets.
    public let vintages: [League: Vintage]

    /// Nil only if the app was built wrongly.
    public init?(species: SpeciesTable) {
        guard let url = Bundle.module.url(forResource: "bundled_targets", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let members = RawJSON(String(decoding: data, as: UTF8.self))?["targets"]?.members,
              let header = try? JSONDecoder().decode(Header.self, from: data) else { return nil }
        targets = TargetSet(members.map { member in
            let known = species[SpeciesID(rawValue: member.key)]
            return TargetSet.Entry(key: member.key, id: known?.id, json: member.value)
        })
        self.vintages = Dictionary(uniqueKeysWithValues: header.vintage.compactMap { name, vintage in
            League(rawValue: name).map { ($0, vintage) }
        })
        labels = header.labels
    }

    /// The label of a bundled target; nil if there is no such target.
    public func label(of id: SpeciesID, in league: League, target name: String) -> Label? {
        labels[id.rawValue]?[league.label]?[name]
    }

    private struct Header: Decodable {
        let vintage: [String: Vintage]
        let labels: [String: [String: [String: Label]]]
    }
}
