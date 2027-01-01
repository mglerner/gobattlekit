import BattleCore
import BattleUI
import SwiftUI

/// What is in the box and where it came from: the last import as a whole, and each Pokemon that was typed in.
struct EntriesScreen: View {
    @Environment(AppModel.self) private var model
    @State private var isClearing = false

    var body: some View {
        List { Rows {
            Section {
                if model.data.imported.isEmpty {
                    Text("Nothing imported.").typeRole(.body).foregroundStyle(.inkSoft)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(model.data.imported.count) Pokemon").typeRole(.rowName).foregroundStyle(.ink)
                        if let date = model.data.importedAt {
                            Text("Imported \(date.formatted(date: .abbreviated, time: .omitted)). The next import replaces them.")
                                .typeRole(.detail).foregroundStyle(.inkSoft)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("entries.import")
                    ForEach(model.importFacts) { FactRow(fact: $0) }
                }
                Button("Choose a Poke Genie file") { model.intake.isChoosingFile = true }
                    .typeRole(.rowName)
                    .accessibilityIdentifier("entries.choose")
                if !model.data.imported.isEmpty {
                    Button("Remove imported Pokemon", role: .destructive) { isClearing = true }
                        .typeRole(.body).foregroundStyle(.danger)
                        .accessibilityIdentifier("entries.clear")
                        .confirmationDialog("Remove \(model.data.imported.count) imported Pokemon?", isPresented: $isClearing, titleVisibility: .visible) {
                            Button("Remove", role: .destructive) { Task { await model.change { $0.clearImported() } } }
                        } message: {
                            Text("What you typed in stays. To get them back, import the file again.")
                        }
                }
            } header: {
                header("From Poke Genie")
            } footer: {
                FormNote("Poke Genie sometimes misses that a Pokemon is a shadow: you can correct that on the copy's row, on the page of its species.")
            }
            if !model.data.shadowCorrections.isEmpty {
                Section {
                    CorrectionRows()
                } header: {
                    header("Your corrections (\(model.data.shadowCorrections.count))")
                } footer: {
                    FormNote("They are applied to every import, to the copy with the same CP, level and IVs.")
                }
            }
            Section {
                ForEach(manualRows, id: \.copy.id) { row in ManualRow(copy: row.copy, verdicts: row.verdicts) }
                Button("Check a Pokemon") { model.router.sheet = .check(CheckRequest()) }
                    .typeRole(.rowName)
                    .accessibilityIdentifier("entries.check")
            } header: {
                header("Typed in (\(model.data.manual.count))")
            } footer: {
                if !model.data.manual.isEmpty {
                    Text("Tap one to change it. Swipe left to delete it.").typeRole(.note).foregroundStyle(.inkSoft)
                }
            }
            if !(model.data.migration?.receipts ?? []).isEmpty {
                Section {
                    Button("What was brought over") { model.router.sheet = .oldApp(.receipt) }
                        .typeRole(.rowName)
                        .accessibilityIdentifier("entries.receipt")
                } header: {
                    header("From the older app")
                }
            }
        } }
        .groupedLook(model.league.accent)
        .navigationTitle("What is in your Box")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("entries")
    }

    private func header(_ title: String) -> some View {
        FormHeader(title)
    }

    /// Newest first, each with its verdict for every species it could be built as.
    private var manualRows: [(copy: OwnedCopy, verdicts: [CopyVerdict])] {
        guard let box = model.results?.box else { return [] }
        let ids = Set(model.data.manual.map(\.id))
        let verdicts = box.all.flatMap(\.copies).filter { ids.contains($0.id) }
        let byID = Dictionary(grouping: verdicts, by: \.id)
        return model.data.manual.reversed().map { ($0, byID[$0.id] ?? []) }
    }
}

private struct ManualRow: View {
    @Environment(AppModel.self) private var model
    let copy: OwnedCopy
    let verdicts: [CopyVerdict]

    var body: some View {
        Button { edit() } label: {
            VStack(alignment: .leading, spacing: 2) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.s) { heading }
                    VStack(alignment: .leading, spacing: 0) { heading }
                }
                Text(copy.pokemon.cpAndLevel).typeRole(.detail).foregroundStyle(.inkSoft)
                if verdicts.isEmpty {
                    Text("Not recognized by the game data in this app.").typeRole(.detail).foregroundStyle(.ink)
                }
                ForEach(verdicts.indices, id: \.self) { index in
                    Text(verdicts[index].shortSentence).typeRole(.detail).foregroundStyle(.ink)
                }
            }
            .frame(maxWidth: .infinity, minHeight: minimumTouchSize, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens it for changes")
        .accessibilityIdentifier("entries.manual.\(ivText)")
        .swipeActions {
            Button("Delete", role: .destructive) { Task { await model.deleteManual(copy) } }
                .accessibilityIdentifier("entries.delete")
            Button("Edit") { edit() }
        }
    }

    private var ivText: String { "\(copy.pokemon.ivs.attack)/\(copy.pokemon.ivs.defense)/\(copy.pokemon.ivs.stamina)" }

    @ViewBuilder private var heading: some View {
        Text(copy.pokemon.species).typeRole(.rowName).foregroundStyle(.ink)
        Text(ivText).typeRole(.number).foregroundStyle(.ink)
    }

    private func edit() { model.router.sheet = .check(CheckRequest(editing: copy, in: model.game)) }
}
