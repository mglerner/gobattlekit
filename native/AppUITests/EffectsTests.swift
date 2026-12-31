import XCTest

/// The effects of App/Effects while they move, which the pictures of `make shot` cannot show.
@MainActor
final class EffectsTests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private func launch(_ effect: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-fixture", "box", "-route", "effects:\(effect)"]
        app.launch()
        return app
    }

    /// As many pictures as fit into the time.
    private func film(_ name: String, seconds: Double) {
        let start = Date.now
        while Date.now.timeIntervalSince(start) < seconds {
            let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            picture.name = "\(name) \(Date.now.timeIntervalSince(start).formatted(.number.precision(.fractionLength(2))))"
            picture.lifetime = .keepAlways
            add(picture)
        }
    }

    func testARippleLeavesTheTapToItsButton() {
        let app = launch("ripple")
        let tile = app.buttons["8"]
        XCTAssertTrue(tile.waitForExistence(timeout: 20))
        XCTAssertFalse(tile.isSelected)
        tile.tap()
        film("ripple", seconds: 0.5)
        XCTAssertTrue(tile.isSelected)
    }

    func testAFloodComesAndGoes() {
        let app = launch("flood.fire")
        let words = app.staticTexts["Ready"]
        XCTAssertTrue(words.waitForExistence(timeout: 20))
        words.tap()
        film("flood", seconds: 1.6)
    }

    func testLiquidTakesItsMoves() {
        let app = launch("liquid")
        let next = app.buttons["Next move"]
        XCTAssertTrue(next.waitForExistence(timeout: 20))
        next.tap()
        film("liquid", seconds: 0.6)
        XCTAssertTrue(app.staticTexts["Quagsire"].exists)
    }
}
