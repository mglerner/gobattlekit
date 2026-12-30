import Foundation
import Testing

/// Which shared files are imported, and which are gone afterwards.
@Suite struct InboxTests {
    private let folder = TemporaryFolder()
    private var inbox: Inbox { Inbox(folder: folder.url, known: ["migrated.csv"]) }

    private func add(_ name: String, minute: Double) throws -> URL {
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        let url = folder.url.appending(path: name)
        try Data(name.utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_798_500_000 + minute * 60)], ofItemAtPath: url.path)
        return url
    }

    /// A then B during a quiz: once B is imported, the next launch must not import A over it.
    @Test func anOlderFileIsNotImportedLater() throws {
        let a = try add("a.csv", minute: 0)
        let first = inbox.receive(Data(), from: a, after: nil)
        let b = try add("b.csv", minute: 1)
        let second = inbox.receive(Data(), from: b, after: first)
        #expect(inbox.finish(second, imported: true) == ["a.csv", "b.csv"])
        #expect(inbox.newest == nil && folder.names.isEmpty)
    }

    /// What was shared last counts, also if the file itself is older.
    @Test func theLastOneSharedCounts() throws {
        let a = try add("a.csv", minute: 5)
        let first = inbox.receive(Data(), from: a, after: nil)
        let second = inbox.receive(Data(), from: try add("b.csv", minute: 0), after: first)
        _ = inbox.finish(second, imported: true)
        #expect(folder.names.isEmpty)
    }

    /// Two files left by an app that was closed: the launch takes the newest, and that settles the other.
    @Test func leftoversAtLaunch() throws {
        _ = try add("b.csv", minute: 1)
        _ = try add("a.csv", minute: 0)
        _ = try add("migrated.csv", minute: 9)
        _ = try add("notes.txt", minute: 9)
        let newest = try #require(inbox.newest)
        #expect(newest.lastPathComponent == "b.csv")
        _ = inbox.finish(inbox.receive(Data(), from: newest, after: nil), imported: true)
        #expect(folder.names == ["migrated.csv", "notes.txt"])
    }

    /// Shared before the data was open, and so before the migration said what it had dealt with.
    @Test func filesOfTheMigrationStay() throws {
        _ = try add("migrated.csv", minute: 0)
        let early = Inbox(folder: folder.url, known: []).receive(Data(), from: try add("a.csv", minute: 1), after: nil)
        #expect(early.superseded.count == 1)
        _ = inbox.finish(early, imported: true)
        #expect(folder.names == ["migrated.csv"])
    }

    @Test func aFileThatCameLaterStays() throws {
        let file = inbox.receive(Data(), from: try add("a.csv", minute: 0), after: nil)
        _ = try add("b.csv", minute: 1)
        _ = inbox.finish(file, imported: true)
        #expect(folder.names == ["b.csv"])
    }

    /// The user's own file is never deleted, nor what came before a file that had nothing in it.
    @Test func whatStays() throws {
        _ = try add("a.csv", minute: 0)
        let empty = inbox.receive(Data(), from: try add("empty.csv", minute: 1), after: nil)
        #expect(inbox.finish(empty, imported: false) == ["empty.csv"])
        #expect(folder.names == ["a.csv"])

        let own = FileManager.default.temporaryDirectory.appending(path: "own-\(UUID()).csv")
        try Data().write(to: own)
        defer { try? FileManager.default.removeItem(at: own) }
        let chosen = inbox.receive(Data(), from: own, after: nil)
        #expect(chosen.inboxCopy == nil)
        _ = inbox.finish(chosen, imported: true)
        #expect(folder.names.isEmpty && FileManager.default.fileExists(atPath: own.path))
    }
}
