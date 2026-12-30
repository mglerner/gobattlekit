import BattleCore
import BattleUI
import SwiftUI

/// Settings, where the data is from, backup, help and credits. A sheet.
struct SettingsScreen: View {
    @Environment(AppModel.self) private var model
    /// Opened at once, over the list.
    @State var page: SettingsPage?

    var body: some View {
        SettingsForm("Settings", id: "settings") {
            Section {
                Toggle("Best buddy levels", isOn: preference(\.bestBuddy))
                    .tint(.inkSoft) // The app's tint is white in the dark, like the knob.
                    .accessibilityIdentifier("settings.bestbuddy")
            } footer: {
                FormNote("On, every copy counts up to level 51 in Great and Ultra League, as it always does in Master League; off, only a copy already at level 50.5 or 51 does, because it must be a best buddy, and all others stop at level 50.")
            }
            Section {
                Toggle("Simulated targets", isOn: preference(\.showGeneratedTargets))
                    .tint(.inkSoft)
                    .accessibilityIdentifier("settings.simulated")
            } footer: {
                FormNote("Targets computed from battle simulations, beside the hand-picked ones. Off also takes them out of the Box and every count.")
            }
            Section {
                Picker("Play used for matchups", selection: preference(\.play)) {
                    play("PoGoDives", "Both sides use PvPoke's battle AI plus the PoGoDives rules.").tag(DivePlay.pogodives)
                    play("PvPoke", "Both sides use PvPoke's battle AI, as on pvpoke.com.").tag(DivePlay.pvpoke)
                }
                .pickerStyle(.inline)
                .labelsHidden()
                .accessibilityIdentifier("settings.play")
            } header: {
                FormHeader("Play used for matchups")
            }
            AskSettings()
            Section {
                link("Game data and downloads", .data, "data")
                link("Export and import", .backup, "backup")
            }
            Section {
                link("Help", .help, "help")
                link("Credits", .credits, "credits")
                link("Legal", .legal, "legal")
                link("About", .about, "about")
            }
        }
        .navigationDestination(for: SettingsPage.self) { SettingsPageView(page: $0) }
        .navigationDestination(item: $page) { SettingsPageView(page: $0) }
    }

    private func play(_ name: String, _ meaning: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).foregroundStyle(.ink)
            FormNote(meaning)
        }
        .accessibilityElement(children: .combine)
    }

    private func link(_ title: String, _ page: SettingsPage, _ id: String) -> some View {
        NavigationLink(title, value: page).accessibilityIdentifier("settings.\(id)")
    }

    private func preference<Value: Sendable>(_ path: WritableKeyPath<Preferences, Value> & Sendable) -> Binding<Value> {
        Binding { model.data.preferences[keyPath: path] } set: { value in
            Task { await model.change { $0.preferences[keyPath: path] = value } }
        }
    }
}
