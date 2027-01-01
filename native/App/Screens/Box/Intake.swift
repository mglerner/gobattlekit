import BattleCore
import BattleUI
import Foundation
import Observation
import SwiftUI

/// What comes in from outside: shared files, and the data of the Python app.
@MainActor @Observable
final class Intake {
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

/// What an import changed. What it brought is in the data and the verdicts.
struct ImportResult {
    let file: String
    /// How many Pokemon of an earlier import it replaced.
    let replaced: Int
    /// The whole box before it.
    let before: [OwnedCopy]
}

/// A message that does not stop the user.
struct Notice: Identifiable {
    let id = UUID()
    let text: String
    /// Instead of `text` where there is little room, which VoiceOver still reads.
    var short: String?
    /// For something that has not happened yet: it stays until the user closes it.
    var isPending = false
    /// Of one that can be undone and is no deletion.
    var symbol = "trash.fill"
    var undo: (@MainActor () async -> Void)?
}

extension AppModel {
    // MARK: Files

    /// A file from another app or from the file picker, at any moment: also before the data is open.
    func receive(_ url: URL) {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        let inbox = inbox
        guard let data = try? Data(contentsOf: url) else {
            // The sweep at launch was quicker than iOS with telling us.
            if inbox.contains(url) && intake.finished.contains(url.lastPathComponent) { return }
            problemTitle = "File not imported"
            problem = "\(url.lastPathComponent) could not be opened. Your Box was not changed."
            return
        }
        intake.waiting = inbox.receive(data, from: url, after: intake.waiting)
        if isQuizActive {
            intake.notice = Notice(text: "\(url.lastPathComponent) arrived. It will be imported when you finish this quiz.", short: "Import waits for the quiz", isPending: true)
        } else if router.sheet?.holdsInput == true {
            intake.notice = Notice(text: "\(url.lastPathComponent) arrived. It will be imported when you close this page.", short: "Import waits for this page", isPending: true)
        } else {
            router.sheet = nil  // nothing to lose there; the import comes when it is gone
        }
        Task { await takeWaitingFile() }
    }

    private var inbox: Inbox {
        Inbox(folder: environment.documents().appending(path: "Inbox"), known: Set((data.migration?.inbox ?? []).map(\.name)))
    }

    /// Imports the waiting file, unless the user is in the middle of something. Called again when that ends.
    func takeWaitingFile() async {
        guard phase == .ready, !isQuizActive, router.top == .tabs, let file = intake.waiting else { return }
        intake.waiting = nil
        intake.notice = nil
        // Gone from the Inbox: it came at the same time as the Python app's data and was brought over with it.
        if let copy = file.inboxCopy, !FileManager.default.fileExists(atPath: copy.path) { return }
        guard let isImported = await importCSV(file.data, named: file.name) else { return }
        intake.finished.formUnion(inbox.finish(file, imported: isImported))
    }

    /// Replaces the last import. False if there is no Pokemon in the file, nil if it could not be saved.
    private func importCSV(_ bytes: Data, named name: String) async -> Bool? {
        let csv = await Task.detached { PokeGenieCSV(bytes) }.value
        guard let csv, !csv.pokemon.isEmpty else {
            let rows = csv?.skippedRows ?? 0
            problemTitle = "File not imported"
            problem = "\(name) has no Pokemon that this app can read" + (rows > 0 ? ": \(rows) rows, none of them readable" : "")
                + ". Your Box was not changed."
            return false
        }
        let replaced = data.imported.count, before = data.imported + data.manual
        guard await change({ $0.replaceImported(with: csv.pokemon, skippedRows: csv.skippedRows) }) else { return nil }
        intake.lastImport = ImportResult(file: name, replaced: replaced, before: before)
        router.sheet = .importSummary
        return true
    }

    /// A file that was shared while a quiz ran, if the app was closed before it ended.
    private func sweepInbox() {
        if intake.waiting == nil, let newest = inbox.newest { receive(newest) }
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
            return "\(name): \(verdict.headline)" + (verdict.headline.hasSuffix(".") ? "" : ".")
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
                case .failure(let error):
                    model.problemTitle = "File not imported"
                    model.problem = "That file could not be opened. (\(error.localizedDescription))"
                }
            }
            .task { await model.finishLaunch() }
    }
}

extension View {
    /// Shows the notice at the bottom of a screen, above the tab bar.
    func noticeHost(on layer: Layer) -> some View { modifier(NoticeHost(layer: layer)) }
}

private struct NoticeHost: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let layer: Layer

    func body(content: Content) -> some View {
        // In the layout, not over it: a notice that waits must not hide what the screen says. Not in the tabs, whose notices go by
        // themselves: in a stack, their large titles collapse when the league changes.
        if layer == .tabs {
            content.safeAreaInset(edge: .bottom, spacing: 0) {
                ZStack { bar }.animation(Motion.open, value: model.intake.notice?.id)
            }
        } else {
            VStack(spacing: 0) {
                content.frame(maxHeight: .infinity)
                    .scrollIndicatorsFlash(trigger: model.intake.notice?.id)  // there is less room, so more is further down
                bar.background { Color.canvas.ignoresSafeArea() }
            }
            .animation(Motion.open, value: model.intake.notice?.id)
        }
    }

    @ViewBuilder private var bar: some View {
        if model.router.top == layer, let notice = model.intake.notice {
            NoticeBar(notice: notice).padding(.horizontal, Spacing.m).padding(.vertical, notice.isPending ? Spacing.xs : Spacing.m)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }
    }
}

/// The notice for a screen that has its own place for it.
struct NoticeStrip: View {
    @Environment(AppModel.self) private var model
    let layer: Layer
    /// For what has not happened yet: what makes it happen now, instead of what it waits for.
    var next: String?

    var body: some View {
        if model.router.top == layer, let notice = model.intake.notice { NoticeBar(notice: notice, instead: notice.isPending ? next : nil) }
    }
}

private struct NoticeBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityVoiceOverEnabled) private var hasVoiceOver
    @Environment(\.dynamicTypeSize) private var type
    let notice: Notice
    /// Instead of its own text.
    var instead: String?

    var body: some View {
        let layout = type.isAccessibilitySize && !notice.isPending ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: Spacing.m))
        layout {
            if !type.isAccessibilitySize {
                Image(systemName: notice.isPending ? "clock.fill" : notice.undo == nil ? "checkmark.circle.fill" : notice.symbol)
                    .foregroundStyle(.brand).accessibilityHidden(true)
            }
            Text(instead ?? notice.short ?? notice.text).typeRole(.detail).foregroundStyle(.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel(instead ?? notice.text)
                .accessibilityIdentifier("notice.text")
            Button {
                model.intake.notice = nil
                if let undo = notice.undo { Task { await undo() } }
            } label: {
                if notice.isPending {
                    Image(systemName: "xmark").frame(minWidth: minimumTouchSize)
                } else {
                    Text(notice.undo == nil ? "Close" : "Undo")
                }
            }
            .accessibilityLabel(notice.undo == nil ? "Close" : "Undo")
            .buttonStyle(.inline)
            .accessibilityIdentifier("notice.button")
        }
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, notice.isPending ? 0 : Spacing.s)
        .background {
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(.card).stroke(.brand.opacity(0.5), lineWidth: 1)
                .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
        }
        .task(id: notice.id) {
            AccessibilityNotification.Announcement(instead ?? notice.text).post()
            // Not taken away from someone who has to find it first.
            guard !notice.isPending, !hasVoiceOver else { return }
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled, model.intake.notice?.id == notice.id { model.intake.notice = nil }
        }
    }
}
