import BattleCore
import BattleUI
import SwiftUI

/// Each copy as one line and a sentence; an open one also shows its ruler and every target.
struct CopiesSection: View {
    @Environment(AppModel.self) private var model
    let verdict: SpeciesVerdict
    /// Nil until the user taps: then the first copy is open, except at the largest text sizes, where it would
    /// push all the others off the screen.
    @State private var open: Set<UUID>?
    @State private var showsAll = false
    @Environment(\.dynamicTypeSize) private var type
    private static let firstCount = 5

    var body: some View {
        let open = open ?? Set(type.isAccessibilitySize ? [] : verdict.copies.prefix(1).map(\.id))
        let isCut = !showsAll && verdict.copies.count > Self.firstCount + 1
        PageSection("Your copies") {
            if verdict.copies.isEmpty {
                Text("You have none in your box, nor anything that evolves into it.")
                    .typeRole(.body).foregroundStyle(.ink)
            } else {
                if !verdict.targets.isEmpty { Text(verdict.headline).typeRole(.body).foregroundStyle(.ink) }
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(isCut ? Array(verdict.copies.prefix(Self.firstCount)) : verdict.copies) { copy in
                        Divider()
                        CopyRow(copy: copy, verdict: verdict, isOpen: open.contains(copy.id)) {
                            self.open = open.symmetricDifference([copy.id])
                        }
                    }
                    Divider()
                }
                if isCut {
                    Button("Show all \(verdict.copies.count) copies") { showsAll = true }
                        .typeRole(.rowName)
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .accessibilityIdentifier("pokemon.copies.all")
                }
            }
            Button { model.router.sheet = .check(CheckRequest(species: verdict.id)) } label: {
                Text("Check \(verdict.copies.isEmpty ? "one" : "another one")").typeRole(.rowName)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .accessibilityIdentifier("pokemon.check")
        }
    }
}

private struct CopyRow: View {
    @Environment(AppModel.self) private var model
    let copy: CopyVerdict
    let verdict: SpeciesVerdict
    let isOpen: Bool
    let toggle: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Button {
                withAnimation(reduceMotion ? nil : .snappy) { toggle() }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .firstTextBaseline, spacing: Spacing.m) { heading }
                            VStack(alignment: .leading, spacing: 0) { heading }
                        }
                        Text(facts).typeRole(.detail).foregroundStyle(.inkSoft)
                        // Without targets there is nothing to say about them once a copy.
                        if !(verdict.targets.isEmpty && copy.stats != nil) {
                            Text(copy.sentence).typeRole(.body).foregroundStyle(.ink)
                        } else if let note = copy.bestBuddyNote {
                            Text(note).typeRole(.body).foregroundStyle(.ink)
                        }
                    }
                    Spacer(minLength: 0)
                    if copy.stats != nil {
                        Image(systemName: "chevron.down").imageScale(.small).foregroundStyle(.quietMark)
                            .rotationEffect(.degrees(isOpen ? 180 : 0))
                            .accessibilityHidden(true)
                    }
                }
                .frame(minHeight: minimumTouchSize, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .allowsHitTesting(copy.stats != nil)  // `disabled` would dim the reason
            .accessibilityElement(children: .combine)
            .accessibilityValue(copy.stats == nil ? "" : isOpen ? "Open" : "Closed")
            .accessibilityIdentifier("pokemon.copy.\(copy.ivText)")

            if let stats = copy.stats {
                if isOpen { details(stats.stats) }
            } else {
                Hatch().stroke(.quietMark, lineWidth: 1).frame(height: 10).clipped().accessibilityHidden(true)
            }
        }
        .padding(.vertical, Spacing.m)
    }

    @ViewBuilder private var heading: some View {
        Text(copy.ivText).typeRole(.figure).foregroundStyle(.ink)
        if let rank = copy.rank { Text(verbatim: "Rank \(rank) of 4096").typeRole(.number).foregroundStyle(.ink) }
    }

    private var isTypedIn: Bool { model.data.manual.contains { $0.id == copy.id } }

    /// "Level 20, 681 CP now. 1499 CP at level 43.5." After "Typed in." if it was not imported.
    private var facts: String {
        let pokemon = copy.copy.pokemon
        var text = isTypedIn ? "Typed in. " : ""
        text += copy.evolvesFrom.map { "\($0), " } ?? ""
        if pokemon.hasNoCP {
            text += "CP and level not known."
        } else if case .unknownLevel = copy.build { text += "\(pokemon.cp) CP now." } else {
            text += "\(copy.evolvesFrom == nil ? "Level" : "level") \(levelText(pokemon.level)), \(pokemon.cp) CP now."
        }
        if let stats = copy.stats, stats.level != pokemon.level {
            text += " \(stats.cp) CP at level \(levelText(stats.level))."
        }
        return text
    }

    @ViewBuilder private func details(_ stats: StatTriple) -> some View {
        let others = verdict.copies.filter { $0.id != copy.id }.compactMap { $0.stats?.stats }
        StatRuler(verdict.lines, stats: stats, others: others)
        TargetResults(copy: copy, verdict: verdict)
        if isTypedIn {
            HStack(spacing: Spacing.m) {
                Button { model.router.sheet = .check(CheckRequest(editing: copy.copy, in: model.game)) } label: { Text("Change").typeRole(.rowName) }
                    .accessibilityIdentifier("pokemon.copy.edit")
                Button { Task { await model.deleteManual(copy.copy) } } label: { Text("Delete").typeRole(.rowName) }
                    .accessibilityIdentifier("pokemon.copy.delete")
            }
            .buttonStyle(.bordered)
        }
        Text(legend(hasOthers: !others.isEmpty)).typeRole(.note).foregroundStyle(.inkSoft)
    }

    private func legend(hasOthers: Bool) -> String {
        "Solid dot: this copy at its level for this league." + (hasOthers ? " Small dots: your other copies." : "")
            + (verdict.lines.contains { !$0.ticks.isEmpty } ? " Bars: target floors, filled when reached." : "")
    }
}

/// Every target of a copy with its gap, and how few spreads have none.
struct TargetResults: View {
    let copy: CopyVerdict
    let verdict: SpeciesVerdict

    var body: some View {
        ForEach(TargetGroup.groups(copy.targets, by: \.target)) { group in
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text(group.title).typeRole(.note).foregroundStyle(.inkSoft)
                ForEach(group.members) { result in
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                        VerdictMark(outcome: result.outcome).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 4 }
                        VStack(alignment: .leading, spacing: 0) {
                            ViewThatFits(in: .horizontal) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(result.target.name).foregroundStyle(.ink)
                                    Spacer()
                                    Text(result.sentence).foregroundStyle(result.isMet ? .ink : .inkSoft)
                                }
                                VStack(alignment: .leading) {
                                    Text(result.target.name).foregroundStyle(.ink)
                                    Text(result.sentence).foregroundStyle(.inkSoft)
                                }
                            }
                            .typeRole(.detail)
                            let count = verdict.qualifyingCounts[result.target.id] ?? 0
                            Text("\(count) of 4096 IV spreads \(count == 1 ? "meets" : "meet") it")
                                .typeRole(.note).foregroundStyle(.inkSoft)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
