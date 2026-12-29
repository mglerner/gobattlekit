import Foundation

/// Copies the data of the Python app, which this app replaces, into the store.
///
/// The old files are only read, so that going back to the old app still works. `run` is for every launch: it
/// migrates once, and after that says whether the old app changed its files again. If it did, `merge` takes
/// over what changed, and nothing else: a target that was edited or deleted in this app stays that way.
public struct LegacyMigration: Sendable {
    public enum Outcome: Equatable, Sendable {
        case noOldApp
        case migrated(Receipt)
        case upToDate
        /// These files changed since the last merge. Ask the user, then call `merge` or `declineMerge`.
        case changed([String])
        /// The store had data that could no longer be read. The old files may be out of date, so ask the user,
        /// then call `merge` or `declineMerge`.
        case storeWasLost
    }

    public enum MigrationError: Error, Equatable {
        case noOldApp
        /// The new data does not have everything it should. Nothing was saved.
        case notVerified(String)
        case notRecoverable
    }

    private let documents: URL
    private let evolutionLines: [String: [String]]
    private let problem: @Sendable (RawJSON) -> String?
    private let files: any FileAccess

    /// - Parameters:
    ///   - documents: The app's Documents folder.
    ///   - evolutionLines: Final forms and their lines, by display name, as `SpeciesTable.evolutionLineNames`.
    ///   - problem: Why a target's spec cannot be used. Nil if it can.
    public init(documents: URL, evolutionLines: [String: [String]], files: any FileAccess = DiskFiles(),
                problem: @escaping @Sendable (RawJSON) -> String?) {
        self.documents = documents
        self.evolutionLines = evolutionLines
        self.files = files
        self.problem = problem
    }

    // MARK: What the app calls

    public func run(_ store: UserDataStore, now: Date = Date()) async throws -> Outcome {
        guard let old = try LegacyFiles(documents: documents, files: files) else { return .noOldApp }
        if let record = try await store.load().migration {
            let changed = old.hashes.filter { record.merged[$0.key] != $0.value && record.declined[$0.key] != $0.value }
            return changed.isEmpty ? .upToDate : .changed(changed.keys.sorted())
        }
        if try await store.hasSetAsideFiles() { return .storeWasLost }
        guard let receipt = try await merge(old, into: store, now: now, onlyIfNew: true) else { return .upToDate }
        return .migrated(receipt)
    }

    /// Takes over what is new or changed in the old files.
    public func merge(_ store: UserDataStore, now: Date = Date()) async throws -> Receipt {
        guard let old = try LegacyFiles(documents: documents, files: files) else { throw MigrationError.noOldApp }
        return try await merge(old, into: store, now: now, onlyIfNew: false)!
    }

    /// Stops offering the files as they are now. A later change is offered again.
    public func declineMerge(_ store: UserDataStore) async throws {
        guard let old = try LegacyFiles(documents: documents, files: files) else { throw MigrationError.noOldApp }
        try await store.update { data in
            var record = data.migration ?? MigrationRecord()
            record.declined.merge(old.hashes) { $1 }
            data.migration = record
        }
    }

    /// Adds the targets of a file in `Receipt.recoverable`. Those the app has stay as they are.
    public func recover(_ file: String, into store: UserDataStore, now: Date = Date()) async throws -> Receipt {
        guard let old = try LegacyFiles(documents: documents, files: files), LegacyFiles.sideFiles.contains(file),
              let found = old.contents[file].flatMap(LegacyFiles.targets(in:)) else {
            throw MigrationError.notRecoverable
        }
        return try await store.update { data in
            var receipt = Receipt(date: now)
            merge(found.entries, since: [], prune: true, into: &data, &receipt)
            try Self.require(receipt.targets.isBalanced, "targets do not add up")
            if found.replacedCharacters { receipt.problems = [.init(file: file, reason: .replacedCharacters)] }
            data.migration?.receipts.append(receipt)
            return receipt
        } check: { old, new in
            try Self.verify(found.entries, handled: [], old, new)
        }
    }

    /// Deletes the Inbox files that were imported, and returns their names. A file that is no longer the one
    /// that was imported stays.
    public func deleteImportedInboxFiles(_ store: UserDataStore) async throws -> [String] {
        // From the disk: what is deleted here must have been saved.
        guard let inbox = try await store.reload().migration?.inbox else { return [] }
        let waiting = inbox.filter { $0.outcome == .imported }
        guard !waiting.isEmpty else { return [] }
        var deleted: [String] = []
        for file in waiting {
            let url = inboxFolder.appending(path: file.name)
            guard let data = try files.contents(of: url), sha256(data) == file.sha256,
                  try files.modificationDate(of: url) == file.modified else { continue }
            try files.remove(url)
            deleted.append(file.name)
        }
        try await store.update { data in
            for index in data.migration!.inbox.indices where data.migration!.inbox[index].outcome == .imported {
                data.migration!.inbox[index].outcome = .deleted
            }
        }
        return deleted
    }

    // MARK: Merging

    /// Nil if `onlyIfNew` and the migration was done already.
    func merge(_ old: LegacyFiles, into store: UserDataStore, now: Date, onlyIfNew: Bool) async throws -> Receipt? {
        try await store.update { data in
            if onlyIfNew && data.migration != nil { return nil }
            let isFirst = data.migration?.receipts.isEmpty ?? true
            var record = data.migration ?? MigrationRecord()
            var receipt = Receipt(date: now)
            receipt.problems = old.failed.map { .init(file: $0, reason: .notRead) }

            func isNew(_ file: String) -> Bool { old.hashes[file] != nil && old.hashes[file] != record.merged[file] }
            func damaged(_ file: String) { receipt.problems.append(.init(file: file, reason: .damaged)) }

            if isNew(LegacyFiles.targets), let bytes = old.contents[LegacyFiles.targets] {
                if let found = LegacyFiles.targets(in: bytes) {
                    // Only once: the old app writes no such copies any more.
                    let prune = record.targets.isEmpty
                    merge(found.entries, since: record.targets, prune: prune, into: &data, &receipt)
                    record.targets = found.entries
                    if found.replacedCharacters {
                        receipt.problems.append(.init(file: LegacyFiles.targets, reason: .replacedCharacters))
                    }
                } else {
                    damaged(LegacyFiles.targets)
                }
            }
            if isNew(LegacyFiles.manual), let bytes = old.contents[LegacyFiles.manual] {
                if let csv = PokeGenieCSV(bytes) {
                    mergeManual(csv, since: record.manual, into: &data, &receipt)
                    record.manual = csv.pokemon.map(\.canonical)
                } else {
                    damaged(LegacyFiles.manual)
                }
            }
            if isNew(LegacyFiles.preferences), let bytes = old.contents[LegacyFiles.preferences] {
                if let members = RawJSON(bytes)?.members {
                    record.preferences = mergePreferences(members, since: record.preferences, into: &data, &receipt)
                } else {
                    damaged(LegacyFiles.preferences)
                }
            }
            let newExport = isNew(LegacyFiles.export) ? old.contents[LegacyFiles.export] : nil
            if newExport != nil, newExport.flatMap(PokeGenieCSV.init) == nil { damaged(LegacyFiles.export) }
            let inbox = try mergeExport(newExport, of: old, withInbox: isFirst, now: now, into: &data, &receipt)
            if isFirst { record.inbox = inbox }

            receipt.recoverable = LegacyFiles.sideFiles.filter(isNew).map { file in
                let bytes = old.contents[file]!
                let isTargets = file.hasPrefix(LegacyFiles.targets)
                return .init(file: file, byteCount: bytes.count,
                             targetCount: isTargets ? LegacyFiles.targets(in: bytes)?.entries.count : nil)
            }

            try Self.require(receipt.targets.isBalanced, "targets do not add up")
            record.merged.merge(old.hashes) { $1 }
            record.receipts.append(receipt)
            data.migration = record
            return receipt
        } check: { old, new in
            try verify(old, new)
        }
    }

    /// - Parameter baseline: The entries at the last merge. An entry that is still the same is left alone.
    private func merge(_ entries: [LegacyTarget], since baseline: [LegacyTarget], prune: Bool,
                       into data: inout UserData, _ receipt: inout Receipt) {
        let baseline = Dictionary(baseline.map { ($0.key, $0.canonical) }, uniquingKeysWith: { $1 })
        let pruned = prune ? prunedKeys(entries) : []
        let known = (unreadable: Set(data.unreadableTargets.map(\.canonical)),
                     pruned: Set(data.prunedTargets.map(\.canonical)))
        let existing = Dictionary(data.targets.map { ($0.key, LegacyTarget($0).canonical) }, uniquingKeysWith: { $1 })

        receipt.targets.total += entries.count
        for entry in entries {
            let old = baseline[entry.key]
            if old == entry.canonical || existing[entry.key] == entry.canonical {
                receipt.targets.alreadyHandled += 1
            } else if let reason = unreadableReason(entry) {
                receipt.targets.unreadable.append(.init(target: entry, reason: reason))
                if !known.unreadable.contains(entry.canonical) { data.unreadableTargets.append(entry) }
            } else if pruned.contains(entry.key) {
                receipt.targets.pruned.append(entry)
                if !known.pruned.contains(entry.canonical) { data.prunedTargets.append(entry) }
            } else if let current = existing[entry.key], current != old {
                receipt.targets.conflicts.append(entry)
            } else if let place = entry.place {
                receipt.targets.brought.append(entry)
                data.setTarget(species: entry.species, league: place.league, name: place.name, spec: entry.value,
                               at: receipt.date)
            }
        }
    }

    private func unreadableReason(_ entry: LegacyTarget) -> String? {
        if entry.league == nil { return "The species has no leagues." }
        if entry.name == nil { return "The league has no targets." }
        if entry.place == nil { return "There is no such league." }
        return problem(entry.value)
    }

    /// The entries that the old app removes at launch: a target of a pre-evolution that equals its final form's
    /// target of the same league and name. An early version of the old app wrote such copies.
    private func prunedKeys(_ entries: [LegacyTarget]) -> Set<String> {
        var finals: [String: [String]] = [:]
        for (final, line) in evolutionLines {
            for member in line where member != final { finals[member, default: []].append(final) }
        }
        var values = Dictionary(entries.map { ($0.key, $0.value) }, uniquingKeysWith: { $1 })
        var pruned: Set<String> = []
        for entry in entries where entry.name != nil {
            let isCopy = (finals[entry.species] ?? []).contains { final in
                let place = LegacyTarget(species: final, league: entry.league, name: entry.name, value: .null).key
                return values[place].map(entry.value.pythonEquals) ?? false
            }
            if isCopy {
                pruned.insert(entry.key)
                values[entry.key] = nil
            }
        }
        return pruned
    }

    private func mergeManual(_ csv: PokeGenieCSV, since baseline: [String], into data: inout UserData,
                             _ receipt: inout Receipt) {
        // Rows have no identity, and the same one can be there twice, so equal rows are counted.
        var old = Self.counts(baseline)
        var spare = Self.counts(data.manual.map(\.pokemon.canonical))
        var rows = Receipt.Rows(file: LegacyFiles.manual)
        rows.unreadable = csv.skippedRows
        for row in csv.pokemon {
            let key = row.canonical
            if old[key, default: 0] > 0 {
                old[key]! -= 1
                spare[key, default: 0] -= 1
                rows.alreadyHandled += 1
            } else if spare[key, default: 0] > 0 {
                spare[key]! -= 1
                rows.alreadyHandled += 1
            } else {
                data.addManual(row, at: receipt.date)
                rows.brought += 1
            }
        }
        receipt.manual = rows
    }

    /// Returns the preferences to compare with next time.
    private func mergePreferences(_ members: [RawJSON.Member], since baseline: [String: Bool],
                                  into data: inout UserData, _ receipt: inout Receipt) -> [String: Bool] {
        var values = baseline
        for member in members {
            guard case .bool(let value) = member.value, let current = data.preferences[old: member.key] else {
                receipt.otherPreferences.append(member.key)
                continue
            }
            if baseline[member.key] == value { continue }
            values[member.key] = value
            let before = baseline[member.key] ?? Preferences()[old: member.key]!
            if current == value || current == before {
                data.preferences[old: member.key] = value
                receipt.preferences[member.key] = value
            } else {
                receipt.otherPreferences.append(member.key)
            }
        }
        return values
    }

    // MARK: Export and Inbox

    private var inboxFolder: URL { documents.appending(path: "Inbox") }

    /// Takes the newest of: the export the old app saved, a CSV in its Inbox, and the import the store has.
    private func mergeExport(_ export: Data?, of old: LegacyFiles, withInbox: Bool, now: Date,
                             into data: inout UserData, _ receipt: inout Receipt) throws -> [InboxFile] {
        // An export without any Pokemon does not replace anything, and no Inbox file is too old for it.
        var newest = data.importedAt ?? .distantPast
        var best: (csv: PokeGenieCSV, rows: Receipt.Rows, date: Date)?
        if let csv = export.flatMap(PokeGenieCSV.init) {
            var rows = Receipt.Rows(file: LegacyFiles.export)
            rows.unreadable = csv.skippedRows
            let date = try files.modificationDate(of: old.folder.appending(path: LegacyFiles.export))
            if !csv.pokemon.isEmpty && date > newest {
                newest = date
                best = (csv, rows, date)
            }
            rows.alreadyHandled = csv.pokemon.count
            receipt.imported = rows
        }

        var inbox: [InboxFile] = []
        if withInbox {
            let found: [(file: InboxFile, csv: PokeGenieCSV?)]
            do {
                found = try inboxFiles(now: now)
            } catch {
                receipt.problems.append(.init(file: "Inbox", reason: .notRead))
                found = []
            }
            receipt.problems += found.filter { $0.file.outcome == .notRead }
                .map { .init(file: $0.file.name, reason: .notRead) }
            let floor = newest
            var hasImported = false
            for (file, csv) in found.sorted(by: { $0.file.modified > $1.file.modified }) {
                var file = file
                if let csv, !csv.pokemon.isEmpty {
                    // The same date as the export is the export itself, whose Inbox file was not deleted.
                    if file.modified < floor {
                        file.outcome = .olderThanExport
                    } else if hasImported {
                        file.outcome = .superseded
                    } else {
                        file.outcome = .imported
                        hasImported = true
                        var rows = Receipt.Rows(file: file.name)
                        rows.unreadable = csv.skippedRows
                        best = (csv, rows, file.modified)
                    }
                }
                inbox.append(file)
            }
        }

        if let best {
            data.replaceImported(with: best.csv.pokemon, at: best.date)
            receipt.imported = best.rows
            receipt.imported?.brought = best.csv.pokemon.count
        }
        return inbox
    }

    private func inboxFiles(now: Date) throws -> [(file: InboxFile, csv: PokeGenieCSV?)] {
        try (files.names(in: inboxFolder) ?? []).filter { $0.lowercased().hasSuffix(".csv") }.compactMap { name in
            let url = inboxFolder.appending(path: name)
            let modified = try files.modificationDate(of: url)
            // iOS may still be copying a file this new. It is a share like any other, for the app to import.
            guard now.timeIntervalSince(modified) > 1 else { return nil }
            guard let data = try? files.contents(of: url) else {
                return (InboxFile(name: name, modified: modified, sha256: "", outcome: .notRead), nil)
            }
            return (InboxFile(name: name, modified: modified, sha256: sha256(data), outcome: .noPokemon),
                    PokeGenieCSV(data))
        }
    }

    // MARK: Verifying

    private static func require(_ condition: Bool, _ what: String) throws {
        guard condition else { throw MigrationError.notVerified(what) }
    }

    private static func counts(_ keys: [String]) -> [String: Int] {
        Dictionary(keys.map { ($0, 1) }, uniquingKeysWith: +)
    }

    /// Compares the new data with the old files, which are read again for this, and with the data before.
    private func verify(_ old: UserData, _ new: UserData) throws {
        guard let source = try LegacyFiles(documents: documents, files: files),
              let record = new.migration, let receipt = record.receipts.last else {
            throw MigrationError.notVerified("no record")
        }
        try Self.require(source.hashes.allSatisfy { record.merged[$0.key] == $0.value }, "the old files changed")

        if let found = source.contents[LegacyFiles.targets].flatMap(LegacyFiles.targets(in:)) {
            try Self.verify(found.entries, handled: old.migration?.targets ?? [], old, new)
        }
        if let csv = source.contents[LegacyFiles.manual].flatMap(PokeGenieCSV.init) {
            let have = Self.counts(new.manual.map(\.pokemon.canonical))
            let handled = Self.counts(old.migration?.manual ?? [])
            for (row, count) in Self.counts(csv.pokemon.map(\.canonical)) {
                try Self.require(have[row, default: 0] >= count - handled[row, default: 0], LegacyFiles.manual)
            }
        }
        try Self.require(new.manual.starts(with: old.manual), "manual entries of this app")
        if let rows = receipt.imported, rows.brought > 0 {
            let bytes = rows.file == LegacyFiles.export
                ? source.contents[rows.file] : try files.contents(of: inboxFolder.appending(path: rows.file))
            let want = bytes.flatMap(PokeGenieCSV.init)?.pokemon.map(\.canonical)
            try Self.require(new.imported.map(\.pokemon.canonical) == want, rows.file)
        } else {
            try Self.require(new.imported == old.imported, "imported Pokemon of this app")
        }
        for (key, value) in receipt.preferences {
            try Self.require(new.preferences[old: key] == value, LegacyFiles.preferences)
        }
    }

    /// Every entry must be in the data as it is in the file, unless it was handled in an earlier merge or this
    /// app has a target of its own there. Every target the data had before must still be there.
    private static func verify(_ entries: [LegacyTarget], handled: [LegacyTarget], _ old: UserData,
                               _ new: UserData) throws {
        let before = Set(old.targets.map { LegacyTarget($0).canonical })
        let after = Set(new.targets.map { LegacyTarget($0).canonical })
        let kept = after.union((new.unreadableTargets + new.prunedTargets).map(\.canonical))
        let handled = Set(handled.map(\.canonical))
        // What this app had at a place and still has.
        let own = Set(old.targets.filter { after.contains(LegacyTarget($0).canonical) }.map(\.key))
        for entry in entries where !kept.contains(entry.canonical) && !handled.contains(entry.canonical) {
            try require(own.contains(entry.key), "target \(entry.key)")
        }
        // Only a target that the old app changed, and this app did not, may be replaced.
        let changed = before.subtracting(after)
        try require(changed.isSubset(of: handled), "targets of this app")
    }
}

extension Preferences {
    /// A preference by the old app's name for it. Nil if there is none by that name.
    fileprivate subscript(old name: String) -> Bool? {
        get {
            if name == "show_generated_targets" { return showGeneratedTargets }
            return Self.introFeature(name).map(skipsIntro)
        }
        set {
            guard let newValue else { return }
            if name == "show_generated_targets" { showGeneratedTargets = newValue }
            if let feature = Self.introFeature(name) { setSkipsIntro(feature, newValue) }
        }
    }

    private static func introFeature(_ name: String) -> String? {
        introFeatures.first { name == "skip_intro_" + $0 }
    }
}

extension SpeciesTable {
    /// The final forms and their lines, by display name, for `LegacyMigration`.
    public var evolutionLineNames: [String: [String]] {
        func name(_ id: SpeciesID) -> String { self[id]?.name ?? id.rawValue }
        return Dictionary(evolution.lines.map { (name($0), $1.map(name)) }, uniquingKeysWith: { $1 })
    }
}
