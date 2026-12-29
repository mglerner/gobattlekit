import Foundation

/// The builds of the simulator and of the gamemaster that a dive ran on. Results are comparable only when
/// both agree.
public struct DiveStamps: Hashable, Sendable {
    public let engineHash: String
    public let gamemasterHash: String
}

/// Which level cap a dive ran under. The raw value is the manifest's `variant`.
public enum DiveLevelCap: String, Sendable {
    /// The league's normal cap, level 50.
    case standard = "default"
    /// Level 51. pogodives.com publishes these files but its own pages do not use them.
    case bestBuddy = "l51"
}

/// One published CORE file: every IV spread of one species with one moveset, against one opponent pool.
public struct DiveFile: Hashable, Sendable {
    /// File name, beside the manifest. It contains a hash of the content, so a file never changes.
    public let name: String
    public let league: League
    /// A limited cup's id, such as "euic2027". Nil for the plain league.
    public let cup: String?
    /// Without " (Shadow)", as in `Species.unshadowedName`.
    public let species: String
    public let isShadow: Bool
    /// 0 is the dive's primary moveset. An index can mean another moveset after a new dive.
    public let movesetIndex: Int
    public let moveset: DiveMoveset
    public let levelCap: DiveLevelCap
    public let byteCount: Int
    public let headerCRC: UInt32
    public let stamps: DiveStamps
}

public enum DiveManifestError: Error, Hashable, Sendable {
    case notAManifest
    case unsupportedVersion(Int)
}

/// The list of dives that pogodives.com publishes, `manifest.json`.
///
/// Fields this code does not know are ignored. An entry it cannot read is left out and counted. SCORES
/// files, which hold exact scores, are left out without being counted.
public struct DiveManifest: Sendable {
    public static let fileName = "manifest.json"

    public let files: [DiveFile]
    /// How many entries could not be read, for example because they are for a league this code lacks.
    public let unreadableEntries: Int

    public init(_ json: Data) throws(DiveManifestError) {
        guard let head = try? JSONDecoder().decode(Head.self, from: json), head.format == "pgdx-manifest" else {
            throw .notAManifest
        }
        guard head.version == 2 else { throw .unsupportedVersion(head.version) }
        guard let entries = try? JSONDecoder().decode(Body.self, from: json).files else { throw .notAManifest }
        let core = entries.filter { $0.kind != "scores" }
        files = core.compactMap(\.file)
        unreadableEntries = core.count - files.count
    }

    /// One pair of hashes when every file is from the same bake, as it should be.
    public var stamps: Set<DiveStamps> { Set(files.map(\.stamps)) }

    /// The file that answers for a species, by the name and shadow flag that .pgdx files use.
    ///
    /// A best buddy file exists only where level 51 changes something. Without one the standard file is
    /// returned, whose results then hold for best buddies too; `DiveFile.levelCap` says which it is.
    ///
    /// The choice of play (`DivePlay`) is not made here: each file holds every play.
    public func file(league: League, cup: String? = nil, species: String, isShadow: Bool, movesetIndex: Int = 0,
                     levelCap: DiveLevelCap = .standard) -> DiveFile? {
        // The last one wins if two match, as on the site.
        func find(_ cap: DiveLevelCap) -> DiveFile? {
            files.last {
                $0.league == league && $0.cup == cup && $0.species == species && $0.isShadow == isShadow
                    && $0.movesetIndex == movesetIndex && $0.levelCap == cap
            }
        }
        return find(levelCap) ?? find(.standard)
    }

    /// Every file about a species, in any league. "Minior (Core only)", which exists only in gopvpsim, is
    /// under the id of "Minior (Core)", after it: use `DiveFile.species` to tell them apart.
    public func files(for id: SpeciesID, in table: SpeciesTable) -> [DiveFile] {
        guard let species = table[id] else { return [] }
        let matches = files.filter { table.id(species: $0.species, shadow: $0.isShadow) == id }
        let isExact = { (file: DiveFile) in file.species == species.unshadowedName }
        return matches.filter(isExact) + matches.filter { !isExact($0) }
    }

    private struct Head: Decodable {
        let format: String
        let version: Int
    }

    private struct Body: Decodable { let files: [Entry] }

    /// Never fails to decode; `file` is nil instead.
    private struct Entry: Decodable {
        let kind: String?
        let file: DiveFile?

        private struct Kind: Decodable { let kind: String }
        private struct Fields: Decodable {
            struct Stamps: Decodable { let engine_hash, gamemaster_hash: String }
            let file, kind, league, species, moveset_label, variant: String
            let cup: String?
            let shadow: Bool
            let moveset_index, bytes: Int
            let header_crc32: UInt32
            let stamps: Stamps
        }

        init(from decoder: any Decoder) throws {
            kind = try? Kind(from: decoder).kind
            guard kind == "core", let fields = try? Fields(from: decoder),
                  DiveManifest.isSafe(fields.file),
                  let league = League(rawValue: fields.league),
                  let levelCap = DiveLevelCap(rawValue: fields.variant)
            else {
                file = nil
                return
            }
            file = DiveFile(
                name: fields.file, league: league, cup: fields.cup, species: fields.species,
                isShadow: fields.shadow, movesetIndex: fields.moveset_index,
                moveset: DiveMoveset(label: fields.moveset_label), levelCap: levelCap, byteCount: fields.bytes,
                headerCRC: fields.header_crc32,
                stamps: DiveStamps(engineHash: fields.stamps.engine_hash,
                                   gamemasterHash: fields.stamps.gamemaster_hash))
        }
    }

    /// Names become paths on the phone, so only a plain .pgdx file name is accepted.
    private static func isSafe(_ name: String) -> Bool {
        name.hasSuffix(".pgdx") && !name.hasPrefix(".") && !name.contains("/") && !name.contains("\0")
    }
}
