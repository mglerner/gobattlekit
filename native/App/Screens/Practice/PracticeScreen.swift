import BattleCore
import BattleUI
import SwiftUI

/// The quizzes, and how the player has done in each.
struct PracticeScreen: View {
    @Environment(AppModel.self) private var model
    /// Only to know which of the missed questions can still be asked.
    @State private var quizzes: Quizzes?

    var body: some View {
        List {
            Section {
                ForEach([model.league] + League.allCases.filter { $0 != model.league }, id: \.self) { league in
                    row(.moveCount(league), league.label + " League")
                }
            } header: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Move counts").typeRole(.section).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
                    Text("How many fast moves until a charged move is ready.").typeRole(.detail).foregroundStyle(.inkSoft)
                }
                .textCase(nil)
            }
            Section {
                row(.timing, "Move timing", "When to throw a charged move, so that your opponent gets the fewest free turns.")
                row(.types, "Type effectiveness", "How well an attack of one type hits another.")
            } header: {
                Text("More quizzes").typeRole(.section).foregroundStyle(.ink).accessibilityAddTraits(.isHeader).textCase(nil)
            } footer: {
                if let source {
                    Text(source).typeRole(.note).foregroundStyle(.inkSoft).padding(.top, Spacing.l)
                        .accessibilityIdentifier("practice.source")
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Practice")
        .holdsReadiness(while: quizzes == nil)
        .task {
            guard quizzes == nil, let game = model.game else { return }
            quizzes = try? await Quizzes.load(species: game.species)  // a quiz that is opened says why not
        }
        .accessibilityIdentifier("practice")
    }

    @ViewBuilder private func row(_ quiz: PracticeQuiz, _ name: String, _ about: String? = nil) -> some View {
        let missed = quizzes?.missed(quiz, in: model.data.practiceHistory).count ?? 0
        VStack(alignment: .leading, spacing: Spacing.s) {
            Button { model.router.quiz = QuizRequest(quiz: quiz) } label: {
                HStack(spacing: Spacing.s) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name).typeRole(.rowName).foregroundStyle(.ink)
                        if let about { Text(about).typeRole(.detail).foregroundStyle(.ink) }
                        Text(record(quiz)).typeRole(.detail).foregroundStyle(.inkSoft)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(.quietMark).accessibilityHidden(true)
                }
                .frame(minHeight: minimumTouchSize, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Starts the quiz")
            .accessibilityIdentifier("practice.quiz.\(quiz.rawValue)")
            if missed > 0 {
                Button("Practice \(missed) missed") { model.router.quiz = QuizRequest(quiz: quiz, isReview: true) }
                    .typeRole(.detail)
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .accessibilityIdentifier("practice.review.\(quiz.rawValue)")
            }
        }
        .padding(.vertical, Spacing.xs)
    }

    /// "Best 85% over 20 questions, best streak 7", and on the next line "Last played Dec 27, 2026".
    private func record(_ quiz: PracticeQuiz) -> String {
        guard let record = model.data.practiceHistory?[quiz] else { return "Not played yet" }
        let date = "Last played \(record.lastPlayed.formatted(date: .abbreviated, time: .omitted))"
        guard let best = record.best else { return date }
        return "Best \(best.percent)% over \(best.questions == 1 ? "1 question" : "\(best.questions) questions"), "
            + "best streak \(record.bestStreak)\n\(date)"
    }

    private var source: String? {
        guard let dates = model.game?.dates.rankings else { return nil }
        let days = League.allCases.compactMap { league in dates[league.rawValue].map { (league.label, dateText($0)) } }
        let text = Set(days.map(\.1)).count == 1 ? days[0].1 : days.map { "\($0.1) (\($0.0))" }.joined(separator: ", ")
        return "Move counts and timing ask about Pokemon in the top \(Rankings.topCount) of PvPoke rankings as of \(text). The quizzes work without a connection."
    }
}
