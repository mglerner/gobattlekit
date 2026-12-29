import Foundation

/// What the server sent to recognize a version of a file by.
public struct CacheValidators: Codable, Hashable, Sendable {
    /// Sent back as If-None-Match.
    public var etag: String?
    /// Sent back as If-Modified-Since.
    public var lastModified: String?

    public init(etag: String? = nil, lastModified: String? = nil) {
        (self.etag, self.lastModified) = (etag, lastModified)
    }
}

public struct CachedFile: Hashable, Sendable {
    public var data: Data
    /// When it was downloaded, or last confirmed by a 304.
    public var checkedAt: Date
    public var validators: CacheValidators

    public init(data: Data, checkedAt: Date, validators: CacheValidators = .init()) {
        (self.data, self.checkedAt, self.validators) = (data, checkedAt, validators)
    }
}

public struct DownloadResponse: Hashable, Sendable {
    public var status: Int
    public var data: Data
    public var validators: CacheValidators

    public init(status: Int, data: Data = Data(), validators: CacheValidators = .init()) {
        (self.status, self.data, self.validators) = (status, data, validators)
    }
}

/// The decisions behind loading a downloaded file, without any network, disk or clock.
///
/// A copy checked within a day is used as it is. After that the server is asked once, with the copy's
/// validators, and if there is no good answer the old copy still serves. An unreadable copy counts as none.
public struct CachedDownload: Sendable {
    public static let timeToLive: TimeInterval = 24 * 60 * 60

    public enum State: Hashable, Sendable {
        /// Send a GET with these validators (none: unconditional), then call `receive`.
        case needsRequest(CacheValidators)
        /// Use the data of `file`. `isOutdated` if the server could not be asked.
        case loaded(isOutdated: Bool)
        /// No copy and no answer.
        case unavailable
    }

    public private(set) var state: State
    /// What the cache should now hold.
    public private(set) var file: CachedFile?
    private let isReadable: @Sendable (Data) -> Bool

    public init(cached: CachedFile?, now: Date, isReadable: @escaping @Sendable (Data) -> Bool) {
        self.isReadable = isReadable
        file = cached.flatMap { isReadable($0.data) ? $0 : nil }
        if let file, now.timeIntervalSince(file.checkedAt) < Self.timeToLive {
            state = .loaded(isOutdated: false)
        } else {
            state = .needsRequest(file?.validators ?? .init())
        }
    }

    /// The answer to the request, or nil if there was none.
    public mutating func receive(_ response: DownloadResponse?, now: Date) {
        guard case .needsRequest = state else { return }
        if let response, 200..<300 ~= response.status, isReadable(response.data) {
            file = CachedFile(data: response.data, checkedAt: now, validators: response.validators)
            state = .loaded(isOutdated: false)
        } else if response?.status == 304, file != nil {
            file?.checkedAt = now
            state = .loaded(isOutdated: false)
        } else {
            state = file == nil ? .unavailable : .loaded(isOutdated: true)
        }
    }
}

/// Where `loadDownload` keeps one file.
public protocol DownloadCache {
    /// Nil if there is none. If only the validators are unreadable, the file without them.
    func read() -> CachedFile?
    /// Must never leave new validators beside old data: every later 304 would then confirm the old data.
    func write(_ file: CachedFile) throws
    func remove()
}

/// Runs a `CachedDownload` against a cache, a clock and a transport. Nil if there is no data at all.
///
/// If the new file cannot be saved it is served all the same, and the next load asks again.
public func loadDownload(
    cache: some DownloadCache,
    now: () -> Date,
    isReadable: @escaping @Sendable (Data) -> Bool,
    send: (CacheValidators) async throws -> DownloadResponse
) async -> (data: Data, isOutdated: Bool)? {
    let cached = cache.read()
    var download = CachedDownload(cached: cached, now: now(), isReadable: isReadable)
    if cached != nil, download.file == nil { cache.remove() }
    let kept = download.file
    if case .needsRequest(let validators) = download.state {
        let response = try? await send(validators)
        download.receive(response, now: now())
    }
    guard case .loaded(let isOutdated) = download.state, let file = download.file else { return nil }
    if file != kept { try? cache.write(file) }
    return (file.data, isOutdated)
}
