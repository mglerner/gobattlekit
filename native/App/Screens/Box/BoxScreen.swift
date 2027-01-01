import BattleCore
import BattleUI
import SwiftUI

/// The player's copies by species: one list, by name.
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
    @State private var showsWithoutData = false

    /// "Targets cover 68 species in Great League. The simulated ones are from Dec 19, 2026."
    private var coverage: String {
        let count = model.results?.coverage[box.league] ?? 0
        let date = model.data.preferences.showGeneratedTargets ? model.game?.bundled.vintages[box.league]?.blobDate : nil
        return (count == 0 ? "No targets in \(box.league.label) League." : "Targets cover \(count) species in \(box.league.label) League.")
            + (date.map { " The simulated ones are from \(dateText($0))\(model.outdatedTargets(in: box.league) == nil ? "" : "; the game data has changed since")." } ?? "")
            + (box.hasSwitchedOff ? " " + NoTargets.switchedOffNote : "")
            + (preset == .allShields ? "" : " Scores, wins and builds here are for \(preset == .oneShield ? "1v1" : preset.label.lowercased()), as chosen on a Pokemon page.")
    }

    /// "60 imported, 3 typed in"
    private var origins: String {
        let imported = model.data.imported.count, manual = model.data.manual.count
        return [imported > 0 ? "\(imported) imported" : nil, manual > 0 ? "\(manual) typed in" : nil].compactMap(\.self).joined(separator: ", ")
    }

    var body: some View {
        let listed = box.listed
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Spacing.s) {
                BoxSummary(box: box)
                Button("Check a Pokemon") { model.router.sheet = .check(CheckRequest()) }
                    .buttonStyle(.solid)
                    .padding(.vertical, Spacing.xs)
                    .accessibilityIdentifier("box.check")
                ForEach(listed) { row($0) }
                if !box.withoutData.isEmpty {
                    // Open where there is nothing else to see.
                    let isOpen = showsWithoutData || listed.isEmpty
                    Button { showsWithoutData.toggle() } label: {
                        HStack(spacing: 6) {
                            Text("No data in this league (\(box.withoutData.count))")
                            if !listed.isEmpty { Image(systemName: "chevron.down").imageScale(.small).rotationEffect(.degrees(isOpen ? 180 : 0)) }
                        }
                    }
                    .buttonStyle(.inline)
                    .allowsHitTesting(!listed.isEmpty)
                    .accessibilityValue(isOpen ? "Open" : "Closed")
                    .accessibilityIdentifier("box.nodata")
                    if isOpen {
                        Text("The app has no battle results and no targets for these, only their IV rank.").typeRole(.note).foregroundStyle(.inkSoft)
                        ForEach(box.withoutData) { row($0) }
                    }
                }
                if !box.unrecognized.isEmpty { unrecognized }
                footer
            }
            .padding(Spacing.l)
        }
    }

    private func row(_ verdict: SpeciesVerdict) -> some View {
        RouteLink(route: .pokemon(verdict.id)) { SpeciesRow(verdict: verdict, preset: preset) }
            .buttonStyle(.row)
            .accessibilityIdentifier("box.row.\(verdict.id.rawValue)")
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

/// "63 Pokemon, 11 species"
private struct BoxSummary: View {
    let box: BoxVerdict

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            CountUp(box.copyCount) { "\($0.formatted(.count)) Pokemon".tidy }.typeRole(.hero)
            Text("\(box.speciesCount.formatted(.count)) species").typeRole(.rowName)
        }
        .heroCard(.hero(box.league), symbol: "archivebox.fill")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(box.copyCount.formatted(.count)) Pokemon, \(box.speciesCount.formatted(.count)) species.")
        .accessibilityIdentifier("box.summary")
    }
}

private struct Request: Hashable {
    let preset: BuildPreset
    let question: AnyHashable
}

/// One species: which copy is best and by what, and targets if a copy meets one.
struct SpeciesRow: View {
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
                if let line = verdict.boxLine {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        if !type.isAccessibilitySize { Image(systemName: "scope").imageScale(.small).accessibilityHidden(true) }
                        Text(line)
                    }
                    .typeRole(.note).foregroundStyle(.inkSoft)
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
                    if !type.isAccessibilitySize { Text("Enter the IVs from the appraisal to see how it ranks.").typeRole(.body) }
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
