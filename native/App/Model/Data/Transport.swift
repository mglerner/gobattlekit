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

/// The real network. It keeps no cookies, passwords or cache, and sends nothing that tells users apart.
struct WebTransport: Transport {
    private static let session: URLSession = {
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
        return URLSession(configuration: configuration)
    }()

    func get(_ url: URL, _ validators: CacheValidators) async throws -> DownloadResponse {
        // The servers let caches on the way answer for up to two days; ask the server itself.
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData)
        request.setValue(validators.etag, forHTTPHeaderField: "If-None-Match")
        request.setValue(validators.lastModified, forHTTPHeaderField: "If-Modified-Since")
        let (data, response) = try await Self.session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return DownloadResponse(status: http.statusCode, data: data,
                                validators: .init(etag: http.value(forHTTPHeaderField: "ETag"),
                                                  lastModified: http.value(forHTTPHeaderField: "Last-Modified")))
    }
}

/// The one door to the network, which "Offline only" closes. Closed until the user's choice is known.
final class Gate: Transport {
    private let transport: any Transport
    private let isOpen = Mutex(false)

    init(_ transport: any Transport) { self.transport = transport }

    func setOpen(_ open: Bool) { isOpen.withLock { $0 = open } }

    func get(_ url: URL, _ validators: CacheValidators) async throws -> DownloadResponse {
        guard isOpen.withLock({ $0 }) else { throw DownloadProblem.offlineOnly }
        return try await transport.get(url, validators)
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
