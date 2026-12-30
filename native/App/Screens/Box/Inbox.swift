import BattleCore
import Foundation

/// A file to import.
struct SharedFile {
    let name: String
    let data: Data
    /// The copy that iOS made for us, to delete once it is done with. Nil for a file that is still the user's own.
    let inboxCopy: URL?
    /// Inbox files that this one is instead of. They stay until it is imported, and must then never be.
    var superseded: [URL] = []
}

/// Where iOS puts the files that other apps share. An import replaces the one before, so of several files only the
/// last counts.
struct Inbox {
    let folder: URL
    /// Files that the look at the older app's data has dealt with. They are left alone.
    let known: Set<String>

    func contains(_ url: URL) -> Bool {
        url.standardizedFileURL.deletingLastPathComponent().path == folder.standardizedFileURL.path
    }

    /// The newest file that was not imported yet.
    var newest: URL? { files.max { $0.date < $1.date }?.url }

    /// - Parameter waiting: The file that came before this one and was not imported yet.
    func receive(_ data: Data, from url: URL, after waiting: SharedFile?) -> SharedFile {
        let copy = contains(url) ? url : nil
        // The user's own file was chosen just now, whatever its date is.
        let date = copy.map(Self.date) ?? .distantFuture
        let older = files.filter { $0.date <= date }.map(\.url) + (waiting.map { $0.superseded + [$0.inboxCopy].compactMap(\.self) } ?? [])
        let own = url.lastPathComponent
        return SharedFile(name: own, data: data, inboxCopy: copy, superseded: older.filter { copy == nil || $0.lastPathComponent != own })
    }

    /// Deletes what an import is done with, and gives the names.
    /// - Parameter imported: False if there was nothing in it to import: then the files before it still count.
    func finish(_ file: SharedFile, imported: Bool) -> Set<String> {
        // Again without the known ones: a file can come before it is known which those are.
        let done = [file.inboxCopy].compactMap(\.self) + (imported ? file.superseded.filter { !known.contains($0.lastPathComponent) } : [])
        for url in done { try? FileManager.default.removeItem(at: url) }
        return Set(done.map(\.lastPathComponent))
    }

    private var files: [(url: URL, date: Date)] {
        let all = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
        return (all ?? []).filter { $0.pathExtension.lowercased() == "csv" && !known.contains($0.lastPathComponent) }.map { ($0, Self.date($0)) }
    }

    private static func date(_ file: URL) -> Date {
        (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }
}
