import BattleCore
import BattleUI
import SwiftUI

/// Ask about the copies of one species in plain words. Every sentence of an answer is one that the app has worked out;
/// the on-device model, or a match by keywords, only picks which. A sheet.
struct AskScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dives) private var dives
    let request: AskRequest

    @State private var source: AskSource?
    @State private var suggestions: [String] = []
    @State private var isLoaded = false
    @State private var text = ""
    /// The question that is being answered.
    @State private var asked: String?
    @State private var answer: AskAnswer?
    @FocusState private var isTyping: Bool
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var species: Species? { model.game?.species[request.species] }
    private var name: String { species?.name ?? "" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                if source != nil {
                    if let answer {
                        AskAnswerView(answer: answer, types: species?.types ?? [])
                            .transition(reduceMotion ? .opacity : .scale(scale: 0.96).combined(with: .opacity))
                    } else if let asked {
                        waiting(asked)
                    }
                    field
                    questions
                } else if isLoaded {
                    Text("You have no \(name) to ask about.").typeRole(.body).foregroundStyle(.ink).card().accessibilityIdentifier("ask.none")
                }
                AskNotes()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.l)
        }
        .screenBackground(species?.types.first?.fill ?? .brand)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Ask about \(name)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { model.router.sheet = nil }.accessibilityIdentifier("close")
            }
        }
        .accessibilityIdentifier("ask")
        .holdsReadiness(while: !isLoaded || asked != nil && answer == nil)
        .task(id: model.questionKey) { await load() }
        .task(id: asked) { await work() }
    }

    private var isBlank: Bool { text.allSatisfy(\.isWhitespace) }

    private var field: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(alignment: .bottom, spacing: Spacing.s) {
                TextField("Your question", text: $text, prompt: Text(type.isAccessibilitySize ? "Question" : "Ask about your \(name)").foregroundStyle(.inkSoft), axis: .vertical)
                    .typeRole(.body)
                    .focused($isTyping)
                    .submitLabel(.send)
                    // A vertical field takes Return as a new line.
                    .onChange(of: text) { if text.contains("\n") { text = text.replacing("\n", with: " "); ask(text) } }
                    .padding(.vertical, Spacing.m)
                    .accessibilityIdentifier("ask.field")
                Button { ask(text) } label: {
                    Image(systemName: "arrow.up").font(.system(size: 19, weight: .heavy))
                        .foregroundStyle(isBlank ? .inkSoft : .onBrand)
                        .frame(width: minimumTouchSize, height: minimumTouchSize)
                        .background(isBlank ? Color.well : .brand, in: .circle)
                        .contentShape(.circle)
                }
                .buttonStyle(.row)
                .disabled(isBlank)
                .accessibilityLabel("Ask")
                .accessibilityIdentifier("ask.send")
            }
            .padding(.leading, Spacing.l).padding(.trailing, 5).padding(.vertical, 5)
            .background {
                RoundedRectangle(cornerRadius: 27, style: .continuous).fill(.card)
                    .stroke(isTyping ? Color.brand : .brand.opacity(0.45), lineWidth: isTyping ? 2 : 1.5)
                    .shadow(color: .black.opacity(0.08), radius: 8, y: 3)
            }
            Text("Answers are for \(model.league.label) League.").typeRole(.note).foregroundStyle(.inkSoft).padding(.horizontal, Spacing.xs)
        }
    }

    private func waiting(_ question: String) -> some View {
        HStack(spacing: Spacing.m) {
            ProgressView().tint(.white).accessibilityHidden(true)
            Text(question).typeRole(.section)
        }
        .heroCard(.hero(species?.types ?? [.normal]), symbol: "text.bubble.fill")
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("ask.waiting")
    }

    private var questions: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            GroupHeader(answer == nil ? "You could ask" : "Ask something else")
            ForEach(Array(suggestions.enumerated()), id: \.element) { index, question in
                Button { ask(question) } label: {
                    HStack(spacing: Spacing.m) {
                        Text(question).typeRole(.rowName).foregroundStyle(.ink).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up").fontWeight(.bold).foregroundStyle(.brand).accessibilityHidden(true)
                    }
                    .card(padding: Spacing.m)
                }
                .buttonStyle(.row)
                .accessibilityIdentifier("ask.suggestion.\(index)")
            }
        }
    }

    // MARK: Work

    private func ask(_ question: String) {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return }
        isTyping = false
        text = ""
        if asked != question { (asked, answer) = (question, nil) }
    }

    private func load() async {
        guard let question = model.question(about: request.species) else { return }
        let builds = await BuildDesk.shared.builds(for: request.species, in: question.league)
        for await state in dives.dive(for: request.species, in: question.league, builds: builds) {
            guard let page = await BuildDesk.shared.facts(question, state) else { break }
            let dive: ProvidedDive? = if case .ready(let dive) = state { dive } else { nil }
            let source = AskSource(page, question, dive, preset: BuildChoices.shared.preset, play: model.data.preferences.play,
                                   typedIn: Set(model.data.manual.map(\.id.uuidString)), about: request)
            let suggestions = await source?.facts(for: "").suggestions ?? []
            guard !Task.isCancelled else { return }
            // An answer from before would be about something else.
            (self.source, self.suggestions, asked, answer) = (source, suggestions, nil, nil)
        }
        #if DEBUG
        if let name = Harness.value("-askModel"), name != "system", StubAskModel(rawValue: name) == nil { Harness.complain("unknown model \(name)") }
        if model.game?.species[request.species] == nil { Harness.complain("unknown species \(request.species.rawValue)") }
        if source != nil, !isLoaded, let question = Harness.value("-askQuestion") { ask(question.replacing("_", with: " ")) }
        #endif
        isLoaded = true
    }

    private func work() async {
        guard let asked, let source else { return }
        let facts = await source.facts(for: asked)
        let answer = await AskModels.answer(from: facts, isModelOn: model.data.preferences.asksModel)
        guard !Task.isCancelled else { return }
        withAnimation(reduceMotion ? nil : Motion.open) { self.answer = answer }
        AccessibilityNotification.Announcement(answer.text).post()
    }
}

private struct AskAnswerView: View {
    let answer: AskAnswer
    let types: [PokemonType]

    /// Facts in a row about the same copy.
    private var groups: [(subject: String?, title: String?, facts: [AskFact])] {
        answer.facts.reduce(into: []) { groups, fact in
            if let last = groups.last, last.subject == fact.subject { groups[groups.count - 1].facts.append(fact) } else { groups.append((fact.subject, fact.title, [fact])) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text(answer.question).typeRole(answer.title == nil ? .section : .detail).accessibilityIdentifier("ask.question")
                if let title = answer.title {
                    Text(title).typeRole(.hero).accessibilityAddTraits(.isHeader).accessibilityIdentifier("ask.title")
                }
            }
            .heroCard(.hero(types.isEmpty ? [.normal] : types), symbol: "text.bubble.fill")
            ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                VStack(alignment: .leading, spacing: Spacing.s) {
                    if let title = group.title { Text(title).typeRole(.figure).foregroundStyle(.ink) }
                    ForEach(group.facts) { fact in
                        Text(fact.sentence).typeRole(.body).foregroundStyle(.ink).accessibilityIdentifier("ask.fact.\(fact.id)")
                    }
                }
                .card()
            }
            if !answer.caveats.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text("Keep in mind").typeRole(.chip).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
                    ForEach(answer.caveats) { fact in
                        Text(fact.sentence).typeRole(.detail).foregroundStyle(.inkSoft).accessibilityIdentifier("ask.caveat.\(fact.id)")
                    }
                }
                .padding(Spacing.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.well, in: .rect(cornerRadius: Radius.control, style: .continuous))
            }
            Text(answer.pickerText).typeRole(.note).foregroundStyle(.inkSoft).padding(.horizontal, Spacing.xs).accessibilityIdentifier("ask.picker")
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Who picks, and where the question goes: nowhere.
private struct AskNotes: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(who).accessibilityIdentifier("ask.who")
            Text("Nothing you ask leaves this phone, and the app does not keep it.").accessibilityIdentifier("ask.privacy")
        }
        .typeRole(.note).foregroundStyle(.inkSoft).padding(.horizontal, Spacing.xs)
    }

    private var who: String {
        if !AskModels.current.isAvailable { return "The on-device model is not available on this iPhone, so answers are picked by keyword match." }
        if !model.data.preferences.asksModel { return "The on-device model is off in the settings, so answers are picked by keyword match." }
        return "The on-device model only picks which of the app's own sentences to show. It can pick the wrong ones."
    }
}

/// Opens the sheet from a page.
struct AskButton: View {
    @Environment(AppModel.self) private var model
    let request: AskRequest

    var body: some View {
        Button { model.router.sheet = .ask(request) } label: {
            LinkRow(title: "Ask about my copies", detail: "Which first, what it costs, and why", symbol: "text.bubble.fill")
        }
        .buttonStyle(.row)
        .accessibilityIdentifier("ask.open")
    }
}

/// The switch in the settings.
struct AskSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let isAvailable = AskModels.current.isAvailable
        Section {
            Toggle("Use the on-device model", isOn: Binding { isAvailable && model.data.preferences.asksModel } set: { value in
                Task { await model.change { $0.preferences.asksModel = value } }
            })
            .disabled(!isAvailable)
            .accessibilityIdentifier("settings.askmodel")
        } footer: {
            FormNote(isAvailable
                ? "When you ask about your copies, Apple's language model on this iPhone picks which of the app's own sentences answer you. Off, they are picked by keyword match. Either way your question stays on this phone and is not kept."
                : "Not available on this iPhone. When you ask about your copies, the answers are picked by keyword match. Your question stays on this phone and is not kept.")
        }
    }
}
