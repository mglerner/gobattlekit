import BattleCore
import BattleUI
import SwiftUI

/// Each topic explains its own terms where it first uses them, because it is opened alone.
enum HelpTopic: String, CaseIterable, Hashable, Identifiable {
    case start, pokemon, targets, team, wall, counts, timing, types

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
        case .wall: "Practice: the wall"
        case .counts: "Practice: Counts"
        case .timing: "Practice: Timing"
        case .types: "Practice: Types"
        }
    }

    var symbol: String {
        switch self {
        case .start: "flag.checkered"
        case .pokemon: "list.number"
        case .targets: "scope"
        case .team: "person.3.fill"
        case .wall: "square.grid.3x3.fill"
        case .counts: "number"
        case .timing: "metronome.fill"
        case .types: "shield.lefthalf.filled"
        }
    }

    var link: (title: String, url: String)? {
        self == .timing ? ("XehrFelrose explains move timing", "https://www.youtube.com/watch?v=UA41fzcAb8A") : nil
    }

    /// Only for those who have such results.
    static let olderTitle = "From older versions"

    var parts: [Part] {
        switch self {
        case .start: [
            Part("", "This app tells you which of your Pokemon to use in player battles, and lets you practice what you need to know in one."),
            Part("IVs and CP", "Every Pokemon you catch has three hidden bonuses from 0 to 15, for attack, defense and HP. They are its IVs (individual values), written 7/15/13. They never change. CP (combat power) is the one number that the game shows for its strength, and it grows as you power up."),
            Part("Why low attack can be good", "Great League allows up to 1500 CP and Ultra League up to 2500. Attack costs the most CP, so a Pokemon with low attack and high defense and HP often ends up stronger under that limit. Master League has no CP limit, and there higher is better."),
            Part("From Poke Genie", "Poke Genie is another app, which reads your Pokemon from screenshots. Export its list as a CSV file (a plain table) and share that file to this app, or save it to Files and use Choose a Poke Genie file in the Box. The export needs Poke Genie's Scan Pro upgrade. A new import replaces the last one. Afterwards you see how many Pokemon came in and how many rows could not be read."),
            Part("By hand", "Check a Pokemon in the Box needs nothing else. Choose the species and tap its three IVs, and the answer is there. Save and next keeps the Pokemon in your Box; Skip does not. These stay when you import."),
        ]
        case .pokemon: [
            Part("", "A Pokemon's page names the copy of yours with the highest average score in simulated battles, for the league at the top of the screen, and what it costs to power up. It also names a copy that wins more battles, and one that needs no power-up, if there are any. All your copies are listed in order of score: with equal scores the one with more wins comes first, then the cheaper one. Without simulated battles the order is by IV rank."),
            Part("The words", "\(Gloss.score) \(Gloss.scoreRank) \(Gloss.ivRank) \(Gloss.build) \(Gloss.target) They are separate facts: a copy in a build may miss every target, and being in a build does not move it up. To see your copies by build, set Order to Build."),
            Part("Shields", "Each side has 0 to 2 shields left in a simulated battle, which makes 9 scenarios. Choose which of them count over the list; score, rank and wins all follow. Touch a copy for its average in each."),
            Part("Compare", "Puts two to six copies side by side and lists only the simulated battles that end differently. The settings choose the battle AI that plays both sides. The results for Great and Ultra League come with the app. None are published for Master League."),
            Part("Not evolved yet", "A copy counts for what it can become: a Frigibax is checked as a Baxcalibur. One with several evolutions is checked as each."),
            Part("Mega Evolutions", "A Mega Evolution keeps the IVs and level of a Pokemon and raises its CP. So a copy is checked as itself and as its Mega form, each with its own CP. A shadow cannot Mega Evolve. In the Mega leagues the game lowers a CP over the limit for the battle. This app assumes the highest level that fits, and says so where it counts on that."),
            Part("Shadow Pokemon", "A shadow hits harder and is hit harder. Shadows have pages and targets of their own, because both change which IVs work. Poke Genie sometimes misses that a Pokemon is a shadow. Touch the copy on its page and say so: the app remembers it for every import."),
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
            Part("", "Ten questions about three opponents from PvPoke's top \(Rankings.topCount), in the league that you chose at the top of the Practice tab. They have the moves that PvPoke lists for them. Who is next depends on which of their move counts are due for you, and on their rank."),
            Part("How well does it hit", "You see an attacking type and the types of the opponent. The answer is resisted, neutral or super effective. It is about types only, not about how strong the move is."),
            Part("How many to a charged move", "Fast moves give energy, and charged moves cost it. The question is how many of its fast moves the opponent needs before it has the energy for a charged move, from 0 energy. The first time you meet a pair of moves you see their energies."),
            Part("How many to the next one", "The opponent has thrown its charged move as soon as it could. Energy that is left over counts toward the next. So the second throw takes as many fast moves as the first, or one fewer."),
            Part("What can it throw", "You see how many fast moves the opponent has finished, and say which of its charged moves it can throw by then."),
            Part("Call it", "After a count of 3, 2, 1 the opponent's fast moves land at the speed of a battle. Tap the large key when the charged move is ready: after the fast move that makes it ready, and before the next one ends. The key never shows that the move is ready, so it is up to you to count. The second time it starts with the energy that was left over. With Reduce Motion, VoiceOver, Switch Control or very large text you add the fast moves yourself, without a clock."),
            Part("Missed questions", "If you miss one of the first \(Round.returning) questions, it comes back once, two at most in a round. The score counts only what was right the first time. Show me counts as a miss."),
            Part("Rematch", "The same three once more. Some questions may repeat. What you get right in it fills no tiles. A miss still counts, and so does your run of right answers."),
        ]
        case .wall: [
            Part("", "The wall has a tile for each of the top \(Rankings.topCount) Pokemon of the league. An outline is one that you have not met. Pale with a filled corner: you have met it, in a question about it or, if they share moves, about another Pokemon. A gold dot: one of its counts is due again today. All of it filled: you know the counts of all its charged moves."),
            Part("Known", "A count is known once you got it right on two different days, with no miss of it in between or since. It counts in How many ... to ...? and in the first call of a pair. Right answers to other kinds of question, to one that comes back and in a rematch do not count, because they follow from what was just shown or can be guessed. A miss counts in any question."),
            Part("Due", "A right count is due again after \(Mastery.intervals[0]) day, then after \(Mastery.intervals.dropFirst().dropLast().map(String.init).joined(separator: ", ")) and from then on \(Mastery.intervals.last!) days, if you get it right each time it is due. After a miss it is due the next day. What is due is preferred, but may not come up that day."),
            Part("When a move changes", "You know a count for the energy and the turns that its moves had. If newer game data changes them, it takes two different days again."),
            Part(Self.olderTitle, "If you practiced with an earlier version of this app, what you had missed then is due from the first day, if one of the questions here is about it, and the longest streak of its quizzes was kept. Questions about four throws in a row are gone, and so are the points."),
        ]
        case .counts: [
            Part("", "Ten questions about how many fast moves a charged move takes, from 0 energy, for ten Pokemon of the league. Counts that are due for you are preferred. If you know them and count all its fast moves, you know when a Pokemon with these moves can first throw."),
            Part("The wall", "A first answer here counts for the wall like one to How many ... to ...? against a new team."),
        ]
        case .timing: [
            Part("", "A battle runs in turns of half a second, and a fast move takes one to five of them. If you throw a charged move while your opponent is in the middle of a fast move, some turns of that move are left. Good timing leaves the fewest."),
            Part("The question", "You see how many turns your fast move takes and how many theirs takes. Both start together. After which of your moves do you throw, so that the fewest turns of theirs are left? If one of theirs ends at that moment, the next one has begun and all its turns are left. If several numbers are right, any of them counts, and all are marked afterwards. For some pairs it makes no difference."),
            Part("Which moves", "The fast moves of the top \(Rankings.topCount) Pokemon in PvPoke's rankings for each league."),
        ]
        case .types: [
            Part("", "Every move has a type, and every Pokemon has one or two. They decide how much of the damage gets through: 1.6 times for a type that is weak to the attack, 0.625 times for one that resists it, and 0.39 times for one that resists it twice over. With two types the numbers are multiplied. 0.39 and 0.24 are rounded."),
            Part("The question", "Ten questions, each an attacking type against a different Pokemon of the league. Resisted is less than 1x, neutral is 1x and super effective is more."),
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
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.m) {
                ForEach(topic.parts.filter { $0.title != HelpTopic.olderTitle || model.data.practiceHistory != nil }, id: \.self) { part in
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
