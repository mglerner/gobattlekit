import BattleCore
import BattleUI
import SwiftUI

/// Reads targets from pasted text and shows what would happen before anything is saved.
struct TargetImportScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var text: String
    @State private var targets: [ImportedTarget] = []
    /// Why the text as a whole was rejected.
    @State private var error: String?
    @State private var read: String?
    /// Those that would replace one of the user's own, which the user said no to.
    @State private var kept: Set<Int> = []
    @State private var failure: String?
    @FocusState private var isTyping: Bool

    private var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        let new = targets.filter { $0.outcome == .new }
        let replacing = targets.filter { if case .replaces = $0.outcome { true } else { false } }
        let others = targets.filter { if case .rejected = $0.outcome { true } else { $0.outcome == .unchanged } }
        let chosen = new + replacing.filter { !kept.contains($0.id) }
        Form {
            Section {
                TextField("Paste the text here", text: $text, axis: .vertical)
                    .lineLimit(1...5)
                    .typeRole(.detail)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .focused($isTyping)
                    .accessibilityLabel("Text to import")
                    .accessibilityIdentifier("import.text")
                PasteButton(payloadType: String.self) { texts in
                    Task { @MainActor in if let pasted = texts.first { text = pasted } }
                }
                .tint(.inkSoft)
                .accessibilityIdentifier("import.paste")
            } footer: {
                Text("From \"Copy for IV scanner\" on pogodives.com, or from Share in this app. Nothing is saved until you say so.")
                    .foregroundStyle(.inkSoft)
            }
            if let error {
                Section {
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text("This text cannot be imported").typeRole(.rowName).foregroundStyle(.ink)
                        Text(error).typeRole(.detail).foregroundStyle(.ink)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("import.error")
                }
            }
            section("Will be added", new)
            section("Will replace yours", replacing)
            section("Will not be added", others)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Import")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }.accessibilityIdentifier("import.cancel")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(chosen.isEmpty ? "Import" : "Import \(chosen.count)") {
                    Task {
                        failure = await model.add(chosen)
                        if failure == nil { dismiss() }
                    }
                }
                .disabled(chosen.isEmpty || read != text)
                .accessibilityIdentifier("import.save")
            }
        }
        .alert("Not saved", isPresented: Binding { failure != nil } set: { if !$0 { failure = nil } }) {
            Button("OK") {}
        } message: {
            Text(failure ?? "")
        }
        .task(id: text) { await readText() }
        .holdsReadiness(while: read != text)
        .accessibilityIdentifier("import")
    }

    private func readText() async {
        guard let library = model.targetLibrary else { return }
        if read != nil { try? await Task.sleep(for: .milliseconds(200)) }
        guard !Task.isCancelled else { return }
        let text = text
        let result: Result<[ImportedTarget], TargetImportError> = isEmpty ? .success([]) : await Task.detached {
            do throws(TargetImportError) { return .success(try library.readImport(text)) } catch { return .failure(error) }
        }.value
        guard !Task.isCancelled else { return }
        switch result {
        case .success(let targets): (self.targets, error) = (targets, nil)
        case .failure(let reason): (targets, error) = ([], reason.message)
        }
        kept = []
        read = text
    }

    @ViewBuilder private func section(_ title: String, _ targets: [ImportedTarget]) -> some View {
        if !targets.isEmpty {
            Section {
                ForEach(targets) { row($0) }
            } header: {
                Text("\(title) (\(targets.count))").foregroundStyle(.inkSoft)
            }
        }
    }

    private func row(_ target: ImportedTarget) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(target.shared.name).typeRole(.rowName).foregroundStyle(.ink)
                Text("\(target.shared.species), \(target.shared.league.label) League").typeRole(.detail).foregroundStyle(.ink)
                Text(target.checked.asks).typeRole(.detail).foregroundStyle(.ink)
                if let rarity = target.rarity { Text(rarity).typeRole(.detail).foregroundStyle(.ink) }
                Text(remark(target)).typeRole(.detail).foregroundStyle(.inkSoft)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("import.row.\(target.id)")
            if case .replaces = target.outcome {
                Toggle("Replace", isOn: Binding { !kept.contains(target.id) } set: { isOn in
                    if isOn { kept.remove(target.id) } else { kept.insert(target.id) }
                })
                .typeRole(.body)
                .tint(.inkSoft)
                .accessibilityIdentifier("import.replace.\(target.id)")
            }
        }
    }

    private func remark(_ target: ImportedTarget) -> String {
        switch target.outcome {
        case .rejected(let reason): return reason
        case .unchanged: return "You have it already."
        case .replaces(let before):
            return "Yours by this name now: \(before.target == nil ? "cannot be read." : before.asks)" + hidden(target)
        case .new:
            return (target.checked.source.map { "Source: \($0)." } ?? "No source given.") + hidden(target)
        }
    }

    private func hidden(_ target: ImportedTarget) -> String {
        target.checked.provenance == .generated && !model.data.preferences.showGeneratedTargets
            ? " It is marked as simulated, so it will not be used while simulated targets are off." : ""
    }
}
