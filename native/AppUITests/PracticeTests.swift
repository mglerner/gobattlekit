import XCTest

/// Plays seeded rounds: seed 12 in Great League is against Mimikyu, Cramorant and Melmetal.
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

    /// The questions of seed 12 before the calls.
    private static let answers = [("Dragon into Mimikyu", "Resisted"), ("How many Shadow Claws to Play Rough?", "8"), ("Fire into Cramorant", "Resisted"), ("How many Pecks to Surf?", "6"),
                                  ("Pecks to the next one?", "6"), ("Ground into Melmetal", "Super effective"), ("How many Thunder Shocks to Dynamic Punch?", "5"), ("What can it throw?", "Only Double Iron Bash")]

    /// From the card through a whole round, with the calls in the form without a clock, to the wall and the next team.
    func testPlaysARoundAgainstATeam() {
        let app = launch("-fixture", "empty", "-route", "practice", "-seed", "12", "-stillCalls")
        expect("practice.wall", "Color in the top 100", in: app)
        element("practice.team.play", in: app).tap()
        for (number, question) in Self.answers.dropLast().enumerated() {
            expect("quiz.prompt", question.0, in: app)
            answer(question.1, in: app).tap()
            expect("quiz.streak", "\(number + 1) in a row", in: app)
        }
        // A swipe down does not end the round.
        expect("quiz.prompt", "What can it throw?", in: app)
        app.swipeDown(velocity: .fast)
        // "Show me" is a miss, and waits.
        element("quiz.show", in: app).tap()
        expect("quiz.reveal", "Only Double Iron Bash", in: app)
        element("quiz.next", in: app).tap()

        expect("quiz.prompt", "Tap when it can throw Double Iron Bash.", in: app)
        for _ in 0..<4 { element("quiz.move", in: app).tap() }
        element("quiz.ready", in: app).tap()
        expect("quiz.prompt", "It threw. 1 energy left. Tap when it can throw Double Iron Bash.", in: app)
        for _ in 0..<3 { element("quiz.move", in: app).tap() }
        element("quiz.ready", in: app).tap()
        expect("quiz.reveal", "One early: 28 of 35.", in: app)
        element("quiz.next", in: app).tap()

        // Both misses come back, and change no score.
        expect("quiz.prompt", "Again.", in: app)
        expect("quiz.prompt", "What can it throw?", in: app)
        answer("Only Double Iron Bash", in: app).tap()
        expect("quiz.prompt", "Again. Suppose it threw on time: 1 energy left.", in: app)
        for _ in 0..<4 { element("quiz.move", in: app).tap() }
        element("quiz.ready", in: app).tap()

        expect("quiz.summary.score", "8 of 10 right the first time", in: app)
        expect("quiz.summary.wall", "3 new on your wall.", in: app)
        expect("quiz.summary.records", "Best yet: 7 in a row", in: app)
        XCTAssertFalse(element("quiz.summary.unsaved", in: app).exists)
        keep("team summary", of: app)
        element("quiz.missed.1", in: app).tap()
        XCTAssertEqual(element("quiz.missed.1", in: app).value as? String, "Open")
        element("quiz.rematch", in: app).tap()
        expect("quiz.prompt", "Mimikyu", in: app)
        element("quiz.end", in: app).tap()  // nothing answered: no summary

        // The three were met, and it is others' turn.
        expect("practice.wall", "0 known, 3 met, 97 not met", in: app)
        XCTAssertFalse(element("practice.team.names", in: app).label.contains("Mimikyu"))
        element("practice.wall", in: app).tap()
        expect("wall.tile.1", "Number 2, Mimikyu. Ghost and Fairy. Met.", in: app)
        expect("wall.tile.4", "Not met.", in: app)
        keep("wall", of: app)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(element("practice.team.play", in: app).waitForExistence(timeout: 10))
    }

    /// Ten answers, whichever, to the end and another ten. A miss waits; a right answer goes on by itself.
    func testPlaysADrill() {
        let app = launch("-fixture", "empty", "-route", "practice", "-seed", "5")
        XCTAssertTrue(element("practice.drill.timing", in: app).waitForExistence(timeout: 20))
        element("practice.drill.timing", in: app).tap()
        expect("quiz.prompt", "You have the energy. Both start together and never pause. You: Metal Claw, 2 turns. They: Volt Switch, 4 turns.", in: app)
        // "Show me" and "Got it", ten times and ten more when they come back.
        for number in 0..<20 {
            if number == 10 { expect("quiz.prompt", "Again.", in: app) }
            element("quiz.show", in: app).tap()
            XCTAssertTrue(element("quiz.next", in: app).waitForExistence(timeout: 10))
            element("quiz.next", in: app).tap()
            _ = element("quiz.show", in: app).waitForExistence(timeout: 2)
        }
        expect("quiz.summary.score", "0 of 10 right the first time", in: app)
        XCTAssertFalse(element("quiz.rematch", in: app).exists)
        element("quiz.chip.4", in: app).tap()  // any of the ten opens
        XCTAssertTrue(element("quiz.chip.4", in: app).isSelected)
        keep("drill summary", of: app)
        element("quiz.again", in: app).tap()
        expect("quiz.prompt", "Leave the fewest turns of their move. If one just ended, the whole next one is left. Throw after which of yours?", in: app)
    }

    /// The live pad with its clock: not tapping is late.
    func testLiveCallRunsOut() {
        let app = launch("-fixture", "empty", "-route", "quiz:team", "-seed", "12")
        for question in Self.answers {
            expect("quiz.prompt", question.0, in: app)
            answer(question.1, in: app).tap()
        }
        XCTAssertTrue(element("quiz.pad", in: app).waitForExistence(timeout: 5))
        XCTAssertEqual(element("quiz.pad", in: app).label, "Call it")  // at any time: it does not say when
        expect("quiz.reveal", "No call in time.", in: app)
    }

    /// A right call with all its motion: the color comes, and leaves the result.
    func testRightCallEndsInItsResult() {
        let app = launch("-fixture", "empty", "-route", "quiz:team", "-seed", "12", "-play", "on*8,right")
        expect("quiz.reveal", "Right on time.", in: app)
        XCTAssertTrue(element("quiz.next", in: app).waitForExistence(timeout: 5))
        keep("right call", of: app)
    }

    /// What was answered is kept when the app goes to the background and is closed there.
    func testSavesInTheBackground() {
        let app = launch("-fixture", "empty", "-route", "quiz:team", "-seed", "12")
        for question in Self.answers.prefix(2) {
            expect("quiz.prompt", question.0, in: app)
            answer(question.1, in: app).tap()
        }
        expect("quiz.prompt", "Fire into Cramorant", in: app)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10) || app.state == .runningBackgroundSuspended)
        app.activate()
        // The round goes on where it was, and its end counts nothing twice.
        expect("quiz.prompt", "Fire into Cramorant", in: app)
        element("quiz.end", in: app).tap()
        expect("quiz.summary.score", "2 of 2", in: app)
        expect("quiz.summary.wall", "New on your wall: Mimikyu.", in: app)
        element("close", in: app).tap()
        expect("practice.wall", "0 known, 1 met, 99 not met", in: app)
    }

    /// Results of the quizzes before schema version 3 are taken over on opening.
    func testOpensAnOldFile() {
        let app = launch("-fixture", "practice-old", "-route", "practice")
        // The two moves of a missed count, and no question about lost data.
        XCTAssertTrue(element("practice.team.play", in: app).waitForExistence(timeout: 20))
        XCTAssertFalse(app.alerts.firstMatch.exists)
        expect("practice.team.names", "Azumarill", in: app)
    }

    /// The answers and the explanation can be reached in the largest text, and a call has no clock there.
    func testLargestText() {
        let app = launch("-fixture", "empty", "-route", "quiz:team", "-seed", "12", "-textSize", "AX5")
        for question in Self.answers {
            expect("quiz.prompt", question.0, in: app)
            let right = answer(question.1, in: app)
            XCTAssertTrue(right.isHittable)
            right.tap()
            XCTAssertTrue(element("quiz.reveal", in: app).waitForExistence(timeout: 10))
            element("quiz.next", in: app).tap()  // nothing goes on by itself
        }
        XCTAssertTrue(element("quiz.move", in: app).waitForExistence(timeout: 10))
        XCTAssertFalse(element("quiz.pad", in: app).exists)
        keep("call AX5", of: app)
    }
}
