import BattleCore
import BattleUI
import SwiftUI

/// The player's copies by species: first those with a copy in a build. Targets are the second line.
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
    @Environment(\.dynamicTypeSize) private var type

    /// "Targets cover 68 species in Great League. The simulated ones are from Dec 19, 2026."
    private var coverage: String {
        let count = model.results?.coverage[box.league] ?? 0
        let date = model.data.preferences.showGeneratedTargets ? model.game?.bundled.vintages[box.league]?.blobDate : nil
        return (count == 0 ? "No targets in \(box.league.label) League." : "Targets cover \(count) species in \(box.league.label) League.")
            + (date.map { " The simulated ones are from \(dateText($0))\(model.outdatedTargets(in: box.league) == nil ? "" : "; the game data has changed since")." } ?? "")
            + (box.hasSwitchedOff ? " " + NoTargets.switchedOffNote : "")
            + (preset == .allShields ? "" : " Builds here are for \(preset == .oneShield ? "1v1" : preset.label.lowercased()), as chosen on a Pokemon page.")
    }

    /// "60 imported, 3 typed in"
    private var origins: String {
        let imported = model.data.imported.count, manual = model.data.manual.count
        return [imported > 0 ? "\(imported) imported" : nil, manual > 0 ? "\(manual) typed in" : nil].compactMap(\.self).joined(separator: ", ")
    }

    var body: some View {
        let ready = Set((standings?.groups ?? []).filter { $0.standing == .inBuild }.flatMap(\.species).map(\.id))
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Spacing.s) {
                summary
                Button("Check a Pokemon") { model.router.sheet = .check(CheckRequest()) }
                    .buttonStyle(.solid)
                    .padding(.top, Spacing.xs)
                    .accessibilityIdentifier("box.check")
                if type.isAccessibilitySize {
                    ForEach(summary.notes, id: \.self) { Text($0).typeRole(.detail).foregroundStyle(.ink) }.accessibilityHidden(true)  // the summary says them
                }
                ForEach(rows) { row in
                    switch row {
                    case .group(let standing, let count): GroupHeader(standing.title, count: count, note: standing.note(in: box.league, isFirst: standing == standings?.groups.first?.standing))
                    case .species(let verdict):
                        RouteLink(route: .pokemon(verdict.id)) { SpeciesRow(verdict: verdict, preset: preset, isReady: ready.contains(verdict.id)) }
                            .buttonStyle(.row)
                            .accessibilityIdentifier("box.row.\(verdict.id.rawValue)")
                    }
                }
                if !box.unrecognized.isEmpty { unrecognized }
                footer
            }
            .padding(Spacing.l)
        }
        .task(id: Request(preset: preset, question: AnyHashable(model.questionKey))) { await BoxAnswers.shared.loadStandings(preset, model) }
        .holdsReadiness(while: standings == nil)
    }

    private var standings: BoxStandings? { BoxAnswers.shared.standings(preset, model) }

    private var summary: BoxSummary {
        BoxSummary(standings: standings, box: box, isOutdated: model.outdatedTargets(in: box.league) != nil)
    }

    private enum Row: Identifiable {
        case group(BuildStanding, Int)
        case species(SpeciesVerdict)

        var id: String {
            switch self {
            case .group(let standing, _): "group.\(standing)"
            case .species(let verdict): verdict.id.rawValue
            }
        }
    }

    /// In one list, not one for each group: a lazy stack kept the old row on screen when a species changed its group.
    private var rows: [Row] {
        (standings?.groups ?? []).flatMap { [.group($0.standing, $0.species.count)] + $0.species.map(Row.species) }
    }

    @ViewBuilder private var unrecognized: some View {
        GroupHeader("Not recognized", count: box.unrecognized.count)
        Text("The game data in this app has no Pokemon by this name, so nothing was checked.").typeRole(.detail).foregroundStyle(.inkSoft)
        ForEach(box.unrecognized) { copy in
            VStack(alignment: .leading, spacing: 2) {
                Text(copy.pokemon.species).typeRole(.rowName).foregroundStyle(.ink)
                Text(copy.pokemon.cpAndLevel).typeRole(.detail).foregroundStyle(.inkSoft)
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

/// How many species have a copy in a build, then how many copies meet a target. Only the second where no builds are published.
private struct BoxSummary: View {
    /// Nil for a moment, while they are worked out.
    let standings: BoxStandings?
    let box: BoxVerdict
    /// The app works with newer game data than the simulated targets here.
    let isOutdated: Bool
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.m)) : AnyLayout(HStackLayout(spacing: Spacing.l))
        layout {
            if !type.isAccessibilitySize {
                Ring(share, tint: .gold, line: 9) { Image(systemName: hasBuilds ? "hammer.fill" : "scope").font(.system(size: 26, weight: .bold)) }
                    .frame(width: 78, height: 78)
            }
            VStack(alignment: .leading, spacing: 2) {
                figure.typeRole(.hero)
                Text((standings?.figureText ?? hitsText).tidy).typeRole(.rowName)
                // At the largest sizes they go under the button, which should be on the first screen.
                if !type.isAccessibilitySize { ForEach(notes, id: \.self) { Text($0.tidy).typeRole(.detail) } }
            }
        }
        .opacity(standings == nil ? 0 : 1)
        .heroCard(.hero(box.league))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((["\(standings?.figure ?? hits) \(standings?.figureText ?? hitsText)"] + notes).map { $0 + "." }.joined(separator: " "))
        .accessibilityIdentifier("box.summary")
    }

    @ViewBuilder private var figure: some View {
        if let standings, hasBuilds { CountUp(standings.inBuild) { "\($0) of \(standings.withBuilds)" } } else { Text(hits) }
    }

    private var hasBuilds: Bool { standings?.figure != nil }
    private var share: Double {
        if let standings, hasBuilds { return Double(standings.inBuild) / Double(standings.withBuilds) }
        return Double(box.hitCopyCount) / Double(max(box.checkedCopies.count, 1))
    }
    private var hits: String { box.hitFigure }
    private var hitsText: String { box.hitText }
    var notes: [String] {
        [standings?.unsureText, standings?.restText, hasBuilds ? "\(hits) \(hitsText)" : nil, isOutdated ? BoxVerdict.outdatedText : nil,
         box.countText { $0.formatted(.count) }].compactMap(\.self)
    }
}

private struct Request: Hashable {
    let preset: BuildPreset
    let question: AnyHashable
}

/// One species: which copy to power up or use, then its targets.
struct SpeciesRow: View {
    @Environment(AppModel.self) private var model
    let verdict: SpeciesVerdict
    let preset: BuildPreset
    /// A golden edge, for those under "In a build". The words say it too.
    var isReady = false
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
                        VerdictMark(.init(verdict.reach), size: 14)
                            .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
                    }
                    Text(verdict.notedHeadline).typeRole(.note).foregroundStyle(.inkSoft)
                }
            }
            if !type.isAccessibilitySize {
                Spacer(minLength: 0)
                Chevron()
            }
        }
        .multilineTextAlignment(.leading)
        .card(padding: Spacing.m)
        .overlay { if isReady { RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(.gold, lineWidth: 1.5) } }
        .accessibilityElement(children: .combine)
        .task(id: Request(preset: preset, question: AnyHashable(model.questionKey))) { await BoxAnswers.shared.load(verdict.id, preset, model) }
        .holdsReadiness(while: answer == nil)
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
    /// For a phrase that goes on inside a sentence. "IV rank" stays as it is.
    var lowercasedFirst: String { dropFirst().first?.isUppercase == true ? self : prefix(1).lowercased() + dropFirst() }
}
