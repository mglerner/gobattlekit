import BattleCore
import Foundation

/// The files of PvPoke that the app uses. Each ships in the app, trimmed, and can be replaced by a newer download.
enum PvPokeFile: String, CaseIterable, Sendable {
    case gamemaster, great, ultra, master

    init(rankings league: League) {
        self = switch league {
        case .great: .great
        case .ultra: .ultra
        case .master: .master
        }
    }

    static let site = URL(string: "https://raw.githubusercontent.com/pvpoke/pvpoke/refs/heads/master/src/data/")!

    var url: URL {
        let path = switch self {
        case .gamemaster: "gamemaster.json"
        case .great: "rankings/all/overall/rankings-1500.json"
        case .ultra: "rankings/all/overall/rankings-2500.json"
        case .master: "rankings/all/overall/rankings-10000.json"
        }
        return Self.site.appending(path: path)
    }

    /// Its name among the app's resources and among the downloads.
    var name: String { self == .gamemaster ? "gamemaster" : "rankings_\(rawValue)" }

    /// Whether the app can work with it: a web page or half a file must never take the place of good data.
    @Sendable func isReadable(_ data: Data) -> Bool {
        switch self {
        case .gamemaster:
            guard let species = SpeciesTable(gamemaster: data), DexNumbers(gamemaster: data, species: species) != nil,
                  let moves = Moves(gamemaster: data) else { return false }
            // The first file had 1755 species.
            return species.all.count >= 1000 && !moves.fast.isEmpty && !moves.charged.isEmpty
        case .great, .ultra, .master:
            struct Entry: Decodable { let speciesId: String; let rating: Double; let moveset: [String] }
            return (try? JSONDecoder().decode([Entry].self, from: data)).map { $0.count >= Rankings.topCount } ?? false
        }
    }
}

/// PvPoke's files on this phone. Blocking: use it off the main actor.
struct PvPokeLibrary: Sendable {
    /// The files in the app, and what is known about them.
    struct Bundled: Sendable {
        let data: @Sendable (PvPokeFile) throws -> Data
        /// ISO dates.
        let days: [PvPokeFile: String]
        let gamemasterHash: String
    }

    /// The version in use of one file.
    struct Copy: Sendable {
        let data: Data
        /// ISO date: of PvPoke's timestamp in the gamemaster, or the day, where the user is, on which the rankings were last known to be current.
        let day: String
        let isDownloaded: Bool
    }

    let folder: URL
    let transport: any Transport
    let now: @Sendable () -> Date
    let bundled: Bundled
    /// Where the user is.
    var zone = TimeZone.autoupdatingCurrent

    func cache(_ file: PvPokeFile) -> FileCache {
        let url = folder.appending(path: file.name + ".download")
        return file == .gamemaster ? FileCache(url: url) { GamemasterStamp(gamemaster: $0) } : FileCache(url: url)
    }

    /// The download or the file in the app, whichever is newer: an update of the app can be ahead of old downloads.
    func current(_ file: PvPokeFile) throws -> Copy {
        if file == .gamemaster { return try currentGamemaster().copy }
        let day = bundled.days[file] ?? ""
        if let download = cache(file).open(), Self.day(download.header.checkedAt, in: .gmt) >= day {
            return Copy(data: download.data, day: Self.day(download.header.checkedAt, in: zone), isDownloaded: true)
        }
        return Copy(data: try bundled.data(file), day: day, isDownloaded: false)
    }

    /// With the hash of the untrimmed file.
    func currentGamemaster() throws -> (copy: Copy, hash: String) {
        struct Timestamp: Decodable { let timestamp: String }
        let data = try bundled.data(.gamemaster)
        let own = try JSONDecoder().decode(Timestamp.self, from: data).timestamp
        if let download = cache(.gamemaster).open(), let stamp = download.header.stamp, stamp.timestamp > own {
            return (Copy(data: download.data, day: String(stamp.timestamp.prefix(10)), isDownloaded: true), stamp.hash)
        }
        return (Copy(data: data, day: String(own.prefix(10)), isDownloaded: false), bundled.gamemasterHash)
    }

    /// When the server last gave a file or said that there is no newer one. Nil if never.
    func checkedAt(_ file: PvPokeFile) -> Date? {
        cache(file).open().map(\.header.checkedAt).flatMap { $0 == .distantPast ? nil : $0 }
    }

    /// Nil if the file is now known to be current.
    func refresh(_ file: PvPokeFile, force: Bool) async -> DownloadProblem? {
        await download(file.url, into: cache(file), force: force, by: transport, now: now, isReadable: file.isReadable).problem
    }

    static func day(_ date: Date, in zone: TimeZone) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: zone).year().month().day())
    }
}
