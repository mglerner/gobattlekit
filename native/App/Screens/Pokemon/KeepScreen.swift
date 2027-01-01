import BattleCore
import BattleUI
import SwiftUI

/// What the page "Which to keep" shows, with every text made.
struct KeepFacts: Sendable {
    struct Row: Sendable, Identifiable {
        let id: UUID
        let ivs: IVs
        /// "Tinkatink, level 20, 476 CP"
        let state: String
        let isCorrected: Bool
        let facts: KeepList.Facts?
        /// Empty for a copy that is not kept.
        let phrases: [KeepList.Phrase]
        /// What there is to say of a copy that is not kept.
        let note: String?
    }

    struct Group: Sendable, Identifiable {
        let kind: KeepList.Reason.Kind
        let rows: [Row]
        var id: KeepList.Reason.Kind { kind }
        var title: String {
            switch kind {
            case .list: "Top by score, IV rank or a target"
            case .own: "Evolved, lucky or above level 35"
            case .hedge: "Just in case"
            }
        }
        var note: String? { kind == .hedge ? "High attack or bulk, if the meta shifts. Not picked by score." : nil }
    }

    let species: Species
    let title, headline: String
    /// A line for each form and league.
    let givenUp: [String]
    let notes: [String]
    let withoutScores: String?
    /// A line for each league, if opponents of its simulations changed since.
    let changedOpponents: [String]
    /// The kept copies by their strongest reason.
    let groups: [Group]
    let others, unchecked: [Row]
    /// For rows that say as what a copy is ranked.
    let hasForms: Bool

    init(_ species: Species, _ copies: [OwnedCopy], _ list: KeepList) {
        func row(_ item: KeepList.Item, _ note: String? = nil) -> Row {
            Row(id: item.id, ivs: item.copy.pokemon.ivs, state: item.state, isCorrected: item.copy.isCorrected, facts: item.facts, phrases: list.phrases(item), note: note)
        }
        (self.species, title, headline, hasForms) = (species, KeepList.title(copies), list.headline, list.hasForms)
        (givenUp, notes, withoutScores, changedOpponents) = (list.givenUpTexts, list.notes, list.withoutScoresText, list.changedOpponentsTexts)
        groups = KeepList.Reason.Kind.allCases.compactMap { kind in
            let rows = list.kept.filter { $0.kind == kind }.map { row($0) }
            return rows.isEmpty ? nil : Group(kind: kind, rows: rows)
        }
        others = list.others.map { row($0, $0.isTwin ? "Same IVs as a copy on the list." : nil) }
        unchecked = list.unchecked.map { row($0, $0.uncheckedText) }
    }
}

/// The copies of a whole line that are on one of a few short lists, each with all its reasons, and then the others. It judges nothing
/// itself and tells nobody to transfer anything.
struct KeepScreen: View {
    @Environment(AppModel.self) private var model
    let id: SpeciesID
    @State private var facts: KeepFacts?
    @State private var scroll = ScrollPosition()
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        ScrollView {
            if let facts { KeepPage(facts: facts).padding(Spacing.l) } else { ProgressView().padding(.top, 120).accessibilityLabel("Working out the list") }
        }
        .screenBackground(model.game?.species[id]?.types.first?.fill ?? .brand)
        .scrollPosition($scroll)
        .accessibilityIdentifier("keep")
        .navigationTitle("Which to keep")
        .navigationBarTitleDisplayMode(type.isAccessibilitySize ? .inline : .large)  // a large title would be cut off
        .holdsReadiness(while: facts == nil)
        .task(id: model.questionKey) { await load() }
    }

    private func load() async {
        guard let questions = model.questions(about: id) else { return }
        #if DEBUG
        let start = ContinuousClock.now
        #endif
        let facts = await BuildDesk.shared.keep(questions)
        guard !Task.isCancelled else { return }
        self.facts = facts
        #if DEBUG
        try? await Task.sleep(for: .milliseconds(1))  // as on the Pokemon page
        Harness.time("keep page \(id.rawValue)", since: start)
        Harness.scroll($scroll)
        #endif
    }
}

private struct KeepPage: View {
    private enum Part: String { case others, unchecked, how }

    let facts: KeepFacts
    @State private var open: Set<Part> = []
    /// Sentences on the card. The rest, of a line with many forms, stands under it.
    private static let onCard = 4

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xl) {
            VStack(alignment: .leading, spacing: Spacing.m) {
                hero
                if facts.givenUp.count > Self.onCard {
                    Disclosure("What you would give up as other forms") { ForEach(facts.givenUp.dropFirst(Self.onCard), id: \.self) { Text($0) } }
                        .padding(.horizontal, Spacing.xs)
                }
                if let text = facts.withoutScores {
                    VStack(alignment: .leading, spacing: Spacing.s) {
                        HatchBand()
                        Text(text).typeRole(.detail).foregroundStyle(.ink)
                    }
                    .card(padding: Spacing.m)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("keep.withoutscores")
                }
                Fold("How this list is made", id: "keep.how", isOpen: isOpen(.how)) {
                    VStack(alignment: .leading, spacing: Spacing.s) { ForEach(KeepList.rules, id: \.self) { Text($0) } }
                        .typeRole(.detail).foregroundStyle(.ink).card(padding: Spacing.m)
                        .accessibilityIdentifier("keep.rules")
                }
            }
            ForEach(facts.groups) { group in
                VStack(alignment: .leading, spacing: Spacing.s) {
                    GroupHeader(group.title, count: group.rows.count, note: group.note).padding(.top, -Spacing.l)
                    // Hundreds are made only when they come on screen.
                    if group.rows.count > 30 { LazyVStack(spacing: Spacing.s) { rows(group.rows) } } else { rows(group.rows) }
                }
            }
            if !facts.others.isEmpty { fold("Others", .others, facts.others, KeepList.othersNote) }
            if !facts.unchecked.isEmpty { fold("Not checked", .unchecked, facts.unchecked, KeepList.uncheckedNote) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        #if DEBUG
        .onAppear {
            for name in (Harness.value("-keepOpen") ?? "").split(separator: ",") {
                if let part = Part(rawValue: String(name)) { open.insert(part) } else { Harness.complain("unknown part \(name)") }
            }
        }
        #endif
    }

    private var hero: some View { KeepCard(facts: facts, givenUp: Array(facts.givenUp.prefix(Self.onCard))) }

    private func rows(_ rows: [KeepFacts.Row]) -> some View { ForEach(rows) { KeepRow(row: $0, hasForms: facts.hasForms) } }

    private func isOpen(_ part: Part) -> Binding<Bool> {
        Binding { open.contains(part) } set: { if $0 { open.insert(part) } else { open.remove(part) } }
    }

    private func fold(_ title: String, _ part: Part, _ rows: [KeepFacts.Row], _ note: String) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(note).typeRole(.detail).foregroundStyle(.inkSoft).padding(.horizontal, Spacing.xs)
            Fold("\(title) (\(rows.count.formatted(.count)))", id: "keep.\(part.rawValue)", isOpen: isOpen(part)) {
                LazyVStack(alignment: .leading, spacing: Spacing.s) { self.rows(rows) }
            }
        }
    }
}

/// A row that opens in place what is under it.
private struct Fold<Content: View>: View {
    let title, id: String
    @Binding var isOpen: Bool
    @ViewBuilder let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ title: String, id: String, isOpen: Binding<Bool>, @ViewBuilder content: () -> Content) { (self.title, self.id, _isOpen, self.content) = (title, id, isOpen, content()) }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Button {
                withAnimation(reduceMotion ? nil : Motion.open) { isOpen.toggle() }
            } label: {
                HStack(spacing: Spacing.m) {
                    Text(title).typeRole(.rowName).foregroundStyle(.ink).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").font(.system(size: 13, weight: .bold)).foregroundStyle(.quietMark).rotationEffect(.degrees(isOpen ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .card(padding: Spacing.m)
            }
            .buttonStyle(.row)
            .accessibilityValue(isOpen ? "Open" : "Closed")
            .accessibilityIdentifier(id)
            if isOpen { content }
        }
    }
}

private struct KeepCard: View {
    let facts: KeepFacts
    let givenUp: [String]
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            if !type.isAccessibilitySize { TypeChips(types: facts.species.types) }
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(facts.title.tidy).typeRole(.chip)
                Text(facts.headline.tidy).typeRole(.hero)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(facts.title). \(facts.headline)")
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("keep.answer")
            if !facts.changedOpponents.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.xs) { ForEach(facts.changedOpponents, id: \.self) { Text($0) } }
                    .typeRole(.detail)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("keep.changedopponents")
            }
            if !givenUp.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("What you would give up").typeRole(.chip)
                    ForEach(givenUp, id: \.self) { Text($0) }
                }
                .typeRole(.body)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("keep.givenup")
            }
            if !facts.notes.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.xs) { ForEach(facts.notes, id: \.self) { Text($0) } }
                    .typeRole(.body)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("keep.notes")
            }
            if type.isAccessibilitySize { TypeChips(types: facts.species.types) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .heroCard(.hero(facts.species.types), symbol: facts.species.types.first?.symbol)
    }
}

/// One copy: its IVs, what it is now, its two ranks, and every reason to keep it.
private struct KeepRow: View {
    let row: KeepFacts.Row
    let hasForms: Bool
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.s) { heading }
                VStack(alignment: .leading, spacing: 2) { heading }
            }
            if row.isCorrected { CorrectedMark() }
            if let note = row.note { Text(note).typeRole(.detail).foregroundStyle(.ink) }
            if let facts = row.facts { if row.phrases.isEmpty { Text(line(facts)).typeRole(.detail).foregroundStyle(.inkSoft) } else { ranks(facts) } }
            if !row.phrases.isEmpty { Flow(spacing: 6) { ForEach(row.phrases) { ReasonChip(phrase: $0) } } }
        }
        .card(padding: Spacing.m)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityIdentifier("keep.copy.\(row.ivs.text)")
    }

    @ViewBuilder private var heading: some View {
        Text(row.ivs.text).typeRole(.figure).foregroundStyle(.ink).fixedSize()
        Text(row.state).typeRole(.detail).foregroundStyle(.inkSoft)
    }

    /// The pair of the Pokemon page.
    @ViewBuilder private func ranks(_ facts: KeepList.Facts) -> some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s)) : AnyLayout(HStackLayout(spacing: Spacing.s))
        layout {
            if let score = facts.score { RankTile(label: "Score rank, \(facts.league.label)", rank: score.rank, aside: "\(score.mean.text) avg") }
            if let rank = facts.ivRank { RankTile(label: "IV rank, \(facts.league.label)", rank: rank) }
        }
        .fixedSize(horizontal: false, vertical: true)
        if hasForms { Text("Ranks as \(facts.species.name)").typeRole(.note).foregroundStyle(.inkSoft) }
    }

    /// "Great as Sableye: score rank #55, IV rank #120"
    private func line(_ facts: KeepList.Facts) -> String {
        facts.league.label + (hasForms ? " as \(facts.species.name)" : "") + ": "
            + [facts.score.map { "score rank #\($0.rank)" }, facts.ivRank.map { "IV rank #\($0)" }].compactMap(\.self).joined(separator: ", ")
    }

    private var spoken: String {
        ([row.ivs.text, row.state, row.isCorrected ? CorrectedMark.text : nil, row.note, row.facts.map(line)] + row.phrases.map(\.text)).compactMap(\.self)
            .map { $0.hasSuffix(".") ? $0 : $0 + "." }.joined(separator: " ")
    }
}

/// A reason. One kept just in case has an outline and no fill.
private struct ReasonChip: View {
    let phrase: KeepList.Phrase

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let league = phrase.league { Circle().fill(league.accent).frame(width: 7, height: 7).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 1 }.accessibilityHidden(true) }
            Text(phrase.text).typeRole(.chip).foregroundStyle(phrase.kind == .own ? .onBrand : .ink).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10).padding(.vertical, 4)
        .background { if phrase.kind != .hedge { shape.fill(phrase.kind == .own ? Color.brand : .well) } }
        .overlay { if phrase.kind == .hedge { shape.strokeBorder(.quietMark, style: StrokeStyle(lineWidth: 1, dash: [4, 3])) } }
    }
}
