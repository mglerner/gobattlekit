import BattleCore
import BattleUI
import SwiftUI

/// Type in the IVs of one Pokemon after the other and read what each is good for.
///
/// Three taps are an answer: a key goes into the chosen stat and moves on to the next. The species and the shadow
/// switch stay for the next one.
struct CheckScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var type
    let request: CheckRequest

    /// Without the shadow.
    @State private var species: Species?
    @State private var isShadow = false
    @State private var ivs: [Int?] = [nil, nil, nil]
    @State private var slot = 0
    @State private var cp = ""
    @FocusState private var isTypingCP: Bool
    @State private var isPicking = false
    @State private var isReady = false
    @State private var answer: Answer?
    @State private var saved: Saved?

    private struct Answer {
        let question: Question
        let checks: [CopyCheck]
    }
    private struct Question: Hashable {
        let pokemon: OwnedPokemon
        let results: UUID?

        // A level that is not known is NaN, which is never equal to itself.
        static func == (a: Question, b: Question) -> Bool {
            a.results == b.results && a.pokemon.species == b.pokemon.species && a.pokemon.ivs == b.pokemon.ivs && a.pokemon.cp == b.pokemon.cp
        }
        func hash(into hasher: inout Hasher) {
            hasher.combine(results)
            hasher.combine(pokemon.species)
            hasher.combine(pokemon.ivs)
            hasher.combine(pokemon.cp)
        }
    }
    private struct Saved {
        let copy: OwnedCopy
        let sentence: String
    }
    private enum Entry {
        case noSpecies, noIVs
        /// No level shows this CP.
        case wrongCP(String)
        case complete(OwnedPokemon)
    }

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.l) {
                    speciesRow
                    if type.isAccessibilitySize {
                        IVPad(ivs: $ivs, slot: $slot, cp: $cp, isTypingCP: $isTypingCP)
                    }
                    if let saved { savedRow(saved) }
                    answerView.id("answer")
                    if type.isAccessibilitySize { buttons }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Spacing.l)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: answer?.question) {
                // The answer is below the keys at the largest sizes.
                if type.isAccessibilitySize, answer?.question == question { withAnimation { scroll.scrollTo("answer", anchor: .top) } }
            }
        }
        .accessibilityIdentifier("check")  // inside the inset, or the keys would get this identifier too
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !type.isAccessibilitySize { bottom } else if isTypingCP { bar { typed } }
        }
        .navigationTitle(request.editing == nil ? "Check" : "Change")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { LeaguePicker() }
            ToolbarItem(placement: .confirmationAction) {
                Button(request.editing == nil ? "Done" : "Cancel") { dismiss() }.accessibilityIdentifier("close")
            }
        }
        .navigationDestination(isPresented: $isPicking) {
            SpeciesPicker { id in
                pin(id)
                isPicking = false
            }
        }
        .onAppear { start() }
        .task(id: question) { await check() }
        .holdsReadiness(while: question != nil && answer?.question != question)
    }

    // MARK: What was entered

    private var shadow: Species? {
        guard let species, let id = model.game?.species.id(species: species.name, shadow: true) else { return nil }
        return model.game?.species[id]
    }
    private var pinned: Species? { isShadow ? shadow ?? species : species }

    private var entry: Entry {
        guard let pinned else { return .noSpecies }
        guard let a = ivs[0], let d = ivs[1], let s = ivs[2], let ivs = IVs(a, d, s) else { return .noIVs }
        if cp.isEmpty { return .complete(OwnedPokemon(species: pinned.name, ivs: ivs)) }
        let typed = Int(cp) ?? 0
        if let level = IVMath.level(forCP: typed, pinned.base, ivs) {
            return .complete(OwnedPokemon(species: pinned.name, cp: typed, ivs: ivs, level: level))
        }
        let near = IVMath.neighbors(ofCP: typed, pinned.base, ivs)
        let nearest = [near.below, near.above].compactMap(\.self).map(String.init).joined(separator: " and ")
        return .wrongCP("\(pinned.name) \(a)/\(d)/\(s) is never \(cp) CP. The nearest it can be: \(nearest). One of the numbers is not right.")
    }

    private var question: Question? {
        guard case .complete(let pokemon) = entry else { return nil }
        return Question(pokemon: pokemon, results: model.results?.id)
    }

    private func start() {
        guard !isReady else { return }  // `onAppear` comes again when the picker closes
        isReady = true
        if let id = request.species {
            pin(id)
            isShadow = model.game?.species[id]?.isShadow ?? false
        } else {
            isPicking = true
        }
        if let given = request.ivs { ivs = [given.attack, given.defense, given.stamina] }
        cp = request.cp
    }

    private func pin(_ id: SpeciesID) {
        guard let game = model.game, let chosen = game.species[id] else { return }
        species = game.species.id(species: chosen.unshadowedName, shadow: false).flatMap { game.species[$0] } ?? chosen
        if shadow == nil { isShadow = false }
        saved = nil
    }

    private func check() async {
        guard let question, let engine = model.results?.engine else { return }
        let others = (model.data.imported + model.data.manual).filter { $0.id != request.editing }
        let checks = await Task.detached(priority: .userInitiated) { engine.check(question.pokemon, among: others) }.value
        guard !Task.isCancelled else { return }
        answer = Answer(question: question, checks: checks)
        if let first = checks.first { AccessibilityNotification.Announcement(first.copy.sentence).post() }
    }

    private func next() {
        ivs = [nil, nil, nil]
        slot = 0
        cp = ""
        isTypingCP = false
    }

    private func save() {
        guard case .complete(let pokemon) = entry else { return }
        let sentence = answer?.question == question ? answer?.checks.first?.copy.shortSentence ?? "" : ""
        if let editing = request.editing {
            Task { if await model.change({ try $0.editManual(editing, pokemon) }) { dismiss() } }
        } else {
            // At once, because the next one is typed in while this one is saved. It comes back if that fails.
            let entered = (ivs, slot, cp)
            next()
            Task {
                guard await model.change({ $0.addManual(pokemon) }), let copy = model.data.manual.last else {
                    (ivs, slot, cp) = entered
                    return
                }
                saved = Saved(copy: copy, sentence: sentence)
            }
        }
    }

    // MARK: Parts

    private var speciesRow: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Button { isPicking = true } label: {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                    Text(species?.name ?? "Choose a Pokemon").typeRole(.section).foregroundStyle(.ink)
                        .multilineTextAlignment(.leading)
                    Image(systemName: "chevron.down").imageScale(.small).foregroundStyle(.quietMark).accessibilityHidden(true)
                }
                .frame(minHeight: minimumTouchSize)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Species")
            .accessibilityValue(species?.name ?? "None")
            .accessibilityIdentifier("check.species")
            if shadow != nil {
                Toggle(isOn: $isShadow) { Text("Shadow").typeRole(.body).foregroundStyle(.ink) }
                    .tint(.inkSoft)
                    .accessibilityIdentifier("check.shadow")
            }
        }
    }

    private func savedRow(_ saved: Saved) -> some View {
        let ivs = saved.copy.pokemon.ivs
        return VStack(alignment: .leading, spacing: 0) {
            Text("Saved \(ivs.attack)/\(ivs.defense)/\(ivs.stamina). \(saved.sentence)").typeRole(.detail).foregroundStyle(.ink)
                .accessibilityIdentifier("check.saved")
            Button {
                Task {
                    guard await model.change({ $0.removeManual(saved.copy.id) }), self.saved?.copy.id == saved.copy.id else { return }
                    self.saved = nil
                }
            } label: {
                Text("Undo").typeRole(.rowName).frame(minHeight: minimumTouchSize).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("check.undo")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Spacing.m)
        .padding(.top, Spacing.m)
        .background(.surfaceRaised, in: .rect(cornerRadius: 8))
    }

    @ViewBuilder private var answerView: some View {
        switch entry {
        case .noSpecies: EmptyView()
        case .noIVs: Text(whatIsChecked).typeRole(.body).foregroundStyle(.inkSoft).accessibilityIdentifier("check.waiting")
        case .wrongCP(let text):
            if isTypingCP {
                Text("Type the whole CP.").typeRole(.body).foregroundStyle(.inkSoft)
            } else {
                Text(text).typeRole(.body).foregroundStyle(.ink).accessibilityIdentifier("check.wrongcp")
            }
        case .complete:
            if let answer, answer.question == question {
                VStack(alignment: .leading, spacing: Spacing.xl) {
                    ForEach(answer.checks) { CheckView(check: $0, showsName: answer.checks.count > 1 || $0.copy.evolvesFrom != nil) }
                }
            }
        }
    }

    /// "Checked against 4 targets for Azumarill in Great League: ..."
    private var whatIsChecked: String {
        guard let pinned, let engine = model.results?.engine else { return "" }
        let league = "\(engine.league.label) League"
        let places = engine.builds(of: OwnedPokemon(species: pinned.name, ivs: IVs(0, 0, 0)!)).map { id -> String in
            let targets = engine.targets(for: id), name = model.game?.species[id]?.name ?? pinned.name
            if targets.isEmpty { return "There are no targets for \(name) in \(league). You still get its rank." }
            return "Checked against \(targets.count == 1 ? "1 target" : "\(targets.count) targets") for \(name) in \(league): "
                + targets.map(\.name).joined(separator: ", ") + "."
        }
        return (["Enter the three IVs as the game shows them."] + places).joined(separator: " ")
    }

    private var bottom: some View {
        bar {
            VStack(spacing: Spacing.m) {
                IVPad(ivs: $ivs, slot: $slot, cp: $cp, isTypingCP: $isTypingCP)
                if isTypingCP { typed } else { buttons }
            }
        }
    }

    private func bar(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .padding(.horizontal, Spacing.l)
            .padding(.vertical, Spacing.m)
            .background(.surface)
            .overlay(alignment: .top) { Divider() }
    }

    /// The number pad has no return key. Not in a toolbar of the keyboard: with anything in one, SwiftUI warns of an
    /// "invalid frame dimension" each time the keyboard comes up.
    private var typed: some View {
        Button { isTypingCP = false } label: { Text("Done").typeRole(.rowName).frame(maxWidth: .infinity) }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .accessibilityLabel("Close the keyboard")
            .accessibilityIdentifier("check.cp.done")
    }

    private var buttons: some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Spacing.s)) : AnyLayout(HStackLayout(spacing: Spacing.m))
        return layout {
            if request.editing == nil {
                Button { next() } label: { Text("Skip").typeRole(.rowName).frame(maxWidth: type.isAccessibilitySize ? .infinity : nil) }
                    .disabled(ivs == [nil, nil, nil] && cp.isEmpty)
                    .accessibilityHint("Clears the IVs without saving")
                    .accessibilityIdentifier("check.skip")
            }
            Button { save() } label: {
                Text(request.editing == nil ? "Save and next" : "Save").typeRole(.rowName).frame(maxWidth: .infinity)
            }
            .disabled(question == nil)
            .accessibilityIdentifier("check.save")
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }
}

/// The answer for one species it could be built as.
private struct CheckView: View {
    let check: CopyCheck
    let showsName: Bool

    var body: some View {
        let copy = check.copy
        VStack(alignment: .leading, spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                if showsName {
                    Text("As \(check.verdict.species.name)").typeRole(.rowName).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
                }
                if let rank = copy.rank { Text(verbatim: "Rank \(rank) of 4096").typeRole(.figure).foregroundStyle(.ink) }
                if let stats = copy.stats {
                    Text(verbatim: "\(stats.cp) CP at level \(levelText(stats.level))").typeRole(.detail).foregroundStyle(.inkSoft)
                }
                Text(copy.sentence).typeRole(.body).foregroundStyle(.ink)
                    .accessibilityIdentifier("check.sentence.\(check.id.rawValue)")
                if let comparison = check.comparison {
                    Text(comparison).typeRole(.body).foregroundStyle(.ink)
                        .accessibilityIdentifier("check.comparison.\(check.id.rawValue)")
                }
                if let limit = check.limit {
                    Text(limit.text).typeRole(.body).foregroundStyle(.ink)
                        .accessibilityIdentifier("check.limit.\(check.id.rawValue)")
                }
            }
            TargetResults(copy: copy, verdict: check.verdict)
            if let caveat = check.verdict.caveat { Text(caveat).typeRole(.detail).foregroundStyle(.inkSoft) }
        }
    }
}
