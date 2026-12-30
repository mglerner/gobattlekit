import BattleCore
import BattleUI
import SwiftUI

/// Loads the questions and plays the quiz asked for, over the whole screen.
struct QuizCover: View {
    let request: QuizRequest
    @Environment(AppModel.self) private var model
    @State private var quizzes: Quizzes?
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            if let quizzes {
                let missed = request.isReview ? quizzes.missed(request.quiz, in: model.data.practiceHistory) : []
                switch request.quiz {
                case .moveCountGreat, .moveCountUltra, .moveCountMaster:
                    if let quiz = quizzes.moveCounts[request.quiz.league!] {
                        QuizFlow(quiz, request.quiz, missed: missed)
                    } else {
                        QuizFailure(reason: "The rankings of this league have no moves to ask about.")
                    }
                case .timing: QuizFlow(quizzes.timing, request.quiz, missed: missed)
                case .types: QuizFlow(quizzes.types, request.quiz, missed: missed)
                }
            } else if let failure {
                QuizFailure(reason: failure)
            } else {
                Color.surface.accessibilityLabel("Opening")
            }
        }
        .holdsReadiness(while: quizzes == nil && failure == nil)
        .task {
            guard quizzes == nil, let game = model.game else { return }
            do { quizzes = try await Quizzes.load(species: game.species) } catch { failure = "The game data could not be read. (\(error))" }
        }
    }
}

private struct QuizFailure: View {
    let reason: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ContentUnavailableView {
            Text("No quiz")
        } description: {
            Text(reason)
        } actions: {
            Button("Close") { dismiss() }.accessibilityIdentifier("close")
        }
        .accessibilityIdentifier("quiz.failure")
    }
}

/// Questions, then the summary, then another round if wanted.
private struct QuizFlow<Question: QuizFace>: View {
    private let quiz: any QuestionSource<Question>
    private let name: PracticeQuiz
    @State private var run: QuizRun<Question>
    /// The history before this round.
    @State private var before: PracticeHistory.Record?
    @State private var isSaved = true
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    /// - Parameter missed: Asks only these, if there are any.
    init(_ quiz: some QuestionSource<Question>, _ name: PracticeQuiz, missed: [PracticeItem]) {
        (self.quiz, self.name) = (quiz, name)
        _run = State(initialValue: Self.run(quiz, missed: missed))
    }

    private static func run(_ quiz: any QuestionSource<Question>, missed: [PracticeItem]) -> QuizRun<Question> {
        #if DEBUG
        let seed = Harness.quizSeed ?? .random(in: 0 ... .max)
        #else
        let seed = UInt64.random(in: 0 ... .max)
        #endif
        if let review = ReviewQuiz(quiz, items: missed) {
            return QuizRun(AnyQuiz(review), reviewCount: review.questions.count, seed: seed)
        }
        return QuizRun(AnyQuiz(quiz), reviewCount: nil, seed: seed)
    }

    var body: some View {
        Group {
            if run.isDone {
                QuizSummary(run: run, quiz: name, before: before, isSaved: isSaved) { missed in
                    run = Self.run(quiz, missed: missed)
                }
            } else {
                QuizScreen(run: run)
            }
        }
        .noticeHost()
        .navigationTitle(name.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                if !run.isDone {
                    Button("End") { if run.finished.isEmpty { dismiss() } else { run.end() } }
                        .accessibilityIdentifier("quiz.end")
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                if run.isDone { Button("Done") { dismiss() }.accessibilityIdentifier("close") }
            }
        }
        .onChange(of: run.isDone) { if run.isDone { save() } }
        #if DEBUG
        .task { await play() }
        #endif
    }

    private func save() {
        before = model.data.practiceHistory?[name]
        let name = name, score = run.score, isReview = run.reviewCount != nil
        let results = run.finished.map { PracticeResult($0.question.item, isFirstTry: $0.isFirstTry) }
        Task {
            await model.change { $0.recordPractice(name, score: score, results: results, isReview: isReview) }
            isSaved = model.problem == nil
        }
    }

    #if DEBUG
    /// Plays the `-play` argument, for pictures.
    private func play() async {
        for step in Harness.quizSteps {
            try? await Task.sleep(for: .milliseconds(400))  // longer than taps are ignored
            switch step {
            case "right": run.answer(run.question.correctAnswer, advances: false)
            case "wrong":
                let wrong = run.question.options.filter { $0 != run.question.correctAnswer && !run.wrongAnswers.contains($0) }
                run.answer(wrong[wrong.count / 2], advances: false)
            case "next": run.next()
            default: run.end()
            }
        }
        Harness.quizDidPlay()
    }
    #endif
}

private struct QuizScreen<Question: QuizFace>: View {
    let run: QuizRun<Question>
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.scenePhase) private var scenePhase
    @AccessibilityFocusState private var focus: Part?

    private enum Part { case prompt, answer, tiles }

    /// Then the question scrolls, and gets as much of the screen as it can.
    private var isLarge: Bool { type.isAccessibilitySize }

    var body: some View {
        VStack(spacing: 0) {
            ScoreLine(run: run).padding(.horizontal, Spacing.l).padding(.vertical, Spacing.s)
            Divider()
            GeometryReader { geometry in
                ScrollViewReader { scroll in
                    ScrollView {
                        // The answers are at the bottom, near the thumb, and stay there from question to question.
                        TopAndBottom(height: geometry.size.height) {
                            VStack(alignment: .leading, spacing: Spacing.l) {
                                question.padding(.top, Spacing.l).id(Part.prompt)
                                if isLarge, !run.isRevealed { triesText }
                                if let last = run.last { reveal(last).id(Part.answer).transition(.opacity) }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            answers.padding(.vertical, Spacing.l).id(Part.tiles)
                        }
                        .padding(.horizontal, Spacing.l)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    #if DEBUG
                    .task {
                        await Harness.quizIsPlayed()
                        Harness.scrollToEnd { scroll.scrollTo(Part.tiles, anchor: .bottom) }
                    }
                    #endif
                    .onChange(of: run.finished.count) {
                        focus = .answer
                        // Only if it may be off the screen.
                        if isLarge { scroll.scrollTo(Part.answer, anchor: .top) }
                    }
                    .onChange(of: run.isRevealed) {
                        guard !run.isRevealed else { return }
                        focus = .prompt
                        scroll.scrollTo(Part.prompt, anchor: .top)
                    }
                }
            }
            if !isLarge || run.isRevealed {
                Divider()
                footer.padding(.horizontal, Spacing.l).padding(.vertical, Spacing.s)
            }
        }
        .background(.surface)
        // Any touch stops the clock.
        .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in run.hold() }, isEnabled: run.countdown != nil)
        .onChange(of: scenePhase) { if scenePhase != .active { run.hold() } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("quiz")
    }

    private var question: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text(run.question.prompt).typeRole(.section).foregroundStyle(.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($focus, equals: .prompt)
                .accessibilityIdentifier("quiz.prompt")
            run.question.setting
        }
    }

    private func reveal(_ last: QuizRun<Question>.Finished) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(headline(last)).typeRole(.rowName).foregroundStyle(.ink)
            Text(last.question.explanation).typeRole(.body).foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true)
            last.question.picture
        }
        .accessibilityElement(children: .combine)
        .accessibilityFocused($focus, equals: .answer)
        .accessibilityIdentifier("quiz.reveal")
    }

    /// "6 is right. 3 points." or "The answer is 6."
    private func headline(_ last: QuizRun<Question>.Finished) -> String {
        let answer = Question.label(last.question.correctAnswer).text
        guard let points = last.points else { return "The answer: \(answer)" }
        return "Right: \(answer) (\(pointsText(points)))"
    }

    private var answers: some View {
        // The numbers are the places among all the options, for the identifiers.
        let options = Array(run.question.options.enumerated()).filter { _, option in
            !(isLarge || Question.hidesUnusedAnswers) || state(option) != .unused
        }
        let columns = min(run.question.columns(at: type), options.count)
        let narrow = options.filter { !Question.label($0.element).isWide }, wide = options.filter { Question.label($0.element).isWide }
        let rows = stride(from: 0, to: narrow.count, by: columns).map { Array(narrow[$0..<min($0 + columns, narrow.count)]) }
            + wide.map { [$0] }
        return Grid(horizontalSpacing: Spacing.s, verticalSpacing: Spacing.s) {
            ForEach(rows, id: \.first!.offset) { row in
                GridRow {
                    ForEach(row, id: \.offset) { number, option in
                        AnswerTile(label: Question.label(option), state: state(option)) {
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { run.answer(option, advances: advances) }
                            announce(option)
                        }
                        .gridCellColumns(number == row.last!.offset && (row.count == 1 || columns == 2) ? columns - row.count + 1 : 1)
                        .accessibilityIdentifier("quiz.answer.\(number)")
                    }
                }
            }
        }
    }

    private func state(_ option: Question.Answer) -> AnswerTile.State {
        if run.wrongAnswers.contains(option) { return .wrong }
        return run.isRevealed ? option == run.question.correctAnswer ? .right : .unused : .open
    }

    /// Not while something reads the screen aloud or steps through it, or if the answer must be scrolled: that
    /// takes longer than the clock gives.
    private var advances: Bool { !voiceOver && !switchControl && !isLarge }

    private func announce(_ option: Question.Answer) {
        guard !run.isRevealed, run.wrongAnswers.last == option else { return }  // the answer gets the focus instead
        AccessibilityNotification.Announcement(tries).post()
    }

    private func pointsText(_ points: Int) -> String { points == 1 ? "1 point" : "\(points) points" }

    /// What the next pick is worth.
    private var tries: String {
        let points = Question.points[Question.points.count - run.attemptsLeft]
        if run.wrongAnswers.isEmpty {
            return run.attemptsLeft == 1 ? "One try, \(pointsText(points))" : "\(run.attemptsLeft) tries, \(pointsText(points)) for the first"
        }
        let left = run.attemptsLeft == 1 ? "Last try" : "\(run.attemptsLeft) tries left"
        return "Not that one. \(left), \(pointsText(points))"
    }

    private var triesText: some View {
        Text(tries).typeRole(.detail).foregroundStyle(run.wrongAnswers.isEmpty ? .inkSoft : .ink)
            .accessibilityIdentifier("quiz.tries")
    }

    /// Both states are always laid out, so that nothing above moves.
    private var footer: some View {
        ZStack {
            VStack(spacing: Spacing.xs) {
                Button { run.next() } label: {
                    Text(run.isLastQuestion ? "See the result" : "Next")
                }
                .buttonStyle(SolidButtonStyle(countdown: reduceMotion ? nil : run.countdown))
                .accessibilityIdentifier("quiz.next")
                if !isLarge {
                    Text("Touch anywhere to stay here").typeRole(.note).foregroundStyle(.inkSoft).opacity(run.countdown == nil ? 0 : 1)
                        .accessibilityHidden(true)
                }
            }
            .opacity(run.isRevealed ? 1 : 0)
            .allowsHitTesting(run.isRevealed)
            .accessibilityHidden(!run.isRevealed)
            if !run.isRevealed { triesText.multilineTextAlignment(.center) }
        }
        .frame(maxWidth: .infinity)
    }
}

/// The first view at the top and the second at the bottom of at least this height. A stack with a spacer in a
/// scroll view did not fill the height at the text sizes XXL and XXXL.
private struct TopAndBottom: Layout {
    let height: CGFloat

    private func heights(_ width: CGFloat?, _ subviews: Subviews) -> [CGFloat] {
        subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 0, height: max(height, heights(proposal.width, subviews).reduce(0, +)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let size = ProposedViewSize(width: bounds.width, height: nil)
        subviews.first?.place(at: bounds.origin, proposal: size)
        subviews.last?.place(at: CGPoint(x: bounds.minX, y: bounds.maxY), anchor: .bottomLeading, proposal: size)
    }
}

/// Points and streak, always on screen.
private struct ScoreLine<Question: QuizFace>: View {
    let run: QuizRun<Question>

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack { parts(Spacer()) }
            HStack { parts(Spacer(), isShort: true) }
            VStack(alignment: .leading, spacing: 0) { parts(EmptyView(), isShort: true) }
        }
        .typeRole(.number)
        .foregroundStyle(.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([points, place, streak].compactMap(\.self).joined(separator: ", "))
        .accessibilityIdentifier("quiz.score")
    }

    private var points: String { run.score.maxPoints == 0 ? "No points yet" : "\(run.score.points) of \(run.score.maxPoints) points" }
    private var streak: String { "Streak \(run.score.streak)" }
    private var place: String? {
        run.reviewCount.map { "Question \(min(run.finished.count + (run.isRevealed ? 0 : 1), $0)) of \($0)" }
    }

    @ViewBuilder private func parts(_ gap: some View, isShort: Bool = false) -> some View {
        Text(!isShort ? points : run.score.maxPoints == 0 ? "0 points" : "\(run.score.points) of \(run.score.maxPoints)")
        gap
        if let place, !isShort {
            Text(place).foregroundStyle(.inkSoft)
            gap
        }
        HStack(spacing: Spacing.xs) {
            Image(systemName: run.score.streak > 0 ? "flame.fill" : "flame").imageScale(.small).accessibilityHidden(true)
            Text(isShort ? "\(run.score.streak)" : streak)
        }
        .foregroundStyle(run.score.streak > 0 ? .ink : .inkSoft)
    }
}

/// One answer. Told apart by shape and mark before color: filled is right, hollow with a cross is wrong.
struct AnswerTile: View {
    enum State { case open, wrong, right, unused }

    let label: AnswerLabel
    let state: State
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        Button(action: action) {
            let isLarge = type.isAccessibilitySize
            let layout = isLarge ? AnyLayout(VStackLayout(alignment: label.note == nil ? .center : .leading, spacing: 0))
                : AnyLayout(HStackLayout(spacing: Spacing.s))
            layout {
                Text(label.text)
                if let note = label.note {
                    if !isLarge { Spacer(minLength: 0) }
                    Text(note)
                }
            }
            .typeRole(state == .open || state == .right ? .rowName : .body)
            .foregroundStyle(ink)
            .multilineTextAlignment(label.note == nil ? .center : .leading)
            .padding(.horizontal, label.note == nil ? Spacing.xs : isLarge ? Spacing.l : Spacing.xl)
            .padding(.vertical, Spacing.xs)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: isLarge && label.note != nil ? .leading : .center)
            .background { shape }
            .overlay(alignment: .topTrailing) {
                if let mark { Image(systemName: mark).font(.system(size: 10, weight: .bold)).foregroundStyle(ink).padding(6) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(TileButtonStyle())
        .disabled(state != .open)
        .accessibilityLabel(label.spoken)
        .accessibilityValue(value)
    }

    private var ink: Color {
        switch state {
        case .open: .ink
        case .right: .onGain
        case .wrong, .unused: .inkSoft
        }
    }

    private var mark: String? {
        switch state {
        case .right: "checkmark"
        case .wrong: "xmark"
        case .open, .unused: nil
        }
    }

    private var value: String {
        switch state {
        case .right: "Right answer"
        case .wrong: "Wrong"
        case .open, .unused: ""
        }
    }

    @ViewBuilder private var shape: some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        switch state {
        case .open, .unused: shape.fill(.surfaceRaised)
        case .right: shape.fill(.gain)
        case .wrong: shape.strokeBorder(.quietMark, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        }
    }
}

/// Dims while pressed, and not when disabled: the tile's own look says that.
private struct TileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.opacity(configuration.isPressed ? 0.6 : 1) }
}

/// The one main action, in the text color. A countdown fills its lower edge.
struct SolidButtonStyle: ButtonStyle {
    var countdown: (start: Date, seconds: Double)?

    init(countdown: (start: Date, seconds: Double)? = nil) { self.countdown = countdown }

    init<Question>(countdown: QuizRun<Question>.Countdown?) { self.countdown = countdown.map { ($0.start, $0.seconds) } }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.typeRole(.rowName).foregroundStyle(.surface)
            .padding(.horizontal, Spacing.l).padding(.vertical, Spacing.s)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background {
                Rectangle().fill(.ink).overlay(alignment: .bottomLeading) {
                    if let countdown {
                        TimelineView(.animation) { time in
                            Rectangle().fill(.surface.opacity(0.5))
                                .scaleEffect(x: min(max(time.date.timeIntervalSince(countdown.start) / countdown.seconds, 0), 1), anchor: .leading)
                        }
                        .frame(height: 4)
                    }
                }
            }
            .clipShape(.rect(cornerRadius: 12))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(.rect)
    }
}
