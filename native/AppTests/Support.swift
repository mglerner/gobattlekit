import BattleCore
import Foundation
import Synchronization
import Testing

/// The repository's native folder. The simulator can read it.
let native = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let goldens = native.appending(path: "Packages/BattleCore/Tests/BattleCoreTests/Goldens")

func resource(_ file: PvPokeFile) throws -> Data {
    try Data(contentsOf: native.appending(path: "App/Resources/\(file.name).json"))
}

func bundledSpecies() throws -> SpeciesTable {
    let gamemaster = try resource(.gamemaster)
    return try #require(SpeciesTable(gamemaster: gamemaster))
}

/// Answers from a closure, and remembers what it was asked.
final class FakeServer: Transport {
    typealias Answer = @Sendable (_ name: String, _ validators: CacheValidators) throws -> DownloadResponse
    private let state: Mutex<(answer: Answer, asked: [String], sent: [CacheValidators])>

    init(_ answer: @escaping Answer) { state = Mutex((answer, [], [])) }

    var asked: [String] { state.withLock { $0.asked } }
    var sent: [CacheValidators] { state.withLock { $0.sent } }
    func answer(_ answer: @escaping Answer) { state.withLock { $0 = (answer, [], []) } }

    func get(_ url: URL, _ validators: CacheValidators) async throws -> DownloadResponse {
        let answer = state.withLock {
            $0.asked.append(url.lastPathComponent)
            $0.sent.append(validators)
            return $0.answer
        }
        return try answer(url.lastPathComponent, validators)
    }
}

/// A clock that the test moves.
final class Clock: Sendable {
    private let time = Mutex(Date(timeIntervalSince1970: 1_798_500_000))
    var now: Date { time.withLock { $0 } }
    func advance(hours: Double) { time.withLock { $0 += hours * 3600 } }
}

final class TemporaryFolder: Sendable {
    let url = URL.temporaryDirectory.appending(path: "test-\(UUID())")
    var names: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []).sorted() }
    deinit { try? FileManager.default.removeItem(at: url) }
}
