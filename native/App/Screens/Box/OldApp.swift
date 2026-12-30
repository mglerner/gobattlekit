import BattleCore
import BattleUI
import SwiftUI

/// What there is to say about the data of the Python app, which this app replaces.
enum OldAppPage: Hashable {
    /// What was brought over.
    case receipt
    /// Opened at the list of targets that were set aside.
    case unreadable
    /// Whether to bring over the files as they are now.
    case question
}

extension AppModel {
    private func migration(_ game: GameData) -> LegacyMigration {
        LegacyMigration(documents: environment.documents(), evolutionLines: game.species.evolutionLineNames)
    }

    /// At launch, before anything reads the data or looks at shared files. A failure does not keep the app from opening.
    func bringOverOldApp(_ store: UserDataStore, _ game: GameData) async {
        let migration = migration(game)
        do {
            switch try await migration.run(store) {
            case .noOldApp: return
            case .migrated(let receipt): if !receipt.isEmpty { intake.oldAppPage = .receipt }
            case .changed, .storeWasLost: intake.oldAppPage = .question
            case .upToDate: break
            }
            if try await store.load().migration?.inbox.contains(where: { $0.outcome == .imported }) == true {
                _ = try await migration.deleteImportedInboxFiles(store)
            }
        } catch {
            problem = "The data of the older version of this app could not be brought over. Nothing was changed. It is tried again the next time you open the app. (\(error))"
        }
    }

    /// The answer to `OldAppPage.question`.
    fileprivate func answerOldApp(_ bringOver: Bool) async -> Bool {
        await withOldApp { migration, store in
            if bringOver { _ = try await migration.merge(store) } else { try await migration.declineMerge(store) }
        }
    }

    fileprivate func recover(_ file: String) async {
        _ = await withOldApp { migration, store in _ = try await migration.recover(file, into: store) }
    }

    private func withOldApp(_ work: (LegacyMigration, UserDataStore) async throws -> Void) async -> Bool {
        guard let store, let game else { return false }
        do {
            try await work(migration(game), store)
        } catch {
            problem = "That did not work. Nothing was changed. (\(error))"
            return false
        }
        return await change { _ in }  // reads what the migration wrote
    }

    /// Everything that was ever brought over, newest first, without the times there was nothing.
    fileprivate var receipts: [Receipt] { (data.migration?.receipts ?? []).reversed().filter { !$0.isEmpty } }

    /// The targets of the older app that this one keeps but does not use. What they are is in the user's data; why is in
    /// the receipts, which may be missing after an import from another phone.
    fileprivate var setAside: [SetAsideTarget] {
        let reasons = receipts.flatMap(\.targets.unreadable)
        return data.unreadableTargets.map { target in
            SetAsideTarget(target: target, reason: reasons.first { $0.target == target }?.shownReason ?? "It could not be read.")
        } + data.prunedTargets.map {
            SetAsideTarget(target: $0, reason: "The older app had made this copy for a pre-evolution by mistake.")
        }
    }

    /// "8 could not be read. 2 were copies it had made ..." Nil if there are none.
    var setAsideText: String? {
        let unreadable = data.unreadableTargets.count, pruned = data.prunedTargets.count
        let parts = [unreadable == 0 ? nil : "\(unreadable) could not be read.",
                     pruned == 0 ? nil : pruned == 1 ? "1 was a copy it had made for a pre-evolution by mistake."
                         : "\(pruned) were copies it had made for pre-evolutions by mistake."].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " ") + " Nothing is checked against \(unreadable + pruned == 1 ? "it" : "them")."
    }

    /// The store was lost, rather than the old files changed: then nothing was ever brought over.
    fileprivate var isFirstQuestion: Bool { data.migration?.receipts.isEmpty ?? true }
}

struct OldAppScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var showsUnreadable: Bool
    @State private var showsReceipt: Bool

    init(page: OldAppPage) {
        showsUnreadable = page == .unreadable
        showsReceipt = page != .question
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xl) {
                if !showsReceipt {
                    QuestionPage(isLost: model.isFirstQuestion) { bringOver in
                        guard await model.answerOldApp(bringOver) else { return }
                        if bringOver { showsReceipt = true } else { dismiss() }
                    }
                } else if model.receipts.isEmpty {
                    Text("Nothing was brought over from an older version of this app.").typeRole(.body).foregroundStyle(.ink)
                        .accessibilityIdentifier("oldapp.nothing")
                } else {
                    ForEach(model.receipts.indices, id: \.self) { index in
                        ReceiptPage(receipt: model.receipts[index]) { showsUnreadable = true }
                    }
                    Text("The files of the older app were only read, not changed.").typeRole(.note).foregroundStyle(.inkSoft)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.l)
        }
        .screenBackground()
        .navigationTitle(showsReceipt ? "Brought over" : "Data of the older app")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsReceipt {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("close") }
            }
        }
        // The question is asked again at the next launch if it is not answered.
        .interactiveDismissDisabled(!showsReceipt)
        .navigationDestination(isPresented: $showsUnreadable) { SetAsideTargets(all: model.setAside) }
        .accessibilityIdentifier("oldapp")
    }
}

private struct QuestionPage: View {
    let isLost: Bool
    let answer: (Bool) async -> Void
    @State private var isBusy = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            Text(isLost ? "Bring over the older app's data again?" : "Bring over what changed?").typeRole(.section).foregroundStyle(.ink)
                .accessibilityAddTraits(.isHeader)
            Text(isLost
                ? "This app's own data could not be read. It was set aside, not deleted. The data of the older version is still on this phone, but it does not have anything you did since you updated."
                : "The older version of this app was used after its data was brought over, and its data is different now.")
                .typeRole(.body).foregroundStyle(.ink)
            Text(isLost
                ? "Bringing it over gives you the targets and Pokemon from before the update."
                : "Only what is new or changed is added. Anything you changed or deleted in this version stays as it is.")
                .typeRole(.body).foregroundStyle(.inkSoft)
            VStack(alignment: .leading, spacing: Spacing.m) {
                button("Bring it over", "oldapp.merge") { await answer(true) }.buttonStyle(.solid)
                button(isLost ? "Start empty" : "Keep only what is here", "oldapp.decline") { await answer(false) }.buttonStyle(.outlined)
            }
            .padding(.top, Spacing.s)
        }
        .disabled(isBusy)
    }

    private func button(_ title: String, _ id: String, _ action: @escaping () async -> Void) -> some View {
        Button {
            isBusy = true
            Task { await action(); isBusy = false }
        } label: {
            Text(title).frame(maxWidth: .infinity)
        }
        .accessibilityIdentifier(id)
    }
}

private struct ReceiptPage: View {
    @Environment(AppModel.self) private var model
    let receipt: Receipt
    let showUnreadable: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text(receipt.headline).typeRole(.section)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("oldapp.headline")
                Text(receipt.date.formatted(date: .abbreviated, time: .omitted)).typeRole(.detail)
            }
            .heroCard(.hero(.great), symbol: "tray.and.arrow.down")
            if !receipt.targets.unreadable.isEmpty {
                let count = receipt.targets.unreadable.count
                VStack(alignment: .leading, spacing: Spacing.m) {
                    Text("\(count) \(count == 1 ? "target" : "targets") could not be read. Nothing is checked against \(count == 1 ? "it" : "them"). \(count == 1 ? "It is" : "They are") kept as \(count == 1 ? "it was" : "they were").")
                        .typeRole(.body).foregroundStyle(.ink)
                    Button { showUnreadable() } label: { Text(count == 1 ? "Show it" : "Show them").typeRole(.rowName) }
                        .buttonStyle(.outlined)
                        .accessibilityIdentifier("oldapp.unreadable")
                }
                .card()
            }
            if !receipt.notes.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(receipt.notes, id: \.self) { note in
                        if note != receipt.notes.first { Divider() }
                        Text(note).typeRole(.body).foregroundStyle(.ink).padding(.vertical, Spacing.m)
                    }
                }
                .card(padding: Spacing.m)
            }
            ForEach(receipt.recoverable, id: \.file) { file in
                if let count = file.targetCount, count > 0 {
                    VStack(alignment: .leading, spacing: Spacing.m) {
                        Text("The older app also left a second file with \(count) \(count == 1 ? "target" : "targets"), from a save that was interrupted or a file that was damaged. It was not brought over.")
                            .typeRole(.body).foregroundStyle(.ink)
                        if isRecovered(file) {
                            Text("Done. Targets you already had were not changed.").typeRole(.detail).foregroundStyle(.inkSoft)
                        } else {
                            Button { Task { await model.recover(file.file) } } label: { Text("Add the ones you do not have").typeRole(.rowName) }
                                .buttonStyle(.outlined)
                                .accessibilityIdentifier("oldapp.recover")
                        }
                    }
                    .card()
                }
            }
        }
    }

    /// A recovery is the only thing that leaves a receipt with neither files nor rows, after this one.
    private func isRecovered(_ file: Receipt.Recoverable) -> Bool {
        (model.data.migration?.receipts ?? []).contains {
            $0.date > receipt.date && $0.imported == nil && $0.manual == nil && $0.recoverable.isEmpty && $0.targets.total == file.targetCount
        }
    }
}

extension Receipt {
    /// "Brought over 6 targets, 9 imported Pokemon and 4 you typed in."
    var headline: String {
        var parts: [String] = []
        let brought = targets.brought.count
        if brought > 0 { parts.append("\(brought) \(brought == 1 ? "target" : "targets")") }
        if let count = imported?.brought, count > 0 { parts.append("\(count) imported Pokemon") }
        if let count = manual?.brought, count > 0 { parts.append("\(count) you typed in") }
        return parts.isEmpty ? "Nothing new was brought over" : "Brought over " + parts.formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
    }

    /// A sentence for everything that did not come over, or came over differently.
    var notes: [String] {
        var notes: [String] = []
        func add(_ count: Int, _ one: String, _ many: (Int) -> String) {
            if count == 1 { notes.append(one) } else if count > 1 { notes.append(many(count)) }
        }
        add(imported?.unreadable ?? 0, "1 row of the import could not be read and was left out.") { "\($0) rows of the import could not be read and were left out." }
        add(manual?.unreadable ?? 0, "1 Pokemon you typed in could not be read and was left out.") { "\($0) Pokemon you typed in could not be read and were left out." }
        if let imported, imported.brought == 0, imported.alreadyHandled > 0 {
            notes.append("The older app's import of \(imported.alreadyHandled) Pokemon was not brought over, because this app has a newer one.")
        }
        add(targets.conflicts.count, "1 target was not brought over, because you have a different one by the same name.") {
            "\($0) targets were not brought over, because you have different ones by the same names."
        }
        add(targets.pruned.count, "1 target was left out: a copy the older app had made for a pre-evolution by mistake.") {
            "\($0) targets were left out: copies the older app had made for pre-evolutions by mistake."
        }
        if preferences["show_generated_targets"] == false {
            notes.append("Simulated targets are hidden, as you had them. You can show them in Settings.")
        }
        for problem in problems {
            let what = Self.words(for: problem.file)
            let note = switch problem.reason {
            case .notRead: "The phone could not open \(what). It is tried again."
            case .damaged: "The file with \(what) is damaged. Nothing was taken from it."
            case .replacedCharacters: "Some characters in the file with \(what) were damaged and were replaced."
            }
            notes.append(note)
        }
        return notes
    }

    private static func words(for file: String) -> String {
        if file.hasPrefix("user_thresholds") { return "your targets" }
        if file.hasPrefix("pokegenie_export") { return "your import" }
        if file.hasPrefix("user_generated") { return "the Pokemon you typed in" }
        if file.hasPrefix("preferences") { return "your settings" }
        return file == "Inbox" ? "files other apps had shared" : file
    }
}

extension Receipt.Unreadable {
    /// Without the "This target: " that it starts with, because it stands under the target's name.
    fileprivate var shownReason: String {
        let prefix = "This target: "
        guard reason.hasPrefix(prefix) else { return reason }
        let rest = reason.dropFirst(prefix.count)
        return rest.prefix(1).uppercased() + rest.dropFirst()
    }
}

private struct SetAsideTarget {
    let target: LegacyTarget
    let reason: String
}

/// The targets that were not brought over as the old app had them, so that nothing the user wrote is lost.
private struct SetAsideTargets: View {
    let all: [SetAsideTarget]

    var body: some View {
        List(all.indices, id: \.self) { index in
            let entry = all[index]
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(entry.target.species).typeRole(.rowName).foregroundStyle(.ink)
                Text([entry.target.league, entry.target.name].compactMap(\.self).joined(separator: ", "))
                    .typeRole(.detail).foregroundStyle(.ink)
                Text(entry.reason).typeRole(.detail).foregroundStyle(.ink)
                Text(entry.target.value.text).typeRole(.note).foregroundStyle(.inkSoft)
            }
            .padding(.vertical, Spacing.xs)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("oldapp.unreadable.\(index)")
            .listRowBackground(Color.card)
        }
        .groupedLook()
        .navigationTitle("Set aside")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem { ShareLink(item: text).accessibilityIdentifier("oldapp.share") } }
    }

    private var text: String {
        all.map { entry in
            [entry.target.species, entry.target.league, entry.target.name].compactMap(\.self).joined(separator: ", ")
                + "\n\(entry.reason)\n\(entry.target.value.text)"
        }.joined(separator: "\n\n")
    }
}
