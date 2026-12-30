import BattleCore
import BattleUI
import SwiftUI

/// The answer: one sentence, why, and then every copy in the order worth building.
struct WhichToBuildSection: View {
    let facts: PokemonFacts
    let recommendation: BuildRecommendation
    @Bindable var choices: BuildChoices
    /// The copies picked for comparing, by id. Nil while the player is not picking.
    @Binding var picked: [String]?
    @Environment(AppModel.self) private var model
    @State private var open: Set<String> = []
    @State private var showsAll = false
    private static let firstCount = 5

    private var species: Species { facts.verdict.species }
    private var league: League { facts.verdict.league }

    var body: some View {
        let checks = facts.checks
        let words = BuildWords(recommendation, species: species.name, league: league, checks: checks)
        let answer = BuildAnswer(recommendation, species: species.name, league: league, checks: checks,
                                 isWithheld: facts.missing == .gameDataChanged)
        VStack(alignment: .leading, spacing: Spacing.l) {
            if let answer {
                AnswerText(answer: answer)
            } else {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text("You have no \(species.name) yet").typeRole(.section).foregroundStyle(.ink)
                    Text("Nor anything that evolves into it." + (facts.builds == nil ? "" : " The builds below say what to look for."))
                        .typeRole(.body).foregroundStyle(.ink)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("pokemon.answer")
            }
            missingWins
            ForEach(facts.evolvesInto, id: \.id) { later in
                RouteLink(route: .pokemon(later.id)) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("It can become \(later.name), which has builds in this league").typeRole(.body).foregroundStyle(.ink)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: Spacing.s)
                        Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(.quietMark).accessibilityHidden(true)
                    }
                    .frame(minHeight: minimumTouchSize)
                }
                .accessibilityIdentifier("pokemon.evolves.\(later.id.rawValue)")
            }
            if !recommendation.verdicts.isEmpty { copies(words, checks) }
            if picked == nil {
                Button { model.router.sheet = .check(CheckRequest(species: species.id)) } label: {
                    Text("Check \(recommendation.verdicts.isEmpty ? "one" : "another one")").typeRole(.rowName)
                }
                .buttonStyle(.outlined)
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
                Hatch().stroke(.quietMark, lineWidth: 1).frame(height: 10).clipped().accessibilityHidden(true)
                Text(missing.sentence(species: species.name, league: league)
                    + (facts.changed.isEmpty ? "" : " Changed: \(namesText(facts.changed)).")).typeRole(.detail).foregroundStyle(.ink)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("pokemon.wins.missing")
        }
    }

    // MARK: The list

    @ViewBuilder private func copies(_ words: BuildWords, _ checks: [String: CopyVerdict]) -> some View {
        let all = recommendation.verdicts, isPicking = picked != nil
        let isCut = !showsAll && !isPicking && all.count > Self.firstCount + 1
        VStack(alignment: .leading, spacing: Spacing.m) {
            if facts.builds != nil { PresetPicker(choices: choices) }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(isCut ? Array(all.prefix(Self.firstCount)) : all) { verdict in
                    Divider()
                    CopyRow(verdict: verdict, check: checks[verdict.id], words: words, missing: facts.missing, page: facts.verdict,
                            isOpen: open.contains(verdict.id), pick: pick(verdict)) {
                        if isPicking { toggle(verdict) } else { open.formSymmetricDifference([verdict.id]) }
                    }
                    .contextMenu {
                        if canCompare, verdict.place != nil, all.count > 1 {
                            Button("Compare this copy", systemImage: "square.split.2x1") { picked = [verdict.id] }
                        }
                    }
                }
                Divider()
            }
            if isCut {
                Button("Show all \(all.count) copies") { showsAll = true }
                    .typeRole(.detail).buttonStyle(.plain).foregroundStyle(.ink).underline()
                    .frame(minHeight: minimumTouchSize)
                    .accessibilityIdentifier("pokemon.copies.all")
            }
            if !isPicking && canCompare { compareButtons }
            basis
        }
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
        VStack(alignment: .leading, spacing: Spacing.s) {
            RouteLink(route: .compare(CompareRequest(species: species.id, copies: usable.prefix(2).map(\.id)))) {
                Text(usable.count == 1 ? "Compare it with the rank 1 spread" : "Compare \(usable[0].copy.ivs.text) with \(usable[1].copy.ivs.text)")
                    .typeRole(.rowName).multilineTextAlignment(.leading)
            }
            .buttonStyle(.outlined)
            .accessibilityIdentifier("pokemon.compare")
            if usable.count > 2 {
                Button("Choose which copies to compare") { picked = [] }
                    .typeRole(.detail).buttonStyle(.plain).foregroundStyle(.ink).underline()
                    .frame(minHeight: minimumTouchSize)
                    .accessibilityIdentifier("pokemon.compare.choose")
            }
        }
    }

    /// What the numbers rest on.
    private var basis: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            if let builds = facts.builds, let vintage = facts.vintage {
                Text("\(choices.preset.explanation) Simulated by pogodives.com with its own play, against \(builds.opponents) opponents, with the data of \(dateText(vintage.rankingsDate)), for level \(levelText(vintage.levelCap)).")
            }
            if facts.builds != nil && model.data.preferences.play == .pvpoke { Text("Builds exist only for that play. Yours, PvPoke, is used when you compare copies.") }
            if facts.isOlder, facts.builds != nil {
                Text("PvPoke's data has changed since, but not for \(species.name)\(facts.missing == nil ? " or these opponents" : ". Its opponents could not be checked").")
                    .accessibilityIdentifier("pokemon.older")
            }
            if let note = levelNote { Text(note) }
        }
        .typeRole(.note).foregroundStyle(.inkSoft)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("pokemon.basis")
    }

    /// The player's setting changes the targets' verdicts but not the published builds.
    private var levelNote: String? {
        facts.verdict.maxLevel > league.maxLevel
            ? "Targets are checked at level \(levelText(facts.verdict.maxLevel)), as you set for best buddies. The order of the copies is for level \(levelText(league.maxLevel))."
            : nil
    }
}

/// A quiet button: an outline, so that it does not weigh more than the answer.
struct OutlinedButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(.ink)
            .padding(.horizontal, Spacing.l).padding(.vertical, Spacing.s)
            .frame(minHeight: minimumTouchSize)
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.quietMark, lineWidth: 1) }
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

extension ButtonStyle where Self == OutlinedButtonStyle {
    static var outlined: OutlinedButtonStyle { OutlinedButtonStyle() }
}

private struct AnswerText: View {
    let answer: BuildAnswer

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(answer.headline).typeRole(.section).foregroundStyle(.ink)
            if let action = answer.action { Text(action).typeRole(.rowName).foregroundStyle(.ink) }
            Text(answer.details.joined(separator: " ")).typeRole(.body).foregroundStyle(.ink)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(answer.spoken)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("pokemon.answer")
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
        if type.isAccessibilitySize {
            picker.pickerStyle(.menu).labelsHidden().padding(.leading, -Spacing.m).frame(minHeight: minimumTouchSize)
        } else {
            picker.pickerStyle(.segmented)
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
    @ScaledMetric(relativeTo: .body) private var leading = 22.0

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Button {
                withAnimation(reduceMotion ? nil : .snappy) { act() }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                    if !type.isAccessibilitySize || pick != .off { leadingMark.frame(minWidth: leading, alignment: .leading) }
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
                                figure
                                Spacer(minLength: 0)
                                wins
                            }
                            VStack(alignment: .leading, spacing: 0) {
                                figure
                                wins
                            }
                        }
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: Spacing.m) { sideBySide }
                            VStack(alignment: .leading, spacing: Spacing.xs) { sideBySide }
                        }
                        Text(facts).typeRole(.detail).foregroundStyle(.inkSoft)
                    }
                    if pick == .off, check?.stats != nil {
                        Image(systemName: "chevron.down").imageScale(.small).foregroundStyle(.quietMark)
                            .rotationEffect(.degrees(isOpen ? 180 : 0))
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
        .padding(.vertical, Spacing.m)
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
            Text(verdict.place.map { "\($0)" } ?? "-").typeRole(.number).foregroundStyle(.inkSoft)
                .accessibilityLabel(verdict.place.map { "Place \($0)" } ?? "No place")
        case .open: Image(systemName: "circle").foregroundStyle(.quietMark).accessibilityHidden(true)
        case .picked: Image(systemName: "checkmark.circle.fill").foregroundStyle(.ink).accessibilityHidden(true)
        case .unavailable: Image(systemName: "circle.slash").foregroundStyle(.quietMark).accessibilityHidden(true)
        }
    }

    private var figure: some View { Text(verdict.copy.ivs.text).typeRole(.figure).foregroundStyle(.ink) }

    @ViewBuilder private var wins: some View {
        if let record = verdict.record {
            Text("\(record.wins) of \(record.total) wins").typeRole(.number).foregroundStyle(.ink)
        } else if verdict.place == nil {
            Text(check?.isBestBuddy == true ? "Best buddy, not in this order" : "Too high for the league").typeRole(.detail).foregroundStyle(.inkSoft)
        } else if let missing, missing != .notPublished {
            Text(missing.short).typeRole(.detail).foregroundStyle(.inkSoft)
        }
    }

    /// The build and the targets: two facts, never one.
    @ViewBuilder private var sideBySide: some View {
        if verdict.place != nil, let placement = verdict.placement { BuildChip(placement: placement) }
        if let floors = words.strictShort(verdict) {
            HStack(spacing: Spacing.xs) {
                VerdictMark(floorsMark).scaleEffect(0.8, anchor: .leading)
                Text(floors).typeRole(.detail).foregroundStyle(.ink)
            }
        }
    }

    private var floorsMark: VerdictMark.Kind {
        guard let check else { return .unchecked }
        if check.metCount == 0 { return check.possibleCount > 0 ? .unchecked : .missed }
        return check.metCount == check.targets.count ? .met : .count(check.metCount)
    }

    /// "Rank 43. Level 20 to 43.5, for 1499 CP."
    private var facts: String {
        let level = verdict.copy.level, cp = check?.copy.pokemon.cp ?? 0
        var parts: [String] = []
        if let check, model.isTypedIn(check.copy) { parts.append("Typed in.") }
        if verdict.reasons.contains(.tied) { parts.append("Tied.") }
        if let from = check?.evolvesFrom { parts.append("Now \(from).") }
        if verdict.place != nil, let note = verdict.placement?.note { parts.append(note) }
        if let reason = words.text(.tooHighForLeague, about: verdict) {
            parts.append(reason)
        } else {
            if let rank = verdict.rank { parts.append("Rank \(rank).") }
            if let built = verdict.built {
                if let level, level < built.level {
                    parts.append("Level \(levelText(level)) to \(levelText(built.level)), for \(built.cp) CP.")
                } else if let level {
                    parts.append("At its level, \(levelText(level)): \(built.cp) CP.")
                } else {
                    parts.append((cp > 0 ? "\(cp) CP now, level" : "Level and CP") + " unknown. Would be \(built.cp) CP at level \(levelText(built.level)).")
                }
            }
        }
        if let note = check?.bestBuddyNote, check?.targets.isEmpty == false { parts.append("Targets: " + note.lowercasedFirst) }
        return parts.joined(separator: " ")
    }
}

/// Where a spread sits among the builds. Quiet on purpose: it is not a target met.
struct BuildChip: View {
    let placement: BuildPlacement

    var body: some View {
        let isIn = placement.tier != .outside
        Text(placement.chip).typeRole(.detail).fixedSize(horizontal: false, vertical: true).foregroundStyle(isIn ? .ink : .inkSoft)
            .padding(.horizontal, isIn ? Spacing.s : 0).padding(.vertical, isIn ? 2 : 0)
            .background { if isIn { RoundedRectangle(cornerRadius: 6).strokeBorder(.quietMark, lineWidth: 1) } }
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
            StatRuler(page.lines, stats: stats, others: others, outcomes: check.outcomes)
            if !check.targets.isEmpty { Text("Targets").typeRole(.rowName).foregroundStyle(.ink) }
            TargetResults(copy: check, verdict: page)
            if model.isTypedIn(check.copy) {
                HStack(spacing: Spacing.m) {
                    Button { model.router.sheet = .check(CheckRequest(editing: check.copy, in: model.game)) } label: { Text("Change").typeRole(.rowName) }
                        .accessibilityIdentifier("pokemon.copy.edit")
                    Button { Task { await model.deleteManual(check.copy) } } label: { Text("Delete").typeRole(.rowName) }
                        .accessibilityIdentifier("pokemon.copy.delete")
                }
                .buttonStyle(.outlined)
            }
            Text(legend(hasOthers: !others.isEmpty)).typeRole(.note).foregroundStyle(.inkSoft)
        }
    }

    private func legend(hasOthers: Bool) -> String {
        "Solid dot: this copy at its level for this league." + (hasOthers ? " Small dots: your other copies." : "")
            + (page.lines.contains { !$0.ticks.isEmpty } ? " Bars: what targets ask for, filled if this copy meets the whole target." : "")
    }
}

extension AppModel {
    /// Rather than imported. Only then can it be changed or deleted by itself.
    func isTypedIn(_ copy: OwnedCopy) -> Bool { data.manual.contains { $0.id == copy.id } }
}
