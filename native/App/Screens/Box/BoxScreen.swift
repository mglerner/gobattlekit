import BattleCore
import BattleUI
import SwiftUI

/// The player's copies by species: first those with a copy that meets a target.
struct BoxScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if let box = model.results?.box {
                if box.copyCount == 0 { EmptyBox() } else { BoxList(box: box) }
            }
        }
        .navigationTitle("Box")
        .accessibilityIdentifier("box")
    }
}

private struct BoxList: View {
    @Environment(AppModel.self) private var model
    let box: BoxVerdict

    /// "Great League: 68 species with targets, simulated ones as of Dec 19, 2026."
    private var coverage: String {
        let count = League.coverageText(model.results?.coverage[box.league] ?? 0).lowercasedFirst
        let date = model.data.preferences.showGeneratedTargets ? model.game?.bundled.vintages[box.league]?.blobDate : nil
        return "\(box.league.label) League: \(count)" + (date.map { ", simulated ones as of \(dateText($0))" } ?? "") + "."
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("\(box.hitCopyCount) of \(box.copyCount) Pokemon meet a target")
                        .typeRole(.rowName).foregroundStyle(.ink)
                    Text(coverage)
                        .typeRole(.detail).foregroundStyle(.inkSoft)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("box.summary")
                .listRowSeparator(.hidden)
            }
            species("Meet a target", box.hits)
            species("Have targets, none met", box.misses)
            species("No targets in this league", box.withoutTargets)
            if !box.unrecognized.isEmpty {
                Section {
                    ForEach(box.unrecognized) { copy in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(copy.pokemon.species).typeRole(.rowName).foregroundStyle(.ink)
                            Text("\(copy.pokemon.cp) CP").typeRole(.detail).foregroundStyle(.inkSoft)
                        }
                    }
                } header: {
                    header("Not recognized", box.unrecognized.count)
                } footer: {
                    Text("The game data in this app has no Pokemon by this name, so nothing was checked.")
                        .typeRole(.note).foregroundStyle(.inkSoft)
                }
            }
        }
        .listStyle(.plain)
    }

    @ViewBuilder private func species(_ title: String, _ verdicts: [SpeciesVerdict]) -> some View {
        if !verdicts.isEmpty {
            Section {
                ForEach(verdicts) { verdict in
                    RouteLink(route: .pokemon(verdict.id)) { SpeciesRow(verdict: verdict) }
                        .accessibilityIdentifier("box.row.\(verdict.id.rawValue)")
                }
            } header: {
                header(title, verdicts.count)
            }
        }
    }

    private func header(_ title: String, _ count: Int) -> some View {
        Text("\(title) (\(count))").typeRole(.detail).foregroundStyle(.inkSoft).textCase(nil)
    }
}

private struct SpeciesRow: View {
    let verdict: SpeciesVerdict
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        // At the largest sizes the mark goes above, to leave the text the whole width.
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.m))
        layout {
            if !verdict.targets.isEmpty {
                VerdictMark(verdict.hitCount > 0 ? .met : .missed).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 4 }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(verdict.species.name).typeRole(.rowName).foregroundStyle(.ink)
                Text(verdict.headline).typeRole(.detail).foregroundStyle(.ink)
                if let first = verdict.copies.first, !verdict.targets.isEmpty {
                    Text("\(first.ivText): \(first.shortSentence)").typeRole(.detail).foregroundStyle(.inkSoft)
                }
            }
        }
        .padding(.vertical, Spacing.xs)
        .frame(minHeight: minimumTouchSize, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct EmptyBox: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.m) {
                Text("No Pokemon yet").typeRole(.section).foregroundStyle(.ink)
                Text("This is where your copies are checked against IV targets, so you know which one to build.")
                    .typeRole(.body).foregroundStyle(.ink)
                Text("They will come from a Poke Genie export, or you type them in. Neither is built yet in this version.")
                    .typeRole(.body).foregroundStyle(.inkSoft)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.l)
        }
        .accessibilityIdentifier("box.empty")
    }
}

extension String {
    /// For a phrase that goes on inside a sentence.
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
