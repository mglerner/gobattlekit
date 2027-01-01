import BattleCore
import BattleUI
import SwiftUI

/// Where every number is from and as of when, what is downloaded, and how to stop that.
struct DataPage: View {
    @Environment(AppModel.self) private var model
    /// Of the builds and matchups in the app.
    @State private var simulated: [League: String] = [:]

    private var updates: DataUpdates { model.updates }
    private var isOfflineOnly: Bool { model.data.preferences.offlineOnly }

    var body: some View {
        SettingsForm("Game data", id: "settings.data") {
            Section {
                Text(state).foregroundStyle(.ink).accessibilityIdentifier("settings.data.state")
                Button {
                    Task { await model.refreshGameData(force: true) }
                } label: {
                    HStack {
                        Text(updates.isUpdating ? "Checking" : "Refresh now")
                        Spacer()
                        if updates.isUpdating { ProgressView().accessibilityHidden(true) }
                    }
                }
                .disabled(updates.isUpdating || isOfflineOnly)
                .accessibilityIdentifier("settings.data.refresh")
                Toggle("Offline only", isOn: Binding { isOfflineOnly } set: { value in
                    Task {
                        await model.change { $0.preferences.offlineOnly = value }
                        if !value { await model.refreshGameData() }
                    }
                })
                .accessibilityIdentifier("settings.data.offline")
            } footer: {
                FormNote("Offline only stops every download. The app works with what is on this phone.")
            }

            Section {
                fact("Species and moves", updates.status.gamemasterDay, isDownloaded: updates.status.isGamemasterDownloaded)
                    .accessibilityIdentifier("settings.data.gamemaster")
                fact("Rankings", updates.status.rankingsDay, isDownloaded: updates.status.areRankingsDownloaded)
            } header: {
                FormHeader("From PvPoke")
            }

            Section {
                if let outdated = League.allCases.lazy.compactMap({ model.outdatedTargets(in: $0) }).first {
                    Text("Computed \(dateText(outdated.blobDate)), against older game data than the app now uses. If a move or a stat has changed since, what they promise may no longer hold.")
                        .foregroundStyle(.ink)
                        .accessibilityIdentifier("settings.data.outdated")
                }
                ForEach(League.allCases, id: \.self) { league in
                    if let vintage = model.game?.bundled.vintages[league] {
                        row("\(league.label) League", "Computed \(dateText(vintage.blobDate)), for level \(levelText(vintage.levelCap))")
                    } else {
                        row("\(league.label) League", "None")
                    }
                }
            } header: {
                FormHeader("Simulated targets")
            } footer: {
                FormNote("They come with the app and change only when the app is updated. So do the hand-picked targets, which are from June 2026 or earlier.")
            }

            Section {
                ForEach(League.allCases.filter { simulated[$0] != nil }, id: \.self) { league in
                    row("\(league.label) League", simulated[league]!).accessibilityIdentifier("settings.data.simulated.\(league.rawValue)")
                }
                row("Downloaded battle results", dives).accessibilityIdentifier("settings.data.dives")
                if let problem = updates.diveProblem { Text(problem.text("PoGoDives")).foregroundStyle(.ink) }
            } header: {
                FormHeader("Builds and battle results from PoGoDives")
            } footer: {
                FormNote("Those for Great and Ultra League come with the app. None are published for Master League.")
            }

            Section {
                Text("Once a day, from PvPoke's files at raw.githubusercontent.com: species, moves and rankings.")
                Text("From pogodives.com, when battle results that did not come with the app are first needed: the list of what it has, and the file for that Pokemon.")
                Text("Downloads send nothing about you: no name or identifier, none of your Pokemon, their IVs or your targets. As with any download, the server sees your internet address, and pogodives.com which species' file is asked for.")
                Text("Two links take something along when you touch them, so that the site receives it: Compare on pogodives.com, the IVs of up to six of your copies; See the spreads on pvpivs.com, what the target asks for.")
                Text("The link named after a Pokemon, such as Sableye on pogodives.com, writes your copies of it into the address: what each is, its IVs and level, and whether it is lucky, for up to 200. They are in the part after the #, which a browser does not send to a site: the page reads them on your phone.")
            } header: {
                FormHeader("What is downloaded")
            }
            .foregroundStyle(.ink)
        }
        .task {
            for league in League.allCases { simulated[league] = await BuildDesk.shared.simulated(in: league) }
        }
    }

    /// One sentence or two on how the data stands.
    private var state: String {
        let checked = updates.status.checkedAt.map { "Last checked \($0.formatted(date: .abbreviated, time: .shortened))." }
        if isOfflineOnly { return "Offline only is on. " + (checked ?? "Nothing was downloaded yet.") }
        if updates.isUpdating { return "Checking for newer data. " + (checked ?? "") }
        if let problem = updates.problem {
            return problem.text("PvPoke") + (checked.map { " The app uses the data it has. " + $0 } ?? " The app uses the data that came with it.")
        }
        return checked.map { "Up to date. " + $0 } ?? "Not checked yet."
    }

    private var dives: String {
        let count = updates.status.diveCount
        guard count > 0 else { return "None yet" }
        return "\(count) \(count == 1 ? "file" : "files"), \(updates.status.diveBytes.formatted(.byteCount(style: .file)))"
    }

    private func fact(_ name: String, _ day: String, isDownloaded: Bool) -> some View {
        row(name, "\(dateText(day)), \(isDownloaded ? "downloaded" : "came with the app")")
    }

    private func row(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).foregroundStyle(.ink)
            Text(value).typeRole(.detail).foregroundStyle(.inkSoft)
        }
        .accessibilityElement(children: .combine)
    }
}
