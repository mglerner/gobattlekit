import BattleCore
import BattleUI
import SwiftUI

/// The quizzes, and how the player has done in each.
struct PracticeScreen: View {
    @Environment(AppModel.self) private var model
    /// Only to know which of the missed questions can still be asked.
    @State private var quizzes: Quizzes?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.m) {
                NextTeamCard(roster: quizzes?.teams[model.league])
                VStack(alignment: .leading, spacing: 2) {
                    Text("Move counts").typeRole(.section).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
                    Text("How many fast moves until a charged move is ready.").typeRole(.detail).foregroundStyle(.inkSoft)
                }
                .padding(.top, Spacing.m)
                ForEach([model.league] + League.allCases.filter { $0 != model.league }, id: \.self) { league in
                    card(.moveCount(league), league.label + " League")
                }
                Text("More quizzes").typeRole(.section).foregroundStyle(.ink).accessibilityAddTraits(.isHeader).padding(.top, Spacing.m)
                card(.timing, "Move timing", "When to throw a charged move, so that your opponent gets the fewest free turns.")
                card(.types, "Type effectiveness", "How well an attack of one type hits another.")
                if let source {
                    Text(source).typeRole(.note).foregroundStyle(.inkSoft).padding(.top, Spacing.s)
                        .accessibilityIdentifier("practice.source")
                }
            }
            .padding(Spacing.l)
        }
        .screenBackground(model.league.accent)
        .navigationTitle("Practice")
        .holdsReadiness(while: quizzes == nil)
        .task(id: model.quizDataVersion) {
            quizzes = try? await model.quizzes()  // a quiz that is opened says why not
            model.practice.quizzes = quizzes
        }
        .accessibilityIdentifier("practice")
    }

    @ViewBuilder private func card(_ quiz: PracticeQuiz, _ name: String, _ about: String? = nil) -> some View {
        let missed = quizzes?.missed(quiz, in: model.data.practiceHistory).count ?? 0
        Button { model.router.quiz = .drill(quiz) } label: {
            QuizCard(quiz: quiz, name: name, about: about, record: model.data.practiceHistory?[quiz])
        }
        .buttonStyle(.row)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([name, about, record(quiz)].compactMap(\.self).joined(separator: ". "))
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Starts the quiz")
        .accessibilityIdentifier("practice.quiz.\(quiz.rawValue)")
        if missed > 0 {
            Button { model.router.quiz = .drill(quiz, isReview: true) } label: {
                Label("Practice \(missed) missed", systemImage: "arrow.counterclockwise").frame(maxWidth: .infinity)
            }
            .buttonStyle(.outlined)
            .accessibilityIdentifier("practice.review.\(quiz.rawValue)")
        }
    }

    /// For VoiceOver: "Best 85% over 20 questions, best streak 7", and on the next line "Last played Dec 27, 2026".
    private func record(_ quiz: PracticeQuiz) -> String {
        guard let record = model.data.practiceHistory?[quiz] else { return "Not played yet" }
        let date = "Last played \(record.lastPlayed.formatted(date: .abbreviated, time: .omitted))"
        guard let best = record.best else { return date }
        return "Best \(best.percent)% over \(best.questions == 1 ? "1 question" : "\(best.questions) questions"), "
            + "best streak \(record.bestStreak)\n\(date)"
    }

    private var source: String? {
        let day = model.updates.status.rankingsDay
        guard !day.isEmpty else { return nil }
        return "Move counts and timing ask about Pokemon in the top \(Rankings.topCount) of PvPoke rankings as of \(dateText(day)). The quizzes work without a connection."
    }
}

/// One quiz, with the player's best in it.
private struct QuizCard: View {
    let quiz: PracticeQuiz
    let name: String
    let about: String?
    let record: PracticeHistory.Record?
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.m)) : AnyLayout(HStackLayout(spacing: Spacing.l))
        layout {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text(name).typeRole(.section)
                if let about { Text(about).typeRole(.detail) }
                if let record {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Spacing.s) { facts(record) }
                        VStack(alignment: .leading, spacing: Spacing.xs) { facts(record) }
                    }
                    Text("Last played \(record.lastPlayed.formatted(date: .abbreviated, time: .omitted))").typeRole(.note)
                } else {
                    Text("Not played yet").typeRole(.detail)
                }
            }
            .multilineTextAlignment(.leading)
            if !type.isAccessibilitySize { Spacer(minLength: 0) }
            Ring(Double(record?.best?.percent ?? 0) / 100, tint: .gold, line: 8) {
                if let best = record?.best {
                    Text("\(best.percent)%").font(.system(size: 19, weight: .heavy, design: .rounded))
                } else {
                    Image(systemName: "play.fill").font(.system(size: 22)).offset(x: 2)
                }
            }
            .frame(width: 76, height: 76)
        }
        .heroCard(quiz.gradient, symbol: quiz.symbol)
    }

    @ViewBuilder private func facts(_ record: PracticeHistory.Record) -> some View {
        StreakBadge(record.bestStreak, label: "Best \(record.bestStreak)")
        if let best = record.best {
            Text("over \(best.questions == 1 ? "1 question" : "\(best.questions) questions")").typeRole(.note)
        }
    }
}

extension PracticeQuiz {
    var gradient: LinearGradient {
        switch self {
        case .moveCountGreat, .moveCountUltra, .moveCountMaster: .hero(league!)
        case .timing: .timing
        case .types: .typeQuiz
        }
    }

    var symbol: String {
        switch self {
        case .moveCountGreat, .moveCountUltra, .moveCountMaster: "bolt.fill"
        case .timing: "timer"
        case .types: "shield.lefthalf.filled"
        }
    }

    /// Behind its screens.
    var glow: Color {
        switch self {
        case .moveCountGreat, .moveCountUltra, .moveCountMaster: league!.accent
        case .timing: League.master.accent
        case .types: PokemonType.fairy.fill
        }
    }
}
