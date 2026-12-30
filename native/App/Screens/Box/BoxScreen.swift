import BattleCore
import BattleUI
import SwiftUI

/// The player's copies by species: first those with a copy that meets a target.
struct BoxScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if let box = model.results?.box {
                if box.copyCount == 0 { EmptyBox() } else { BoxList(box: box, preset: BuildChoices.shared.preset) }
            }
        }
        .screenBackground(model.league.accent)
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
    let preset: BuildPreset

    /// "68 species with targets in Great League, simulated ones as of Dec 19, 2026."
    private var coverage: String {
        let count = League.coverageText(model.results?.coverage[box.league] ?? 0)
        let date = model.data.preferences.showGeneratedTargets ? model.game?.bundled.vintages[box.league]?.blobDate : nil
        return "\(count) in \(box.league.label) League" + (date.map { ", simulated ones as of \(dateText($0))" + (model.outdatedTargets(in: box.league) == nil ? "" : ", from older game data than the app now uses") } ?? "") + "."
            + (box.hasSwitchedOff ? " " + NoTargets.switchedOffNote : "")
            + (preset == .allShields ? "" : " Builds here are for \(preset == .oneShield ? "1v1" : preset.label.lowercased()), as chosen on a Pokemon page.")
    }

    /// "60 imported, 3 typed in"
    private var origins: String {
        let imported = model.data.imported.count, manual = model.data.manual.count
        return [imported > 0 ? "\(imported) imported" : nil, manual > 0 ? "\(manual) typed in" : nil].compactMap(\.self).joined(separator: ", ")
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Spacing.s) {
                summary
                Button("Check a Pokemon") { model.router.sheet = .check(CheckRequest()) }
                    .buttonStyle(.solid)
                    .padding(.top, Spacing.xs)
                    .accessibilityIdentifier("box.check")
                ForEach(rows) { row in
                    switch row {
                    case .group(let title, let count): GroupHeader(title, count: count)
                    case .species(let verdict):
                        RouteLink(route: .pokemon(verdict.id)) { SpeciesRow(verdict: verdict, preset: preset) }
                            .buttonStyle(.row)
                            .accessibilityIdentifier("box.row.\(verdict.id.rawValue)")
                    }
                }
                if !box.unrecognized.isEmpty { unrecognized }
                footer
            }
            .padding(Spacing.l)
        }
    }

    private var summary: some View {
        BoxSummary(share: Double(box.hitCopyCount) / Double(max(box.copyCount, 1)), hits: box.hitCopyCount, count: box.copyCount,
                   pastCap: box.pastCap.count, league: box.league)
    }

    private enum Row: Identifiable {
        case group(String, Int)
        case species(SpeciesVerdict)

        var id: String {
            switch self {
            case .group(let title, _): "group.\(title)"
            case .species(let verdict): verdict.id.rawValue
            }
        }
    }

    /// In one list, not one for each group: a lazy stack kept the old row on screen when a species changed its group.
    private var rows: [Row] {
        [("Meet a target", box.hits), ("May meet a target, CP not entered", box.possible), ("Have targets, none met", box.misses),
         ("Targets switched off", box.switchedOff), ("No targets in this league", box.withoutTargets)].flatMap { title, verdicts in
            verdicts.isEmpty ? [] : [.group(title, verdicts.count)] + verdicts.map(Row.species)
        }
    }

    @ViewBuilder private var unrecognized: some View {
        GroupHeader("Not recognized", count: box.unrecognized.count)
        Text("The game data in this app has no Pokemon by this name, so nothing was checked.").typeRole(.detail).foregroundStyle(.inkSoft)
        ForEach(box.unrecognized) { copy in
            VStack(alignment: .leading, spacing: 2) {
                Text(copy.pokemon.species).typeRole(.rowName).foregroundStyle(.ink)
                Text(copy.pokemon.stateText).typeRole(.detail).foregroundStyle(.inkSoft)
            }
            .card()
            .accessibilityElement(children: .combine)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            RouteLink(route: .entries) { LinkRow(title: "What is in your Box", detail: origins, symbol: "archivebox.fill") }
                .buttonStyle(.row)
                .accessibilityIdentifier("box.entries")
            Text(coverage).typeRole(.note).foregroundStyle(.inkSoft)
                .accessibilityIdentifier("box.coverage")
        }
        .padding(.top, Spacing.l)
    }
}

/// How much of the box is worth something in this league.
private struct BoxSummary: View {
    let share: Double
    let hits, count, pastCap: Int
    let league: League
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.m)) : AnyLayout(HStackLayout(spacing: Spacing.l))
        layout {
            if !type.isAccessibilitySize {
                Ring(share, tint: .gold, line: 9) { Image(systemName: "scope").font(.system(size: 26, weight: .bold)) }.frame(width: 78, height: 78)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("\(hits.formatted(.count)) of \(count.formatted(.count))").typeRole(.hero)
                Text("Pokemon \(hits == 1 ? "meets" : "meet") a target").typeRole(.rowName)
                if pastCap > 0 { Text("\(pastCap.formatted(.count)) past the cap, not checked").typeRole(.detail) }
            }
        }
        .heroCard(.hero(league))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(hits) of \(count) Pokemon \(hits == 1 ? "meets" : "meet") a target." + (pastCap > 0 ? " \(pastCap) past the cap, not checked." : ""))
        .accessibilityIdentifier("box.summary")
    }
}

private struct SpeciesRow: View {
    @Environment(AppModel.self) private var model
    let verdict: SpeciesVerdict
    let preset: BuildPreset
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let answer = BoxAnswers.shared.text(for: verdict.id, preset, model)
        // At the largest sizes the tile goes above, to leave the text the whole width.
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s)) : AnyLayout(HStackLayout(spacing: Spacing.m))
        layout {
            TypeTile(verdict.species.types)
            VStack(alignment: .leading, spacing: 3) {
                Text(verdict.species.name).typeRole(.rowName).foregroundStyle(.ink)
                Text(answer ?? " ").typeRole(.detail).foregroundStyle(.ink)
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    if !verdict.targets.isEmpty {
                        VerdictMark(verdict.hitCount > 0 ? .met : verdict.possibleCount > 0 ? .unchecked : .missed, size: 14)
                            .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
                    }
                    Text(verdict.headline).typeRole(.note).foregroundStyle(.inkSoft)
                }
            }
            if !type.isAccessibilitySize {
                Spacer(minLength: 0)
                Chevron()
            }
        }
        .multilineTextAlignment(.leading)
        .card(padding: Spacing.m)
        .accessibilityElement(children: .combine)
        .task(id: Request(preset: preset, question: AnyHashable(model.questionKey))) { await BoxAnswers.shared.load(verdict.id, preset, model) }
        .holdsReadiness(while: answer == nil)
    }

    private struct Request: Hashable {
        let preset: BuildPreset
        let question: AnyHashable
    }
}

/// The three ways in. No made-up Pokemon to look at.
private struct EmptyBox: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    Text("Which of your Pokemon should you power up?").typeRole(.hero).accessibilityAddTraits(.isHeader)
                    // At the largest sizes the button should be on the first screen.
                    if !type.isAccessibilitySize { Text("Three taps for the IVs, and you have the answer.").typeRole(.body) }
                }
                .heroCard(.hero(model.league), symbol: "chevron.up.2")
                Button("Check a Pokemon") { model.router.sheet = .check(CheckRequest()) }
                    .buttonStyle(.solid)
                    .accessibilityIdentifier("box.empty.check")
                VStack(alignment: .leading, spacing: Spacing.m) {
                    Text("Bring them all from Poke Genie").typeRole(.rowName).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
                    Text("Export your scans in Poke Genie and share the CSV file to \(appName), or choose the file here. The export needs Poke Genie's Scan Pro upgrade.")
                        .typeRole(.body).foregroundStyle(.inkSoft)
                    Button("Choose a Poke Genie file") { model.intake.isChoosingFile = true }
                        .buttonStyle(.outlined)
                        .accessibilityIdentifier("box.empty.choose")
                }
                .card()
                if !(model.data.migration?.receipts ?? []).isEmpty {
                    Button { model.router.sheet = .oldApp(.receipt) } label: {
                        LinkRow(title: "From the older app", detail: "What this app took over, and what it could not read.", symbol: "tray.and.arrow.down.fill")
                    }
                    .buttonStyle(.row)
                    .accessibilityIdentifier("box.empty.receipt")
                }
                Button("What are IVs?") { model.router.go(Destination("settings:help.start")!) }
                    .buttonStyle(.inline)
                    .accessibilityIdentifier("box.empty.help")
            }
            .padding(Spacing.l)
        }
        .accessibilityIdentifier("box.empty")
    }
}

extension String {
    /// For a phrase that goes on inside a sentence.
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
