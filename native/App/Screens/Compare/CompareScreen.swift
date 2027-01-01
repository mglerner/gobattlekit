import BattleCore
import BattleUI
import SwiftUI

/// Which copies of which species: each by its id or, in a launch argument, by its IVs.
struct CompareRequest: Hashable {
    let species: SpeciesID
    /// One to six. One is compared with the rank 1 spread.
    let copies: [String]

    init(species: SpeciesID, copies: [String]) { (self.species, self.copies) = (species, copies) }

    /// "medicham:7/15/13,9/15/10"
    init?(_ text: String) {
        let parts = text.split(separator: ":").map(String.init)
        guard parts.count == 2 else { return nil }
        let copies = parts[1].split(separator: ",").map(String.init)
        guard (1...DiveComparison.maxCopies).contains(copies.count) else { return nil }
        self.init(species: SpeciesID(rawValue: parts[0]), copies: copies)
    }
}

/// The player's copies against each other: only what differs, and how sure that is.
struct CompareScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dives) private var dives
    let request: CompareRequest
    @State private var facts: CompareFacts?
    @State private var problem: Problem?
    @State private var attempt = 0
    @State private var scroll = ScrollPosition()

    private struct Problem {
        let text: String
        let canRetry: Bool
        /// What is known of them all the same.
        let copies: [CopyVerdict]
    }
    private struct Work: Hashable {
        let question: AnyHashable
        let attempt: Int
    }

    var body: some View {
        ScrollView {
            if let facts {
                ComparePage(facts: facts, choices: .shared).padding(Spacing.l)
            } else if let problem {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    ForEach(problem.copies) { PlainCard(copy: $0) }
                    VStack(alignment: .leading, spacing: Spacing.m) {
                        HatchBand()
                        Text(problem.text).typeRole(.body).foregroundStyle(.ink).accessibilityIdentifier("compare.problem")
                        if problem.canRetry {
                            Button("Try again") { attempt += 1 }.buttonStyle(.solid).accessibilityIdentifier("compare.retry")
                        }
                    }
                    .card()
                }
                .padding(Spacing.l)
            }
        }
        .screenBackground(model.game?.species[request.species]?.types.first?.fill ?? .brand)
        .scrollPosition($scroll)
        .navigationTitle("Compare")
        .navigationBarTitleDisplayMode(.inline)
        .holdsReadiness(while: facts == nil && problem == nil)
        .task(id: Work(question: AnyHashable(model.questionKey), attempt: attempt)) { await load() }
        .accessibilityIdentifier("compare")
    }

    private func load() async {
        guard let question = model.question(about: request.species) else { return }
        let species = question.species[request.species]?.name ?? ""
        let builds = await BuildDesk.shared.builds(for: request.species, in: question.league)
        for await state in dives.dive(for: request.species, in: question.league, builds: builds) {
            var facts: CompareFacts?, problem: (text: String, canRetry: Bool)?
            switch state {
            case .missing(let reason): problem = (reason.comparison(species: species, league: question.league), reason.canRetry)
            case .ready(let dive):
                facts = await BuildDesk.shared.compare(request, question, dive, play: model.data.preferences.play)
                if let old = facts, !old.changed.isEmpty {
                    facts = nil
                    let date = old.vintage == nil ? nil : old.builds?.simulatedDate.map(dateText)
                    problem = (MissingWins.changedText(namesText(old.changed), since: date), false)
                } else if facts == nil { problem = ("These copies cannot be compared: one is gone, or the battle results could not be read.", false) }
            }
            let copies = problem == nil ? [] : await model.verdict(for: request.species)?.copies ?? []
            guard !Task.isCancelled else { return }
            self.facts = facts
            self.problem = problem.map { problem in
                Problem(text: problem.text, canRetry: problem.canRetry,
                        copies: copies.filter { request.copies.contains($0.id.uuidString) || request.copies.contains($0.ivText) })
            }
        }
        #if DEBUG
        Harness.scroll($scroll)
        #endif
    }
}

private struct ComparePage: View {
    enum Side: Hashable { case copy(Int), rankOne }

    let facts: CompareFacts
    @Bindable var choices: BuildChoices
    /// "What changes with `mine` instead of `other`."
    @State private var mine: Int
    @State private var other: Side
    @State private var showsAll = false
    @Environment(\.dynamicTypeSize) private var type
    private static let firstCount = 12

    init(facts: CompareFacts, choices: BuildChoices) {
        (self.facts, self.choices) = (facts, choices)
        let usable = facts.comparison.copies.indices.filter { !facts.comparison.copies[$0].settings.isEmpty }
        _mine = State(initialValue: usable.first ?? 0)
        _other = State(initialValue: usable.count > 1 ? .copy(usable[1]) : .rankOne)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            HStack(spacing: Spacing.m) {
                if !type.isAccessibilitySize { TypeTile(facts.species.types) }
                Text(facts.species.name).typeRole(.hero).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
            }
            if let changed = facts.changedOpponents { Text(changed.sentence).typeRole(.detail).foregroundStyle(.ink).accessibilityIdentifier("compare.changedopponents") }
            PresetPicker(choices: choices)
            differences
            assumptions
            AskButton(request: AskRequest(species: facts.species.id, copies: facts.copies.map(\.id.uuidString)))
            SiteLink(league: facts.league, species: facts.species, builds: facts.builds, opponents: linkOpponents,
                     copies: facts.copies.map(\.ivs), play: facts.play)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var table: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            if !CopyRow.isStacked(type) {
                HStack(spacing: Spacing.s) {
                    Text("Your copies").frame(maxWidth: .infinity, alignment: .leading)
                    StatCells(texts: Stat.allCases.map(\.shortLabel))
                }
                .typeRole(.chip).foregroundStyle(.inkSoft).accessibilityHidden(true)
            }
            ForEach(facts.copies.indices, id: \.self) { index in
                if index > 0 { Divider() }
                CopyRow(facts: facts, index: index, preset: choices.preset)
            }
        }
        .card()
    }

    // MARK: Differences

    private var result: Result<DiveDifferences, DiveMismatch>? {
        let copies = facts.comparison.copies
        guard copies.indices.contains(mine) else { return nil }
        let from: DiveCopyResult? = switch other {
        case .copy(let index): copies[index]
        case .rankOne: facts.comparison.rankOne
        }
        guard let from else { return nil }
        do { return .success(try from.differences(to: copies[mine])) } catch { return .failure(error) }
    }

    private func name(_ side: Side) -> String {
        switch side {
        case .copy(let index): facts.copies[index].copy.pokemon.ivsNow
        case .rankOne: "IV rank 1, \(facts.comparison.rankOne?.copy.ivs.text ?? "")"
        }
    }

    @ViewBuilder private var differences: some View {
        sides.padding(.vertical, -Spacing.s)
        switch result {
        case .success(let differences): list(differences)
        case .failure, nil:
            Text("There are no results for one of the two, so nothing can be compared.").typeRole(.body).foregroundStyle(.ink)
            table
        }
    }

    /// "With 7/15/13 instead of 9/15/10", each of which is a menu when there is a choice.
    private var sides: some View {
        let usable = facts.comparison.copies.indices.filter { !facts.comparison.copies[$0].settings.isEmpty }
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.s) { menus(usable) }
            VStack(alignment: .leading, spacing: 0) { menus(usable) }
        }
    }

    @ViewBuilder private func menus(_ usable: [Int]) -> some View {
        menu("With", name(.copy(mine)), id: "compare.mine", usable.count < 2 ? [] : usable.map(Side.copy)) { side in
            guard case .copy(let index) = side else { return }
            if other == side { other = .copy(mine) }
            mine = index
        }
        menu("instead of", name(other), id: "compare.baseline", usable.filter { $0 != mine }.map(Side.copy) + [.rankOne]) { other = $0 }
    }

    private func menu(_ lead: String, _ value: String, id: String, _ sides: [Side], choose: @escaping (Side) -> Void) -> some View {
        Menu {
            ForEach(sides, id: \.self) { side in Button(name(side).uppercasedFirst) { showsAll = false; choose(side) } }
        } label: {
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.s))
            layout {
                Text(lead).typeRole(.body).foregroundStyle(.inkSoft).fixedSize()
                HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                    Text(value).typeRole(.figure).foregroundStyle(.ink).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: !value.contains(" "), vertical: true)  // IVs never break across lines
                    if sides.count > 1 { Image(systemName: "chevron.up.chevron.down").imageScale(.small).foregroundStyle(.quietMark) }
                }
            }
            .frame(minHeight: minimumTouchSize, alignment: .leading)
        }
        .disabled(sides.count < 2)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder private func list(_ differences: DiveDifferences) -> some View {
        let changes = OpponentChange.all(ChangeGroup.groups(differences, preset: choices.preset))
        let gains = changes.filter(\.isGain), losses = changes.filter { !$0.isGain }
        let better = gains.reduce(0) { $0 + $1.count }, worse = losses.reduce(0) { $0 + $1.count }, count = better + worse
        let total = facts.comparison.copies[mine].record(preset: choices.preset)?.total ?? 0
        // As many of better as of worse, so that the short list does not flatter.
        let isCut = !showsAll && changes.count > Self.firstCount + 2
        if count > 0 { Score(better: better, worse: worse) }
        VStack(alignment: .leading, spacing: 2) {
            Text(count == 0 ? "Nothing changes: all \(total) simulated battles end the same way."
                 : "\(count) of \(total) simulated battles \(count == 1 ? "ends" : "end") differently.")
                .typeRole(.rowName).foregroundStyle(.ink)
                .accessibilityIdentifier("compare.summary")
            if count > 0 { Text(ChangeGroup.key).typeRole(.detail).foregroundStyle(.inkSoft) }
        }
        table
        if !gains.isEmpty { ChangeCard(changes: isCut ? Array(gains.prefix(Self.firstCount / 2)) : gains, isGain: true, of: gains.count) }
        if !losses.isEmpty { ChangeCard(changes: isCut ? Array(losses.prefix(Self.firstCount / 2)) : losses, isGain: false, of: losses.count) }
        if isCut {
            Button("Show all \(count) differences") { showsAll = true }
                .buttonStyle(.inline)
                .accessibilityIdentifier("compare.all")
        }
        if !differences.notCompared.isEmpty {
            Text("Not compared, because only one of the two has results: \(differences.notCompared.joined(separator: ", ")).")
                .typeRole(.detail).foregroundStyle(.ink)
        }
    }

    /// Never folded away: a result is only true under these.
    private var assumptions: some View {
        // Only if the battles are those of the builds is it their date.
        let date = facts.vintage == nil ? "" : facts.builds?.simulatedDate.map { ", simulated \(dateText($0))" } ?? ""
        let newer = !facts.isOlder ? "" : " " + (facts.changedOpponents?.namesText ?? "PvPoke's data has changed since, but not for these Pokemon and their moves.")
        return Text("""
            Assumes \(facts.species.name) with \(facts.moveset), even if yours knows others. Opponents: PvPoke's moves and default IVs. \
            Full HP, no energy, no switching, level \(levelText(facts.league.maxLevel)) at most. \
            \(facts.play.label) battle AI\(date).\(newer)
            """)
            .typeRole(.note).foregroundStyle(.inkSoft)
            .accessibilityIdentifier("compare.assumptions")
    }

    /// Those that the copies differ against come first, because the link only takes some.
    private var linkOpponents: [MetaExplorerLink.Pokemon] {
        var changed: Set<String> = []
        if case .success(let differences) = result { changed = Set(differences.changes.map(\.matchup.opponent)) }
        return (facts.opponents.filter { changed.contains($0.name) } + facts.opponents.filter { !changed.contains($0.name) })
            .map { .init(species: $0.species, isShadow: $0.isShadow) }
    }
}

/// Three columns of the same width in every row.
private struct StatCells: View {
    let texts: [String]
    @ScaledMetric private var width = 62.0

    var body: some View {
        HStack(spacing: 0) { ForEach(texts.indices, id: \.self) { Text(texts[$0]).lineLimit(1).frame(width: $0 == 2 ? width * 0.72 : width, alignment: .trailing) } }
    }
}

/// One copy: stats as built, rank, build and results.
private struct CopyRow: View {
    let facts: CompareFacts
    let index: Int
    let preset: BuildPreset
    @Environment(\.dynamicTypeSize) private var type

    /// Where the columns do not fit.
    static func isStacked(_ type: DynamicTypeSize) -> Bool { type >= .xxLarge }

    var body: some View {
        let copy = facts.copies[index], result = facts.comparison.copies[index], record = result.record(preset: preset), spread = result.spread
        let placement = result.settings.isEmpty ? nil : facts.builds?.presets[preset]?.placement(of: copy.ivs)
        let wins = record.map { "\($0.wins) wins, \($0.ties) \($0.ties == 1 ? "tie" : "ties"), \($0.losses) losses" }
        let tooHigh = "Too high for \(facts.league.label) League, so there are no results."
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                Text(copy.ivText).typeRole(.figure).foregroundStyle(.ink).frame(maxWidth: .infinity, alignment: .leading)
                if let spread, record != nil, !Self.isStacked(type) {
                    StatCells(texts: Stat.allCases.map { $0.text($0.value(in: spread.stats)) }).typeRole(.number).foregroundStyle(.ink)
                }
            }
            Text(copy.nowLine).typeRole(.detail).foregroundStyle(.inkSoft)
            Text(wins ?? tooHigh).typeRole(.rowName).foregroundStyle(.ink)
            if let spread, record != nil {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Spacing.s) { detail(spread.rank, placement) }
                    VStack(alignment: .leading, spacing: Spacing.xs) { detail(spread.rank, placement) }
                }
                if Self.isStacked(type) { Text(verbatim: statsText(spread.stats)).typeRole(.detail).foregroundStyle(.inkSoft) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([copy.ivText, copy.nowLine, placement?.chip.map { "In \($0)" }, wins ?? tooHigh, record == nil ? nil : spread.map { "IV rank \($0.rank). \(statsText($0.stats))" }]
            .compactMap(\.self).joined(separator: ". "))
        .accessibilityIdentifier("compare.copy.\(copy.ivText)")
    }

    @ViewBuilder private func detail(_ rank: Int, _ placement: BuildPlacement?) -> some View {
        if let chip = placement?.chip { BuildChip(text: chip) }
        Text(verbatim: "IV rank \(rank)").typeRole(.detail).foregroundStyle(.inkSoft)
    }
}

/// "Attack 92.40, Defense 137.90, HP 193"
func statsText(_ stats: StatTriple) -> String { Stat.allCases.map { "\($0.label) \($0.text($0.value(in: stats)))" }.joined(separator: ", ") }

/// A copy without results.
private struct PlainCard: View {
    let copy: CopyVerdict

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(copy.ivText).typeRole(.figure).foregroundStyle(.ink)
            Text(copy.nowLine).typeRole(.detail).foregroundStyle(.ink)
            if let stats = copy.stats, let rank = copy.rank {
                Text(verbatim: "IV rank \(rank). \(statsText(stats.stats))").typeRole(.detail).foregroundStyle(.inkSoft)
            } else {
                Text(copy.headline).typeRole(.detail).foregroundStyle(.ink)
            }
        }
        .card(padding: Spacing.m)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("compare.copy.\(copy.ivText)")
    }
}

/// How many matchups end better and how many worse. Better is a filled shape and worse a hollow one.
private struct Score: View {
    let better, worse: Int
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Spacing.s)) : AnyLayout(HStackLayout(spacing: Spacing.s))
        layout {
            tile(better, "better", "arrowtriangle.up.fill").foregroundStyle(.onGain)
                .background(.gain, in: .rect(cornerRadius: Radius.card, style: .continuous))
            tile(worse, "worse", "arrowtriangle.down").foregroundStyle(.loss)
                .background(.card, in: .rect(cornerRadius: Radius.card, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(.loss, lineWidth: 2.5) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("compare.score")
    }

    private func tile(_ count: Int, _ word: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(count)").typeRole(.display)
            HStack(spacing: 6) {
                Image(systemName: symbol).imageScale(.small).accessibilityHidden(true)
                Text(word)
            }
            .typeRole(.rowName)
        }
        .padding(.horizontal, Spacing.l).padding(.vertical, Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What ends better, or worse, by opponent. How sure that is stands over the list if it is the same for all, else with each.
private struct ChangeCard: View {
    let changes: [OpponentChange]
    let isGain: Bool
    /// How many opponents there are in all.
    let count: Int
    @Environment(\.dynamicTypeSize) private var type

    init(changes: [OpponentChange], isGain: Bool, of count: Int) { (self.changes, self.isGain, self.count) = (changes, isGain, count) }

    var body: some View {
        let kinds = Set(changes.flatMap(\.lines).map(\.robustness)), shared = kinds.count == 1 ? kinds.first : nil
        VStack(alignment: .leading, spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Image(systemName: isGain ? "arrowtriangle.up.fill" : "arrowtriangle.down").imageScale(.small).accessibilityHidden(true)
                    Text("\(isGain ? "Better" : "Worse") against \(changes.count < count ? "\(changes.count) of " : "")\(count) \(count == 1 ? "opponent" : "opponents")")
                }
                .typeRole(.rowName).foregroundStyle(isGain ? .gain : .loss)
                if let shared { Text(shared).typeRole(.detail).foregroundStyle(.inkSoft) }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ForEach(changes) { change in
                VStack(alignment: .leading, spacing: 3) {
                    Text(change.opponent).typeRole(.rowName).foregroundStyle(.ink)
                    ForEach(change.lines, id: \.self) { line in
                        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
                        layout {
                            Text(line.sentence).typeRole(.detail).foregroundStyle(.ink)
                            if !type.isAccessibilitySize { Spacer(minLength: Spacing.s) }
                            Text(line.notation).typeRole(.number).foregroundStyle(.ink).multilineTextAlignment(type.isAccessibilitySize ? .leading : .trailing)
                        }
                        if shared == nil { Text(line.robustness).typeRole(.note).foregroundStyle(.inkSoft) }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(change.spoken)
                .accessibilityIdentifier("compare.opponent.\(change.opponent)")
            }
        }
        .card()
    }
}

extension String {
    var uppercasedFirst: String { prefix(1).uppercased() + dropFirst() }
}
