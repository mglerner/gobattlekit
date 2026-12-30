import BattleCore
import BattleUI
import SwiftUI

/// What the last import brought, and what became of every row.
struct ImportSummaryScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var type
    /// Nil while they are looked for. The rest does not wait for them.
    @State private var newFirst: [NewFirst]?

    private var standings: BoxStandings? { BoxAnswers.shared.standings(BuildChoices.shared.preset, model) }

    private struct NewFirst: Identifiable {
        let species: Species
        let sentence: String
        var id: SpeciesID { species.id }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.m) {
                if model.data.importedAt == nil {
                    Text("Nothing was imported yet.").typeRole(.body).foregroundStyle(.ink)
                } else {
                    let facts = model.importFacts
                    VStack(alignment: .leading, spacing: Spacing.s) {
                        Text("\(model.data.imported.count) Pokemon imported").typeRole(.hero)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("import.count")
                        if let text = standings?.wholeBoxText {
                            HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                                if !type.isAccessibilitySize { Image(systemName: "hammer.fill").foregroundStyle(.gold).accessibilityHidden(true) }
                                Text(text.tidy)
                            }
                            .typeRole(.rowName)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(text)
                            .accessibilityIdentifier("import.builds")
                        }
                        if let hits = facts.first(where: { $0.id == "hits" }) {
                            HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                                if !type.isAccessibilitySize { Image(systemName: "scope").foregroundStyle(.gold).accessibilityHidden(true) }
                                Text("\(hits.title) in \(model.league.label) League.")
                            }
                            .typeRole(.body)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("import.hits")
                        }
                        if let text = replacedText { Text(text).typeRole(.detail) }
                    }
                    .heroCard(.hero(model.league), symbol: "tray.and.arrow.down.fill")
                    Button("See your Box") { model.router.go(.push(.box, [])) }
                        .buttonStyle(.solid)
                        .accessibilityIdentifier("import.box")
                    if let newFirst, !newFirst.isEmpty {
                        VStack(alignment: .leading, spacing: Spacing.s) {
                            GroupHeader("New since the last import", count: newFirst.count)
                            ForEach(newFirst.prefix(5)) { row($0.species, $0.sentence, "import.new") }
                            if newFirst.count > 5 { Text("And \(newFirst.count - 5) more.").typeRole(.note).foregroundStyle(.inkSoft) }
                        }
                    }
                    let best = (standings?[.inBuild] ?? []).filter { species in newFirst?.contains { $0.id == species.id } != true }.prefix(3)
                    if !best.isEmpty {
                        VStack(alignment: .leading, spacing: Spacing.s) {
                            GroupHeader(BuildStanding.inBuild.title)
                            ForEach(best) { verdict in
                                Button { model.router.go(.push(.box, [.pokemon(verdict.id)])) } label: {
                                    SpeciesRow(verdict: verdict, preset: BuildChoices.shared.preset, isReady: true)
                                }
                                .buttonStyle(.row)
                                .accessibilityIdentifier("import.row.\(verdict.id.rawValue)")
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: Spacing.s) {
                        GroupHeader("What was left out")
                        ForEach(facts.filter { $0.id != "hits" }) { FactRow(fact: $0).card(padding: Spacing.m) }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.l)
        }
        .screenBackground(model.league.accent)
        .navigationTitle("Import")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("close") }
        }
        .accessibilityIdentifier("import")
        .task(id: model.questionKey) {
            await BoxAnswers.shared.loadStandings(BuildChoices.shared.preset, model)
            await findNewFirst()
        }
        .holdsReadiness(while: newFirst == nil)
    }

    private func row(_ species: Species, _ text: String, _ id: String) -> some View {
        Button { model.router.go(.push(.box, [.pokemon(species.id)])) } label: {
            HStack(spacing: Spacing.m) {
                TypeTile(species.types)
                LinkText(title: species.name, detail: text)
            }
            .card(padding: Spacing.m)
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.row)
        .accessibilityIdentifier("\(id).\(species.id.rawValue)")
    }

    /// The species whose page now puts another copy first than it did before this import, by the same data and settings.
    private func findNewFirst() async {
        guard let before = model.intake.lastImport?.before, !before.isEmpty else { return newFirst = [] }
        guard model.isSettled, let box = model.results?.box else { return }
        let preset = BuildChoices.shared.preset
        var found: [NewFirst] = []
        for verdict in box.all {
            guard let now = model.question(about: verdict.id) else { return }
            let then = BuildDesk.Question(id: now.id, league: now.league, box: before, engine: now.engine, species: now.species, simulated: now.simulated)
            let state = BundledDives.state(in: now.league, await BuildDesk.shared.builds(for: now.id, in: now.league))
            guard let old = await BuildDesk.shared.facts(then, state), let new = await BuildDesk.shared.facts(now, state) else { continue }
            if Task.isCancelled { return }
            if let sentence = old.recommendations[preset].flatMap({ new.recommendations[preset]?.newFirstSentence(since: $0, missing: new.missing) }) {
                found.append(NewFirst(species: verdict.species, sentence: sentence))
            }
        }
        newFirst = found
    }

    private var replacedText: String? {
        guard let result = model.intake.lastImport else { return nil }
        let replaced = result.replaced == 0 ? "" : "They replace the \(result.replaced) of the import before."
        let manual = model.data.manual.count
        let kept = manual == 0 ? "" : manual == 1 ? "The one you typed in was kept." : "The \(manual) you typed in were kept."
        let text = [replaced, kept].filter { !$0.isEmpty }.joined(separator: " ")
        return text.isEmpty ? nil : text
    }
}

/// One number about an import, and what it means.
struct ImportFact: Identifiable {
    let id: String
    let title: String
    let detail: String
}

struct FactRow: View {
    let fact: ImportFact

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(fact.title).typeRole(.rowName).foregroundStyle(.ink)
            Text(fact.detail).typeRole(.detail).foregroundStyle(.inkSoft)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("import.\(fact.id)")
    }
}

extension AppModel {
    /// Where the imported Pokemon stand in the league that is chosen now. Nothing that was left out goes unsaid.
    var importFacts: [ImportFact] {
        guard let box = results?.box, !data.imported.isEmpty else { return [] }
        let imported = Set(data.imported.map(\.id))
        let all = box.all
        let hits = Set(all.flatMap { $0.copies.filter { $0.metCount > 0 }.map(\.id) }).intersection(imported).count
        let checked = box.checkedCopies.intersection(imported).count
        let past = box.pastCap.intersection(imported).count
        let unrecognized = box.unrecognized.count { imported.contains($0.id) }
        let league = "\(box.league.label) League"
        var facts = [ImportFact(id: "hits", title: checked == 0 ? "None of these was checked against a target" : "\(hits) of these \(checked) that were checked \(hits == 1 ? "meets" : "meet") a target",
                                detail: "In \(league). Targets are checked again for each league.")]
        if past > 0 {
            facts.append(.init(id: "overcap", title: "\(past) already past the cap",
                               detail: "Too powered up for \(league), so not checked. They are in your Box and say so."))
        }
        if unrecognized > 0 {
            facts.append(.init(id: "unrecognized", title: "\(unrecognized) not recognized",
                               detail: "The game data in this app has no Pokemon by that name. They are at the end of your Box."))
        }
        switch data.skippedRows {
        case nil: facts.append(.init(id: "skipped", title: "Unreadable rows not counted", detail: "This import was made by an older version of the app, which did not count them."))
        case 0?: facts.append(.init(id: "skipped", title: "No unreadable rows", detail: "Every row of the file is in your Box."))
        case let rows?: facts.append(.init(id: "skipped", title: "\(rows) unreadable \(rows == 1 ? "row" : "rows") left out",
                                           detail: "IVs, CP or another value were missing or impossible. Scan \(rows == 1 ? "it" : "them") again in Poke Genie, or type \(rows == 1 ? "it" : "them") in."))
        }
        return facts
    }
}
