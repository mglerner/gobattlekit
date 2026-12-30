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
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("Add Pokemon", systemImage: "plus") {
                    Button("Check a Pokemon", systemImage: "square.and.pencil") { model.router.sheet = .check(CheckRequest()) }
                    Button("Choose a Poke Genie file", systemImage: "folder") { model.intake.isChoosingFile = true }
                }
                .accessibilityIdentifier("box.add")
            }
        }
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

    /// "60 imported, 3 typed in"
    private var origins: String {
        let imported = model.data.imported.count, manual = model.data.manual.count
        return [imported > 0 ? "\(imported) imported" : nil, manual > 0 ? "\(manual) typed in" : nil].compactMap(\.self).joined(separator: ", ")
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("\(box.hitCopyCount) of \(box.copyCount) Pokemon \(box.hitCopyCount == 1 ? "meets" : "meet") a target")
                        .typeRole(.rowName).foregroundStyle(.ink)
                    Text(coverage)
                        .typeRole(.detail).foregroundStyle(.inkSoft)
                    if !box.pastCap.isEmpty {
                        Text("\(box.pastCap.count) already past the cap of this league, so not checked.")
                            .typeRole(.detail).foregroundStyle(.inkSoft)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("box.summary")
                .listRowSeparator(.hidden)
                Button { model.router.sheet = .check(CheckRequest()) } label: {
                    Text("Check a Pokemon").typeRole(.rowName).frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .listRowSeparator(.hidden)
                .accessibilityIdentifier("box.check")
                RouteLink(route: .entries) {
                    Text(origins).typeRole(.detail).foregroundStyle(.ink).frame(minHeight: minimumTouchSize)
                }
                .accessibilityIdentifier("box.entries")
            }
            species("Meet a target", box.hits)
            species("May meet a target, CP not entered", box.possible)
            species("Have targets, none met", box.misses)
            species("No targets in this league", box.withoutTargets)
            if !box.unrecognized.isEmpty {
                Section {
                    ForEach(box.unrecognized) { copy in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(copy.pokemon.species).typeRole(.rowName).foregroundStyle(.ink)
                            Text(copy.pokemon.stateText).typeRole(.detail).foregroundStyle(.inkSoft)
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
    @Environment(AppModel.self) private var model
    let verdict: SpeciesVerdict
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        // At the largest sizes the mark goes above, to leave the text the whole width.
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.m))
        layout {
            if !verdict.targets.isEmpty {
                VerdictMark(verdict.hitCount > 0 ? .met : verdict.possibleCount > 0 ? .unchecked : .missed).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 4 }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(verdict.species.name).typeRole(.rowName).foregroundStyle(.ink)
                Text(verdict.headline).typeRole(.detail).foregroundStyle(.ink)
                if let first = verdict.copies.first, !verdict.targets.isEmpty {
                    Text("\(first.ivText)\(model.data.manual.contains { $0.id == first.id } ? ", typed in" : ""): \(first.shortSentence)").typeRole(.detail).foregroundStyle(.inkSoft)
                }
            }
        }
        .padding(.vertical, Spacing.xs)
        .frame(minHeight: minimumTouchSize, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The three ways in. No made-up Pokemon to look at.
private struct EmptyBox: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xl) {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    Text("No Pokemon yet").typeRole(.section).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
                    Text("Your copies are checked here against IV targets, so that you know which one to build. There are three ways to get them in.")
                        .typeRole(.body).foregroundStyle(.ink)
                }
                way("Type one in", "Three taps for the IVs, and you have the answer. You need nothing else for this.") {
                    button("Check a Pokemon", "box.empty.check") { model.router.sheet = .check(CheckRequest()) }
                }
                way("Share from Poke Genie", "Export your scans in Poke Genie and share the CSV file to \(appName). The export needs Poke Genie's Scan Pro upgrade.") {}
                way("Choose a file", "If the export is already in the Files app.") {
                    button("Choose a Poke Genie file", "box.empty.choose") { model.intake.isChoosingFile = true }
                }
                if !(model.data.migration?.receipts ?? []).isEmpty {
                    way("From the older app", "What this app took over, and what it could not read.") {
                        button("What was brought over", "box.empty.receipt") { model.router.sheet = .oldApp(.receipt) }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.l)
        }
        .accessibilityIdentifier("box.empty")
    }

    private func way(_ title: String, _ text: String, @ViewBuilder button: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(title).typeRole(.rowName).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
            Text(text).typeRole(.body).foregroundStyle(.inkSoft)
            button()
        }
    }

    private func button(_ title: String, _ id: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).typeRole(.rowName).multilineTextAlignment(.leading) }
            .buttonStyle(.bordered).controlSize(.large)
            .padding(.top, Spacing.xs)
            .accessibilityIdentifier(id)
    }
}

extension String {
    /// For a phrase that goes on inside a sentence.
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
