import BattleCore
import BattleUI
import SwiftUI

/// The answer: one sentence, why, and then every copy in the order of the builds.
struct WhichToBuildSection: View {
    let facts: PokemonFacts
    let recommendation: BuildRecommendation
    @Bindable var choices: BuildChoices
    /// The copies picked for comparing, by id. Nil while the player is not picking.
    @Binding var picked: [String]?
    @Environment(AppModel.self) private var model
    /// Those whose row the player opened or closed. The first is open to begin with.
    @State private var toggled: Set<String> = []
    @State private var showsAll = false
    private static let firstCount = 5

    private var species: Species { facts.verdict.species }
    private var league: League { facts.verdict.league }

    var body: some View {
        let checks = facts.checks
        let words = BuildWords(recommendation, species: species.name, league: league, checks: checks, advice: facts.advice)
        VStack(alignment: .leading, spacing: Spacing.m) {
            AnswerCard(species: species, answer: facts.answer(recommendation.preset), hasBuilds: facts.builds != nil)
            if let gloss = Gloss.form(facts.verdict) {
                Text(gloss).typeRole(.detail).foregroundStyle(.inkSoft).padding(.horizontal, Spacing.xs).accessibilityIdentifier("pokemon.form")
            }
            missingWins
            ForEach(facts.evolvesInto, id: \.id) { later in
                RouteLink(route: .pokemon(later.id)) {
                    LinkRow(title: later.name, detail: "It can become this, which has builds in this league", symbol: "arrow.up.forward.circle.fill")
                }
                .buttonStyle(.row)
                .accessibilityIdentifier("pokemon.evolves.\(later.id.rawValue)")
            }
            ForEach(facts.forms, id: \.id) { form in
                RouteLink(route: .pokemon(form.id)) {
                    LinkRow(title: form.name, detail: form.temporary?.linkText(from: species.id) ?? "", symbol: "arrow.up.forward.circle.fill")
                }
                .buttonStyle(.row)
                .accessibilityIdentifier("pokemon.form.\(form.id.rawValue)")
            }
            if !recommendation.verdicts.isEmpty { copies(words, checks) }
            if picked == nil {
                let isEmpty = recommendation.verdicts.isEmpty
                Button { model.router.sheet = .check(CheckRequest(species: species.temporary?.base ?? species.id)) } label: {
                    Label("Check \(isEmpty ? "one" : "another one")", systemImage: "square.and.pencil").frame(maxWidth: .infinity)
                }
                .modifier(MainOrOther(isMain: isEmpty))
                .accessibilityIdentifier("pokemon.check")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Wins that are not there

    @ViewBuilder private var missingWins: some View {
        // Without builds the answer has said that nothing is published.
        if let missing = facts.missing, !(missing == .notPublished && facts.builds == nil && league != .master) {
            VStack(alignment: .leading, spacing: Spacing.s) {
                HatchBand()
                Text(missing.sentence(species: species.name, league: league)
                    + (facts.changed.isEmpty ? "" : " Changed: \(namesText(facts.changed)).")).typeRole(.detail).foregroundStyle(.ink)
            }
            .card(padding: Spacing.m)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("pokemon.wins.missing")
        }
    }

    // MARK: The list

    @ViewBuilder private func copies(_ words: BuildWords, _ checks: [String: CopyVerdict]) -> some View {
        let all = recommendation.verdicts, isPicking = picked != nil
        let isCut = !showsAll && !isPicking && all.count > Self.firstCount + 1
        VStack(alignment: .leading, spacing: Spacing.s) {
            if !isPicking && canCompare { compareButtons }
            GroupHeader("Your copies", count: all.count).padding(.top, -Spacing.s)
            if facts.builds != nil { PresetPicker(choices: choices) }
            ForEach(isCut ? Array(all.prefix(Self.firstCount)) : all) { verdict in
                CopyRow(verdict: verdict, check: checks[verdict.id], words: words, missing: facts.missing, page: facts.verdict,
                        isOpen: toggled.contains(verdict.id) != (verdict.id == all.first?.id), pick: pick(verdict)) {
                    if isPicking { toggle(verdict) } else { toggled.formSymmetricDifference([verdict.id]) }
                }
                .contextMenu {
                    if canCompare, verdict.place != nil, all.count > 1 {
                        Button("Compare this copy", systemImage: "square.split.2x1") { picked = [verdict.id] }
                    }
                }
            }
            if isCut {
                Button("Show all \(all.count) copies") { showsAll = true }
                    .buttonStyle(.inline)
                    .accessibilityIdentifier("pokemon.copies.all")
            }
            basis.padding(.horizontal, Spacing.xs)
        }
        #if DEBUG
        .onAppear {
            // Of a copy given by its IVs. The first is open anyway.
            guard let name = Harness.value("-openCopy"), all.first?.copy.ivs.text != name else { return }
            guard let copy = all.first(where: { $0.copy.ivs.text == name }) else { return Harness.complain("no copy \(name)") }
            (toggled, showsAll) = ([copy.id], true)
        }
        #endif
    }

    private var canCompare: Bool { facts.missing == nil && recommendation.verdicts.contains { $0.place != nil } }

    private func pick(_ verdict: BuildRecommendation.Verdict) -> CopyRow.Pick {
        guard let picked else { return .off }
        if picked.contains(verdict.id) { return .picked }
        return verdict.place == nil || picked.count == DiveComparison.maxCopies ? .unavailable : .open
    }

    private func toggle(_ verdict: BuildRecommendation.Verdict) {
        switch pick(verdict) {
        case .picked: picked?.removeAll { $0 == verdict.id }
        case .open: picked?.append(verdict.id)
        case .off, .unavailable: break
        }
    }

    @ViewBuilder private var compareButtons: some View {
        let usable = recommendation.verdicts.filter { $0.place != nil }
        VStack(alignment: .leading, spacing: 0) {
            RouteLink(route: .compare(CompareRequest(species: species.id, copies: usable.prefix(2).map(\.id)))) {
                Text(usable.count == 1 ? "Compare it with IV rank 1" : "Compare \(usable[0].copy.ivs.text) with \(usable[1].copy.ivs.text)")
            }
            .buttonStyle(.solid)
            .accessibilityIdentifier("pokemon.compare")
            if usable.count > 2 {
                Button("Choose which copies to compare") { picked = [] }
                    .buttonStyle(.inline)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("pokemon.compare.choose")
            }
        }
    }

    /// What the numbers rest on.
    private var basis: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            if let builds = facts.builds, let vintage = facts.vintage {
                Text(builds.basis(date: builds.simulatedDate.map(dateText), levelCap: vintage.levelCap))
            }
            if facts.builds != nil && model.data.preferences.play == .pvpoke { Text("Compare uses PvPoke's battle AI, as you chose in Settings. Builds do not.") }
            if facts.isOlder, facts.builds != nil {
                Text("PvPoke's data has changed since, but not for \(species.name)\(facts.missing == nil ? " or these opponents" : ". Its opponents could not be checked").")
                    .accessibilityIdentifier("pokemon.older")
            }
            Text("IV rank: attack times defense times HP at the league's limit. 1 is the highest.")
            if let note = levelNote { Text(note) }
        }
        .typeRole(.note).foregroundStyle(.inkSoft)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("pokemon.basis")
    }

    /// The player's setting changes the targets' verdicts but not the published builds.
    private var levelNote: String? {
        facts.verdict.maxLevel > league.maxLevel
            ? "Best buddy levels is on: targets count to level \(levelText(facts.verdict.maxLevel)), the order here to level \(levelText(league.maxLevel))."
            : nil
    }
}

/// The answer that the page is for, on the colors of the species.
private struct AnswerCard: View {
    let species: Species
    let answer: BuildAnswer?
    let hasBuilds: Bool
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let none = species.noCopies, noneDetail = none.detail + (hasBuilds ? " The builds below say what to look for." : "")
        VStack(alignment: .leading, spacing: Spacing.m) {
            // At the largest sizes the first screen is for the answer.
            if !type.isAccessibilitySize { TypeChips(types: species.types) }
            VStack(alignment: .leading, spacing: Spacing.m) {
                Text((answer?.headline ?? none.headline).tidy).typeRole(.hero)
                // Before the rest, so that it is on the first screen at any text size.
                if let targets = answer?.targets {
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                        if !type.isAccessibilitySize { Image(systemName: "scope").foregroundStyle(.gold) }
                        Text(targets.tidy)
                    }
                    .typeRole(.rowName)
                }
                if let action = answer?.action {
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                        Image(systemName: "chevron.up.2").foregroundStyle(.gold)
                        Text(action.tidy)
                    }
                    .typeRole(.rowName)
                }
                let why = answer?.shown ?? [noneDetail]
                if !why.isEmpty { Text(why.joined(separator: " ").tidy).typeRole(.body) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(answer?.spoken ?? "\(none.headline). \(noneDetail)")
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("pokemon.answer")
            if type.isAccessibilitySize { TypeChips(types: species.types) }
        }
        .heroCard(.hero(species.types), symbol: species.types.first?.symbol)
    }
}

/// The solid button if it is the main action here, the outlined one if not.
private struct MainOrOther: ViewModifier {
    let isMain: Bool
    func body(content: Content) -> some View {
        if isMain { content.buttonStyle(.solid) } else { content.buttonStyle(.outlined) }
    }
}

/// Which shield scenarios count. The site calls it "Build criteria".
struct PresetPicker: View {
    @Bindable var choices: BuildChoices
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let picker = Picker("Shields that count", selection: $choices.preset) {
            ForEach(BuildPreset.allCases, id: \.self) { Text($0.label).tag($0) }
        }
        .accessibilityIdentifier("pokemon.preset")
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("Shields").typeRole(.chip).foregroundStyle(.inkSoft).padding(.horizontal, Spacing.xs).accessibilityHidden(true)  // the picker says it
            if type.isAccessibilitySize {
                picker.pickerStyle(.menu).labelsHidden().padding(.leading, -Spacing.m).frame(minHeight: minimumTouchSize)
            } else {
                picker.pickerStyle(.segmented)
            }
            Text(choices.preset.explanation).typeRole(.note).foregroundStyle(.inkSoft).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Spacing.xs)
                .accessibilityIdentifier("pokemon.preset.explanation")
        }
    }
}

/// One copy: where it sits among the builds beside which targets it meets, its wins, rank and level.
private struct CopyRow: View {
    @Environment(AppModel.self) private var model
    enum Pick { case off, open, picked, unavailable }

    let verdict: BuildRecommendation.Verdict
    let check: CopyVerdict?
    let words: BuildWords
    let missing: MissingWins?
    let page: SpeciesVerdict
    let isOpen: Bool
    let pick: Pick
    let act: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var type
    @ScaledMetric(relativeTo: .body) private var leading = 30.0

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Button {
                withAnimation(reduceMotion ? nil : .snappy) { act() }
            } label: {
                HStack(alignment: .top, spacing: Spacing.m) {
                    if !type.isAccessibilitySize || pick != .off { leadingMark }
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: Spacing.s) { heading }
                            VStack(alignment: .leading, spacing: Spacing.xs) { heading }
                        }
                        .padding(.trailing, Spacing.xl)
                        wins
                        targets
                        Text(facts).typeRole(.detail).foregroundStyle(.inkSoft)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // In the corner, so that the text below has the whole width.
                .overlay(alignment: .topTrailing) {
                    if pick == .off, check?.stats != nil {
                        Image(systemName: "chevron.down").font(.system(size: 13, weight: .bold)).foregroundStyle(.quietMark)
                            .rotationEffect(.degrees(isOpen ? 180 : 0))
                            .padding(.top, Spacing.s)
                            .accessibilityHidden(true)
                    }
                }
                .frame(minHeight: minimumTouchSize, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .allowsHitTesting(pick == .off ? check?.stats != nil : pick != .unavailable)  // `disabled` would dim the text
            .accessibilityElement(children: .combine)
            .accessibilityValue(spokenState)
            .accessibilityAddTraits(pick == .picked ? .isSelected : [])
            .accessibilityIdentifier("pokemon.copy.\(verdict.copy.ivs.text)")

            if pick == .off, isOpen, let check, let stats = check.stats { CopyDetails(check: check, stats: stats.stats, page: page) }
        }
        .card(padding: Spacing.m)
        .overlay {
            if pick == .picked { RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(.brand, lineWidth: 2) }
        }
    }

    private var spokenState: String {
        switch pick {
        case .off: check?.stats == nil ? "" : isOpen ? "Open" : "Closed"
        case .open: "Not picked"
        case .picked: "Picked"
        case .unavailable: "Cannot be picked"
        }
    }

    @ViewBuilder private var leadingMark: some View {
        switch pick {
        case .off:
            Text(verdict.place.map { "\($0)" } ?? "-").typeRole(.number)
                .foregroundStyle(verdict.place == 1 ? .onGold : .inkSoft)
                .frame(minWidth: leading, minHeight: leading)
                .background(verdict.place == 1 ? Color.gold : .well, in: .circle)
                .accessibilityLabel(verdict.place.map { "Place \($0)" } ?? "No place")
        case .open: Image(systemName: "circle").font(.title2).foregroundStyle(.quietMark).accessibilityHidden(true)
        case .picked: Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.brand).accessibilityHidden(true)
        case .unavailable: Image(systemName: "circle.slash").font(.title2).foregroundStyle(.quietMark).accessibilityHidden(true)
        }
    }

    /// The IVs, and where they sit among the builds.
    @ViewBuilder private var heading: some View {
        Text(verdict.copy.ivs.text).typeRole(.figure).foregroundStyle(.ink)
        if verdict.place != nil, let placement = verdict.placement { BuildChip(placement: placement) }
    }

    @ViewBuilder private var wins: some View {
        if let record = verdict.record {
            Text("Wins \(record.wins) of \(record.total) simulated battles" + (words.winsBesideFirst(verdict).map { ", \($0)" } ?? "")).typeRole(.number).foregroundStyle(.ink)
        } else if verdict.place == nil {
            Text(verbatim: check?.isBestBuddy == true ? "Best buddy: not ranked, as this order stops at level 50" : "Over \(page.league.maxCP) CP\(check?.evolvesFrom == nil ? "" : " as \(page.species.name)")").typeRole(.detail).foregroundStyle(.inkSoft)
        } else if let missing, missing != .notPublished {
            Text(missing.short).typeRole(.detail).foregroundStyle(.inkSoft)
        }
    }

    /// Beside the build, never blended with it.
    @ViewBuilder private var targets: some View {
        if let text = words.strictShort(verdict) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                VerdictMark(floorsMark, size: 16).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                Text(text).typeRole(.detail).foregroundStyle(.ink)
            }
        }
    }

    private var floorsMark: VerdictMark.Kind {
        check.map { .init(met: $0.metCount, possible: $0.possibleCount, of: $0.targets.count) } ?? .unchecked
    }

    /// "IV rank 43 of 4096. Level 20 to 43.5, for 1499 CP."
    private var facts: String {
        var parts: [String] = []
        if let check, model.isTypedIn(check.copy) { parts.append("Typed in.") }
        if verdict.reasons.contains(.tied) { parts.append("Tied.") }
        if let from = check?.stillToEvolve { parts.append("Now \(from).") }
        if verdict.place != nil, let note = verdict.placement?.note { parts.append(note) }
        if let reason = words.text(.tooHighForLeague, about: verdict) {
            parts.append(reason)
        } else {
            if let rank = verdict.rank { parts.append("IV rank \(rank) of 4096.") }
            parts += [words.levelFact(verdict)].compactMap(\.self)
        }
        if let note = check?.bestBuddyNote, check?.targets.isEmpty == false { parts.append("Targets: " + note.lowercasedFirst) }
        return parts.joined(separator: " ")
    }
}

/// Where a spread sits among the builds: solid in one, outlined around one. No mark, because it is not a target met.
struct BuildChip: View {
    let placement: BuildPlacement
    /// White on the card's color.
    var isOnHero = false

    var body: some View {
        let isBuild = placement.tier.isBuild, isNear = !isBuild && placement.tier != .outside
        Text(placement.chip).typeRole(.chip).fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(isOnHero ? isBuild ? Color(white: 0.1) : .white : isBuild ? .onBrand : .inkSoft)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background {
                let shape = RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)  // a capsule cuts into two lines of large text
                if isBuild {
                    shape.fill(isOnHero ? .white : .brand)
                } else if isNear {
                    shape.strokeBorder(isOnHero ? .white : .quietMark, lineWidth: 1)
                } else {
                    shape.fill(isOnHero ? .black.opacity(0.22) : .well)
                }
            }
    }
}

/// An open copy: its stats against the floors, and every target with its result.
private struct CopyDetails: View {
    @Environment(AppModel.self) private var model
    let check: CopyVerdict
    let stats: StatTriple
    let page: SpeciesVerdict

    var body: some View {
        let others = page.copies.filter { $0.id != check.id }.compactMap { $0.stats?.stats }
        VStack(alignment: .leading, spacing: Spacing.m) {
            Divider()
            StatRuler(page.lines, stats: stats, others: others, outcomes: check.outcomes)
            if !check.targets.isEmpty { Text("Targets").typeRole(.rowName).foregroundStyle(.ink) }
            TargetResults(copy: check, verdict: page)
            if model.isTypedIn(check.copy) {
                HStack(spacing: Spacing.m) {
                    Button("Change") { model.router.sheet = .check(CheckRequest(editing: check.copy, in: model.game)) }
                        .accessibilityIdentifier("pokemon.copy.edit")
                    Button("Delete") { Task { await model.deleteManual(check.copy) } }
                        .accessibilityIdentifier("pokemon.copy.delete")
                }
                .buttonStyle(.outlined)
            }
            Text(legend(hasOthers: !others.isEmpty)).typeRole(.note).foregroundStyle(.inkSoft)
        }
    }

    private func legend(hasOthers: Bool) -> String {
        "Large dot: this copy at its level for this league." + (hasOthers ? " Small dots: your other copies." : "")
            + (page.lines.contains { !$0.ticks.isEmpty } ? " Bars above the line: what targets ask for, filled if this copy meets the whole target." : "")
    }
}

extension AppModel {
    /// Rather than imported. Only then can it be changed or deleted by itself.
    func isTypedIn(_ copy: OwnedCopy) -> Bool { data.manual.contains { $0.id == copy.id } }
}
