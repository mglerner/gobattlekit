import Foundation

/// What a migration, or a later merge, took from the old app's files.
public struct Receipt: Codable, Equatable, Sendable {
    public struct Targets: Codable, Equatable, Sendable {
        /// Entries in the old file.
        public internal(set) var total = 0
        /// Added, or updated by a later merge.
        public internal(set) var brought: [LegacyTarget] = []
        /// Kept as they are in `UserData.unreadableTargets`.
        public internal(set) var unreadable: [Unreadable] = []
        /// Not brought, because they are the old app's own copies of the final form's target. Kept in
        /// `UserData.prunedTargets`.
        public internal(set) var pruned: [LegacyTarget] = []
        /// Not brought, because the new app has a different target of the same name.
        public internal(set) var conflicts: [LegacyTarget] = []
        /// Already in the new app, or unchanged since the last merge.
        public internal(set) var alreadyHandled = 0

        /// Whether every entry is accounted for.
        public var isBalanced: Bool {
            total == brought.count + unreadable.count + pruned.count + conflicts.count + alreadyHandled
        }
    }

    public struct Unreadable: Codable, Equatable, Sendable {
        public let target: LegacyTarget
        public let reason: String
    }

    public struct Rows: Codable, Equatable, Sendable {
        /// The file they are from.
        public let file: String
        public internal(set) var brought = 0
        /// Readable rows that were not brought: the new app has them, or has a newer import.
        public internal(set) var alreadyHandled = 0
        /// Rows that could not be read, such as one cut off at the end of the file.
        public internal(set) var unreadable = 0
    }

    public struct FileProblem: Codable, Equatable, Sendable {
        public enum Reason: String, Codable, Sendable {
            /// The phone would not read it. It is offered again next time.
            case notRead
            /// Not the kind of file it should be.
            case damaged
            /// Readable, but some characters were invalid and were replaced.
            case replacedCharacters
        }
        public let file: String
        public let reason: Reason
    }

    /// A second copy that the old app left behind. It is never merged unless the user asks for that.
    public struct Recoverable: Codable, Equatable, Sendable {
        public let file: String
        public let byteCount: Int
        /// How many targets it has. Nil if it is not a readable file of targets.
        public let targetCount: Int?
    }

    public let date: Date
    public internal(set) var targets = Targets()
    /// Nil if there was no new export.
    public internal(set) var imported: Rows?
    /// Nil if there were no new manual entries.
    public internal(set) var manual: Rows?
    /// The old app's preferences that were taken over, by its names for them.
    public internal(set) var preferences: [String: Bool] = [:]
    /// Preferences that were not: unknown or unreadable ones, and ones already changed in the new app.
    public internal(set) var otherPreferences: [String] = []
    public internal(set) var problems: [FileProblem] = []
    public internal(set) var recoverable: [Recoverable] = []

    init(date: Date) { self.date = date }

    /// Whether there is nothing to tell the user.
    public var isEmpty: Bool {
        var blank = Receipt(date: date)
        blank.targets.alreadyHandled = targets.alreadyHandled
        blank.targets.total = targets.alreadyHandled
        return self == blank
    }
}

/// What the store remembers about the old app's files.
public struct MigrationRecord: Codable, Equatable, Sendable {
    /// One for the migration and one for each later merge.
    public internal(set) var receipts: [Receipt] = []
    /// SHA-256 of the old files that were merged, by name.
    var merged: [String: String] = [:]
    /// The same for changed files that the user chose not to merge.
    var declined: [String: String] = [:]
    /// What was in the merged files, to tell a later change in the old app from one in the new app.
    var targets: [LegacyTarget] = []
    var manual: [String] = []
    var preferences: [String: Bool] = [:]
    /// CSV files that were waiting in the Inbox when the migration ran.
    public internal(set) var inbox: [InboxFile] = []
}

/// A CSV that another app shared with the old app and that was never imported.
public struct InboxFile: Codable, Equatable, Sendable {
    public enum Outcome: String, Codable, Sendable {
        /// Imported. `LegacyMigration.deleteImportedInboxFiles` may delete it.
        case imported
        case deleted
        /// Not imported, because the saved export is newer.
        case olderThanExport
        /// Not imported, because a newer file was.
        case superseded
        /// Not imported, because it has no readable Pokemon.
        case noPokemon
        /// The phone would not read it.
        case notRead
    }
    public let name: String
    public let modified: Date
    let sha256: String
    public internal(set) var outcome: Outcome
}
