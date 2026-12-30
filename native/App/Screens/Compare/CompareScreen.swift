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
    @State private var problem: String?
    @State private var scroll = ScrollPosition()

    var body: some View {
        ScrollView {
            if let facts {
                ComparePage(facts: facts, choices: .shared).padding(Spacing.l)
            } else if let problem {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Hatch().stroke(.quietMark, lineWidth: 1).frame(height: 10).clipped().accessibilityHidden(true)
                    Text(problem).typeRole(.body).foregroundStyle(.ink).accessibilityIdentifier("compare.problem")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Spacing.l)
            }
        }
        .scrollPosition($scroll)
        .navigationTitle(request.copies.count > 1 ? "Compare copies" : "Compare")
        .navigationBarTitleDisplayMode(.inline)
        .holdsReadiness(while: facts == nil && problem == nil)
        .task(id: model.questionKey) { await load() }
        .accessibilityIdentifier("compare")
    }

    private func load() async {
        guard let question = model.question(about: request.species) else { return }
        let species = question.species[request.species]?.name ?? ""
        let builds = await BuildDesk.shared.builds(for: request.species, in: question.league)
        for await state in dives.dive(for: request.species, in: question.league, builds: builds) {
            var facts: CompareFacts?, problem: String?
            switch state {
            case .missing(let reason): problem = reason.sentence(species: species, league: question.league)
            case .ready(let dive):
                facts = await BuildDesk.shared.compare(request, question, dive, play: model.data.preferences.play)
                if let changed = facts?.changed, !changed.isEmpty {
                    facts = nil
                    problem = "The game data of \(namesText(changed)) changed since these matchups were simulated, so they are withheld."
                } else if facts == nil { problem = "These copies cannot be compared: one is gone, or the matchups could not be read." }
            }
            guard !Task.isCancelled else { return }
            (self.facts, self.problem) = (facts, problem)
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
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(facts.copies.indices, id: \.self) { index in
                        Divider()
                        CompareCard(facts: facts, index: index, preset: choices.preset)
                    }
                    Divider()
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
        let groups = OpponentDifferences.groups(differences, preset: choices.preset)
        let count = groups.reduce(0) { $0 + $1.changes.count }
        let total = facts.comparison.copies[mine].record(preset: choices.preset)?.total ?? 0
        let isCut = !showsAll && groups.count > Self.firstCount + 2
        Text(count == 0 ? "Nothing: all \(total) simulated matchups end the same way."
             : "\(count) of \(total) simulated matchups \(count == 1 ? "ends" : "end") differently.")
            .typeRole(.body).foregroundStyle(.ink)
            .accessibilityIdentifier("compare.summary")
        assumptions
        if count > 0 {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(isCut ? Array(groups.prefix(Self.firstCount)) : groups) { group in
                    Divider()
                    OpponentRow(group: group)
                }
                Divider()
            }
            if isCut {
                Button("Show all \(groups.count) opponents") { showsAll = true }
                    .typeRole(.rowName).buttonStyle(.outlined)
                    .accessibilityIdentifier("compare.all")
            }
        }
        if !differences.notCompared.isEmpty {
            Text("Not compared, because only one of the two has results: \(differences.notCompared.joined(separator: ", ")).")
                .typeRole(.detail).foregroundStyle(.ink)
        }
    }

    /// Never folded away: a result is only true under these.
    private var assumptions: some View {
        let date = facts.vintage.map { ", with the data of \(dateText($0.rankingsDate))" } ?? ""
        let newer = facts.isOlder ? " PvPoke's data has changed since, but not for these Pokemon and their moves." : ""
        return Text("""
            Assumes \(facts.species.name) with \(facts.moveset), whatever moves yours know, against opponents with PvPoke's moves \
            and default IVs. Up to level \(levelText(facts.league.maxLevel)), both at full HP with no energy, and no switching. \
            \(facts.play.label) play\(date).\(newer)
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
        .padding(.vertical, Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("compare.copy.\(copy.ivText)")
    }

    @ViewBuilder private func heading(_ copy: CopyVerdict) -> some View {
        Text(copy.ivText).typeRole(.figure).foregroundStyle(.ink)
        if !facts.comparison.copies[index].settings.isEmpty, let placement = facts.builds?.presets[preset]?.placement(of: copy.ivs) { BuildChip(placement: placement) }
    }

    private func stats(_ stats: StatTriple) -> String {
        Stat.allCases.map { "\($0.label) \($0.text($0.value(in: stats)))" }.joined(separator: ", ")
    }
}

private struct OpponentRow: View {
    let group: OpponentDifferences

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(group.opponent).typeRole(.rowName).foregroundStyle(.ink)
            ForEach(group.changes) { change in
                HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                    Image(systemName: change.isGain ? "arrowtriangle.up.fill" : "arrowtriangle.down")
                        .imageScale(.small).foregroundStyle(change.isGain ? .gain : .loss)
                        .accessibilityHidden(true)  // the text says the same
                    VStack(alignment: .leading, spacing: 0) {
                        Text(change.sentence).typeRole(.body).foregroundStyle(.ink)
                        Text("\(change.matchup.shields.words.uppercasedFirst) (\(change.matchup.shields.label)); \(change.robustness)")
                            .typeRole(.detail).foregroundStyle(.inkSoft)
                    }
                }
            }
        }
        .padding(.vertical, Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("compare.opponent.\(group.opponent)")
    }
}

extension String {
    var uppercasedFirst: String { prefix(1).uppercased() + dropFirst() }
}
