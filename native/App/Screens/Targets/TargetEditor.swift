import BattleCore
import BattleUI
import SwiftUI

/// The form for one of the user's own targets, with what it would ask as you type.
struct TargetEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var type
    let start: TargetEditorStart

    /// Nil until the target to start from is found.
    @State private var draft: TargetDraft?
    @State private var original: TargetDraft?
    @State private var preview: DraftPreview?
    @State private var previewed: TargetDraft?
    /// Set once the user tried to save, so that an empty form does not start with complaints.
    @State private var showsMissing = false
    @State private var clash: UserTarget?
    @State private var failure: String?
    @State private var asksToDiscard = false
    @FocusState private var focus: TargetDraft.Field?

    private var uid: UUID? { if case .edit(let uid) = start { uid } else { nil } }
    private var isChanged: Bool { draft != original }

    var body: some View {
        Group {
            if let draft = Binding($draft) {
                ScrollViewReader { scroll in
                    form(draft)
                    #if DEBUG
                        .task { Harness.scrollToEnd { scroll.scrollTo("end", anchor: .bottom) } }
                    #endif
                }
            } else {
                Color.canvas  // an empty view would never run the task below
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(isChanged)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { if isChanged { asksToDiscard = true } else { dismiss() } }
                    .accessibilityIdentifier("editor.cancel")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }.accessibilityIdentifier("editor.save")
            }
        }
        .alert("Discard your changes?", isPresented: $asksToDiscard) {
            Button("Discard", role: .destructive) { dismiss() }
            Button("Keep editing", role: .cancel) {}
        }
        .alert("You have this target already", isPresented: Binding { clash != nil } set: { if !$0 { clash = nil } }, presenting: clash) { clash in
            Button("Replace it", role: .destructive) { store(replacing: clash.uid) }
            Button("Keep editing", role: .cancel) {}
        } message: { clash in
            Text("\"\(clash.name)\" for \(clash.species) in \(clash.league.label) League would be lost.")
        }
        .alert("Not saved", isPresented: Binding { failure != nil } set: { if !$0 { failure = nil } }) {
            Button("OK") {}
        } message: {
            Text(failure ?? "")
        }
        .task { open() }
        .task(id: draft) { await updatePreview() }
        .holdsReadiness(while: draft == nil || previewed != draft)
    }

    private var glow: Color {
        let id = draft.flatMap { model.game?.species.id(named: $0.species) }
        return id.flatMap { model.game?.species[$0]?.types.first?.fill } ?? model.league.accent
    }

    private var title: String {
        switch start {
        case .new: "New target"
        case .edit: "Edit target"
        case .copy: "Copy of a target"
        }
    }

    // MARK: Steps

    private func open() {
        guard draft == nil, let library = model.targetLibrary else { return }
        switch start {
        case .new(let species):
            draft = TargetDraft(league: model.league, species: species ?? "")
        case .edit(let uid):
            draft = library.own.first { $0.uid == uid }.map(TargetDraft.init(editing:))
        case .copy(let ref):
            draft = library.target(ref).map { target in
                TargetDraft(copying: target, credit: "\"\(target.checked.name)\" in this app. \(target.provenance).",
                            taken: library.ownNames(species: target.speciesName, league: target.league))
            }
        }
        original = draft
    }

    private func updatePreview() async {
        guard let draft, let library = model.targetLibrary else { return }
        // Not for every key of a number.
        if previewed != nil { try? await Task.sleep(for: .milliseconds(200)) }
        guard !Task.isCancelled else { return }
        let preview = await Task.detached { library.preview(draft) }.value
        guard !Task.isCancelled else { return }
        (self.preview, previewed) = (preview, draft)
    }

    private func save() {
        guard let draft, let library = model.targetLibrary else { return }
        guard draft.problems(in: library.species).isEmpty else {
            showsMissing = true
            return
        }
        if let clash = library.clash(with: draft, editing: uid) { self.clash = clash } else { store(replacing: nil) }
    }

    private func store(replacing replaced: UUID?) {
        guard let draft else { return }
        Task {
            failure = await model.save(draft, editing: uid, replacing: replaced)
            if failure == nil { dismiss() }
        }
    }

    // MARK: Form

    private func form(_ draft: Binding<TargetDraft>) -> some View {
        let problems = model.game.map { draft.wrappedValue.problems(in: $0.species) } ?? [:]
        return Form { Rows {
            // At the largest sizes a bar over the keyboard would leave no room for the fields.
            if type.isAccessibilitySize { Section { PreviewText(preview: preview, draft: draft.wrappedValue) } }
            if draft.wrappedValue.replacesUnreadable {
                Section { Text("What was stored could not be read. Saving replaces it with what you enter here.") }
            }
            Section {
                NavigationLink {
                    TargetSpeciesPicker(selection: draft.species)
                } label: {
                    LabeledContent("Pokemon") {
                        Text(draft.wrappedValue.species.isEmpty ? "Choose" : draft.wrappedValue.species).foregroundStyle(.inkSoft)
                    }
                }
                .accessibilityIdentifier("editor.species")
                if showsMissing { problem(problems[.species]) }
                Picker("League", selection: draft.league) {
                    ForEach(League.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .accessibilityIdentifier("editor.league")
                field("Name", draft.name, .name, "Such as Bulk", problem: showsMissing ? problems[.name] : nil)
            }
            Section {
                number(.attack, draft.attack, .attack, problems)
                number(.defense, draft.defense, .defense, problems)
                number(.hp, draft.hp, .hp, problems)
            } header: {
                header("Lowest stats")
            } footer: {
                footer("At the highest level for the league, shadow bonus included. Empty or 0 means any.")
            }
            Section {
                field("Only the top", draft.onlyTop, .onlyTop, "Any", problem: problems[.onlyTop], keyboard: .numberPad)
            } header: {
                header("Rank")
            } footer: {
                footer("20 accepts ranks 1 to 20 by stat product. Empty or 0 means any.")
            }
            Section {
                TextField("Any", text: draft.ivs, axis: .vertical)
                    .keyboardType(.numbersAndPunctuation)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .ivs)
                    .accessibilityLabel("Only these IVs")
                    .accessibilityIdentifier("editor.ivs")
                problem(problems[.ivs])
            } header: {
                header("Only these IVs")
            } footer: {
                footer("Attack/Defense/HP with commas between, such as 0/15/15, 1/14/15. Empty means any.")
            }
            Section {
                TextField("None", text: draft.notes, axis: .vertical).accessibilityLabel("Notes").accessibilityIdentifier("editor.notes")
            } header: {
                header("Notes")
            } footer: {
                if let source = draft.wrappedValue.source { footer("Source: \(source)").id("end") }
            }
            .id("end")
        } }
        .groupedLook(glow)
        .scrollDismissesKeyboard(.interactively)
        // Here, because outside the inset it would replace the identifiers in there.
        .accessibilityIdentifier("editor")
        .safeAreaInset(edge: .bottom) {
            // Not in a toolbar of the keyboard: see `CheckScreen.typed`.
            if !type.isAccessibilitySize || focus != nil {
                HStack(spacing: Spacing.m) {
                    if !type.isAccessibilitySize {
                        PreviewText(preview: preview, draft: draft.wrappedValue).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if focus != nil { keyboardDone.buttonStyle(.inline) }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Spacing.xl)
                .padding(.vertical, Spacing.m)
                .background { Rectangle().fill(.card).shadow(color: .black.opacity(0.12), radius: 10, y: -2).ignoresSafeArea() }
            }
        }
    }

    private var keyboardDone: some View {
        Button("Done") { focus = nil }.accessibilityLabel("Close the keyboard").accessibilityIdentifier("editor.keyboard.done")
    }

    private func header(_ text: String) -> some View { FormHeader(text) }
    private func footer(_ text: String) -> some View { FormNote(text) }

    @ViewBuilder private func problem(_ text: String?) -> some View {
        if let text {
            Label(text, systemImage: "exclamationmark.triangle").typeRole(.detail).foregroundStyle(.ink)
                .accessibilityIdentifier("editor.problem")
        }
    }

    private func number(_ stat: Stat, _ text: Binding<String>, _ field: TargetDraft.Field,
                        _ problems: [TargetDraft.Field: String]) -> some View {
        self.field(stat.label, text, field, "Any",
                   hint: preview?.reach[stat].map { "From \(stat.text($0.lowerBound)) to \(stat.text($0.upperBound)) across all IVs." },
                   problem: problems[field], keyboard: stat == .hp ? .numberPad : .decimalPad)
    }

    /// A name and its text side by side, or one above the other when large.
    private func field(_ name: String, _ text: Binding<String>, _ field: TargetDraft.Field, _ prompt: String, hint: String? = nil,
                       problem: String?, keyboard: UIKeyboardType = .default) -> some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: Spacing.m))
        return VStack(alignment: .leading, spacing: Spacing.xs) {
            layout {
                Text(name).accessibilityHidden(true)
                TextField(prompt, text: text)
                    .multilineTextAlignment(type.isAccessibilitySize ? .leading : .trailing)
                    .keyboardType(keyboard)
                    .focused($focus, equals: field)
                    .accessibilityLabel(name)
                    .accessibilityIdentifier("editor.\(field)")
            }
            if let hint { Text(hint).typeRole(.note).foregroundStyle(.inkSoft) }
            self.problem(problem)
        }
        .contentShape(.rect)
        .onTapGesture { focus = field }
    }
}

/// "12 of 4096 IV spreads qualify." as the fields change.
private struct PreviewText: View {
    let preview: DraftPreview?
    let draft: TargetDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let preview {
                Text(preview.asks).typeRole(.detail).foregroundStyle(.inkSoft)
                Text(preview.sentence).typeRole(.rowName).foregroundStyle(.ink)
            } else {
                Text(draft.species.isEmpty ? "Choose a Pokemon to see how many IV spreads would qualify."
                    : "Correct the conditions to see how many IV spreads would qualify.")
                    .typeRole(.detail).foregroundStyle(.inkSoft)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("editor.preview")
    }
}

/// Unlike the box's `SpeciesPicker`, this lists shadows as species of their own, as targets do.
private struct TargetSpeciesPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Binding var selection: String
    @State private var search = ""
    @State private var all: [Species] = []

    var body: some View {
        // Names that start with the text come first.
        let found = search.isEmpty ? all : all.filter { $0.name.localizedStandardContains(search) }
        let first = found.filter { $0.name.range(of: search, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil }
        let shown = search.isEmpty ? all : first + found.filter { !first.contains($0) }
        List(shown, id: \.id) { species in
            Button {
                selection = species.name
                dismiss()
            } label: {
                HStack {
                    Text(species.name).foregroundStyle(.ink)
                    Spacer(minLength: Spacing.s)
                    if species.name == selection { Image(systemName: "checkmark").accessibilityHidden(true) }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(species.name == selection ? .isSelected : [])
            .accessibilityIdentifier("editor.species.\(species.id.rawValue)")
        }
        .listRowBackground(Color.card)
        .groupedLook(model.league.accent)
        .overlay { if shown.isEmpty && !search.isEmpty { ContentUnavailableView.search(text: search) } }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Pokemon")
        .autocorrectionDisabled()
        .navigationTitle("Pokemon")
        .navigationBarTitleDisplayMode(.inline)
        .task { all = model.game?.species.all ?? [] }
    }
}
