import BattleCore
import BattleUI
import SwiftUI

/// What the router opens over the whole screen.
struct QuizCover: View {
    let request: QuizRequest

    var body: some View {
        switch request {
        case .drill(let quiz, let isReview): DrillCover(quiz: quiz, isReview: isReview)
        case .team: TeamCover()
        }
    }
}

/// Loads the questions and plays the quiz asked for.
private struct DrillCover: View {
    let quiz: PracticeQuiz
    let isReview: Bool
    @Environment(AppModel.self) private var model
    @State private var quizzes: Quizzes?
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            if let quizzes {
                let missed = isReview ? quizzes.missed(quiz, in: model.data.practiceHistory) : []
                switch quiz {
                case .moveCountGreat, .moveCountUltra, .moveCountMaster:
                    if let counts = quizzes.moveCounts[quiz.league!] {
                        QuizFlow(counts, quiz, missed: missed)
                    } else {
                        QuizFailure(reason: "The rankings of this league have no moves to ask about.")
                    }
                case .timing: QuizFlow(quizzes.timing, quiz, missed: missed)
                case .types: QuizFlow(quizzes.types, quiz, missed: missed)
                }
            } else if let failure {
                QuizFailure(reason: failure)
            } else {
                Color.canvas.accessibilityLabel("Opening")
            }
        }
        .holdsReadiness(while: quizzes == nil && failure == nil)
        .task {
            guard quizzes == nil else { return }  // a running quiz keeps its questions
            do { quizzes = try await model.quizzes() } catch { failure = "The game data could not be read. (\(error))" }
        }
    }
}

struct QuizFailure: View {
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
        .screenBackground(name.glow)
        .noticeHost(on: .quiz)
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
            isSaved = await model.change { $0.recordPractice(name, score: score, results: results, isReview: isReview) }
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
            GeometryReader { geometry in
                ScrollViewReader { scroll in
                    ScrollView {
                        // The answers are at the bottom, near the thumb, and stay there from question to question.
                        TopAndBottom(height: geometry.size.height) {
                            VStack(alignment: .leading, spacing: Spacing.l) {
                                question.padding(.top, Spacing.xs).id(Part.prompt)
                                if isLarge, !run.isRevealed { triesText }
                                if !isLarge { run.question.meter(isRevealed: run.isRevealed).id(questionNumber) }
                                if let last = run.last { reveal(last).id(Part.answer).transition(reduceMotion ? .opacity : .scale(scale: 0.96).combined(with: .opacity)) }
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
                footer.padding(.horizontal, Spacing.l).padding(.vertical, Spacing.s)
            }
        }
        // Any touch stops the clock.
        .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in run.touch() }, isEnabled: run.countdown != nil)
        .onChange(of: scenePhase) { if scenePhase != .active { run.hold() } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("quiz")
    }

    private var questionNumber: Int { run.finished.count - (run.isRevealed ? 1 : 0) }

    private var question: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text(run.question.prompt).typeRole(isLarge ? .rowName : .section)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($focus, equals: .prompt)
                .accessibilityIdentifier("quiz.prompt")
            run.question.setting
        }
        .heroCard(run.question.gradient, symbol: run.question.symbol)
        .id(questionNumber)
        .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)).combined(with: .opacity))
    }

    private func reveal(_ last: QuizRun<Question>.Finished) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(spacing: Spacing.s) {
                Image(systemName: last.points == nil ? "xmark.circle" : "checkmark.circle.fill").imageScale(.large).accessibilityHidden(true)
                Text(headline(last))
            }
            .typeRole(.rowName).foregroundStyle(last.points == nil ? .loss : .gain)
            Text(last.question.explanation).typeRole(.body).foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true)
            last.question.picture
        }
        .card()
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
        // Once the answer is shown, a row where nothing was picked only takes room from the explanation.
        let rows = (stride(from: 0, to: narrow.count, by: columns).map { Array(narrow[$0..<min($0 + columns, narrow.count)]) }
            + wide.map { [$0] }).filter { row in isLarge || !run.isRevealed || row.contains { state($0.element) != .unused } }
        return Grid(horizontalSpacing: Spacing.s, verticalSpacing: Spacing.s) {
            ForEach(rows, id: \.first!.offset) { row in
                GridRow {
                    ForEach(row, id: \.offset) { number, option in
                        AnswerTile(label: Question.label(option), state: state(option), celebrates: run.score.streak >= 3) {
                            withAnimation(reduceMotion ? nil : Motion.open) { run.answer(option, advances: advances) }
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
                .buttonStyle(SolidButtonStyle(countdown: reduceMotion ? nil : run.countdown.map { ($0.start, $0.seconds) }))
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

/// Points, the last answers and the streak, always on screen.
private struct ScoreLine<Question: QuizFace>: View {
    let run: QuizRun<Question>

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            ViewThatFits(in: .horizontal) {
                HStack { parts(Spacer()) }
                HStack { parts(Spacer(), isShort: true) }
                VStack(alignment: .leading, spacing: 0) { parts(EmptyView(), isShort: true) }
            }
            .typeRole(.number)
            .foregroundStyle(.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            Trail(answers: run.finished.map(\.isFirstTry), count: run.reviewCount)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([points, place, run.score.streak == 0 ? nil : "Streak \(run.score.streak)"].compactMap(\.self).joined(separator: ", "))
        .accessibilityIdentifier("quiz.score")
    }

    private var points: String { run.score.maxPoints == 0 ? "No points yet" : "\(run.score.points) of \(run.score.maxPoints) points" }
    private var place: String? {
        run.reviewCount.map { "Question \(min(run.finished.count + (run.isRevealed ? 0 : 1), $0)) of \($0)" }
    }

    @ViewBuilder private func parts(_ gap: some View, isShort: Bool = false) -> some View {
        Text(!isShort ? points : run.score.maxPoints == 0 ? "0 points" : "\(run.score.points) of \(run.score.maxPoints)")
            .contentTransition(.numericText())
        gap
        if let place, !isShort {
            Text(place).foregroundStyle(.inkSoft)
            gap
        }
        StreakBadge(run.score.streak, label: isShort ? "\(run.score.streak)" : "Streak \(run.score.streak)")
            // Laid out always, so that nothing moves when the first streak begins.
            .opacity(run.score.streak == 0 ? 0 : 1)
            .scaleEffect(run.score.streak == 0 ? 0.6 : 1, anchor: .trailing)
    }
}

/// The round so far: solid for right on the first try, hollow for the others, faint for what is to come.
private struct Trail: View {
    let answers: [Bool]
    /// How many questions there are. Nil for a quiz that goes on, which shows the last ones.
    let count: Int?
    private static let most = 12

    var body: some View {
        let shown = answers.suffix(Self.most)
        let isAll = (count ?? .max) <= Self.most
        HStack(spacing: 5) {
            ForEach(0..<(isAll ? count! : Self.most), id: \.self) { index in
                Group {
                    if index >= shown.count {
                        Capsule().fill(.quietMark.opacity(0.22))
                    } else if shown[shown.startIndex + index] {
                        Capsule().fill(.gain)
                    } else {
                        Capsule().strokeBorder(.quietMark, lineWidth: 1.5)
                    }
                }
                .frame(height: 7)
            }
        }
    }
}

/// One answer. Told apart by shape and mark before color: filled is right, hollow with a cross is wrong.
struct AnswerTile: View {
    enum State { case open, wrong, right, unused }

    let label: AnswerLabel
    let state: State
    /// The right answer sets off sparks.
    var celebrates = false
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
            .typeRole(.rowName)
            .foregroundStyle(ink)
            .multilineTextAlignment(label.note == nil ? .center : .leading)
            .padding(.horizontal, label.note == nil ? Spacing.xs : isLarge ? Spacing.l : Spacing.xl)
            .padding(.vertical, Spacing.xs)
            .frame(maxWidth: .infinity, minHeight: 54, alignment: isLarge && label.note != nil ? .leading : .center)
            .background { shape }
            .overlay(alignment: .topTrailing) {
                if let mark { Image(systemName: mark).font(.system(size: 11, weight: .heavy)).foregroundStyle(ink).padding(7) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(TileButtonStyle())
        .disabled(state != .open)
        .modifier(Reaction(state: state, isOn: !reduceMotion))
        .overlay { if celebrates { Burst(state == .right) } }
        .zIndex(state == .right ? 1 : 0)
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
        let shape = RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)
        switch state {
        case .open: shape.fill(.card).stroke(.brand.opacity(0.45), lineWidth: 1.5).shadow(color: .black.opacity(0.08), radius: 5, y: 3)
        case .unused: shape.fill(.well)
        case .right: shape.fill(.gain)
        case .wrong: shape.strokeBorder(.loss, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
        }
    }

    /// The right answer jumps, a wrong one shakes.
    private struct Reaction: ViewModifier {
        let state: State
        let isOn: Bool
        private struct Pose { var scale = 1.0, x = 0.0 }

        func body(content: Content) -> some View {
            content.keyframeAnimator(initialValue: Pose(), trigger: state) { view, pose in
                view.scaleEffect(pose.scale).offset(x: pose.x)
            } keyframes: { _ in
                KeyframeTrack(\.scale) {
                    CubicKeyframe(isOn && state == .right ? 1.1 : 1, duration: 0.12)
                    SpringKeyframe(1, duration: 0.35, spring: .bouncy)
                }
                KeyframeTrack(\.x) {
                    CubicKeyframe(isOn && state == .wrong ? -7 : 0, duration: 0.06)
                    CubicKeyframe(isOn && state == .wrong ? 6 : 0, duration: 0.08)
                    CubicKeyframe(isOn && state == .wrong ? -3 : 0, duration: 0.07)
                    CubicKeyframe(0, duration: 0.06)
                }
            }
        }
    }
}

/// Gives way while pressed, and does not dim when disabled: the tile's own look says that.
private struct TileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.modifier(Press(isPressed: configuration.isPressed)) }
}
