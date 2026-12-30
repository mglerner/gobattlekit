import BattleCore
import BattleUI
import SwiftUI

/// Each topic explains its own terms where it first uses them, because it is opened alone.
enum HelpTopic: String, CaseIterable, Hashable, Identifiable {
    case start, pokemon, targets, team, counts, timing, types

    struct Part: Hashable {
        /// Empty for an opening paragraph.
        let title: String
        let text: String
        init(_ title: String, _ text: String) { (self.title, self.text) = (title, text) }
    }

    var id: Self { self }

    var title: String {
        switch self {
        case .start: "Getting started"
        case .pokemon: "Reading a Pokemon page"
        case .targets: "Targets, and your own"
        case .team: "Practice: next team"
        case .counts: "Practice: move counts"
        case .timing: "Practice: when to throw"
        case .types: "Practice: type matchups"
        }
    }

    var symbol: String {
        switch self {
        case .start: "flag.checkered"
        case .pokemon: "list.number"
        case .targets: "scope"
        case .team: "person.3.fill"
        case .counts: "bolt.fill"
        case .timing: "timer"
        case .types: "shield.lefthalf.filled"
        }
    }

    var link: (title: String, url: String)? {
        self == .timing ? ("XehrFelrose explains move timing", "https://www.youtube.com/watch?v=UA41fzcAb8A") : nil
    }

    var parts: [Part] {
        switch self {
        case .start: [
            Part("", "This app tells you which of your Pokemon to power up for player battles, and lets you practice what you need to know in one."),
            Part("IVs and CP", "Every Pokemon you catch has three hidden bonuses from 0 to 15, for attack, defense and HP. They are its IVs (individual values), written 7/15/13. They never change. CP (combat power) is the one number that the game shows for its strength, and it grows as you power up."),
            Part("Why low attack can be good", "Great League allows up to 1500 CP and Ultra League up to 2500. Attack costs the most CP, so a Pokemon with low attack and high defense and HP often ends up stronger under that limit. Master League has no CP limit, and there higher is better."),
            Part("From Poke Genie", "Poke Genie is another app, which reads your Pokemon from screenshots. Export its list as a CSV file (a plain table) and share that file to this app, or save it to Files and use Choose a Poke Genie file in the Box. The export needs Poke Genie's Scan Pro upgrade. A new import replaces the last one. Afterwards you see how many Pokemon came in and how many rows could not be read."),
            Part("By hand", "Check a Pokemon in the Box needs nothing else. Choose the species and tap its three IVs, and the answer is there. Save and next keeps the Pokemon in your Box; Skip does not. These stay when you import."),
        ]
        case .pokemon: [
            Part("", "A Pokemon's page says which of your copies to power up or use, for the league at the top of the screen, and lists them all in that order: the better build first, then more simulated wins, then the better IV rank."),
            Part("The words", "\(Gloss.build) \(Gloss.target) IV rank: attack times defense times HP at the league's limit, where 1 of 4096 is the highest. They are three separate facts: a copy in a build may miss every target."),
            Part("Compare", "Puts two to six copies side by side and lists only the simulated battles that end differently. The settings choose the battle AI that plays both sides. The results for Great and Ultra League come with the app. None are published for Master League."),
            Part("Not evolved yet", "A copy counts for what it can become: a Frigibax is checked as a Baxcalibur. One with several evolutions is checked as each."),
            Part("Shadow Pokemon", "A shadow hits harder and is hit harder. Shadows have pages and targets of their own, because both change which IVs work."),
            Part("Best buddies", "Your best buddy can go one level above the usual limit, to 51. A copy that is already at level 50.5 or 51 must be one, so it is always checked up to 51, and says so. To check all your copies like that in Great and Ultra League too, turn on Best buddy levels in the settings. Master League always counts to 51."),
        ]
        case .targets: [
            Part("", "A target is a stat goal: a minimum attack, defense or HP at its level for the league, a list of IVs, or an IV rank. Most are met by few of the 4096 sets of IVs, so a box of good Pokemon may meet none. Touch one for the IVs that meet it."),
            Part("Hand-picked", "Some targets were picked by a person, from published advice or from simulations. The credits name their sources."),
            Part("Simulated", "Others come from PoGoDives, which simulates battles for all 4096 spreads and finds the stats where results change. They are less tried in real battles. They are always marked with the day they were computed, and you can turn them off in the settings or in the Targets tab. Then they count nowhere."),
            Part("Your own", "In the Targets tab, New target asks for a species, a league and what you want: the lowest stats, only the top ranks, or only certain IVs. What you leave empty can be anything. Your copies are checked against it too. You can also copy a target that is there and change it."),
            Part("Sharing", "Share in the menu of a target makes a text, and Import reads it on another phone. Import also reads what Copy for IV scanner on pogodives.com copies."),
        ]
        case .team: [
            Part("", "A round is \(Round.length) questions about three opponents from the top \(Rankings.topCount) of PvPoke's rankings, in the league that you chose at the top of the Practice tab. They have the moves that PvPoke lists for them."),
            Part("How hard does it hit", "You see an attacking type and the types of the opponent. The answer is resisted, neutral or super effective. It is about types only, not about how strong the move is."),
            Part("How many to charge", "How many of its fast moves the opponent needs before it has the energy for a charged move, from 0 energy. The first time you meet a pair of moves you see their energies."),
            Part("Call it", "The opponent's fast moves land at the speed of a battle. Tap when the charged move is ready: after the fast move that makes it ready, and before the next one ends. The second time it starts with the energy that was left over. With Reduce Motion, VoiceOver or Switch Control you add the fast moves yourself, without a clock."),
            Part("Missed questions", "A question about types or a count that you miss comes back once, if the round has questions left before the calls. The score counts only what was right the first time."),
            Part("Not saved yet", "Rounds against a team are not kept when you close the app, nor is your streak in them. The other quizzes keep your results."),
        ]
        case .counts: [
            Part("", "Fast moves give energy, and charged moves cost it. If you know how many fast moves a charged move takes, you know when your opponent can throw it."),
            Part("Two kinds of question", "One asks how many fast moves it takes to reach the first charged move. The other asks for each of the first four, where energy left over from one counts toward the next. The answers go from 1 to 20, and then More than 20."),
            Part("Points", "Three attempts for each question: 3 points at the first, 2 at the second, 1 at the third. The streak counts questions answered at the first attempt."),
            Part("Which moves", "Questions use the movesets of the top 100 Pokemon in PvPoke's rankings for the league."),
        ]
        case .timing: [
            Part("", "A battle runs in turns of half a second, and a fast move takes one to five of them. If you throw a charged move while your opponent is in the middle of a fast move, they may get free turns. Throw it as their move ends, and they get the fewest."),
            Part("The question", "You see how many turns your fast move takes and how many theirs takes. The answer is how many of your fast moves to finish before you throw. It repeats, so an answer such as 2, 5, 8, 11, ... means after any of these. For some pairs it does not matter."),
            Part("Points", "Three attempts for each question: 3 points at the first, 2 at the second, 1 at the third."),
            Part("Which moves", "The fast moves of the top 100 Pokemon in PvPoke's rankings for each league."),
        ]
        case .types: [
            Part("", "Every move has a type, and every Pokemon has one or two. The pair decides how much damage the move does."),
            Part("The question", "You see an attacking and a defending type. The answer is super effective (more damage), neutral, not very effective (less), or double resisted (much less; in the main games this would be no damage at all)."),
            Part("Points", "One attempt and one point for each question."),
            Part("What you missed", "After any quiz, and later in the Practice tab, you can practice only the questions you missed. That does not count for your best score."),
        ]
        }
    }
}

struct HelpPage: View {
    var body: some View {
        SettingsForm("Help", id: "settings.help") {
            Section {
                ForEach(HelpTopic.allCases) { topic in
                    NavigationLink(value: SettingsPage.topic(topic)) {
                        Label { Text(topic.title).foregroundStyle(.ink) } icon: { Image(systemName: topic.symbol).foregroundStyle(.brand) }
                    }
                        .accessibilityIdentifier("settings.help.\(topic.rawValue)")
                }
            }
            Section {
                WebLink("Support page", AboutPage.support)
            }
        }
    }
}

struct HelpTopicPage: View {
    let topic: HelpTopic

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.m) {
                ForEach(topic.parts, id: \.self) { part in
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        if !part.title.isEmpty {
                            Text(part.title).typeRole(.rowName).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
                        }
                        Text(part.text).typeRole(.body).foregroundStyle(.ink)
                    }
                    .modifier(TopicPart(isOpening: part.title.isEmpty))
                }
                if let link = topic.link { WebLink(link.title, link.url).typeRole(.body).card() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.l)
        }
        .screenBackground()
        .settingsPage(topic.title, id: "settings.help.topic")
    }
}

/// The opening stands on the page, and what follows in cards.
private struct TopicPart: ViewModifier {
    let isOpening: Bool
    func body(content: Content) -> some View {
        if isOpening { content.padding(.horizontal, Spacing.xs) } else { content.card() }
    }
}
