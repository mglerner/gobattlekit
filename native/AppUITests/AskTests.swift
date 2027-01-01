import XCTest

/// Asking about one's copies. The model is a stub, see `StubAskModel`: no test depends on what a real one says.
@MainActor
final class AskTests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private func launch(_ arguments: String...) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }

    private func element(_ id: String, in app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    @discardableResult
    private func expect(_ id: String, contains text: String = "", in app: XCUIApplication, line: UInt = #line) -> XCUIElement {
        let found = element(id, in: app)
        XCTAssertTrue(found.waitForExistence(timeout: 30), "\(id) is not on screen", line: line)
        if !text.isEmpty { XCTAssertTrue(found.label.contains(text), "\(id): \(found.label)", line: line) }
        return found
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication, line: UInt = #line) {
        for _ in 0..<20 where !element.exists || !element.isHittable || element.frame.maxY > app.frame.maxY - 120 { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(element.isHittable, line: line)
    }

    /// From the page, a suggested question and a typed one, without a model. The page gives the same numbers.
    func testAsksFromThePage() {
        let app = launch("-fixture", "builds", "-route", "pokemon:quagsire", "-askModel", "unavailable")
        expect("pokemon.answer", contains: "Your best by score: 0/14/6", in: app)
        // "Average score 494.6, number 72 of 4096 IV spreads." and "Wins 301 of 603 simulated battles and ties 1."
        let page = ["score", "wins"].map { expect("pokemon.answer.\($0)", in: app).label }
        let open = expect("ask.open", in: app)
        reveal(open, in: app)
        open.tap()
        expect("ask.who", contains: "not available on this iPhone, so answers are picked by keyword match", in: app)
        expect("ask.privacy", contains: "Nothing you ask leaves this phone", in: app)
        expect("ask.suggestion.0", in: app).tap()
        expect("ask.title", contains: "Your best by score: 0/14/6", in: app)
        expect("ask.picker", contains: "Picked by keyword match", in: app)
        let standing = expect("ask.fact.0/14/6.standing", in: app).label
        for fact in page {
            let said = fact.replacing("number ", with: "#").replacing("Wins ", with: "wins ")
            XCTAssertTrue(standing.contains(said), "\(said) is not in: \(standing)")
        }

        let field = element("ask.field", in: app)
        for _ in 0..<10 where !field.isHittable { app.swipeDown(velocity: .slow) }
        field.tap()
        field.typeText("what is the weather like")
        element("ask.send", in: app).tap()
        expect("ask.title", contains: "The app has worked out nothing that answers this.", in: app)
        element("close", in: app).tap()
        expect("pokemon.answer", in: app)
    }

    /// Whatever the model does, the app's order stands and the answer says who picked.
    func testTheModelDoesNotOverruleTheApp() {
        for (name, title, picker) in [("good", "Your best by score: 0/14/6", "Picked by the on-device model"), ("contradicts", "Your best by score: 0/14/6", "The on-device model picked another copy. This is the app's own order."),
                                      ("garbage", "Your best by score: 0/14/6", "Picked by keyword match"), ("slow", "Your best by score: 0/14/6", "Picked by keyword match")] {
            let app = launch("-fixture", "builds", "-route", "ask:quagsire", "-askQuestion", "Which one should I power up first?", "-askModel", name)
            expect("ask.title", contains: title, in: app)
            expect("ask.picker", contains: picker, in: app)
            if name == "contradicts" { expect("ask.fact.order", contains: "The app's own order is 0/14/6", in: app) }
        }
    }

    func testTheSwitchTurnsTheModelOff() {
        let app = launch("-fixture", "builds", "-route", "settings", "-askModel", "good")
        let toggle = expect("settings.askmodel", in: app)
        reveal(toggle, in: app)
        let control = toggle.switches.firstMatch.exists ? toggle.switches.firstMatch : toggle
        XCTAssertEqual(control.value as? String, "1")
        control.tap()
        wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '0'"), object: control)], timeout: 10)
        element("close", in: app).tap()
        let row = expect("box.row.quagsire", in: app)
        reveal(row, in: app)
        row.tap()
        let open = expect("ask.open", in: app)
        reveal(open, in: app)
        open.tap()
        expect("ask.who", contains: "off in the settings", in: app)
        expect("ask.suggestion.0", in: app).tap()
        expect("ask.picker", contains: "Picked by keyword match", in: app)
    }
}
