import Foundation

/// The only reader and writer of the user's data, which is one JSON file in a folder of its own.
///
/// A save writes a new file, reads it back, and then renames it over the old one, so a crash at any point
/// leaves the old data or the new. The version before the current one is kept as a second file.
public actor UserDataStore {
    /// 1: the first. 2: `UserData.skippedRows`; without it, version 1 reads as it is.
    public static let schemaVersion = 2

    public enum Opening: Equatable, Sendable {
        /// There was no data.
        case empty
        case normal
        /// The current file was missing or damaged, so the version before it was used.
        case previousVersion
        /// There was data, but no version of it could be read. The files were set aside, not deleted.
        case lost
    }

    public enum StoreError: Error, Equatable {
        /// The data was written by a later version of the app. Nothing is changed.
        case newerSchema(Int)
        /// The document to import is not one this app exported.
        case notABackup
        /// Something other than this store wrote its file.
        case changedOnDisk
        /// What was written does not read back the same.
        case writeNotVerified
    }

    private struct Header: Codable {
        var format = "gobattlekit-user-data"
        var schemaVersion = UserDataStore.schemaVersion
    }
    private struct Document: Codable {
        var format = Header().format
        var schemaVersion = Header().schemaVersion
        let data: UserData
    }
    private struct Opened {
        var data: UserData
        /// The current file. Nil if there is none.
        var bytes: Data?
        var how: Opening
    }

    private let folder: URL
    private let files: any FileAccess
    private var opened: Opened?

    private var current: URL { folder.appending(path: "user-data.json") }
    private var previous: URL { folder.appending(path: "user-data.previous.json") }
    private var temporary: URL { folder.appending(path: "user-data.new.json") }
    private static let setAsidePrefix = "user-data.unreadable-"

    /// Nothing is read or written until the first call.
    /// - Parameter folder: Used by nothing else. Created if needed.
    public init(folder: URL, files: any FileAccess = DiskFiles()) {
        self.folder = folder
        self.files = files
    }

    /// Throws if a file exists but cannot be read at all, as before the first unlock of the phone. That is not
    /// damage, so nothing is set aside, and a later call tries again.
    public func load() throws -> UserData { try open().data }

    public func opening() throws -> Opening { try open().how }

    /// Reads the file again, instead of using what is in memory.
    func reload() throws -> UserData {
        opened = nil
        return try load()
    }

    /// Changes the data and saves it. If anything throws, neither the file nor `load()` has changed.
    /// - Parameter check: Called with the old data, and with the new as read back from the disk before it
    ///   replaces the old. Not called if nothing changed.
    public func update<Result: Sendable>(_ change: @Sendable (inout UserData) throws -> Result,
                                         check: @Sendable (_ old: UserData, _ new: UserData) throws -> Void
                                             = { _, _ in }) throws -> Result {
        var data = try open().data
        let result = try change(&data)
        try save(data, check: check)
        return result
    }

    // MARK: Backup

    /// All the user's data as one JSON document.
    public func exportBackup() throws -> Data { try Self.encode(open().data) }

    /// Replaces all the user's data with that of a backup.
    ///
    /// What this phone knows about its own old app files stays, because the backup may be from another phone.
    public func importBackup(_ backup: Data) throws {
        var new = switch Self.decode(backup) {
        case .data(let data): data
        case .newer(let version): throw StoreError.newerSchema(version)
        case .damaged: throw StoreError.notABackup
        }
        new.migration = try open().data.migration ?? new.migration
        try save(new, check: { _, _ in })
    }

    // MARK: Files

    private enum Decoded { case data(UserData), newer(Int), damaged }

    private static let nonFinite = (positive: "inf", negative: "-inf", nan: "nan")

    private static func encode(_ data: UserData) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.nonConformingFloatEncodingStrategy = .convertToString(
            positiveInfinity: nonFinite.positive, negativeInfinity: nonFinite.negative, nan: nonFinite.nan)
        return try encoder.encode(Document(data: data))
    }

    private static func decode(_ bytes: Data) -> Decoded {
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(
            positiveInfinity: nonFinite.positive, negativeInfinity: nonFinite.negative, nan: nonFinite.nan)
        guard let header = try? decoder.decode(Header.self, from: bytes), header.format == Header().format else {
            return .damaged
        }
        if header.schemaVersion > schemaVersion { return .newer(header.schemaVersion) }
        return (try? decoder.decode(Document.self, from: bytes)).map { .data($0.data) } ?? .damaged
    }

    private func open() throws -> Opened {
        if let opened { return opened }
        let result = try readFiles()
        opened = result
        return result
    }

    private func readFiles() throws -> Opened {
        let currentBytes = try files.contents(of: current)
        let currentVersion = currentBytes.map(Self.decode)
        if case .newer(let version) = currentVersion { throw StoreError.newerSchema(version) }
        if case .data(let data) = currentVersion { return Opened(data: data, bytes: currentBytes, how: .normal) }

        let previousBytes = try files.contents(of: previous)
        let previousVersion = previousBytes.map(Self.decode)
        if case .newer(let version) = previousVersion { throw StoreError.newerSchema(version) }
        if let currentBytes { try setAside(current, currentBytes) }
        if case .data(let data) = previousVersion { return Opened(data: data, bytes: nil, how: .previousVersion) }
        if let previousBytes { try setAside(previous, previousBytes) }
        return Opened(data: UserData(), bytes: nil, how: try hasSetAsideFiles() ? .lost : .empty)
    }

    private func setAside(_ file: URL, _ bytes: Data) throws {
        try files.rename(file, to: folder.appending(path: Self.setAsidePrefix + sha256(bytes).prefix(12) + ".json"))
    }

    /// Whether data was ever set aside, even if there is a readable file again.
    func hasSetAsideFiles() throws -> Bool {
        try files.names(in: folder)?.contains { $0.hasPrefix(Self.setAsidePrefix) } ?? false
    }

    private func save(_ data: UserData, check: (UserData, UserData) throws -> Void) throws {
        let old = try open()
        let bytes = try Self.encode(data)
        let onDisk = try files.contents(of: current)
        guard onDisk == old.bytes else {
            if let onDisk, case .newer(let version) = Self.decode(onDisk) { throw StoreError.newerSchema(version) }
            throw StoreError.changedOnDisk
        }
        guard bytes != old.bytes else { return }

        try files.createFolder(folder)
        try files.write(bytes, to: temporary)
        guard let written = try files.contents(of: temporary), written == bytes,
              case .data(let readBack) = Self.decode(written) else { throw StoreError.writeNotVerified }
        try check(old.data, readBack)
        if let onDisk {
            // Copied, not renamed, so that the current file is never missing.
            let copy = folder.appending(path: "user-data.previous.new.json")
            try files.write(onDisk, to: copy)
            try files.rename(copy, to: previous)
        }
        try files.rename(temporary, to: current)
        opened = Opened(data: readBack, bytes: bytes, how: old.how)
    }
}
