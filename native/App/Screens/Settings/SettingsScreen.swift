import BattleCore
import BattleUI
import SwiftUI

/// Settings, where the data is from, help and credits.
struct SettingsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollViewReader { scroll in
            form
            #if DEBUG
                .task { Harness.scrollToEnd { scroll.scrollTo("end", anchor: .bottom) } }
            #endif
        }
    }

    private var form: some View {
        Form {
            Section {
                Toggle("Best buddy levels", isOn: preference(\.bestBuddy))
                    .tint(.inkSoft) // The app's tint is white in the dark, like the knob.
                    .accessibilityIdentifier("settings.bestbuddy")
            } footer: {
                Text("Power up to level 51 in Great and Ultra League instead of 50. It is for best buddies only. Master League always counts to 51.").foregroundStyle(.inkSoft)
            }
            Section {
                Toggle("Simulated targets", isOn: preference(\.showGeneratedTargets))
                    .tint(.inkSoft) // The app's tint is white in the dark, like the knob.
                    .accessibilityIdentifier("settings.simulated")
            } footer: {
                Text("Targets computed from battle simulations, beside those written by people.").foregroundStyle(.inkSoft)
            }
            if let game = model.game {
                Section(header: header("Where the data is from")) {
                    ForEach(League.allCases, id: \.self) { league in
                        if let vintage = game.bundled.vintages[league] {
                            fact("Simulated targets, \(league.label)", "\(dateText(vintage.blobDate)), level \(levelText(vintage.levelCap))")
                        } else {
                            fact("Simulated targets, \(league.label)", "None")
                        }
                    }
                    fact("Targets by people", "Date unknown")
                    fact("Species and moves", "PvPoke, \(dateText(game.dates.gamemaster))")
                    if let rankings = game.dates.rankings["great"] { fact("Rankings", "PvPoke, \(dateText(rankings))") }
                    Text("This version uses only the data that came with it and does not look for newer data.")
                        .foregroundStyle(.inkSoft)
                }
            }
            Section(header: header("Help")) { Text("Not built yet.").foregroundStyle(.inkSoft) }
            Section(header: header("Credits")) {
                Text("Game data and rankings: PvPoke by EmpoleonDynamite (MIT license).")
                Text("Simulated targets: pogodives.com.")
                Text("This is an unofficial fan project. It is not affiliated with, endorsed, sponsored or approved by Niantic, Nintendo, The Pokemon Company, Game Freak or Poke Genie. Pokemon and Pokemon GO are trademarks of their respective owners.")
                    .foregroundStyle(.inkSoft)
                    .id("end")
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }.accessibilityIdentifier("close")
            }
        }
    }

    private func header(_ title: String) -> some View { Text(title).foregroundStyle(.inkSoft) }

    private func fact(_ name: String, _ value: String) -> some View {
        LabeledContent(name) { Text(value).foregroundStyle(.inkSoft) }
    }

    private func preference(_ path: WritableKeyPath<Preferences, Bool> & Sendable) -> Binding<Bool> {
        Binding { model.data.preferences[keyPath: path] } set: { value in
            Task { await model.change { $0.preferences[keyPath: path] = value } }
        }
    }
}
