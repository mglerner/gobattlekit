import BattleCore
import BattleUI
import SwiftUI

struct CreditsPage: View {
    @Environment(AppModel.self) private var model

    /// Bundled targets with a source of their own, by species. The simulated ones are credited together.
    private var sources: [(species: String, source: String)] {
        guard let game = model.game else { return [] }
        return game.bundled.targets.entries.compactMap { entry in
            guard let id = entry.id, let species = game.species[id], let credit = Self.credits[id.rawValue] else { return nil }
            return (species.name, credit)
        }
    }

    /// The people behind the targets file's `sources`, without its notes on how the file was made.
    private static let credits = [
        "florges": "Inadequance, \"A Deep Dive into Chilling Water Florges!\" on YouTube",
        "baxcalibur": "PoGoDives, June 20, 2026",
    ]

    var body: some View {
        SettingsForm("Credits", id: "settings.credits") {
            Section {
                Text("Species, moves and rankings are from PvPoke, by EmpoleonDynamite.")
                WebLink("pvpoke.com", "https://pvpoke.com")
                Text(Notices.unwrapped(Notices.pvpoke)).typeRole(.note).textSelection(.enabled).accessibilityIdentifier("settings.credits.mit")
            } header: { FormHeader("PvPoke") }
            Section {
                Text("Simulated targets and battle results are from pogodives.com, made with gopvpsim, a Python port of PvPoke's simulator by the author of this app.")
                WebLink("pogodives.com", "https://pogodives.com")
            } header: { FormHeader("PoGoDives") }
            Section {
                ForEach(sources, id: \.species) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.species)
                        Text(item.source).typeRole(.detail).foregroundStyle(.inkSoft)
                    }
                    .accessibilityElement(children: .combine)
                }
                WebLink("Florges video", "https://www.youtube.com/watch?v=KXLWLcOw3G4")
            } header: { FormHeader("Sources of targets") }
            Section {
                Text("IV research by Ryan Swag, JRE47, DragapultSim and HomeSliceHenry, through GamePress and Pokemon GO Hub.")
                WebLink("Ryan Swag on YouTube", "https://www.youtube.com/@SwagTips")
                WebLink("XehrFelrose's Discord", "https://discord.gg/UkCdztFf2n")
                WebLink("Efficient IVs, by orgodemir", "https://www.reddit.com/r/TheSilphArena/comments/yxzg7f/")
            } header: { FormHeader("Community") }
        }
        .foregroundStyle(.ink)
    }
}

struct LegalPage: View {
    var body: some View {
        SettingsForm("Legal", id: "settings.legal") {
            Section {
                Text("\(appName) is an unofficial fan project. It is not affiliated with, endorsed, sponsored, or approved by Niantic, Nintendo, The Pokemon Company, Game Freak, or Poke Genie. Pokemon and Pokemon GO are trademarks of their respective owners.")
                    .foregroundStyle(.ink)
            }
            Section {
                WebLink("Privacy policy", "https://mglerner.com/gobattlekit/privacy.html")
            } footer: {
                FormNote("No accounts and no tracking. Your data stays on this phone unless you export or share it, or open pogodives.com or pvpivs.com from a page here, which takes along what that page is about.")
            }
        }
    }
}

struct AboutPage: View {
    static let support = "https://mglerner.com/gobattlekit/support.html"

    private var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
    }

    var body: some View {
        SettingsForm("About", id: "settings.about") {
            Section {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(appName).typeRole(.section)
                    Text("A companion for Pokemon GO player battles").typeRole(.detail).foregroundStyle(.inkSoft)
                }
                LabeledContent("Version") { Text(version).foregroundStyle(.inkSoft) }
                    .accessibilityElement(children: .combine).accessibilityIdentifier("settings.about.version")
            }
            Section {
                Text("Michael G. Lerner (TitanTrainers15)")
                WebLink("Support page", Self.support)
                WebLink("Discord", "https://discord.com/users/460510521112920105")
                WebLink("Source code on GitHub", "https://github.com/mglerner/gobattlekit")
            } header: { FormHeader("Made by") }
        }
        .foregroundStyle(.ink)
    }
}
