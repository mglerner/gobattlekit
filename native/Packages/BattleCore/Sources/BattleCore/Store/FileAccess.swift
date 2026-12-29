import Foundation

/// The file operations that the store and the migration use. Tests replace it to make each one fail.
public protocol FileAccess: Sendable {
    /// Nil if there is no such file. Any other reason for not reading it throws.
    func contents(of file: URL) throws -> Data?
    /// The names in a folder, sorted. Nil if there is no such folder.
    func names(in folder: URL) throws -> [String]?
    func modificationDate(of file: URL) throws -> Date
    func createFolder(_ folder: URL) throws
    /// Writes a file and waits until it is on disk. Not atomic: a failure can leave part of it.
    func write(_ data: Data, to file: URL) throws
    /// Renames a file in one step, replacing any file that has the new name.
    func rename(_ file: URL, to newFile: URL) throws
    func remove(_ file: URL) throws
}

public struct DiskFiles: FileAccess {
    public init() {}

    private func nilIfMissing<T>(_ read: () throws -> T) throws -> T? {
        do { return try read() } catch CocoaError.fileReadNoSuchFile { return nil }
    }

    public func contents(of file: URL) throws -> Data? { try nilIfMissing { try Data(contentsOf: file) } }

    public func names(in folder: URL) throws -> [String]? {
        try nilIfMissing { try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() }
    }

    public func modificationDate(of file: URL) throws -> Date {
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        guard let date = attributes[.modificationDate] as? Date else { throw CocoaError(.fileReadUnknown) }
        return date
    }

    public func createFolder(_ folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    public func write(_ data: Data, to file: URL) throws {
        try data.write(to: file)
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.synchronize()
    }

    public func rename(_ file: URL, to newFile: URL) throws {
        guard Foundation.rename(file.path, newFile.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    public func remove(_ file: URL) throws { try FileManager.default.removeItem(at: file) }
}
