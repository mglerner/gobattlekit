import BattleCore
import BattleUI
import SwiftUI

/// What the last import brought, and what became of every row.
struct ImportSummaryScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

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
                        if let hits = facts.first(where: { $0.id == "hits" }) {
                            HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                                Image(systemName: "scope").foregroundStyle(.gold).accessibilityHidden(true)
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
                    let best = model.results?.box.hits.prefix(3) ?? []
                    if !best.isEmpty {
                        VStack(alignment: .leading, spacing: Spacing.s) {
                            GroupHeader("Start with")
                            ForEach(best) { verdict in
                                Button { model.router.go(.push(.box, [.pokemon(verdict.id)])) } label: {
                                    HStack(spacing: Spacing.m) {
                                        TypeTile(verdict.species.types)
                                        LinkText(title: verdict.species.name, detail: verdict.headline)
                                    }
                                    .card(padding: Spacing.m)
                                    .accessibilityElement(children: .combine)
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
        let past = box.pastCap.intersection(imported).count
        let unrecognized = box.unrecognized.count { imported.contains($0.id) }
        let league = "\(box.league.label) League"
        var facts = [ImportFact(id: "hits", title: "\(hits) \(hits == 1 ? "meets" : "meet") a target",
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
