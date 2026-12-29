@testable import BattleCore
import Foundation
import Testing

/// One Goldens/migration_<case>.json: files as the Python app leaves them, and what it reads back from them.
struct MigrationFixture: Decodable {
    struct File: Decodable {
        let text, base64: String?
        let modified: Double
        let sha256: String
        var data: Data { text.map { Data($0.utf8) } ?? Data(base64Encoded: base64!)! }
    }
    struct Rows: Decodable { let rows: [String]; let python_raises: String? }
    struct Targets: Decodable { let imported, unreadable, pruned: [String] }
    struct Expected: Decodable {
        let imported_from: String?
        let imported, manual: Rows?
        let preferences: [String: Bool]
        /// Nil if Python finds no readable file.
        let targets: Targets?
    }
    let files: [String: File]
    let evolution_lines: [String: [String]]
    let expected: Expected

    static let names = ["empty", "typical", "large", "corrupt_thresholds", "malformed_thresholds", "tmp_leftovers",
                        "tmp_only", "torn_csv", "pre_evos", "inbox_leftovers"]
    /// After every date in the fixtures.
    static let now = Date(timeIntervalSince1970: 1_780_001_000)

    init(_ name: String) throws { self = try golden("migration_\(name)") }
}

/// An app container in a temporary folder, deleted when this goes away.
final class Container: Sendable {
    let root = FileManager.default.temporaryDirectory.appending(path: "gobattlekit-\(UUID().uuidString)")
    let evolutionLines: [String: [String]]

    var documents: URL { root.appending(path: "Documents") }
    var cache: URL { documents.appending(path: "gobattlekit_cache") }
    var inbox: URL { documents.appending(path: "Inbox") }
    var storeFolder: URL { root.appending(path: "Library/Application Support/GoBattleKit") }
    var storeFile: URL { storeFolder.appending(path: "user-data.json") }
    var previousFile: URL { storeFolder.appending(path: "user-data.previous.json") }

    init(_ fixture: MigrationFixture? = nil) throws {
        evolutionLines = fixture?.evolution_lines ?? [:]
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for (path, file) in fixture?.files ?? [:] {
            try write(file.data, to: root.appending(path: path), modified: Date(timeIntervalSince1970: file.modified))
        }
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    func write(_ data: Data, to file: URL, modified: Date = MigrationFixture.now - 60) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file)
        try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: file.path)
    }

    func store(_ files: any FileAccess = DiskFiles()) -> UserDataStore {
        UserDataStore(folder: storeFolder, files: files)
    }

    func migration(_ files: any FileAccess = DiskFiles()) -> LegacyMigration {
        LegacyMigration(documents: documents, evolutionLines: evolutionLines, files: files, problem: pythonProblem)
    }

    /// Path, date and contents of everything in Documents.
    func legacyFiles() throws -> [String: String] {
        var result: [String: String] = [:]
        for path in try FileManager.default.subpathsOfDirectory(atPath: documents.path) {
            let file = documents.appending(path: path)
            var isFolder: ObjCBool = false
            FileManager.default.fileExists(atPath: file.path, isDirectory: &isFolder)
            let date = try DiskFiles().modificationDate(of: file)
            let content = isFolder.boolValue ? "folder" : try Data(contentsOf: file).base64EncodedString()
            result[path] = "\(date.timeIntervalSince1970) \(content)"
        }
        return result
    }
}

/// Everything in the data except uids and dates, as text.
struct Content: Equatable {
    let targets, unreadable, pruned, imported, manual: [String]
    let preferences: Preferences

    init(_ data: UserData) {
        targets = data.targets.map { LegacyTarget($0).canonical }
        unreadable = data.unreadableTargets.map(\.canonical)
        pruned = data.prunedTargets.map(\.canonical)
        imported = data.imported.map(\.pokemon.canonical)
        manual = data.manual.map(\.pokemon.canonical)
        preferences = data.preferences
    }
}

/// The rules of `_validate_spec` in user_thresholds.py.
@Sendable func pythonProblem(_ spec: RawJSON) -> String? {
    guard let members = spec.members else { return "not an object" }
    for member in members {
        switch member.key {
        case "attack", "defense", "stamina", "onlytop":
            guard let value = member.value.double, value.isFinite, value >= 0 else { return member.key }
        case "ivs":
            guard case .array(let spreads) = member.value, !spreads.isEmpty else { return "ivs" }
            for spread in spreads {
                guard case .array(let ivs) = spread, ivs.count == 3,
                      ivs.allSatisfy({ $0.double.map { (0...15).contains($0) } ?? false }) else { return "ivs" }
            }
        case "class":
            guard ["\"expert\"", "\"generated\"", "null"].contains(member.value.text) else { return "class" }
        case "source", "desc":
            switch member.value {
            case .string, .null: break
            default: return member.key
            }
        default: return "unknown key"
        }
    }
    return nil
}

/// The disk, except that one operation fails.
final class FaultyFiles: FileAccess, @unchecked Sendable {
    enum Fault: CaseIterable {
        /// Nothing happens but the error.
        case before
        /// A write leaves half of the file.
        case torn
        /// The operation is done, and then the app dies.
        case after
        /// A write puts 4 for every 5 in the file, or a rename does nothing, and says that all is well.
        case silent
    }
    struct Failure: Error {}

    private let disk = DiskFiles()
    private let lock = NSLock()
    private let fault: Fault
    private let failing: Int?
    private let readsToo: Bool
    private var count = 0
    private var dead = false
    private var log: [String] = []

    /// - Parameter failing: The number of the operation to fail, from 1. The app is dead after that: later
    ///   writes fail too.
    init(failing: Int?, _ fault: Fault = .before, readsToo: Bool = false) {
        self.failing = failing
        self.fault = fault
        self.readsToo = readsToo
    }

    /// Whether there were enough operations to reach the one that fails.
    var didFail: Bool { lock.withLock { failing.map { count >= $0 } ?? false } }
    /// The paths that were written, renamed or removed.
    var changedPaths: [String] { lock.withLock { log } }

    private func perform<T>(isRead: Bool, _ paths: [URL], torn: () throws -> Void = {},
                            altered: () throws -> Void = {}, _ operation: () throws -> T) throws -> T {
        lock.lock()
        defer { lock.unlock() }
        if isRead && !readsToo { return try operation() }
        if dead && !isRead { throw Failure() }
        if !isRead { log += paths.map(\.path) }
        count += 1
        guard count == failing else { return try operation() }
        if isRead { throw Failure() }
        switch fault {
        case .before: break
        case .torn: try torn()
        case .after: _ = try operation()
        case .silent:
            try altered()
            if let done = () as? T { return done }
        }
        dead = true
        throw Failure()
    }

    func contents(of file: URL) throws -> Data? { try perform(isRead: true, [file]) { try disk.contents(of: file) } }
    func names(in folder: URL) throws -> [String]? {
        try perform(isRead: true, [folder]) { try disk.names(in: folder) }
    }
    func modificationDate(of file: URL) throws -> Date {
        try perform(isRead: true, [file]) { try disk.modificationDate(of: file) }
    }
    func createFolder(_ folder: URL) throws { try perform(isRead: false, [folder]) { try disk.createFolder(folder) } }
    func write(_ data: Data, to file: URL) throws {
        try perform(isRead: false, [file], torn: { try disk.write(data.prefix(data.count / 2), to: file) },
                    altered: { try disk.write(Data(data.map { $0 == 0x35 ? 0x34 : $0 }), to: file) },
                    { try disk.write(data, to: file) })
    }
    func rename(_ file: URL, to newFile: URL) throws {
        try perform(isRead: false, [file, newFile]) { try disk.rename(file, to: newFile) }
    }
    func remove(_ file: URL) throws { try perform(isRead: false, [file]) { try disk.remove(file) } }
}
