import BattleCore
import BattleUI
import SwiftUI

/// The answer: which copy comes first and by what, and then every copy in that order or by build.
struct WhichToBuildSection: View {
    let facts: PokemonFacts
    let lineCount: Int
    let recommendation: BuildRecommendation
    let words: BuildWords
    @Bindable var choices: BuildChoices
    /// The copies picked for comparing, by id. Nil while the player is not picking.
    @Binding var picked: [String]?
    @Environment(AppModel.self) private var model
    /// Those whose row the player opened or closed, by `rowID`. The first is open to begin with.
    @State private var toggled: Set<String> = []
    @State private var showsAll = false
    /// The sections by build that are shown whole.
    @State private var wholeSections: Set<String> = []
    private static let sectionCount = 3

    private var species: Species { facts.verdict.species }
    private var league: League { facts.verdict.league }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            AnswerCard(species: species, answer: facts.answers[recommendation.preset], hasBuilds: facts.builds != nil)
            if recommendation.first != nil {
                Disclosure("What the numbers mean") { ForEach(glosses, id: \.self) { Text($0) } }
                    .padding(.horizontal, Spacing.xs).padding(.vertical, -Spacing.s)
                    .accessibilityIdentifier("pokemon.glosses")
            }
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
            if picked == nil, lineCount >= KeepList.minimumCount {
                RouteLink(route: .keep(species.id)) { Label("Which to keep", systemImage: "tray.full").frame(maxWidth: .infinity) }
                    .buttonStyle(.outlined)
                    .accessibilityIdentifier("pokemon.keep")
            }
            if !recommendation.verdicts.isEmpty { copies }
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

    /// Of what the page shows.
    private var glosses: [String] {
        (recommendation.mode == .score ? [Gloss.score, Gloss.scoreRank] : []) + [Gloss.ivRank] + (facts.builds == nil ? [] : [Gloss.builds])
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
        } else if recommendation.mode == .wins {
            Text(Gloss.winsOnly).typeRole(.detail).foregroundStyle(.ink).card(padding: Spacing.m).accessibilityIdentifier("pokemon.winsonly")
        }
    }

    // MARK: The list

    private var isByBuild: Bool { choices.order == .build && canOrder && picked == nil }
    /// There is something to order, and another way to.
    private var canOrder: Bool { facts.builds != nil && recommendation.mode != .ivRank && recommendation.usableCount > 1 }

    @ViewBuilder private var copies: some View {
        let all = recommendation.verdicts, isPicking = picked != nil
        VStack(alignment: .leading, spacing: Spacing.s) {
            if !isPicking && canCompare { compareButtons }
            GroupHeader("Your copies", count: all.count, note: words.tooHighNote).padding(.top, -Spacing.s)
            if facts.builds != nil { PresetPicker(choices: choices) }
            if canOrder && !isPicking { OrderPicker(choices: choices, mode: recommendation.mode) }
            if isByBuild { byBuild } else {
                let shown = showsAll || isPicking ? all : recommendation.shortList
                rows(shown)
                if shown.count < all.count {
                    Button("Show all \(all.count) copies") { showsAll = true }
                        .buttonStyle(.inline)
                        .accessibilityIdentifier("pokemon.copies.all")
                }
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

    /// - Parameters:
    ///   - shown: In order. One that has the IVs of the one before it says only that.
    ///   - section: The build that they are listed under. A copy can be under several, each time with a row of its own.
    @ViewBuilder private func rows(_ shown: [BuildRecommendation.Verdict], in section: CopySection? = nil) -> some View {
        // Hundreds are made only when they come on screen. Fewer are all there at once, so that VoiceOver finds them.
        if shown.count > 30 {
            LazyVStack(alignment: .leading, spacing: Spacing.s) { each(shown, section) }
        } else {
            each(shown, section)
        }
    }

    private func rowID(_ verdict: BuildRecommendation.Verdict, _ section: CopySection?) -> String { (section.map { $0.id + " " } ?? "") + verdict.id }

    private func each(_ shown: [BuildRecommendation.Verdict], _ section: CopySection?) -> some View {
        // The first copy is open where it is listed first.
        let sections = facts.sections[recommendation.preset] ?? [], first = recommendation.verdicts.first
        let opens = section == nil || section?.id == sections.first { $0.copies.contains { $0.id == first?.id } }?.id
        return ForEach(Array(shown.enumerated()), id: \.element.id) { index, verdict in
            let id = rowID(verdict, section)
            let isSame = index > 0 && verdict.place != nil && shown[index - 1].copy.ivs == verdict.copy.ivs && picked == nil
            CopyRow(verdict: verdict, check: facts.checks[verdict.id], words: words, missing: facts.missing, page: facts.verdict,
                    spread: facts.ranking.spreads[verdict.copy.ivs], isSame: isSame,
                    isOpen: toggled.contains(id) != (opens && verdict.id == first?.id), pick: pick(verdict)) {
                if picked != nil { toggle(verdict) } else { toggled.formSymmetricDifference([id]) }
            }
            .contextMenu {
                if canCompare, verdict.place != nil, recommendation.verdicts.count > 1 {
                    Button("Compare this copy", systemImage: "square.split.2x1") { picked = [verdict.id] }
                }
            }
        }
    }

    /// Every build, also one that no copy is in, and then the others.
    @ViewBuilder private var byBuild: some View {
        ForEach(facts.sections[recommendation.preset] ?? []) { section in
            let count = section.copies.count, isWhole = count <= Self.sectionCount + 1 || wholeSections.contains(section.id)
            GroupHeader(section.title + (count == 0 ? "" : ": \(count) \(count == 1 ? "copy" : "copies")"), note: [count == 0 ? "None of your copies." : nil, section.promise].compactMap(\.self).joined(separator: " "))
                .padding(.top, -Spacing.s)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("pokemon.section.\(section.title)")
            rows(isWhole ? section.copies : Array(section.copies.prefix(Self.sectionCount)), in: section)
            if !isWhole {
                Button("Show all \(count)") { wholeSections.insert(section.id) }
                    .buttonStyle(.inline)
                    .accessibilityLabel("Show all \(count) copies: \(section.title)")
            }
        }
        let high = recommendation.verdicts.filter { $0.place == nil }
        if !high.isEmpty {
            GroupHeader("Too high", count: high.count, note: "Not in this order.").padding(.top, -Spacing.s)
            rows(high)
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
        // Two with the same IVs would show no difference.
        let pair = [usable[0], usable.first { $0.copy.ivs != usable[0].copy.ivs }].compactMap(\.self)
        VStack(alignment: .leading, spacing: 0) {
            RouteLink(route: .compare(CompareRequest(species: species.id, copies: pair.map(\.id)))) {
                Text(pair.count == 1 ? "Compare \(usable.count == 1 ? "it" : usable[0].copy.ivs.text) with IV rank 1" : "Compare \(pair[0].copy.ivs.text) with \(pair[1].copy.ivs.text)")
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
            if let note = levelNote { Text(note) }
            let costs = CostNotes.all(recommendation, facts.verdict, typedIn: Set(model.data.manual.map(\.id.uuidString)))
            if !costs.isEmpty { Text(costs.joined(separator: " ")) }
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
        VStack(alignment: .leading, spacing: Spacing.m) {
            // At the largest sizes the first screen is for the answer.
            if !type.isAccessibilitySize { TypeChips(types: species.types) }
            title
            if let answer, !answer.rows.isEmpty { AnswerRows(rows: answer.rows) }
            if let targets = answer?.targets {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                    if !type.isAccessibilitySize { Image(systemName: "scope").foregroundStyle(.gold) }
                    Text(targets.tidy)
                }
                .typeRole(.rowName)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(targets)
                .accessibilityIdentifier("pokemon.answer.targets")
            }
            if type.isAccessibilitySize { TypeChips(types: species.types) }
        }
        .heroCard(.hero(species.types), symbol: species.types.first?.symbol)
    }

    private var title: some View {
        let none = species.noCopies, details = answer?.details ?? [none.detail + (hasBuilds ? " The builds below say what to look for." : "")]
        return VStack(alignment: .leading, spacing: Spacing.xs) {
            if let eyebrow = answer?.eyebrow { Text(eyebrow.tidy).typeRole(.chip) }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Spacing.m) { headline(none.headline, lines: 1) }
                VStack(alignment: .leading, spacing: Spacing.s) { headline(none.headline, lines: nil) }
            }
            if !details.isEmpty { Text(details.joined(separator: " ").tidy).typeRole(.body).padding(.top, Spacing.s) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(answer?.spokenTitle ?? "\(none.headline). \(details[0])")
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("pokemon.answer")
    }

    @ViewBuilder private func headline(_ none: String, lines: Int?) -> some View {
        Text((answer?.headline ?? none).tidy).typeRole(.hero).lineLimit(lines)
        if let chip = answer?.placement?.chip { BuildChip(text: chip, isOnHero: true) }
    }
}

/// The facts of the card: a quiet label, and its value beside it or, in large text, under it.
private struct AnswerRows: View {
    let rows: [BuildAnswer.Row]
    @Environment(\.dynamicTypeSize) private var type
    /// Of the longest label, "Other shields".
    @ScaledMetric(relativeTo: .footnote) private var labelWidth = 88.0

    var body: some View {
        let isStacked = type >= .xxLarge
        VStack(alignment: .leading, spacing: isStacked ? Spacing.m : 6) {
            ForEach(rows) { row in
                let layout = isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.s))
                layout {
                    Text(row.label).typeRole(.note).frame(width: isStacked ? nil : labelWidth, alignment: .leading)
                    Text(row.value.tidy).typeRole(.number)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.spoken)
                .accessibilityIdentifier("pokemon.answer.\(row.kind.rawValue)")
            }
        }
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

/// The copies by what they are ranked by, or by build.
private struct OrderPicker: View {
    @Bindable var choices: BuildChoices
    let mode: BuildRecommendation.Mode
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let picker = Picker("Order of the copies", selection: $choices.order) {
            Text(mode == .score ? "Score" : "Wins").tag(BuildChoices.Order.rank)
            Text("Build").tag(BuildChoices.Order.build)
        }
        .accessibilityIdentifier("pokemon.order")
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("Order").typeRole(.chip).foregroundStyle(.inkSoft).padding(.horizontal, Spacing.xs).accessibilityHidden(true)  // the picker says it
            if type.isAccessibilitySize {
                picker.pickerStyle(.menu).labelsHidden().padding(.leading, -Spacing.m).frame(minHeight: minimumTouchSize)
            } else {
                picker.pickerStyle(.segmented)
            }
        }
    }
}

/// One copy: its place, the build it is in, its two ranks, its wins, which targets it meets, and what it takes to use it.
private struct CopyRow: View {
    @Environment(AppModel.self) private var model
    enum Pick { case off, open, picked, unavailable }

    let verdict: BuildRecommendation.Verdict
    let check: CopyVerdict?
    let words: BuildWords
    let missing: MissingWins?
    let page: SpeciesVerdict
    let spread: SpreadFacts?
    /// It has the IVs of the row above, which has said all but what it takes.
    let isSame: Bool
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
                        if let check { Text(check.nowLine).typeRole(.number).foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true) }
                        if check?.isCorrected == true { CorrectedMark() }
                        if !isSame {
                            ranks
                            wins
                            targets
                        }
                        Text(facts).typeRole(.detail).foregroundStyle(.inkSoft)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // In the corner, so that the text below has the whole width.
                .overlay(alignment: .topTrailing) {
                    if pick == .off, canOpen {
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
            .allowsHitTesting(pick == .off ? canOpen : pick != .unavailable)  // `disabled` would dim the text
            .accessibilityElement(children: .combine)
            .accessibilityValue(spokenState)
            .accessibilityAddTraits(pick == .picked ? .isSelected : [])
            .accessibilityIdentifier("pokemon.copy.\(verdict.copy.ivs.text)")

            if pick == .off, isOpen, let check {
                if let stats = check.stats {
                    CopyDetails(check: check, stats: stats.stats, page: page, spread: spread, preset: words.preset, note: note)
                } else if canOpen {
                    Divider()
                    CorrectionButton(copy: check.copy)
                }
            }
        }
        .card(padding: Spacing.m)
        .overlay {
            if pick == .picked { RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(.brand, lineWidth: 2) }
        }
    }

    /// One that is too high has nothing more to say, but can be corrected.
    private var canOpen: Bool { check?.stats != nil || check.flatMap { model.opposite(of: $0.copy) } != nil }

    private var spokenState: String {
        switch pick {
        case .off: !canOpen ? "" : isOpen ? "Open" : "Closed"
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

    /// The IVs, and the build they are in.
    @ViewBuilder private var heading: some View {
        if isSame {
            Text("Same IVs").typeRole(.rowName).foregroundStyle(.ink).accessibilityLabel("\(verdict.copy.ivs.text), the same IVs")
        } else {
            Text(verdict.copy.ivs.text).typeRole(.figure).foregroundStyle(.ink)
            if verdict.place != nil, let chip = verdict.placement?.chip { BuildChip(text: chip) }
        }
    }

    /// Its two places among all IV spreads, side by side: by average score, and by stats as Poke Genie gives it.
    @ViewBuilder private var ranks: some View {
        if let rank = verdict.rank, verdict.place != nil {
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s)) : AnyLayout(HStackLayout(spacing: Spacing.s))
            layout {
                if let score = verdict.score { RankTile(label: "Score rank", rank: score.rank, aside: "\(score.mean.text) avg") }
                RankTile(label: "IV rank", rank: rank)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 2)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel((verdict.score.map { "Score rank \($0.rank), average score \($0.mean.text). " } ?? "") + "IV rank \(rank), of 4096.")
        }
    }

    @ViewBuilder private var wins: some View {
        if let text = words.winsText(verdict) {
            Text(text).typeRole(.number).foregroundStyle(.ink)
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

    /// What only the open row says: "Not in a build. Ties 5 battles."
    private var note: String? {
        let ties = verdict.record?.ties ?? 0
        let parts = [verdict.place == nil ? nil : verdict.placement?.note, ties > 0 ? "Ties \(ties) \(ties == 1 ? "battle" : "battles")." : nil].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    /// "Level 11 to 25, for 1499 CP: 64,000 stardust and 64 candy."
    private var facts: String {
        var parts: [String] = []
        if let check, model.isTypedIn(check.copy) { parts.append("Typed in.") }
        if verdict.reasons.contains(.tied), !isSame { parts.append("Tied.") }
        parts += [words.text(.tooHighForLeague, about: verdict) ?? words.cost(verdict)].compactMap(\.self)
        if let note = check?.bestBuddyNote, check?.targets.isEmpty == false { parts.append("Targets: " + note.lowercasedFirst) }
        return parts.joined(separator: " ")
    }
}

/// "#212" under what it is the place by.
struct RankTile: View {
    let label: String
    let rank: Int
    /// What it is the place of.
    var aside: String?
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).typeRole(.chip).foregroundStyle(.inkSoft)
            // Side by side, so that the tiles of all rows look the same.
            let layout = type >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 4))
            layout {
                Text(verbatim: "#\(rank)").typeRole(.figure).foregroundStyle(.ink).fixedSize()
                if let aside { Text(aside).typeRole(.note).foregroundStyle(.inkSoft).lineLimit(1).minimumScaleFactor(0.75) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(.well, in: .rect(cornerRadius: Radius.tile, style: .continuous))
    }
}

/// The builds that a spread is in. No mark, because it is not a target met.
struct BuildChip: View {
    /// "Build 1, 3"
    let text: String
    /// White on the card's color.
    var isOnHero = false

    var body: some View {
        Text(text).typeRole(.chip).fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(isOnHero ? Color(white: 0.1) : .onBrand)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(isOnHero ? .white : .brand, in: .rect(cornerRadius: Radius.tile, style: .continuous))  // a capsule cuts into two lines of large text
    }
}

/// An open copy: its stats against the floors, and every target with its result.
private struct CopyDetails: View {
    @Environment(AppModel.self) private var model
    let check: CopyVerdict
    let stats: StatTriple
    let page: SpeciesVerdict
    let spread: SpreadFacts?
    let preset: BuildPreset
    /// "Not in a build. Ties 5 battles."
    let note: String?

    var body: some View {
        let others = page.copies.filter { $0.id != check.id }.compactMap { $0.stats?.stats }
        VStack(alignment: .leading, spacing: Spacing.m) {
            Divider()
            if let note { Text(note).typeRole(.detail).foregroundStyle(.ink) }
            if let spread, !spread.averages.isEmpty { ScoreByShields(spread: spread, preset: preset) }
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
            CorrectionButton(copy: check.copy)
            Text(legend(hasOthers: !others.isEmpty)).typeRole(.note).foregroundStyle(.inkSoft)
        }
    }

    private func legend(hasOthers: Bool) -> String {
        "Large dot: this copy at its level for this league." + (hasOthers ? " Small dots: your other copies." : "")
            + (page.lines.contains { !$0.ticks.isEmpty } ? " Bars above the line: what targets ask for, filled if this copy meets the whole target." : "")
    }
}

/// The average score for every number of shields, and over those that each preset counts.
private struct ScoreByShields: View {
    let spread: SpreadFacts
    let preset: BuildPreset
    @Environment(\.dynamicTypeSize) private var type
    private static let counts = [0, 1, 2]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text("Average score by shields").typeRole(.rowName).foregroundStyle(.ink)
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                GridRow {
                    Text(type.isAccessibilitySize ? "" : "You").frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(Self.counts, id: \.self) { Text(type.isAccessibilitySize ? "v\($0)" : "Opponent \($0)").lineLimit(1).minimumScaleFactor(0.7) }
                }
                .typeRole(.chip).foregroundStyle(.inkSoft).accessibilityHidden(true)
                ForEach(Self.counts, id: \.self) { own in
                    GridRow {
                        Text(type.isAccessibilitySize ? "\(own)" : own == 1 ? "1 shield" : "\(own) shields").typeRole(.chip).foregroundStyle(.inkSoft)
                            .frame(maxWidth: .infinity, alignment: .leading).accessibilityHidden(true)
                        ForEach(Self.counts, id: \.self) { cell(DiveShields(own: own, opponent: $0)) }
                    }
                }
            }
            if preset != .allShields { Text("Filled: counted with \(preset.label.lowercased()).").typeRole(.note).foregroundStyle(.inkSoft) }
            VStack(alignment: .leading, spacing: 4) {
                ForEach([preset] + BuildPreset.allCases.filter { $0 != preset }, id: \.self) { line($0) }
            }
        }
    }

    @ViewBuilder private func cell(_ shields: DiveShields) -> some View {
        let isCounted = preset.counts(shields), value = spread.averages[shields].map { $0.value.formatted(.number.precision(.fractionLength(0))) } ?? "-"
        Text(value).typeRole(isCounted ? .number : .detail).foregroundStyle(isCounted ? .ink : .inkSoft).lineLimit(1).minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, minHeight: 34)
            .background(isCounted ? Color.well : .clear, in: .rect(cornerRadius: Radius.tile, style: .continuous))
            .accessibilityLabel("\(shields.own) \(shields.own == 1 ? "shield" : "shields") against \(shields.opponent): \(value)\(isCounted ? ", counted" : "")")
    }

    @ViewBuilder private func line(_ each: BuildPreset) -> some View {
        if let score = spread.scores[each] {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "checkmark").font(.footnote.bold()).foregroundStyle(.brand).opacity(each == preset ? 1 : 0)
                Text(verbatim: "\(each.label): \(score.mean.text), #\(score.rank) of 4096").typeRole(each == preset ? .number : .detail).foregroundStyle(.ink)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(each.label): average \(score.mean.text), score rank \(score.rank) of 4096\(each == preset ? ", chosen" : "")")
        }
    }
}

extension AppModel {
    /// Rather than imported. Only then can it be changed or deleted by itself.
    func isTypedIn(_ copy: OwnedCopy) -> Bool { data.manual.contains { $0.id == copy.id } }
}
