import BattleCore
import BattleUI
import SwiftUI
import UIKit

/// The string to paste into the game's storage search, and what it is worth.
struct SearchSection: View {
    @Environment(AppModel.self) private var model
    let verdict: SpeciesVerdict
    /// Nil is any of the targets.
    @State private var chosen: String?
    @State private var result: SearchVerdict?
    @State private var isCopied = false

    var body: some View {
        PageSection("Find more in the game") {
            if verdict.targets.count > 1 {
                Picker("For", selection: $chosen) {
                    Text("Any of the \(verdict.targets.count) targets").tag(String?.none)
                    ForEach(verdict.targets) { Text($0.name).tag(String?.some($0.id)) }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .padding(.leading, -Spacing.m)  // the menu's own inset
                .frame(minHeight: minimumTouchSize)
                .accessibilityIdentifier("pokemon.search.target")
            }
            switch result {
            case nil: EmptyView()
            case .found(let search): found(search)
            case .nothingQualifies:
                note("No IV spread of \(verdict.species.name) can meet this at level \(levelText(verdict.maxLevel)).")
            case .notSearchable:
                note("The game cannot search for this Pokemon by name, and its number is not in the data.")
            }
        }
        .holdsReadiness(while: result == nil)
        .task(id: Request(results: model.results?.id, chosen: chosen, targets: verdict.targets, maxLevel: verdict.maxLevel, league: verdict.league)) {
            let targets = verdict.targets.filter { chosen == nil || $0.id == chosen }, id = verdict.id
            guard let engine = model.results?.engine else { return }
            let result = await Task.detached { engine.search(for: id, targets: targets) }.value
            guard !Task.isCancelled else { return }
            self.result = result
            isCopied = false
        }
    }

    private struct Request: Hashable {
        /// Other game data gives other stats, and so another string for the same targets.
        let results: UUID?
        let chosen: String?
        let targets: [CheckedTarget]
        let maxLevel: Double
        let league: League
    }

    private func note(_ text: String) -> some View { Text(text).typeRole(.body).foregroundStyle(.ink) }

    @ViewBuilder private func found(_ search: SearchString) -> some View {
        Text(search.text).typeRole(.body).foregroundStyle(.ink).textSelection(.enabled)
            .padding(Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.surfaceRaised, in: .rect(cornerRadius: 8))
            .accessibilityIdentifier("pokemon.search.text")
        Text(SearchVerdict.honesty(search)
            + (SearchVerdict.isMostlyNoise(search) ? " Expect to check many that do not." : ""))
            .typeRole(.detail).foregroundStyle(.ink)
            .accessibilityIdentifier("pokemon.search.honesty")
        Button {
            UIPasteboard.general.string = search.text
            isCopied = true
        } label: {
            Label(isCopied ? "Copied" : "Copy search string", systemImage: isCopied ? "checkmark" : "doc.on.doc")
                .typeRole(.rowName)
        }
        .buttonStyle(.outlined)
        .accessibilityIdentifier("pokemon.search.copy")
        Text("The game can only search by appraisal bars. Paste it in your Pokemon storage, then check what it finds.")
            .typeRole(.detail).foregroundStyle(.inkSoft)
    }
}
