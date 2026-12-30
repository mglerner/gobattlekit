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
        .navigationTitle("Compare \(model.game?.species[request.species]?.name ?? "")")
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
                if let changed = facts?.changed, !changed.isEmpty {
                    facts = nil
                    problem = ("The game data of \(namesText(changed)) changed since these matchups were simulated, so they are withheld.", false)
                } else if facts == nil { problem = ("These copies cannot be compared: one is gone, or the matchups could not be read.", false) }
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
    private static let firstCount = 12

    init(facts: CompareFacts, choices: BuildChoices) {
        (self.facts, self.choices) = (facts, choices)
        let usable = facts.comparison.copies.indices.filter { !facts.comparison.copies[$0].settings.isEmpty }
        _mine = State(initialValue: usable.first ?? 0)
        _other = State(initialValue: usable.count > 1 ? .copy(usable[1]) : .rankOne)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xl) {
            VStack(alignment: .leading, spacing: Spacing.m) {
                PresetPicker(choices: choices)
                VStack(alignment: .leading, spacing: Spacing.s) {
                    ForEach(facts.copies.indices, id: \.self) { CompareCard(facts: facts, index: $0, preset: choices.preset) }
                }
            }
            differences
            AskButton(request: AskRequest(species: facts.species.id, copies: facts.copies.map(\.id.uuidString)))
            SiteLink(league: facts.league, species: facts.species, builds: facts.builds, opponents: linkOpponents,
                     copies: facts.copies.map(\.ivs), play: facts.play)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
        case .copy(let index): facts.copies[index].ivText
        case .rankOne: "the rank 1 spread, \(facts.comparison.rankOne?.copy.ivs.text ?? "")"
        }
    }

    private var differences: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text("What changes").typeRole(.section).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
            sides.padding(.vertical, -Spacing.s)
            switch result {
            case .success(let differences): list(differences)
            case .failure, nil:
                Text("There are no results for one of the two, so nothing can be compared.").typeRole(.body).foregroundStyle(.ink)
            }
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
        menu("With", facts.copies[mine].ivText, id: "compare.mine", usable.count < 2 ? [] : usable.map(Side.copy)) { side in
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
            HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                Text(lead).typeRole(.body).foregroundStyle(.inkSoft)
                Text(value).typeRole(.figure).foregroundStyle(.ink).multilineTextAlignment(.leading)
                if sides.count > 1 { Image(systemName: "chevron.up.chevron.down").imageScale(.small).foregroundStyle(.quietMark) }
            }
            .frame(minHeight: minimumTouchSize, alignment: .leading)
        }
        .disabled(sides.count < 2)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder private func list(_ differences: DiveDifferences) -> some View {
        let groups = ChangeGroup.groups(differences, preset: choices.preset)
        let better = Self.count(groups.filter(\.isGain)), worse = Self.count(groups.filter { !$0.isGain }), count = better + worse
        let total = facts.comparison.copies[mine].record(preset: choices.preset)?.total ?? 0
        let rows = groups.reduce(0) { $0 + $1.rows.count }, isCut = !showsAll && rows > Self.firstCount + 2
        if count > 0 { Score(better: better, worse: worse) }
        VStack(alignment: .leading, spacing: 2) {
            Text(count == 0 ? "Nothing: all \(total) simulated matchups end the same way."
                 : "\(count) of \(total) simulated matchups \(count == 1 ? "ends" : "end") differently.")
                .typeRole(.rowName).foregroundStyle(.ink)
                .accessibilityIdentifier("compare.summary")
            Text("Simulated, with set moves and IVs. Details below.").typeRole(.detail).foregroundStyle(.inkSoft)
        }
        ForEach(isCut ? cut(groups) : groups) { ChangeCard(group: $0) }
        if isCut {
            Button("Show all \(rows) differences") { showsAll = true }
                .buttonStyle(.inline)
                .accessibilityIdentifier("compare.all")
        }
        if !differences.notCompared.isEmpty {
            Text("Not compared, because only one of the two has results: \(differences.notCompared.joined(separator: ", ")).")
                .typeRole(.detail).foregroundStyle(.ink)
        }
        assumptions
    }

    private static func count(_ groups: [ChangeGroup]) -> Int { groups.flatMap(\.rows).reduce(0) { $0 + $1.shields.count } }

    /// The first rows of better and of worse alike, so that the short list does not flatter.
    private func cut(_ groups: [ChangeGroup]) -> [ChangeGroup] {
        [true, false].flatMap { isGain in
            var left = Self.firstCount / 2
            return groups.filter { $0.isGain == isGain }.compactMap { group in
                let rows = Array(group.rows.prefix(left))
                left -= rows.count
                return rows.isEmpty ? nil : ChangeGroup(isGain: isGain, robustness: group.robustness, rows: rows)
            }
        }
    }

    /// Never folded away: a result is only true under these.
    private var assumptions: some View {
        let date = facts.vintage.map { ", with the data of \(dateText($0.rankingsDate))" } ?? ""
        let newer = facts.isOlder ? " PvPoke's data has changed since, but not for these Pokemon and their moves." : ""
        return Text("""
            Assumes \(facts.species.name) with \(facts.moveset), whatever moves yours know, against opponents with PvPoke's moves \
            and default IVs. Up to level \(levelText(facts.league.maxLevel)), both at full HP with no energy, and no switching. \
            \(facts.play.label) play\(date).\(newer) \(ChangeGroup.key)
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

/// One copy: stats as built, rank, build and results.
private struct CompareCard: View {
    let facts: CompareFacts
    let index: Int
    let preset: BuildPreset

    var body: some View {
        let copy = facts.copies[index], result = facts.comparison.copies[index]
        VStack(alignment: .leading, spacing: Spacing.xs) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Spacing.m) { heading(copy) }
                VStack(alignment: .leading, spacing: Spacing.xs) { heading(copy) }
            }
            if let record = result.record(preset: preset) {
                Text("\(record.wins) wins, \(record.ties) \(record.ties == 1 ? "tie" : "ties"), \(record.losses) losses")
                    .typeRole(.number).foregroundStyle(.ink)
                if let spread = result.spread {
                    Text(verbatim: "Rank \(spread.rank). \(stats(spread.stats))").typeRole(.detail).foregroundStyle(.inkSoft)
                }
            } else {
                Text("Too high for \(facts.league.label) League, so there are no results.").typeRole(.detail).foregroundStyle(.ink)
            }
        }
        .card(padding: Spacing.m)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("compare.copy.\(copy.ivText)")
    }

    @ViewBuilder private func heading(_ copy: CopyVerdict) -> some View {
        Text(copy.ivText).typeRole(.figure).foregroundStyle(.ink)
        if !facts.comparison.copies[index].settings.isEmpty, let placement = facts.builds?.presets[preset]?.placement(of: copy.ivs) { BuildChip(placement: placement) }
    }

    private func stats(_ stats: StatTriple) -> String { statsText(stats) }
}

/// "Attack 92.40, Defense 137.90, HP 193"
func statsText(_ stats: StatTriple) -> String { Stat.allCases.map { "\($0.label) \($0.text($0.value(in: stats)))" }.joined(separator: ", ") }

/// A copy without results.
private struct PlainCard: View {
    let copy: CopyVerdict

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(copy.ivText).typeRole(.figure).foregroundStyle(.ink)
            if let stats = copy.stats, let rank = copy.rank {
                Text(verbatim: "Rank \(rank). \(statsText(stats.stats))").typeRole(.detail).foregroundStyle(.inkSoft)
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

/// What ends better, or worse, and rests on the same assumptions.
private struct ChangeCard: View {
    let group: ChangeGroup
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Image(systemName: group.isGain ? "arrowtriangle.up.fill" : "arrowtriangle.down").imageScale(.small).accessibilityHidden(true)
                    Text(group.isGain ? "Better" : "Worse")
                }
                .typeRole(.rowName).foregroundStyle(group.isGain ? .gain : .loss)
                Text(group.robustness.uppercasedFirst).typeRole(.detail).foregroundStyle(.inkSoft)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ForEach(group.rows) { row in
                VStack(alignment: .leading, spacing: 2) {
                    let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
                    layout {
                        Text(row.opponent).typeRole(.rowName).foregroundStyle(.ink)
                        if !type.isAccessibilitySize { Spacer(minLength: Spacing.s) }
                        Text(row.notation).typeRole(.number).foregroundStyle(.ink)
                    }
                    Text(row.sentence).typeRole(.detail).foregroundStyle(.inkSoft)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(row.spoken) \(group.robustness.uppercasedFirst).")
                .accessibilityIdentifier("compare.opponent.\(row.opponent)")
            }
        }
        .card()
    }
}

extension String {
    var uppercasedFirst: String { prefix(1).uppercased() + dropFirst() }
}
