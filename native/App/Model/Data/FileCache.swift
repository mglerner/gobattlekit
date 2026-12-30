import BattleCore
import Foundation

/// One downloaded file and what is known about it, as a single file: a line of JSON, then the content. So neither
/// can be there without the other, or be of another version.
struct FileCache: DownloadCache, Sendable {
    struct Header: Codable, Sendable {
        var checkedAt: Date
        var validators: CacheValidators
        /// Only for the gamemaster.
        var stamp: GamemasterStamp?
    }

    let url: URL
    /// Worked out when the content changes, because it takes a while.
    var stamp: @Sendable (Data) -> GamemasterStamp? = { _ in nil }

    func open() -> (header: Header, data: Data)? {
        guard let file = try? Data(contentsOf: url), let end = file.firstIndex(of: UInt8(ascii: "\n")) else { return nil }
        let header = try? JSONDecoder().decode(Header.self, from: file[..<end])
        // Without a readable header the content still serves until the server has been asked.
        return (header ?? Header(checkedAt: .distantPast, validators: .init()), Data(file[(end + 1)...]))
    }

    func read() -> CachedFile? {
        open().map { CachedFile(data: $0.data, checkedAt: $0.header.checkedAt, validators: $0.header.validators) }
    }

    func write(_ file: CachedFile) throws {
        let old = open()
        let known = old?.data == file.data ? old?.header.stamp : nil
        try write(Header(checkedAt: file.checkedAt, validators: file.validators, stamp: known ?? stamp(file.data)), file.data)
    }

    func write(_ header: Header, _ data: Data) throws {
        try Self.makeFolder(url.deletingLastPathComponent())
        try (JSONEncoder().encode(header) + Data("\n".utf8) + data).write(to: url, options: .atomic)
    }

    func remove() { try? FileManager.default.removeItem(at: url) }

    static func makeFolder(_ folder: URL) throws {
        guard !FileManager.default.fileExists(atPath: folder.path) else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var folder = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
    }
}

/// `loadDownload`, with the reason if the server gave nothing new.
/// - Parameter force: Ask also if the copy was checked within the day.
@concurrent
func download(_ url: URL, into cache: FileCache, force: Bool, by transport: any Transport, now: @Sendable () -> Date,
              isReadable: @escaping @Sendable (Data) -> Bool) async -> (data: Data?, problem: DownloadProblem?) {
    /// The same copy, but due for a check.
    struct Due: DownloadCache {
        let cache: FileCache
        func read() -> CachedFile? {
            cache.read().map { CachedFile(data: $0.data, checkedAt: .distantPast, validators: $0.validators) }
        }
        func write(_ file: CachedFile) throws { try cache.write(file) }
        func remove() { cache.remove() }
    }

    var problem: DownloadProblem?
    let send: (CacheValidators) async throws -> DownloadResponse = { validators in
        do {
            let response = try await transport.get(url, validators)
            if !(200..<300 ~= response.status || response.status == 304) { problem = .serverProblem }
            return response
        } catch {
            problem = DownloadProblem(error)
            throw error
        }
    }
    let result = force ? await loadDownload(cache: Due(cache: cache), now: now, isReadable: isReadable, send: send)
        : await loadDownload(cache: cache, now: now, isReadable: isReadable, send: send)
    if problem == nil, result?.isOutdated ?? true { problem = .unreadable }
    return (result?.data, problem)
}
