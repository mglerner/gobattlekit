@testable import BattleCore
import Foundation
import Testing

@Suite struct MigrationTests {
    private let now = MigrationFixture.now

    private func migrated(_ name: String) async throws
        -> (container: Container, store: UserDataStore, receipt: Receipt) {
        let container = try Container(MigrationFixture(name))
        let store = container.store()
        guard case .migrated(let receipt) = try await container.migration().run(store, now: now) else {
            throw LegacyMigration.MigrationError.noOldApp
        }
        return (container, store, receipt)
    }

    /// Rewrites the old app's targets as that app would.
    private func edit(_ container: Container, _ text: String, modified: Date? = nil) throws {
        try container.write(Data(text.utf8), to: container.cache.appending(path: "user_thresholds.json"),
                            modified: modified ?? now)
    }

    @Test(arguments: MigrationFixture.names)
    func bringsWhatPythonReads(_ name: String) async throws {
        let fixture = try MigrationFixture(name), expected = fixture.expected
        let container = try Container(fixture)
        let before = try container.legacyFiles()
        let files = FaultyFiles(failing: nil)
        let store = container.store()
        let outcome = try await container.migration(files).run(store, now: now)
        guard case .migrated(let receipt) = outcome else { Issue.record("\(outcome)"); return }

        // From the disk, not from memory.
        let data = try await container.store().load(), content = Content(data)
        #expect(content.targets == expected.targets?.imported ?? [])
        #expect(content.unreadable == expected.targets?.unreadable ?? [])
        #expect(content.pruned == expected.targets?.pruned ?? [])
        #expect(content.imported == expected.imported?.rows ?? [])
        #expect(content.manual == expected.manual?.rows ?? [])
        for (key, value) in expected.preferences {
            let kept = key == "show_generated_targets" ? data.preferences.showGeneratedTargets
                : data.preferences.skipsIntro(String(key.dropFirst("skip_intro_".count)))
            #expect(kept == value, "\(key)")
        }

        #expect(receipt.targets.isBalanced)
        #expect(receipt.targets.brought.map(\.canonical) == content.targets)
        #expect(receipt.targets.unreadable.map(\.target.canonical) == content.unreadable)
        #expect(receipt.targets.unreadable.allSatisfy { !$0.reason.isEmpty })
        #expect(receipt.targets.pruned.map(\.canonical) == content.pruned)
        #expect(receipt.targets.total == content.targets.count + content.unreadable.count + content.pruned.count)
        #expect(receipt.targets.conflicts.isEmpty && receipt.targets.alreadyHandled == 0)
        #expect(receipt.preferences == expected.preferences)
        #expect(receipt.imported?.file == expected.imported_from)
        #expect(receipt.imported?.brought == expected.imported?.rows.count)
        #expect(receipt.imported?.unreadable == expected.imported.map { $0.python_raises == nil ? 0 : 1 })
        #expect(receipt.manual?.brought == expected.manual?.rows.count)
        #expect(receipt.manual?.unreadable == expected.manual.map { $0.python_raises == nil ? 0 : 1 })
        #expect(receipt.isEmpty == (name == "empty"))

        let record = try #require(data.migration)
        let wanted = ["user_thresholds.json", "preferences.json", "pokegenie_export.csv", "user_generated.csv"]
        let hashes = fixture.files.compactMap { path, file -> (String, String)? in
            let file = (name: (path as NSString).lastPathComponent, hash: file.sha256)
            return wanted.contains { file.name.hasPrefix($0) } ? (file.name, file.hash) : nil
        }
        #expect(record.merged == Dictionary(uniqueKeysWithValues: hashes))

        // The old files are as they were, and running again changes nothing.
        #expect(files.changedPaths.isEmpty)
        #expect(try container.legacyFiles() == before)
        let bytes = try Data(contentsOf: container.storeFile)
        #expect(try await container.migration().run(container.store(), now: now + 60) == .upToDate)
        #expect(try Data(contentsOf: container.storeFile) == bytes)
        let again = try await container.migration().merge(container.store(), now: now + 60)
        #expect(again.isEmpty)
        #expect(Content(try await container.store().load()) == content)
        #expect(try container.legacyFiles() == before)
    }

    @Test func noOldApp() async throws {
        let container = try Container()
        try container.write(Data("Name\n".utf8), to: container.inbox.appending(path: "a.csv"))
        #expect(try await container.migration().run(container.store(), now: now) == .noOldApp)
        #expect(!FileManager.default.fileExists(atPath: container.storeFolder.path))
    }

    // MARK: Damaged and left-over files

    @Test func damagedTargetsDoNotBlockTheRest() async throws {
        let (_, store, receipt) = try await migrated("corrupt_thresholds")
        #expect(receipt.problems == [.init(file: "user_thresholds.json", reason: .damaged)])
        #expect(receipt.recoverable == [.init(file: "user_thresholds.json.corrupt", byteCount: 22, targetCount: nil)])
        let data = try await store.load()
        #expect(data.targets.isEmpty && data.imported.count == 9 && data.manual.count == 4)
        #expect(!data.preferences.showGeneratedTargets)
    }

    @Test func malformedPreferencesAreListed() async throws {
        let (_, _, receipt) = try await migrated("malformed_thresholds")
        #expect(receipt.otherPreferences == ["skip_intro_timing_quiz", "from_the_future"])
    }

    @Test func leftOverFilesAreOnlyMergedOnRequest() async throws {
        let (container, store, receipt) = try await migrated("tmp_leftovers")
        #expect(receipt.recoverable.map(\.file) == ["user_thresholds.json.tmp", "preferences.json.tmp"])
        #expect(receipt.recoverable.map(\.targetCount) == [7, nil])
        let before = try await store.load()
        #expect(!before.targets.contains { $0.species == "Medicham" })

        let recovered = try await container.migration().recover("user_thresholds.json.tmp", into: store, now: now)
        #expect(recovered.targets.brought.map(\.species) == ["Medicham"])
        #expect(recovered.targets.conflicts.map(\.species) == ["Azumarill"])
        #expect(recovered.targets.alreadyHandled == 5)
        let after = try await container.store().load()
        #expect(Array(after.targets.dropLast()) == before.targets && after.targets.last?.species == "Medicham")
        #expect(after.migration?.receipts.count == 2)
        for file in ["preferences.json.tmp", "user_thresholds.json", "nothing"] {
            await #expect(throws: LegacyMigration.MigrationError.notRecoverable) {
                try await container.migration().recover(file, into: store)
            }
        }
    }

    @Test func interruptedFirstWriteIsOffered() async throws {
        let (container, store, receipt) = try await migrated("tmp_only")
        #expect(receipt.recoverable.map(\.targetCount) == [1])
        #expect(try await store.load().targets.isEmpty)
        _ = try await container.migration().recover("user_thresholds.json.tmp", into: store)
        #expect(try await store.load().targets.map(\.name) == ["First"])
    }

    @Test func fileThePhoneWillNotReadIsOfferedLater() async throws {
        let container = try Container(MigrationFixture("typical"))
        let targets = container.cache.appending(path: "user_thresholds.json")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: targets.path)
        let store = container.store()
        guard case .migrated(let receipt) = try await container.migration().run(store, now: now) else { return }
        #expect(receipt.problems == [.init(file: "user_thresholds.json", reason: .notRead)])
        #expect(try await store.load().manual.count == 4)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: targets.path)
        #expect(try await container.migration().run(store, now: now) == .changed(["user_thresholds.json"]))
        #expect(try await container.migration().merge(store, now: now).targets.brought.count == 6)
        #expect(try await store.load().manual.count == 4)
    }

    @Test func cleanupStillRunsIfTheTargetsWereReadLate() async throws {
        let container = try Container(MigrationFixture("pre_evos"))
        let targets = container.cache.appending(path: "user_thresholds.json")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: targets.path)
        let store = container.store()
        _ = try await container.migration().run(store, now: now)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: targets.path)
        #expect(try await container.migration().merge(store, now: now).targets.pruned.count == 5)
    }

    @Test func cleanupStillRunsIfTheTargetsWereDamagedAtFirst() async throws {
        let container = try Container(MigrationFixture("pre_evos"))
        let good = try Data(contentsOf: container.cache.appending(path: "user_thresholds.json"))
        try edit(container, "{")
        let store = container.store()
        _ = try await container.migration().run(store, now: now)
        try edit(container, String(decoding: good, as: UTF8.self))
        #expect(try await container.migration().merge(store, now: now).targets.pruned.count == 5)
    }

    @Test func emptyExportDoesNotReplaceAnything() async throws {
        let container = try Container(MigrationFixture("empty"))
        try container.write(Data("Name,Form\n".utf8), to: container.cache.appending(path: "pokegenie_export.csv"))
        try container.write(Data([0xFF]), to: container.cache.appending(path: "user_generated.csv"))
        let store = container.store()
        let mine = OwnedPokemon(species: "A", cp: 10, ivs: IVs(0, 0, 0)!, level: 1)
        try await store.update { $0.replaceImported(with: [mine], at: now - 9999) }
        guard case .migrated(let receipt) = try await container.migration().run(store, now: now) else { return }
        #expect(receipt.problems == [.init(file: "user_generated.csv", reason: .damaged)])
        #expect(try await store.load().imported.count == 1)
    }

    // MARK: Inbox

    @Test func inboxFilesAreSorted() async throws {
        let (container, store, _) = try await migrated("inbox_leftovers")
        let inbox = try #require(try await store.load().migration?.inbox)
        #expect(Dictionary(uniqueKeysWithValues: inbox.map { ($0.name, $0.outcome) }) == [
            "photo.csv": .noPokemon, "empty.csv": .noPokemon, "Newest.CSV": .imported,
            "newer.csv": .superseded, "older.csv": .olderThanExport,
        ])
        #expect(try await store.load().importedAt == Date(timeIntervalSince1970: 1_780_000_100))

        let kept = ["empty.csv", "newer.csv", "notes.txt", "older.csv", "photo.csv"]
        #expect(try await container.migration().deleteImportedInboxFiles(store) == ["Newest.CSV"])
        #expect(try DiskFiles().names(in: container.inbox) == kept)
        #expect(try await store.load().migration?.inbox.contains { $0.outcome == .imported } == false)
        // Sharing the same file again makes a new one, which is not ours to delete.
        try container.write(MigrationFixture("inbox_leftovers").files["Documents/Inbox/Newest.CSV"]!.data,
                            to: container.inbox.appending(path: "Newest.CSV"))
        #expect(try await container.migration().deleteImportedInboxFiles(container.store()).isEmpty)
        #expect(try DiskFiles().names(in: container.inbox)?.count == kept.count + 1)
    }

    @Test(arguments: [true, false]) func inboxFileThatChangedIsNotDeleted(sameDate: Bool) async throws {
        let (container, store, _) = try await migrated("inbox_leftovers")
        let file = container.inbox.appending(path: "Newest.CSV")
        let date = try DiskFiles().modificationDate(of: file)
        try container.write(sameDate ? Data("new".utf8) : Data(contentsOf: file), to: file,
                            modified: sameDate ? date : date + 1)
        #expect(try await container.migration().deleteImportedInboxFiles(store).isEmpty)
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    @Test func onlyInboxLeftOversOlderThanTheExport() async throws {
        let container = try Container(MigrationFixture("inbox_leftovers"))
        for name in ["Newest.CSV", "newer.csv"] {
            try FileManager.default.removeItem(at: container.inbox.appending(path: name))
        }
        let store = container.store()
        guard case .migrated(let receipt) = try await container.migration().run(store, now: now) else { return }
        #expect(receipt.imported?.file == "pokegenie_export.csv" && receipt.imported?.brought == 9)
        #expect(try await container.migration().deleteImportedInboxFiles(store).isEmpty)
    }

    @Test func inboxFileStillBeingCopiedIsLeftAlone() async throws {
        let container = try Container(MigrationFixture("inbox_leftovers"))
        let store = container.store()
        // One half second after Newest.CSV arrived.
        _ = try await container.migration().run(store, now: Date(timeIntervalSince1970: 1_780_000_100.5))
        let inbox = try #require(try await store.load().migration?.inbox)
        #expect(inbox.map(\.name) == ["newer.csv", "older.csv"])
        #expect(inbox[0].outcome == .imported)
    }

    // MARK: Going back and forth between the apps

    @Test func mergeAfterEditsInBothApps() async throws {
        let container = try Container(MigrationFixture("empty"))
        @Sendable func spec(_ attack: Int) -> RawJSON { .object([.init(key: "attack", value: .number("\(attack)"))]) }
        func file(_ specs: [String: Int]) -> String {
            #"{"X":{"Great":{"# + specs.sorted { $0.key < $1.key }.map { #""\#($0.key)":{"attack":\#($0.value)}"# }
                .joined(separator: ",") + "}}}"
        }
        func values(_ data: UserData) -> [String: String] {
            Dictionary(uniqueKeysWithValues: data.targets.map { ($0.name, $0.spec["attack"]!.text) })
        }
        let names = ["same", "newDeleted", "newEdited", "oldEdited", "oldDeleted", "bothEdited", "deletedThenOldEdited"]
        try edit(container, file(Dictionary(uniqueKeysWithValues: names.map { ($0, 1) })))
        let store = container.store()
        _ = try await container.migration().run(store, now: now)

        try await store.update { data in
            for name in ["newDeleted", "deletedThenOldEdited"] {
                data.removeTarget(data.targets.first { $0.name == name }!.uid)
            }
            for name in ["newEdited", "bothEdited", "newAdded", "bothAdded", "bothAddedSame"] {
                data.setTarget(species: "X", league: .great, name: name, spec: spec(2))
            }
        }
        #expect(try await container.migration().run(store, now: now) == .upToDate)
        let mine = values(try await store.load())

        try edit(container, file(["same": 1, "newDeleted": 1, "newEdited": 1, "oldEdited": 3, "bothEdited": 3,
                                  "deletedThenOldEdited": 3, "oldAdded": 3, "bothAdded": 3, "bothAddedSame": 2]))
        #expect(try await container.migration().run(store, now: now) == .changed(["user_thresholds.json"]))
        #expect(values(try await store.load()) == mine)  // asking changes nothing

        let receipt = try await container.migration().merge(store, now: now)
        #expect(Set(receipt.targets.brought.map(\.name)) == ["oldEdited", "oldAdded", "deletedThenOldEdited"])
        #expect(Set(receipt.targets.conflicts.map(\.name)) == ["bothEdited", "bothAdded"])
        #expect(receipt.targets.alreadyHandled == 4 && receipt.targets.isBalanced)
        #expect(values(try await container.store().load()) == [
            "same": "1", "newEdited": "2", "oldEdited": "3", "oldDeleted": "1", "bothEdited": "2", "newAdded": "2",
            "bothAdded": "2", "bothAddedSame": "2", "oldAdded": "3", "deletedThenOldEdited": "3",
        ])
        #expect(try await container.migration().run(store, now: now) == .upToDate)
    }

    @Test func mergeOfRowsAndPreferences() async throws {
        let (container, store, _) = try await migrated("typical")
        let manual = container.cache.appending(path: "user_generated.csv")
        let export = container.cache.appending(path: "pokegenie_export.csv")
        let gone = try await store.load().manual[0].uid
        try await store.update { data in
            data.removeManual(gone)
            data.addManual(OwnedPokemon(species: "New (Shadow)", cp: 10, ivs: IVs(1, 1, 1)!, level: 3))
            data.clearImported()
            data.preferences.setSkipsIntro("type_quiz", true)
        }

        // The same row as in the new app, one more Medicham, and a different preference.
        let rows = "New,,10,1,1,1,3,1,0\r\nMedicham,,1500,5,15,15,50,0,0\r\n"
        try container.write(try Data(contentsOf: manual) + Data(rows.utf8), to: manual)
        let preferences = #"{"skip_intro_iv_checker":false,"skip_intro_type_quiz":false,"show_generated_targets":false}"#
        try container.write(Data(preferences.utf8), to: container.cache.appending(path: "preferences.json"))
        #expect(try await container.migration().run(store, now: now)
            == .changed(["preferences.json", "user_generated.csv"]))
        let receipt = try await container.migration().merge(store, now: now)
        #expect(receipt.manual == .init(file: "user_generated.csv", brought: 1, alreadyHandled: 5))
        #expect(receipt.preferences == ["skip_intro_iv_checker": false] && receipt.otherPreferences.isEmpty)
        var data = try await store.load()
        #expect(data.manual.map(\.pokemon.name) == ["Weezing (Galarian)", "Medicham", "Medicham", "New", "Medicham"])
        #expect(!data.preferences.skipsIntro("iv_checker") && data.preferences.skipsIntro("type_quiz"))
        #expect(data.imported.isEmpty)  // cleared in this app, and the export did not change

        // A new export in the old app counts only if it is newer than the last import here.
        let mine = OwnedPokemon(species: "Mine", cp: 10, ivs: IVs(0, 0, 0)!, level: 1)
        try await store.update { $0.replaceImported(with: [mine], at: now) }
        let shorter = try Data(contentsOf: export).split(separator: 0x0A).prefix(3).joined(separator: [0x0A])
        try container.write(Data(shorter), to: export, modified: now - 1)
        #expect(try await container.migration().merge(store, now: now).imported?.alreadyHandled == 2)
        #expect(try await store.load().imported.map(\.pokemon.name) == ["Mine"])
        try container.write(Data(shorter) + Data([0x0A]), to: export, modified: now + 1)
        #expect(try await container.migration().merge(store, now: now).imported?.brought == 2)
        data = try await store.load()
        #expect(data.imported.map(\.pokemon.name) == ["Azumarill", "Azumarill"] && data.importedAt == now + 1)
    }

    @Test func declinedMergeIsNotOfferedAgain() async throws {
        let (container, store, _) = try await migrated("typical")
        let count = try await store.load().targets.count
        try edit(container, #"{"X":{"Great":{"a":{"attack":1}}}}"#)
        try await container.migration().declineMerge(store)
        #expect(try await container.migration().run(container.store(), now: now) == .upToDate)
        #expect(try await container.store().load().targets.count == count)
        try edit(container, #"{"X":{"Great":{"a":{"attack":2}}}}"#)
        #expect(try await container.migration().run(container.store(), now: now) == .changed(["user_thresholds.json"]))
        #expect(try await container.migration().merge(container.store(), now: now).targets.brought.count == 1)
    }

    @Test func dataFromBeforeTheMigrationIsKept() async throws {
        let container = try Container(MigrationFixture("typical"))
        let store = container.store()
        try await store.update { data in
            data.setTarget(species: "Azumarill", league: .great, name: "Bulky", spec: .object([]))
            data.addManual(OwnedPokemon(species: "Medicham", cp: 1500, ivs: IVs(5, 15, 15)!, level: 50))
        }
        guard case .migrated(let receipt) = try await container.migration().run(store, now: now) else { return }
        #expect(receipt.targets.conflicts.map(\.name) == ["Bulky"] && receipt.targets.brought.count == 5)
        #expect(try await store.load().targets[0].spec == .object([]))
        #expect(try await store.load().manual.count == 4)
    }

    @Test func lostStoreAsksBeforeItMigratesAgain() async throws {
        for accept in [true, false] {
            let (container, _, _) = try await migrated("typical")
            try Data("bad".utf8).write(to: container.storeFile)
            #expect(try await container.migration().run(container.store(), now: now) == .storeWasLost)
            // Still, after something else was saved.
            let store = container.store()
            try await store.update { $0.preferences.bestBuddy = true }
            #expect(try await container.migration().run(container.store(), now: now) == .storeWasLost)
            if accept {
                #expect(try await container.migration().merge(store, now: now).targets.brought.count == 6)
            } else {
                try await container.migration().declineMerge(store)
                #expect(try await store.load().targets.isEmpty)
            }
            #expect(try await container.migration().run(container.store(), now: now) == .upToDate)
        }
    }

    @Test func migrationNeverRunsTwice() async throws {
        let (container, store, _) = try await migrated("typical")
        let data = try await store.load()
        // As when a second launch looked for a record before the first one wrote it.
        let old = try #require(try LegacyFiles(documents: container.documents, files: DiskFiles()))
        #expect(try await container.migration().merge(old, into: store, now: now, onlyIfNew: true) == nil)
        #expect(try await store.load() == data)
    }

    @Test func cleanupRunsOnlyOnce() async throws {
        let (container, store, _) = try await migrated("pre_evos")
        let url = container.cache.appending(path: "user_thresholds.json")
        let text = try String(contentsOf: url, encoding: .utf8)
        // A target the user made since, though it equals the final form's.
        var edited = text
        for species in ["Marill", "Azumarill"] {
            edited = edited.replacing(#""\#(species)": {"#, with: #""\#(species)": {"Master": {"M": {"attack": 1}},"#)
        }
        try edit(container, edited)
        let receipt = try await container.migration().merge(store, now: now)
        #expect(receipt.targets.pruned.isEmpty && receipt.targets.brought.count == 2)
        #expect(try await store.load().targets.contains { $0.species == "Marill" && $0.league == .master })
    }

    @Test func launchesAtTheSameTimeMigrateOnce() async throws {
        let container = try Container(MigrationFixture("typical"))
        let store = container.store()
        let outcomes = try await withThrowingTaskGroup(of: LegacyMigration.Outcome.self) { group in
            for _ in 0..<8 { group.addTask { try await container.migration().run(store, now: now) } }
            return try await group.reduce(into: []) { $0.append($1) }
        }
        #expect(outcomes.filter { $0 != .upToDate }.count == 1)
        #expect(try await store.load().manual.count == 4)
    }

    @Test func linesByName() throws {
        let lines = try gopvpsimSpecies().evolutionLineNames
        #expect(lines["Azumarill"]?.suffix(2) == ["Marill", "Azumarill"])
        // What the Python app prunes by, for the final forms that both know.
        let python = try MigrationFixture("large").evolution_lines
        let shared = python.keys.filter { lines[$0] != nil }
        #expect(shared.count > 20)
        for final in shared { #expect(Set(python[final]!).isSubset(of: lines[final]!), "\(final)") }
    }

    // MARK: Failures

    /// Fails every file operation in turn. Afterwards the old files are as they were, the store has the old data or
    /// the new, and the next launch completes the migration without doubling anything.
    @Test(arguments: ["typical", "pre_evos", "inbox_leftovers"], FaultyFiles.Fault.allCases)
    func failedMigrationCanBeRepeated(_ name: String, _ fault: FaultyFiles.Fault) async throws {
        let (reference, referenceStore, _) = try await migrated(name)
        let complete = Content(try await referenceStore.load())
        withExtendedLifetime(reference) {}

        for readsToo in [false, true] {
            if readsToo && fault != .before { continue }  // reads have one way to fail
            var failures = 0
            while true {
                let container = try Container(MigrationFixture(name))
                try await container.store().update { $0.preferences.bestBuddy = true }
                let old = Content(try await container.store().load())
                let before = try container.legacyFiles()
                let files = FaultyFiles(failing: failures + 1, fault, readsToo: readsToo)
                let result = await Task {
                    try await container.migration(files).run(container.store(files), now: now)
                }.result
                guard files.didFail else { break }
                failures += 1
                let label: Comment = "\(name) \(fault) \(readsToo) \(failures)"

                #expect(try container.legacyFiles() == before, label)
                #expect(files.changedPaths.allSatisfy { !$0.hasPrefix(container.documents.path) }, label)
                let store = container.store()
                #expect(try await store.opening() == .normal, label)
                let content = Content(try await store.load())
                var new = complete
                new = Content(new, bestBuddy: true)
                var isPartial = false
                if case .success(.migrated(let receipt)) = result { isPartial = !receipt.problems.isEmpty }
                #expect(content == old || content == new || isPartial, label)

                switch try await container.migration().run(store, now: now) {
                case .migrated, .upToDate: break
                case .changed: _ = try await container.migration().merge(store, now: now)
                case let other: Issue.record("\(other) \(label)")
                }
                let final = Content(try await container.store().load())
                #expect(final.targets == new.targets && final.pruned == new.pruned && final.manual == new.manual, label)
                #expect(final.preferences == new.preferences, label)
                // If the Inbox could not be listed, its files are left for the app's own import.
                if !isPartial { #expect(final.imported == new.imported, label) }
                #expect(try container.legacyFiles() == before, label)
            }
            #expect(readsToo ? failures > 15 : failures == 5)
        }
    }

    @Test(arguments: FaultyFiles.Fault.allCases)
    func failedInboxDeletionLosesNothing(_ fault: FaultyFiles.Fault) async throws {
        var failures = 0
        while true {
            let (container, store, _) = try await migrated("inbox_leftovers")
            let content = Content(try await store.load())
            let files = FaultyFiles(failing: failures + 1, fault)
            _ = try? await container.migration(files).deleteImportedInboxFiles(container.store(files))
            guard files.didFail else { break }
            failures += 1
            #expect(Content(try await container.store().load()) == content)
            _ = try await container.migration().deleteImportedInboxFiles(container.store())
            #expect(Content(try await container.store().load()) == content)
            #expect(try DiskFiles().names(in: container.cache)?.count == 6)
        }
        #expect(failures == 6)
    }
}

extension Content {
    init(_ content: Content, bestBuddy: Bool) {
        targets = content.targets
        unreadable = content.unreadable
        pruned = content.pruned
        imported = content.imported
        manual = content.manual
        var preferences = content.preferences
        preferences.bestBuddy = bestBuddy
        self.preferences = preferences
    }
}
