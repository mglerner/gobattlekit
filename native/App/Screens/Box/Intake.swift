import BattleCore
import BattleUI
import Foundation
import Observation
import SwiftUI

/// What comes in from outside: shared files, and the data of the Python app.
@MainActor @Observable
final class Intake {
    /// Set by a quiz while it runs: a shared file then waits until this is false again.
    var isQuizRunning = false
    /// Shown above the tab bar until it is replaced or closed.
    var notice: Notice?
    var isChoosingFile = false

    /// A file that came while the user was busy, or before the data was open. Only the newest counts.
    fileprivate(set) var waiting: SharedFile?
    /// Inbox files that this run of the app has read and deleted.
    @ObservationIgnored fileprivate var finished: Set<String> = []
    /// The last import of this run of the app.
    fileprivate(set) var lastImport: ImportResult?
    /// What the look at the Python app's files at launch came to. Nil if there is nothing to say.
    var oldAppPage: OldAppPage?
}

struct SharedFile {
    let name: String
    let data: Data
    /// The copy that iOS made for us, to delete once it is done with. Nil for a file that is still the user's own.
    let inboxCopy: URL?
}

/// What an import changed. What it brought is in the data and the verdicts.
struct ImportResult {
    let file: String
    /// How many Pokemon of an earlier import it replaced.
    let replaced: Int
}

/// A message that does not stop the user.
struct Notice: Identifiable {
    let id = UUID()
    let text: String
    var undo: (@MainActor () async -> Void)?
}

extension AppModel {
    // MARK: Files

    /// A file from another app or from the file picker, at any moment: also before the data is open.
    func receive(_ url: URL) {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        let isInInbox = url.standardizedFileURL.deletingLastPathComponent().path == inbox.standardizedFileURL.path
        guard let data = try? Data(contentsOf: url) else {
            // The sweep at launch was quicker than iOS with telling us.
            if isInInbox && intake.finished.contains(url.lastPathComponent) { return }
            problem = "\(url.lastPathComponent) could not be opened. Your Box was not changed."
            return
        }
        intake.waiting = SharedFile(name: url.lastPathComponent, data: data, inboxCopy: isInInbox ? url : nil)
        if intake.isQuizRunning {
            intake.notice = Notice(text: "\(url.lastPathComponent) arrived. It will be imported when you finish this quiz.")
        }
        Task { await takeWaitingFile() }
    }

    private var inbox: URL { environment.documents().appending(path: "Inbox") }

    /// Imports the waiting file, unless the user is in the middle of something. Called again when that ends.
    func takeWaitingFile() async {
        guard phase == .ready, !intake.isQuizRunning, router.sheet == nil, let file = intake.waiting else { return }
        intake.waiting = nil
        intake.notice = nil
        // Gone from the Inbox: it came at the same time as the Python app's data and was brought over with it.
        if let copy = file.inboxCopy, !FileManager.default.fileExists(atPath: copy.path) { return }
        if await importCSV(file.data, named: file.name), let copy = file.inboxCopy {
            intake.finished.insert(file.name)
            try? FileManager.default.removeItem(at: copy)
        }
    }

    /// Replaces the last import. False if that could not be saved; a file without Pokemon is refused and is done with.
    private func importCSV(_ bytes: Data, named name: String) async -> Bool {
        let csv = await Task.detached { PokeGenieCSV(bytes) }.value
        guard let csv, !csv.pokemon.isEmpty else {
            let rows = csv?.skippedRows ?? 0
            problem = "\(name) has no Pokemon that this app can read" + (rows > 0 ? ": \(rows) rows, none of them readable" : "")
                + ". Your Box was not changed."
            return true
        }
        let replaced = data.imported.count
        guard await change({ $0.replaceImported(with: csv.pokemon, skippedRows: csv.skippedRows) }) else { return false }
        intake.lastImport = ImportResult(file: name, replaced: replaced)
        router.sheet = .importSummary
        return true
    }

    /// Files that were shared while a quiz ran, if the app was closed before it ended.
    private func sweepInbox() {
        guard intake.waiting == nil,
              let files = try? FileManager.default.contentsOfDirectory(at: inbox, includingPropertiesForKeys: [.contentModificationDateKey])
        else { return }
        let known = Set((data.migration?.inbox ?? []).map(\.name))
        func date(_ file: URL) -> Date { (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        let new = files.filter { $0.pathExtension.lowercased() == "csv" && !known.contains($0.lastPathComponent) }
        if let newest = new.max(by: { date($0) < date($1) }) { receive(newest) }
    }

    /// Once the first screen is there: what the launch has to say, then a file that was shared to open the app.
    func finishLaunch() async {
        if let page = intake.oldAppPage {
            intake.oldAppPage = nil
            if router.sheet == nil { router.sheet = .oldApp(page) }
        }
        sweepInbox()
        await takeWaitingFile()
    }

    // MARK: Pokemon typed in

    func deleteManual(_ copy: OwnedCopy) async {
        guard let index = data.manual.firstIndex(where: { $0.id == copy.id }) else { return }
        guard await change({ $0.removeManual(copy.id) }) else { return }
        let ivs = copy.pokemon.ivs
        let what = "Deleted \(copy.pokemon.species) \(ivs.attack)/\(ivs.defense)/\(ivs.stamina)."
        let left = (results?.engine.builds(of: copy.pokemon) ?? []).map { id -> String in
            let name = game?.species[id]?.name ?? copy.pokemon.species
            guard let verdict = results?.box[id] else { return "You have nothing else for \(name)." }
            return "\(name): \(verdict.headline)."
        }
        intake.notice = Notice(text: ([what] + left).joined(separator: " ")) { [weak self] in
            await self?.change { $0.restoreManual(copy, at: index) }
        }
    }
}

/// Puts the file picker over the tabs, and gets what waits going.
struct IntakeHost: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        @Bindable var intake = model.intake
        content
            .fileImporter(isPresented: $intake.isChoosingFile, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
                switch result {
                case .success(let url): model.receive(url)
                case .failure(let error): model.problem = "That file could not be opened. (\(error.localizedDescription))"
                }
            }
            .task { await model.finishLaunch() }
            .onChange(of: intake.isQuizRunning) { Task { await model.takeWaitingFile() } }
    }
}

extension View {
    /// Shows the notice at the bottom of a screen, above the tab bar.
    func noticeHost() -> some View { modifier(NoticeHost()) }
}

private struct NoticeHost: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            if let notice = model.intake.notice { NoticeBar(notice: notice).padding(Spacing.m) }
        }
    }
}

private struct NoticeBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityVoiceOverEnabled) private var hasVoiceOver
    @Environment(\.dynamicTypeSize) private var type
    let notice: Notice

    var body: some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: Spacing.m))
        layout {
            Text(notice.text).typeRole(.detail).foregroundStyle(.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("notice.text")
            Button(notice.undo == nil ? "Close" : "Undo") {
                model.intake.notice = nil
                if let undo = notice.undo { Task { await undo() } }
            }
            .typeRole(.rowName)
            .frame(minHeight: minimumTouchSize)
            .accessibilityIdentifier("notice.button")
        }
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.s)
        .background(.surfaceRaised, in: .rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.hairline) }
        .task(id: notice.id) {
            AccessibilityNotification.Announcement(notice.text).post()
            // Not taken away from someone who has to find it first, and not before a waiting file is imported.
            guard notice.undo != nil, !hasVoiceOver else { return }
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled, model.intake.notice?.id == notice.id { model.intake.notice = nil }
        }
    }
}
