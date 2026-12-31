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
                    .accessibilityIdentifier("settings.bestbuddy")
            } footer: {
FormNote("On: every copy counts up to level 51 in Great and Ultra League. Off: up to level 50, except copies already above it. Master League always uses 51.")
            }
            Section {
                Toggle("Simulated targets", isOn: preference(\.showGeneratedTargets))
                    .accessibilityIdentifier("settings.simulated")
            } footer: {
                FormNote("Targets computed from battle simulations, beside the hand-picked ones. Off also takes them out of the Box and every count.")
            }
            Section {
                Picker("Battle AI for comparing copies", selection: preference(\.play)) {
                    play("PoGoDives", "Both sides use PvPoke's battle AI plus the PoGoDives rules.").tag(DivePlay.pogodives)
                    play("PvPoke", "Both sides use PvPoke's battle AI, as on pvpoke.com.").tag(DivePlay.pvpoke)
                }
                .pickerStyle(.inline)
                .labelsHidden()
                .accessibilityIdentifier("settings.play")
            } header: {
                FormHeader("Battle AI for comparing copies")
            }
            Section {
                Toggle("Wait after each answer", isOn: preference(\.waitsAfterAnswer))
                    .accessibilityIdentifier("settings.wait")
            } header: {
                FormHeader("Practice")
            } footer: {
                FormNote("On: the next question waits until you tap Next. Off: after a right answer it comes by itself. With VoiceOver, Switch Control or very large text it always waits.")
            }
            AskSettings()
            Section {
                link("Game data and downloads", .data, "data", "arrow.down.circle")
                link("Export and import", .backup, "backup", "externaldrive")
            }
            Section {
                link("Help", .help, "help", "questionmark.circle")
                link("Credits", .credits, "credits", "person.2")
                link("Legal", .legal, "legal", "doc.text")
                link("About", .about, "about", "info.circle")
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

    private func link(_ title: String, _ page: SettingsPage, _ id: String, _ symbol: String) -> some View {
        NavigationLink(value: page) { Label { Text(title).foregroundStyle(.ink) } icon: { Image(systemName: symbol).foregroundStyle(.brand) } }
            .accessibilityIdentifier("settings.\(id)")
    }

    private func preference<Value: Sendable>(_ path: WritableKeyPath<Preferences, Value> & Sendable) -> Binding<Value> {
        Binding { model.data.preferences[keyPath: path] } set: { value in
            Task { await model.change { $0.preferences[keyPath: path] = value } }
        }
    }
}
