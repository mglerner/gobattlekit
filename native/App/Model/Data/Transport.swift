import BattleCore
import Foundation
import Synchronization

/// Sends a GET. Everything the app downloads goes through one of these, so that tests and fixtures never use the network.
protocol Transport: Sendable {
    /// Throws only if there was no answer; an HTTP error is an answer.
    func get(_ url: URL, _ validators: CacheValidators) async throws -> DownloadResponse
}

/// Why there is nothing newer.
enum DownloadProblem: Error, Hashable {
    case offlineOnly
    case noConnection
    /// It answered, but not with the file.
    case serverProblem
    /// An answer that is damaged, or in a format this version does not know.
    case unreadable

    init(_ error: any Error) {
        self = switch error {
        case let problem as DownloadProblem: problem
        case is URLError: .noConnection
        case DiveUpdateError.noManifest, DiveUpdateError.missingFile: .serverProblem
        default: .unreadable
        }
    }

    /// A whole sentence. `site` such as "PvPoke".
    func text(_ site: String) -> String {
        switch self {
        case .offlineOnly: "Offline only is on, so nothing was downloaded."
        case .noConnection: "\(site) could not be reached."
        case .serverProblem: "\(site) did not have the file."
        case .unreadable: "What \(site) sent could not be read. A newer version of this app may be needed."
        }
    }
}

/// The real network. It keeps no cookies, passwords or cache, and sends nothing that tells users apart. It takes only
/// answers of a sensible size, from the server that was asked.
struct WebTransport: Transport {
    private static let shared = session()
    private let session: URLSession

    /// - Parameter stubs: Only for tests: they answer instead of the network.
    init(stubs: [AnyClass]? = nil) { session = stubs.map(Self.session) ?? Self.shared }

    private static func session(_ stubs: [AnyClass] = []) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        // iOS would otherwise send the user's languages, and the versions of the app and of iOS.
        configuration.httpAdditionalHeaders = ["Accept-Language": "en", "User-Agent": "GoBattleKit"]
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 120
        if !stubs.isEmpty { configuration.protocolClasses = stubs }
        return URLSession(configuration: configuration)
    }

    /// Bytes, unpacked. In December 2026 the largest dive had 0.5 MB, the largest other file 1.7 MB.
    static func limit(_ url: URL) -> Int { url.pathExtension == "pgdx" ? 2_000_000 : 8_000_000 }

    /// Refuses to be sent to another server. The redirect itself is then the answer, which is not the file.
    private final class SameHostOnly: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? {
            let asked = task.originalRequest?.url
            return request.url?.host() == asked?.host() && request.url?.scheme == asked?.scheme ? request : nil
        }
    }

    func get(_ url: URL, _ validators: CacheValidators) async throws -> DownloadResponse {
        // The servers let caches on the way answer for up to two days; ask the server itself.
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData)
        request.setValue(validators.etag, forHTTPHeaderField: "If-None-Match")
        request.setValue(validators.lastModified, forHTTPHeaderField: "If-Modified-Since")
        let (bytes, response) = try await session.bytes(for: request, delegate: SameHostOnly())
        // Counted as they come, because a server need not say how many there will be.
        let limit = Self.limit(url)
        guard response.expectedContentLength <= limit else {
            bytes.task.cancel()
            throw DownloadProblem.unreadable
        }
        var data = Data()
        data.reserveCapacity(max(0, Int(response.expectedContentLength)))
        for try await byte in bytes {
            guard data.count < limit else {
                bytes.task.cancel()
                throw DownloadProblem.unreadable
            }
            data.append(byte)
        }
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return DownloadResponse(status: http.statusCode, data: data,
                                validators: .init(etag: http.value(forHTTPHeaderField: "ETag"),
                                                  lastModified: http.value(forHTTPHeaderField: "Last-Modified")))
    }
}

/// The one door to the network, which "Offline only" closes. Closed until the user's choice is known.
final class Gate: Transport {
    private typealias Request = Task<DownloadResponse, any Error>
    private struct State {
        var isOpen = false
        var running: [UUID: Request] = [:]
    }
    private let transport: any Transport
    private let state = Mutex(State())

    init(_ transport: any Transport) { self.transport = transport }

    /// Closing it also stops what is running.
    func setOpen(_ open: Bool) {
        let stopped = state.withLock { state -> [Request] in
            state.isOpen = open
            guard !open else { return [] }
            defer { state.running = [:] }
            return Array(state.running.values)
        }
        for request in stopped { request.cancel() }
    }

    func get(_ url: URL, _ validators: CacheValidators) async throws -> DownloadResponse {
        let id = UUID()
        let request = state.withLock { state -> Request? in
            guard state.isOpen else { return nil }
            let request = Request { [transport] in try await transport.get(url, validators) }
            state.running[id] = request
            return request
        }
        guard let request else { throw DownloadProblem.offlineOnly }
        let result = await withTaskCancellationHandler { await request.result } onCancel: { request.cancel() }
        // No longer there: it was closed meanwhile, and nothing that came counts.
        guard state.withLock({ $0.running.removeValue(forKey: id) }) != nil else { throw DownloadProblem.offlineOnly }
        return try result.get()
    }
}

/// Where downloads come from and go to, so that a fixture can stand in for it.
struct DownloadEnvironment: Sendable {
    /// Holds only what may be lost: downloads and recent searches. Not in backups.
    var folder: @Sendable () -> URL
    var transport: any Transport
    var now: @Sendable () -> Date = { Date() }
    /// Runs once, before the folder is first read.
    var prepare: @Sendable (URL) throws -> Void = { _ in }

    static let live = DownloadEnvironment(
        folder: { URL.applicationSupportDirectory.appending(path: "GoBattleKit-downloads") }, transport: WebTransport())
    /// For an environment that does not say: no network, and a folder that goes away.
    static let none = DownloadEnvironment(
        folder: { URL.temporaryDirectory.appending(path: "no-downloads") }, transport: Gate(WebTransport()))
}
