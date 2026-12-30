import XCTest

/// Plays seeded quizzes: seed 5 in Great League first asks about Azumarill (6 Bubbles for Play Rough).
@MainActor
final class PracticeTests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private func launch(_ arguments: String...) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }

    private func element(_ id: String, in app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func expect(_ id: String, _ text: String, in app: XCUIApplication, line: UInt = #line) {
        let found = element(id, in: app)
        XCTAssertTrue(found.waitForExistence(timeout: 20), "\(id) is not on screen", line: line)
        let matches = expectation(for: NSPredicate(format: "label CONTAINS %@", text), evaluatedWith: found)
        XCTAssertEqual(XCTWaiter.wait(for: [matches], timeout: 10), .completed, "\(id) says \(found.label)", line: line)
    }

    /// The answer with this text, whatever its place.
    private func answer(_ text: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'quiz.answer.' AND label == %@", text)).firstMatch
    }

    private func keep(_ name: String, of app: XCUIApplication) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// From the practice tab through three questions to the summary, a review round, and the history.
    func testPlaysThreeQuestionsToTheSummary() {
        let app = launch("-fixture", "empty", "-route", "practice", "-seed", "5")
        expect("practice.quiz.move_count_great", "Not played yet", in: app)
        element("practice.quiz.move_count_great", in: app).tap()
        for (number, question) in Self.questions.enumerated() {
            expect("quiz.prompt", question.prompt, in: app)
            let right = answer(question.answer, in: app)
            // Double taps throughout: they neither score twice nor skip a question.
            right.doubleTap()
            expect("quiz.score", "\(3 * number + 3) of \(3 * number + 3) points", in: app)
            expect("quiz.score", "Streak \(number + 1)", in: app)
            // The next question comes by itself.
        }
        element("quiz.end", in: app).tap()
        expect("quiz.summary.score", "100%, 9 of 9 points", in: app)
        XCTAssertFalse(element("quiz.review", in: app).exists)
        keep("summary", of: app)
        element("close", in: app).tap()
        expect("practice.quiz.move_count_great", "Best 100% over 3 questions, best streak 3", in: app)
    }

    /// The first questions of seed 5.
    private static let questions = [
        (prompt: "Azumarill", answer: "6"), (prompt: "Altaria", answer: "13"), (prompt: "Gourgeist", answer: "2"),
    ]

    func testWrongPickIsDisabledAndCostsOneTry() {
        let app = launch("-fixture", "empty", "-route", "quiz:move_count_great", "-seed", "5")
        expect("quiz.tries", "3 tries, 3 points for the first", in: app)
        let wrong = answer("5", in: app)
        wrong.doubleTap()
        expect("quiz.tries", "Not that one. 2 tries left, 2 points", in: app)
        XCTAssertFalse(wrong.isEnabled)
        XCTAssertEqual(wrong.value as? String, "Wrong")
        answer("6", in: app).tap()
        expect("quiz.score", "2 of 3 points", in: app)
        expect("quiz.prompt", "Altaria", in: app)

        element("quiz.end", in: app).tap()
        element("quiz.missed.0", in: app).tap()
        XCTAssertEqual(element("quiz.missed.0", in: app).value as? String, "Open")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '66 after 6, but only 55 after 5'")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts["You said: 5"].exists)
        keep("missed question open", of: app)
        element("quiz.review", in: app).tap()
        expect("quiz.score", "Question 1 of 1", in: app)
        expect("quiz.prompt", "Azumarill", in: app)
        answer("6", in: app).tap()
        expect("quiz.summary.score", "100%, 3 of 3 points", in: app)
        element("close", in: app).tap()
        // Right on the first try, so no longer missed.
        expect("practice.quiz.move_count_great", "Best 66% over 1 question", in: app)
        XCTAssertFalse(element("practice.review.move_count_great", in: app).exists)
    }

    func testTouchHoldsTheAnswer() {
        let app = launch("-fixture", "empty", "-route", "quiz:type", "-seed", "9")
        let first = element("quiz.prompt", in: app)
        XCTAssertTrue(first.waitForExistence(timeout: 20))
        let prompt = first.label
        element("quiz.answer.0", in: app).tap()
        first.tap()  // within the 1.5 seconds
        XCTAssertFalse(app.wait(for: .notRunning, timeout: 4))
        XCTAssertEqual(first.label, prompt)
        element("quiz.next", in: app).tap()
        let moved = expectation(for: NSPredicate(format: "label != %@", prompt), evaluatedWith: first)
        XCTAssertEqual(XCTWaiter.wait(for: [moved], timeout: 10), .completed)
    }

    // MARK: Against a team

    /// The questions of seed 5: Mimikyu, Cramorant, Melmetal.
    private static let teamAnswers = [("Normal attack into Mimikyu", "Resisted"), ("Shadow Sneak", "7"), ("Flying attack into Cramorant", "Neutral"),
                                      ("Fly", "6"), ("Fighting attack into Melmetal", "Super effective")]

    /// From the card through a whole round, with the calls in the form without a clock.
    func testPlaysARoundAgainstATeam() {
        let app = launch("-fixture", "empty", "-route", "practice", "-seed", "5", "-stillCalls")
        XCTAssertTrue(element("practice.team.play", in: app).waitForExistence(timeout: 20))
        element("practice.team.play", in: app).tap()
        for (number, question) in Self.teamAnswers.enumerated() {
            expect("quiz.prompt", question.0, in: app)
            answer(question.1, in: app).tap()
            expect("quiz.streak", "\(number + 1) in a row", in: app)
        }
        // A swipe down does not end the round.
        expect("quiz.prompt", "Melmetal uses Thunder Shock", in: app)
        app.swipeDown(velocity: .fast)
        // "Show me" is a miss, and waits.
        element("quiz.show", in: app).tap()
        expect("quiz.reveal", "It takes", in: app)
        element("quiz.next", in: app).tap()

        expect("quiz.prompt", "Melmetal is attacking. Tap when Double Iron Bash is ready.", in: app)
        for _ in 0..<4 { element("quiz.move", in: app).tap() }
        element("quiz.ready", in: app).tap()
        expect("quiz.prompt", "Tap when the next Double Iron Bash is ready.", in: app)
        for _ in 0..<3 { element("quiz.move", in: app).tap() }
        element("quiz.ready", in: app).tap()
        expect("quiz.reveal", "One early: 28 of 35.", in: app)
        element("quiz.next", in: app).tap()

        expect("quiz.summary.score", "6 of 8 right the first time", in: app)
        keep("team summary", of: app)
        element("quiz.missed.1", in: app).tap()
        XCTAssertEqual(element("quiz.missed.1", in: app).value as? String, "Open")
        element("quiz.rematch", in: app).tap()
        expect("quiz.prompt", "Mimikyu", in: app)
        element("quiz.end", in: app).tap()  // nothing answered: no summary
        // The three were played.
        XCTAssertTrue(element("practice.team.play", in: app).waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Mimikyu"].exists)
    }

    /// The live pad with its clock: not tapping is late.
    func testLiveCallRunsOut() {
        let app = launch("-fixture", "empty", "-route", "quiz:team", "-seed", "5")
        for question in Self.teamAnswers {
            expect("quiz.prompt", question.0, in: app)
            answer(question.1, in: app).tap()
        }
        expect("quiz.prompt", "Melmetal uses Thunder Shock", in: app)
        element("quiz.show", in: app).tap()
        expect("quiz.reveal", "It takes", in: app)
        element("quiz.next", in: app).tap()
        XCTAssertTrue(element("quiz.pad", in: app).waitForExistence(timeout: 5))
        expect("quiz.reveal", "One late. It was ready after 4.", in: app)
    }

    /// All answers can be reached, and the explanation read, in the largest text.
    func testLargestText() {
        let app = launch("-fixture", "empty", "-route", "quiz:move_count_great", "-seed", "5", "-textSize", "AX5")
        let right = answer("6", in: app)
        XCTAssertTrue(right.waitForExistence(timeout: 20))
        for _ in 0..<8 where !right.isHittable { app.swipeUp(velocity: .slow) }
        right.tap()
        expect("quiz.reveal", "Right: 6", in: app)
        app.swipeUp(velocity: .slow)
        keep("answer AX5 scrolled", of: app)
        element("quiz.next", in: app).tap()
        expect("quiz.prompt", "Altaria", in: app)
    }
}
