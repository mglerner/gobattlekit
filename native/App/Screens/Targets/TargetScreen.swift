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

    private struct Request: Equatable {
        let own: [UserTarget]
        let preferences: Preferences
        let imported: Date?
        let manual: [OwnedCopy]
    }

    var body: some View {
        ScrollView {
            if let detail {
                TargetPage(detail: detail, verdict: verdict).padding(Spacing.l)
            } else if isLoaded {
                Text("This target is no longer there.").typeRole(.body).foregroundStyle(.ink).padding(Spacing.l)
            }
        }
        .scrollPosition($scroll)
        .navigationTitle(detail?.target.speciesName ?? "")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            if let target = detail?.target {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Actions", systemImage: "ellipsis") { TargetActions(target: target) { dismiss() } }
                        .accessibilityIdentifier("target.actions")
                }
            }
        }
        .holdsReadiness(while: !isLoaded)
        .task(id: Request(own: model.data.targets, preferences: model.data.preferences, imported: model.data.importedAt,
                          manual: model.data.manual)) {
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
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: What it asks

    private var requirement: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(target.checked.name).typeRole(.section).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("target.name")
            if target.checked.target != nil {
                Text(target.checked.asks).typeRole(.body).foregroundStyle(.ink).accessibilityIdentifier("target.asks")
            }
            if let rarity = target.rarity {
                Text(rarity).typeRole(.body).foregroundStyle(.ink).accessibilityIdentifier("target.rarity")
            }
            if let disuse = target.disuse { aside(disuse).accessibilityIdentifier("target.disuse") }
            if let warning = target.warning { aside(warning) }
            if let caveat = detail.caveat { aside(caveat) }
            VStack(alignment: .leading, spacing: Spacing.xs) {
                // The title may be cut off, and the form matters.
                Text("\(target.speciesName), \(target.league.label) League, up to level \(levelText(target.maxLevel)). \(provenance).")
                if let summary = target.checked.target?.summary {
                    Text(target.checked.provenance == .generated ? model.game?.species.tidied(summary) ?? summary : summary)
                    if target.isMine { Text("Sharing leaves this note out.") }
                }
                if let source = target.checked.source, target.isMine || target.checked.provenance != .generated {
                    Text("Source: \(source)")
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
        Text(text).typeRole(.detail).foregroundStyle(.ink)
            .padding(.leading, Spacing.m)
            .overlay(alignment: .leading) { Rectangle().fill(.quietMark).frame(width: 2) }
    }

    // MARK: The user's copies

    private func copies(_ species: Species) -> some View {
        PageSection("Your copies that meet it") {
            if target.league != model.league {
                Text("This is a \(target.league.label) League target, and the app is set to \(model.league.label) League.")
                    .typeRole(.body).foregroundStyle(.ink)
                Button("Switch to \(target.league.label) League") {
                    Task { [league = target.league] in await model.change { $0.preferences.selectedLeague = league } }
                }
                .typeRole(.rowName).buttonStyle(.bordered).controlSize(.large)
                .accessibilityIdentifier("target.league")
            } else if target.use == .hidden {
                Text("Not checked, because simulated targets are off.").typeRole(.body).foregroundStyle(.ink)
            } else if let verdict {
                let meeting = verdict.copies.filter { copy in copy.targets.contains { $0.id == target.checked.id && $0.isMet } }
                Text(copiesText(meeting.count, of: verdict.copies.count)).typeRole(.body).foregroundStyle(.ink)
                    .accessibilityIdentifier("target.copies")
                if !meeting.isEmpty {
                    VStack(alignment: .leading, spacing: Spacing.s) {
                        ForEach(meeting) { copy in
                            HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                                VerdictMark(.met).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 4 }
                                Text(copyText(copy)).typeRole(.body).foregroundStyle(.ink)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                RouteLink(route: .pokemon(species.id)) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Open \(species.name)").typeRole(.rowName)
                        Spacer(minLength: Spacing.s)
                        Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(.quietMark).accessibilityHidden(true)
                    }
                    .foregroundStyle(.ink)
                    .frame(minHeight: minimumTouchSize)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("target.pokemon")
            }
        }
    }

    private func copiesText(_ meeting: Int, of all: Int) -> String {
        switch (meeting, all) {
        case (_, 0): "You have none in your box, nor anything that evolves into it."
        case (0, 1): "Your one copy does not meet it."
        case (1, 1): "Your one copy meets it."
        case (0, _): "None of your \(all) copies meets it."
        case (1, _): "1 of your \(all) copies meets it."
        default: "\(meeting) of your \(all) copies meet it."
        }
    }

    /// "7/15/13, rank 12, now a Meditite"
    private func copyText(_ copy: CopyVerdict) -> String {
        [copy.ivText, copy.rank.map { "rank \($0) of 4096" }, copy.evolvesFrom.map { "still \($0)" },
         copy.isBestBuddy ? "a best buddy, checked up to level \(levelText(copy.maxLevel))" : nil].compactMap(\.self).joined(separator: ", ")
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
                        Label("See the spreads on pvpivs.com", systemImage: "arrow.up.right.square").typeRole(.rowName)
                            .frame(minHeight: minimumTouchSize)
                    }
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
            .background(.surfaceRaised, in: .rect(cornerRadius: 8))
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
            Label(isCopied ? "Copied" : "Copy search string", systemImage: isCopied ? "checkmark" : "doc.on.doc").typeRole(.rowName)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .accessibilityIdentifier("target.search.copy")
        Text((["The game can only search by appraisal bars."] + detail.searchNotes).joined(separator: " "))
            .typeRole(.detail).foregroundStyle(.inkSoft)
            .accessibilityIdentifier("target.search.notes")
    }
}

/// The spreads that meet the target, a few at first.
private struct SpreadsSection: View {
    let spreads: [QualifyingSpread]
    @State private var count = 10

    var body: some View {
        PageSection(spreads.count == 1 ? "The one IV spread that qualifies" : "IV spreads that qualify, best rank first") {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(spreads.prefix(count), id: \.rank) { spread in
                    Divider()
                    SpreadRow(spread: spread)
                }
                Divider()
            }
            if count < spreads.count {
                Button("Show \(min(50, spreads.count - count)) more of \(spreads.count)") { count += 50 }
                    .typeRole(.rowName).buttonStyle(.bordered).controlSize(.large)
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
        Text(verbatim: "Rank \(spread.rank) of 4096").typeRole(.number).foregroundStyle(.ink)
    }
}
