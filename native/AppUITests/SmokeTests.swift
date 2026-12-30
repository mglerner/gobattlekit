import XCTest

/// Drives the app on a fixture. Elements are found by identifier; the convention is in CLAUDE.md.
@MainActor
final class SmokeTests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private func launch(_ arguments: String...) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }

    private func element(_ id: String, in app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func expect(_ id: String, in app: XCUIApplication, line: UInt = #line) {
        XCTAssertTrue(element(id, in: app).waitForExistence(timeout: 20), "\(id) is not on screen", line: line)
    }

    private func keep(_ name: String, of app: XCUIApplication) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// From the box to a copy's gap and a search string on the clipboard.
    func testFindsWhichCopyToBuild() {
        let app = launch("-fixture", "box")
        let row = element("box.row.medicham", in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        XCTAssertTrue(row.label.contains("4 of 9 copies meet a target"), row.label)
        row.tap()

        // The answer comes first. The best copy is open, and closes.
        XCTAssertTrue(element("pokemon.answer", in: app).waitForExistence(timeout: 20))
        let first = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'pokemon.copy.'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 20))
        while !first.isHittable || first.frame.maxY > app.frame.maxY - 120 { app.swipeUp(velocity: .slow) }
        XCTAssertEqual(first.value as? String, "Open")
        first.tap()
        XCTAssertEqual(first.value as? String, "Closed")
        first.tap()
        keep("copy open", of: app)

        let copy = element("pokemon.search.copy", in: app)
        for _ in 0..<40 where !copy.exists || copy.frame.maxY > app.frame.maxY - 120 { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(element("pokemon.search.honesty", in: app).label.contains("IV spreads this string matches would qualify."))
        copy.tap()
        XCTAssertTrue(copy.label.contains("Copied"), copy.label)
        keep("search string copied", of: app)
    }

    func testLeagueIsOneChoiceAndSaysWhatItHas() {
        let app = launch("-fixture", "box")
        expect("box.row.medicham", in: app)
        element("root.league", in: app).tap()
        let ultra = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Ultra'")).firstMatch
        XCTAssertTrue(ultra.waitForExistence(timeout: 5))
        XCTAssertTrue(ultra.label.contains("2 species with targets"), ultra.label)
        keep("league menu", of: app)
        ultra.tap()
        expect("box.row.baxcalibur", in: app)
        let coverage = element("box.coverage", in: app)
        for _ in 0..<20 where !coverage.exists { app.swipeUp() }
        XCTAssertTrue(coverage.label.contains("2 species with targets in Ultra League"), coverage.label)
        app.swipeDown(velocity: .fast)
        app.swipeDown(velocity: .fast)
        element("box.row.florges", in: app).tap()
        expect("pokemon.copy.10/12/13", in: app)
    }

    func testBestBuddyLevelsAreAChoice() {
        let app = launch("-fixture", "box", "-route", "settings")
        expect("settings.bestbuddy", in: app)
        app.switches["settings.bestbuddy"].firstMatch.switches.firstMatch.tap()
        element("close", in: app).tap()
        // The level 51 copy counts either way. One more needed the extra level.
        let row = element("box.row.medicham", in: app)
        expectation(for: NSPredicate(format: "label CONTAINS '5 of 9 copies'"), evaluatedWith: row)
        waitForExpectations(timeout: 20)
    }

    func testLargestText() {
        let app = launch("-fixture", "box", "-textSize", "AX5")
        expect("box.summary", in: app)
        app.swipeUp()
        keep("box rows AX5", of: app)
        app.swipeUp()
        app.swipeUp()
        keep("box rows AX5 further", of: app)
    }
}
