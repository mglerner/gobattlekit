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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let request: CheckRequest

    /// Without the shadow.
    @State private var species: Species?
    @State private var isShadow = false
    @State private var ivs: [Int?] = [nil, nil, nil]
    @State private var slot = 0
    @State private var showsKeys = true
    @State private var cp = ""
    @FocusState private var isTypingCP: Bool
    @State private var isPicking = false
    @State private var isReady = false
    @State private var answer: Answer?
    @State private var saved: Saved?

    private struct Answer {
        let question: Question
        let checks: [CopyCheck]
        /// Where it would stand on the page of each species.
        let places: [SpeciesID: PagePlace]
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
                        IVPad(ivs: $ivs, slot: $slot, cp: $cp, isTypingCP: $isTypingCP, showsKeys: $showsKeys)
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
        .screenBackground(pinned?.types.first?.fill ?? model.league.accent)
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
        if let given = request.ivs { (ivs, showsKeys) = ([given.attack, given.defense, given.stamina], false) }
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
        var places: [SpeciesID: PagePlace] = [:]
        for check in checks {
            guard var page = model.question(about: check.id) else { break }
            page = .init(id: page.id, league: page.league, box: others + [check.copy.copy], engine: page.engine, species: page.species, simulated: page.simulated)
            let builds = await BuildDesk.shared.builds(for: check.id, in: page.league)
            places[check.id] = await BuildDesk.shared.place(of: check.copy.id, page, BundledDives.state(in: page.league, builds),
                                                            preset: BuildChoices.shared.preset)
        }
        guard !Task.isCancelled else { return }
        withAnimation(reduceMotion || !hasMotion ? nil : Motion.settle) { answer = Answer(question: question, checks: checks, places: places) }
        if let first = checks.first {
            AccessibilityNotification.Announcement([first.copy.sentence, places[first.id]?.sentence].compactMap(\.self).joined(separator: " ")).post()
        }
    }

    private func next() {
        ivs = [nil, nil, nil]
        slot = 0
        showsKeys = true
        cp = ""
        isTypingCP = false
    }

    private func save() {
        guard case .complete(let pokemon) = entry else { return }
        let known = answer?.question == question ? answer : nil
        let sentence = known?.checks.first.map { known?.places[$0.id]?.savedSentence ?? $0.copy.shortSentence } ?? ""
        if let editing = request.editing {
            Task { if await model.change({ try $0.editManual(editing, pokemon) }) { dismiss() } }
        } else {
            // At once, because the next one is typed in while this one is saved. It comes back if that fails.
            let entered = (ivs, slot, cp, showsKeys)
            next()
            Task {
                guard await model.change({ $0.addManual(pokemon) }), let copy = model.data.manual.last else {
                    (ivs, slot, cp, showsKeys) = entered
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
                HStack(spacing: Spacing.m) {
                    if let pinned, !type.isAccessibilitySize { TypeTile(pinned.types) }
                    Text(species?.name ?? "Choose a Pokemon").typeRole(.section).foregroundStyle(.ink)
                        .multilineTextAlignment(.leading)
                    Image(systemName: "chevron.up.chevron.down").imageScale(.small).foregroundStyle(.quietMark).accessibilityHidden(true)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: minimumTouchSize)
                .contentShape(.rect)
            }
            .buttonStyle(.row)
            .accessibilityLabel("Species")
            .accessibilityValue(species?.name ?? "None")
            .accessibilityIdentifier("check.species")
            if shadow != nil {
                Toggle(isOn: $isShadow) { Text("Shadow").typeRole(.body).foregroundStyle(.ink) }
                    .accessibilityIdentifier("check.shadow")
            }
        }
    }

    private func savedRow(_ saved: Saved) -> some View {
        let ivs = saved.copy.pokemon.ivs
        return VStack(alignment: .leading, spacing: 0) {
            Label {
                Text("Saved \(ivs.attack)/\(ivs.defense)/\(ivs.stamina). \(saved.sentence)").foregroundStyle(.ink)
                    .accessibilityIdentifier("check.saved")
            } icon: {
                Image(systemName: "tray.and.arrow.down.fill").foregroundStyle(.brand)
            }
            .typeRole(.detail)
            Button("Undo") {
                Task {
                    guard await model.change({ $0.removeManual(saved.copy.id) }), self.saved?.copy.id == saved.copy.id else { return }
                    self.saved = nil
                }
            }
            .buttonStyle(.inline)
            .accessibilityIdentifier("check.undo")
        }
        .card(padding: Spacing.m)
    }

    @ViewBuilder private var answerView: some View {
        switch entry {
        case .noSpecies: EmptyView()
        case .noIVs: waiting
        case .wrongCP(let text):
            if isTypingCP {
                Text("Type the whole CP.").typeRole(.body).foregroundStyle(.inkSoft)
            } else {
                Text(text).typeRole(.body).foregroundStyle(.ink).accessibilityIdentifier("check.wrongcp")
            }
        case .complete:
            if let answer, answer.question == question {
                VStack(alignment: .leading, spacing: Spacing.xl) {
                    ForEach(answer.checks) {
                        CheckView(check: $0, place: answer.places[$0.id], showsName: answer.checks.count > 1 || $0.copy.evolvesFrom != nil)
                    }
                }
                .id(answer.question)  // so that it comes in anew for the next one
                .transition(reduceMotion ? .opacity : .scale(scale: 0.92).combined(with: .opacity))
            }
        }
    }

    /// Before the IVs are in.
    private var waiting: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text("What are its IVs?").typeRole(.hero).accessibilityAddTraits(.isHeader)
                Text("Enter the three numbers from the appraisal to see how it ranks.").typeRole(.body)
            }
            .heroCard(.hero(pinned?.types ?? [.normal]), symbol: pinned?.types.first?.symbol)
            if !whatIsChecked.isEmpty {
                Text(whatIsChecked).typeRole(.detail).foregroundStyle(.inkSoft).padding(.horizontal, Spacing.xs)
                    .accessibilityIdentifier("check.waiting")
            }
        }
    }

    /// "Checked against 4 targets for Azumarill in Great League: ..."
    private var whatIsChecked: String {
        guard let pinned, let engine = model.results?.engine else { return "" }
        let league = "\(engine.league.label) League"
        let places = engine.builds(of: OwnedPokemon(species: pinned.name, ivs: IVs(0, 0, 0)!)).map { id -> String in
            let targets = engine.targets(for: id), name = model.game?.species[id]?.name ?? pinned.name
            if targets.isEmpty { return NoTargets.sentence(name, engine.league, switchedOff: engine.switchedOffCount(for: id)) }
            return "Checked against \(targets.count == 1 ? "1 target" : "\(targets.count) targets") for \(name) in \(league): "
                + targets.map(\.name).joined(separator: ", ") + "."
        }
        return places.joined(separator: " ")
    }

    private var bottom: some View {
        bar {
            VStack(spacing: Spacing.m) {
                IVPad(ivs: $ivs, slot: $slot, cp: $cp, isTypingCP: $isTypingCP, showsKeys: $showsKeys)
                if isTypingCP { typed } else { buttons }
            }
        }
    }

    private func bar(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .padding(.horizontal, Spacing.l)
            .padding(.vertical, Spacing.m)
            .background {
                UnevenRoundedRectangle(topLeadingRadius: Radius.card + 6, topTrailingRadius: Radius.card + 6, style: .continuous).fill(.card)
                    .shadow(color: .black.opacity(0.12), radius: 12, y: -3).ignoresSafeArea()
            }
    }

    /// The number pad has no return key. Not in a toolbar of the keyboard: with anything in one, SwiftUI warns of an
    /// "invalid frame dimension" each time the keyboard comes up.
    private var typed: some View {
        Button { isTypingCP = false } label: { Text("Done").frame(maxWidth: .infinity) }
            .buttonStyle(.outlined)
            .accessibilityLabel("Close the keyboard")
            .accessibilityIdentifier("check.cp.done")
    }

    private var buttons: some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Spacing.s)) : AnyLayout(HStackLayout(spacing: Spacing.m))
        return layout {
            if request.editing == nil {
                Button { next() } label: { Text("Skip").frame(maxWidth: type.isAccessibilitySize ? .infinity : nil, minHeight: 36) }
                    .disabled(ivs == [nil, nil, nil] && cp.isEmpty)
                    .accessibilityHint("Clears the IVs without saving")
                    .buttonStyle(.outlined)
                    .accessibilityIdentifier("check.skip")
            }
            Button(request.editing == nil ? "Save and next" : "Save") { save() }
                .buttonStyle(.solid)
                .disabled(question == nil)
                .accessibilityIdentifier("check.save")
        }
    }
}

/// The answer for one species it could be built as: where it would stand on its page, then the targets.
private struct CheckView: View {
    let check: CopyCheck
    let place: PagePlace?
    let showsName: Bool
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let copy = check.copy, species = check.verdict.species
        VStack(alignment: .leading, spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: Spacing.m) {
                if showsName { Text("As \(species.name)").typeRole(.rowName).accessibilityAddTraits(.isHeader) }
                if let place, place.figure != nil || place.placement != nil { standing(place) }
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    if let rank = place?.ivRank ?? copy.rank, let stats = copy.stats {
                        Text(verbatim: "\(place?.scoreRank.map { "Score rank #\($0), " } ?? "")IV rank #\(rank) of 4096.\n\(stats.cp) CP at level \(levelText(stats.level)).").typeRole(.number)
                            .accessibilityIdentifier("check.ranks.\(check.id.rawValue)")
                    }
                    if let changed = place?.changedOpponents { Text(changed.sentence).typeRole(.detail).accessibilityIdentifier("check.changedopponents.\(check.id.rawValue)") }
                    HStack(spacing: Spacing.s) {
                        if let mark, !type.isAccessibilitySize { VerdictMark(mark, size: place?.figure == nil ? 34 : 26, draws: hasMotion, isOnHero: true) }
                        Text(copy.headline).typeRole(place?.figure == nil ? .section : .rowName)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(copy.sentence)
                    .accessibilityIdentifier("check.sentence.\(check.id.rawValue)")
                }
                if !notes.isEmpty || check.limit != nil {
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        if let limit = check.limit { Text(limit.text).accessibilityIdentifier("check.limit.\(check.id.rawValue)") }
                        ForEach(notes, id: \.self) { Text($0) }
                    }
                    .typeRole(.detail)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .heroCard(.hero(species.types), symbol: species.types.first?.symbol)
            let beside = [place?.comparison, check.onlyOne].compactMap(\.self)
            if !beside.isEmpty {
                Text(beside.joined(separator: "\n")).typeRole(.body).foregroundStyle(.ink).card()
                    .accessibilityIdentifier("check.comparison.\(check.id.rawValue)")
            }
            if !copy.targets.isEmpty { VStack(alignment: .leading, spacing: Spacing.m) { TargetResults(copy: copy, verdict: check.verdict) }.card() }
            if let caveat = check.verdict.caveat { Text(caveat).typeRole(.detail).foregroundStyle(.inkSoft).padding(.horizontal, Spacing.xs) }
        }
    }

    /// Its place on the page, large, and what that depends on.
    private func standing(_ place: PagePlace) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Spacing.m) { figure(place) }
                VStack(alignment: .leading, spacing: Spacing.s) { figure(place) }
            }
            if let figure = place.figure {
                Text(figure.caption.tidy).typeRole(.body)
                if let doubt = figure.doubt { Text(doubt.tidy).typeRole(.rowName) }
            }
            if let note = place.placement?.note { Text(note).typeRole(.detail) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([place.placement.map { $0.chip.map { "In \($0)." } ?? BuildPlacement.notInBuild }, place.sentence].compactMap(\.self).joined(separator: " "))
        .accessibilityIdentifier("check.place.\(check.id.rawValue)")
    }

    @ViewBuilder private func figure(_ place: PagePlace) -> some View {
        if let figure = place.figure { Text(figure.figure).typeRole(.display).lineLimit(1).fixedSize() }
        if let chip = place.placement?.chip { BuildChip(text: chip, isOnHero: true) }
    }

    private var notes: [String] {
        check.copy.rank == nil ? [] : [check.copy.outdatedNote, check.copy.bestBuddyNote, check.copy.scaledNote].compactMap(\.self)
    }

    /// Nil without targets.
    private var mark: VerdictMark.Kind? {
        check.copy.rank != nil && check.copy.targets.isEmpty ? nil : .init(check.copy)
    }
}
