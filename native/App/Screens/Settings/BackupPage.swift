import BattleCore
import BattleUI
import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

/// Everything the user entered or imported, out to a file and back.
struct BackupPage: View {
    @Environment(AppModel.self) private var model
    @State private var isChoosing = false
    /// Read and checked, waiting for the user's word.
    @State private var chosen: Chosen?
    @State private var result: String?

    private struct Chosen {
        let file: Data
        let data: UserData
    }

    var body: some View {
        SettingsForm("Export and import", id: "settings.backup") {
            Section {
                Text("On this phone: \(contents(model.data)).").foregroundStyle(.ink)
                    .accessibilityIdentifier("settings.backup.contents")
                export
            } footer: {
                FormNote("One file with your Pokemon, your targets and these settings. Keep it anywhere. It is the only copy outside this phone and its own backup.")
            }
            Section {
                Button("Import from a file") { startImport() }.accessibilityIdentifier("settings.backup.import")
                if let result { Text(result).foregroundStyle(.ink).accessibilityIdentifier("settings.backup.result") }
            } footer: {
                FormNote("Takes a file made by the export above and replaces everything here with it. For a Poke Genie export, use the Box.")
            }
        }
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.json]) { choice in
            switch choice {
            case .success(let url): Task { await read(url) }
            case .failure: result = "The file could not be opened. Nothing was changed."
            }
        }
        .alert("Replace everything?", isPresented: Binding { chosen != nil } set: { if !$0 { chosen = nil } }, presenting: chosen) { chosen in
            Button("Replace", role: .destructive) { Task { await replace(with: chosen) } }
            Button("Cancel", role: .cancel) {}
        } message: { chosen in
            Text("The file has \(contents(chosen.data)). It replaces what is on this phone: \(contents(model.data)).")
        }
    }

    @ViewBuilder private var export: some View {
        #if DEBUG
        if let file = Harness.backupFile {
            Button("Export everything") {
                Task {
                    do {
                        try await model.exportBackup().write(to: file)
                        result = "Exported."
                    } catch { result = "\(error)" }
                }
            }
            .accessibilityIdentifier("settings.backup.export")
        } else {
            share
        }
        #else
        share
        #endif
    }

    private var share: some View {
        let backup = Backup { [model] in try await model.exportBackup() }
        return ShareLink(item: backup, preview: SharePreview(Backup.fileName)) { Text("Export everything") }
            .accessibilityIdentifier("settings.backup.export")
    }

    private func startImport() {
        result = nil
        #if DEBUG
        if let file = Harness.backupFile {
            Task { await read(file) }
            return
        }
        #endif
        isChoosing = true
    }

    /// Tries the file in a store of its own, which checks it as a real import would.
    private func read(_ url: URL) async {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        let folder = URL.temporaryDirectory.appending(path: "import-\(UUID())")
        do {
            let file = try await Task.detached { try Data(contentsOf: url) }.value
            let store = UserDataStore(folder: folder)
            try await store.importBackup(file)
            chosen = Chosen(file: file, data: try await store.load())
        } catch {
            result = refusal(error)
        }
        try? FileManager.default.removeItem(at: folder)
    }

    private func replace(with chosen: Chosen) async {
        do {
            try await model.importBackup(chosen.file)
            result = "Imported \(contents(model.data))."
        } catch {
            result = refusal(error)
        }
    }

    private func refusal(_ error: any Error) -> String {
        switch error {
        case UserDataStore.StoreError.notABackup: "That file is not an export of this app. Nothing was changed."
        case UserDataStore.StoreError.newerSchema: "That file is from a newer version of this app. Update the app first. Nothing was changed."
        default: "The file could not be imported. Nothing was changed. (\(error))"
        }
    }

    /// "63 Pokemon and 1 target"
    private func contents(_ data: UserData) -> String {
        "\(data.imported.count + data.manual.count) Pokemon and \(data.targets.count) \(data.targets.count == 1 ? "target" : "targets") of your own"
    }
}

/// Written when the user has picked where it goes, so it is never out of date.
private struct Backup: Transferable {
    let export: @Sendable () async throws -> Data

    static var fileName: String { "\(appName) \(Date().formatted(Date.ISO8601FormatStyle().year().month().day())).json" }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { backup in
            let folder = URL.temporaryDirectory.appending(path: "export-\(UUID())")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appending(path: fileName)
            try await backup.export().write(to: file)
            return SentTransferredFile(file)
        }
    }
}
