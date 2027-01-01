import BattleCore
import BattleUI
import SwiftUI
import UIKit

/// One target: what it asks, how few spreads meet it, which of the user's copies do, and how to find one that does.
struct TargetScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let ref: TargetRef
    @State private var detail: TargetDetail?
    /// The user's copies, by the same verdict as on the Pokemon's own page.
    @State private var verdict: SpeciesVerdict?
    @State private var isLoaded = false
    @State private var scroll = ScrollPosition()

    var body: some View {
        ScrollView {
            if let detail {
                TargetPage(detail: detail, verdict: verdict).padding(Spacing.l)
            } else if isLoaded {
                Text("This target is no longer there.").typeRole(.body).foregroundStyle(.ink).padding(Spacing.l)
            }
        }
        .scrollPosition($scroll)
        .screenBackground(detail?.target.species?.types.first?.fill ?? model.league.accent)
        .navigationTitle("Target")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let target = detail?.target {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Actions", systemImage: "ellipsis") { TargetActions(target: target) { dismiss() } }
                        .accessibilityIdentifier("target.actions")
                }
            }
        }
        .holdsReadiness(while: !isLoaded)
        // New after any change to the targets, the box, the league, the settings or the game data. The data itself changes
        // earlier, when `verdict(for:)` would still answer for what was before.
        .task(id: model.results?.id) {
            guard let library = model.targetLibrary else { return }
            let ref = ref
            let detail = await Task.detached { library.detail(ref) }.value
            var verdict: SpeciesVerdict?
            if let target = detail?.target, target.league == model.league, let id = target.species?.id {
                verdict = await model.verdict(for: id)
            }
            guard !Task.isCancelled else { return }
            (self.detail, self.verdict, isLoaded) = (detail, verdict, true)
            #if DEBUG
            Harness.scroll($scroll)
            #endif
        }
        .accessibilityIdentifier("target")
    }
}

private struct TargetPage: View {
    @Environment(AppModel.self) private var model
    let detail: TargetDetail
    let verdict: SpeciesVerdict?

    private var target: LibraryTarget { detail.target }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xl) {
            requirement
            if let species = target.species, target.checked.target != nil {
                copies(species)
                if let search = detail.search { SearchCard(detail: detail, species: species, search: search) }
                if !detail.spreads.isEmpty { SpreadsSection(spreads: detail.spreads) }
            }
            if let source = target.checked.source, target.isMine || target.checked.provenance != .generated {
                Text("Source: \(source)").typeRole(.note).foregroundStyle(.inkSoft).accessibilityIdentifier("target.source")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: What it asks

    private var requirement: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text("\(target.speciesName), \(target.league.label) League").typeRole(.rowName)
                Text(target.checked.name).typeRole(.hero).accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("target.name")
                if target.checked.target != nil {
                    Text(target.checked.asks).typeRole(.rowName).accessibilityIdentifier("target.asks")
                }
                if let rarity = target.rarity { Text(rarity).typeRole(.body).accessibilityIdentifier("target.rarity") }
            }
            .heroCard(.hero(target.species?.types ?? [.normal]), symbol: "scope")
            if let disuse = target.disuse { aside(disuse).accessibilityIdentifier("target.disuse") }
            // The note for simulated targets says more than the warning.
            if let note = target.species.flatMap({ model.outdatedTargetsNote(for: $0.id, among: [target.checked], in: target.league) }) ?? target.warning {
                aside(note).accessibilityIdentifier("target.outdated")
            }
            if let caveat = detail.caveat { aside(caveat) }
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("\(provenance). Checked up to level \(levelText(target.maxLevel)).")
                if let summary = target.checked.target?.summary {
                    Text(target.checked.provenance == .generated ? model.game?.species.tidied(summary) ?? summary : summary)
                    if target.isMine { Text("Sharing leaves this note out.") }
                }
            }
            .typeRole(.detail).foregroundStyle(.inkSoft)
        }
    }

    /// The simulations are for one level cap, which need not be the one that is counted to.
    private var provenance: String {
        guard let cap = target.checked.vintage?.levelCap, cap != target.maxLevel else { return target.provenance }
        return target.provenance + ", for level \(levelText(cap))"
    }

    private func aside(_ text: String) -> some View {
        Label { Text(text).typeRole(.detail).foregroundStyle(.ink) } icon: { Image(systemName: "info.circle.fill").foregroundStyle(.brand) }
            .card(padding: Spacing.m)
            .accessibilityElement(children: .combine)
    }

    // MARK: The user's copies

    private func copies(_ species: Species) -> some View {
        PageSection("Your copies") {
            if target.league != model.league {
                Text("This is a \(target.league.label) League target, and the app is set to \(model.league.label) League.")
                    .typeRole(.body).foregroundStyle(.ink)
                Button("Switch to \(target.league.label) League") {
                    Task { [league = target.league] in await model.change { $0.preferences.selectedLeague = league } }
                }
                .buttonStyle(.outlined)
                .accessibilityIdentifier("target.league")
            } else if target.use == .hidden {
                Text("Not checked, because simulated targets are off.").typeRole(.body).foregroundStyle(.ink)
            } else if let verdict {
                let tally = TargetTally(target.checked.id, verdict.copies, of: species)
                Text(tally.sentence).typeRole(.body).foregroundStyle(.ink)
                    .accessibilityIdentifier("target.copies")
                if let line { TargetLine(line: line, copies: verdict.copies, target: target.checked.id) }
                if !(tally.met + tally.possible).isEmpty {
                    VStack(alignment: .leading, spacing: Spacing.s) {
                        ForEach(tally.met + tally.possible) { copy in
                            HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                                VerdictMark(outcome: copy.outcome(of: target.checked.id) ?? .unreadable).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 4 }
                                Text(copyText(copy)).typeRole(.body).foregroundStyle(.ink)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .card()
                }
                RouteLink(route: .pokemon(species.id)) {
                    LinkRow(title: "Open \(species.name)", detail: "Which copy comes first", symbol: species.types.first?.symbol)
                }
                .buttonStyle(.row)
                .accessibilityIdentifier("target.pokemon")
            }
        }
    }

    /// The stat that the target has a floor for. Nil if it has several or none, or if nothing was checked.
    private var line: StatLine? {
        let id = target.checked.id
        let lines = verdict?.lines.filter { $0.ticks.contains { $0.id == id } } ?? []
        guard lines.count == 1, let line = lines.first, verdict?.copies.contains(where: { $0.stats != nil }) == true else { return nil }
        return StatLine(stat: line.stat, range: line.range, ticks: line.ticks.filter { $0.id == id })
    }

    /// "7/15/13, IV rank 12 of 4096, now Meditite, 388 CP, level 23"
    private func copyText(_ copy: CopyVerdict) -> String {
        [copy.ivText, copy.rank.map { "IV rank \($0) of 4096" }, copy.nowShort == nil ? copy.now : "now \(copy.now)",
         copy.isCorrected ? CorrectedMark.text.lowercased() : nil,
         copy.isBestBuddy ? "a best buddy, counted up to level \(levelText(copy.maxLevel))" : nil].compactMap(\.self).joined(separator: ", ")
    }
}

/// The copies along the stat that the target asks for.
private struct TargetLine: View {
    let line: StatLine
    let copies: [CopyVerdict]
    let target: String

    var body: some View {
        let known = copies.compactMap { copy in copy.stats.map { (copy: copy, value: line.stat.value(in: $0.stats)) } }
        let best = known.max { $0.value < $1.value }!
        VStack(alignment: .leading, spacing: Spacing.s) {
            StatRuler([line], stats: best.copy.stats!.stats, others: known.filter { $0.copy.id != best.copy.id }.map { $0.copy.stats!.stats },
                      outcomes: best.copy.outcomes)
            Text("Large dot: \(best.copy.ivText), your highest \(line.stat == .hp ? "HP" : line.stat.label.lowercased())." + (known.count > 1 ? " Small dots: your other copies." : "")
                + " Bar above the line: the target, filled if that copy meets it.")
                .typeRole(.note).foregroundStyle(.inkSoft)
        }
        .card()
    }
}

/// The string to paste into the game's storage search, and what it is worth.
private struct SearchCard: View {
    let detail: TargetDetail
    let species: Species
    let search: SearchVerdict
    @State private var isCopied = false

    var body: some View {
        PageSection("Find one in the game") {
            switch search {
            case .found(let string): found(string)
            case .nothingQualifies:
                note("There is nothing to search for: no IV spread of \(species.name) can meet this at level \(levelText(detail.target.maxLevel)).")
            case .notSearchable:
                note("The game cannot search for this Pokemon by name, and its number is not in the data.")
            }
            if let link = detail.link {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Link(destination: link.url) {
                        Label("See the spreads on pvpivs.com", systemImage: "arrow.up.right")
                    }
                    .buttonStyle(.outlined)
                    .accessibilityIdentifier("target.link")
                    if link.needsShadowBox {
                        Text("The site shows stats without the shadow bonus until you tick its Shadow box.")
                            .typeRole(.detail).foregroundStyle(.inkSoft)
                    }
                }
            }
        }
    }

    private func note(_ text: String) -> some View { Text(text).typeRole(.body).foregroundStyle(.ink) }

    @ViewBuilder private func found(_ search: SearchString) -> some View {
        Text(search.text).typeRole(.body).foregroundStyle(.ink).textSelection(.enabled)
            .padding(Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.well, in: .rect(cornerRadius: Radius.tile))
            .accessibilityIdentifier("target.search.text")
        Text(SearchVerdict.honesty(search)).typeRole(.body).foregroundStyle(.ink)
            .accessibilityIdentifier("target.search.honesty")
        if SearchVerdict.isMostlyNoise(search) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
                Text("That is under 5%. Nearly everything it finds will miss this target, so check each one.")
            }
            .typeRole(.detail).foregroundStyle(.ink)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("target.search.warning")
        }
        Button {
            UIPasteboard.general.string = search.text
            isCopied = true
        } label: {
            Label(isCopied ? "Copied" : "Copy search string", systemImage: isCopied ? "checkmark" : "doc.on.doc")
        }
        .buttonStyle(.solid)
        .accessibilityIdentifier("target.search.copy")
        Text((["Paste it in the game's storage search. The game searches appraisal bars, not exact IVs, so check what it finds."] + detail.searchNotes).joined(separator: " "))
            .typeRole(.detail).foregroundStyle(.inkSoft)
            .accessibilityIdentifier("target.search.notes")
    }
}

/// The spreads that meet the target, a few at first.
private struct SpreadsSection: View {
    let spreads: [QualifyingSpread]
    @State private var count = 10

    var body: some View {
        PageSection(spreads.count == 1 ? "The one IV spread that meets it" : "IV spreads that meet it, best IV rank first") {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(spreads.prefix(count), id: \.rank) { spread in
                    if spread.rank != spreads.first?.rank { Divider() }
                    SpreadRow(spread: spread)
                }
            }
            .card()
            if count < spreads.count {
                Button("Show \(min(50, spreads.count - count)) more of \(spreads.count)") { count += 50 }
                    .buttonStyle(.inline)
                    .accessibilityIdentifier("target.spreads.more")
            }
        }
    }
}

private struct SpreadRow: View {
    let spread: QualifyingSpread

    var body: some View {
        let stats = spread.stats.stats, ivs = "\(spread.ivs.attack)/\(spread.ivs.defense)/\(spread.ivs.stamina)"
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.m) { heading(ivs) }
                VStack(alignment: .leading, spacing: 0) { heading(ivs) }
            }
            Text(verbatim: "\(Stat.allCases.map { "\($0.label) \($0.text($0.value(in: stats)))" }.joined(separator: ", ")). \(spread.stats.cp) CP at level \(levelText(spread.stats.level)).")
                .typeRole(.detail).foregroundStyle(.inkSoft)
        }
        .padding(.vertical, Spacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("target.spread.\(ivs)")
    }

    @ViewBuilder private func heading(_ ivs: String) -> some View {
        Text(ivs).typeRole(.figure).foregroundStyle(.ink)
        Text(verbatim: "IV rank \(spread.rank) of 4096").typeRole(.number).foregroundStyle(.ink)
    }
}
