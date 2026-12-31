import XCTest

/// Getting Pokemon into the box: typed in, imported, and brought over from the Python app.
@MainActor
final class BoxInputTests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private func launch(_ arguments: String...) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }

    @discardableResult private func element(_ id: String, in app: XCUIApplication, line: UInt = #line) -> XCUIElement {
        let found = app.descendants(matching: .any)[id].firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 20), "\(id) is not on screen", line: line)
        return found
    }

    private func wait(for element: XCUIElement, label text: String) {
        expectation(for: NSPredicate(format: "label CONTAINS %@", text), evaluatedWith: element)
        waitForExpectations(timeout: 20)
    }

    private func keep(_ name: String, of app: XCUIApplication) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    private func enter(_ ivs: Int..., in app: XCUIApplication) { for iv in ivs { element("check.key.\(iv)", in: app).tap() } }

    /// From an empty box: choose a species, three keys, the verdict; save, and the next one is compared with it.
    func testTypeInAndSeeTheVerdict() {
        let app = launch("-fixture", "empty")
        element("box.empty.check", in: app).tap()
        element("species", in: app)
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("azuma")
        element("species.row.azumarill", in: app).tap()

        enter(0, 15, 15, in: app)
        let sentence = element("check.sentence.azumarill", in: app)
        XCTAssertTrue(sentence.label.hasPrefix("Misses all 4 targets."), sentence.label)
        // The keys make room for the answer, and a field brings them back.
        XCTAssertFalse(app.descendants(matching: .any)["check.key.0"].firstMatch.exists)
        element("check.iv.hp", in: app).tap()
        element("check.key.15", in: app).tap()
        XCTAssertTrue(element("check.sentence.azumarill", in: app).label.hasPrefix("Misses all 4 targets."))
        element("check.save", in: app).tap()
        XCTAssertTrue(element("check.saved", in: app).label.hasPrefix("Saved 0/15/15."))

        // The species stays. Without a CP, meeting a target depends on it.
        enter(15, 0, 0, in: app)
        XCTAssertTrue(element("check.sentence.azumarill", in: app).label.hasPrefix("May meet Attack 101.32, if it still fits 1500 CP."))
        XCTAssertTrue(element("check.comparison.azumarill", in: app).label.hasPrefix("Meets more targets than your 0/15/15"))
        element("check.save", in: app).tap()
        wait(for: element("check.saved", in: app), label: "Saved 15/0/0.")
        element("close", in: app).tap()
        XCTAssertTrue(element("box.summary", in: app).label.contains("0 of 2 checked Pokemon meet a target"))
        wait(for: element("box.row.azumarill", in: app), label: "1 may, if it still fits 1500 CP")
    }

    func testCPThatCannotBeIsNotSaved() {
        let app = launch("-fixture", "empty", "-route", "check:azumarill,4/14/11")
        let cp = element("check.cp", in: app)
        cp.tap()
        cp.typeText("801")
        keep("typing a CP", of: app)
        element("check.cp.done", in: app).tap()
        XCTAssertTrue(element("check.wrongcp", in: app).label.contains("798 and 819"))
        XCTAssertFalse(element("check.save", in: app).isEnabled)
    }

    func testChangeDeleteAndUndo() {
        let app = launch("-fixture", "box", "-route", "entries")
        element("entries.import", in: app)
        // The list makes a row only when it is near the screen.
        let row = app.descendants(matching: .any)["entries.manual.7/15/13"].firstMatch
        for _ in 0..<8 where !row.exists || row.frame.maxY > app.frame.maxY - 120 { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(row.exists)
        row.swipeLeft()
        element("entries.delete", in: app).tap()
        let notice = element("notice.text", in: app)
        XCTAssertTrue(notice.label.contains("Deleted Medicham 7/15/13. Medicham: Targets: met by 3 of 8 copies"), notice.label)
        element("notice.button", in: app).tap()
        XCTAssertTrue(row.waitForExistence(timeout: 20))

        row.tap()
        element("check.iv.attack", in: app).tap()
        element("check.key.8", in: app).tap()
        let cp = element("check.cp", in: app)
        cp.tap()
        cp.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5))
        element("check.cp.done", in: app).tap()
        element("check.save", in: app).tap()
        element("entries.manual.8/15/13", in: app)
    }

    /// The file is shared before the app is open, as when it is closed at the time.
    func testImport() {
        let app = launch("-fixture", "box", "-import", "box")
        XCTAssertEqual(element("import.count", in: app).label, "60 Pokemon imported")
        XCTAssertTrue(element("import.skipped", in: app).label.contains("2 unreadable rows left out"))
        XCTAssertTrue(element("import.overcap", in: app).label.contains("over 1500 CP"))
        element("close", in: app).tap()
        XCTAssertTrue(element("box.summary", in: app).label.contains("63 Pokemon in your Box"))  // the three typed in are kept
    }

    /// The file arrives while a real quiz is on screen. The quiz goes on, and the import runs once it is closed.
    func testImportWaitsForAQuiz() {
        let app = launch("-fixture", "empty", "-import", "box", "-quizRunning")
        XCTAssertTrue(element("notice.text", in: app).label.contains("when you finish this quiz"))
        element("quiz.answer.0", in: app).tap()
        XCTAssertFalse(app.staticTexts["60 Pokemon imported"].waitForExistence(timeout: 3))
        element("quiz.prompt", in: app)
        element("quiz.end", in: app).tap()
        element("quiz.summary.score", in: app)
        XCTAssertTrue(element("notice.text", in: app).label.contains("Tap Done to open the import."))
        element("close", in: app).tap()
        XCTAssertEqual(element("import.count", in: app).label, "60 Pokemon imported")
        element("close", in: app).tap()
        XCTAssertTrue(element("box.summary", in: app).label.contains("60 Pokemon in your Box"))
    }

    /// Settings hold nothing that could be lost, so they make way.
    func testAFileClosesTheSettings() {
        let app = launch("-fixture", "empty", "-route", "settings:help", "-share", "box")
        XCTAssertEqual(element("import.count", in: app).label, "60 Pokemon imported")
        element("close", in: app).tap()
        XCTAssertTrue(element("box.summary", in: app).label.contains("60 Pokemon in your Box"))
    }

    /// What is being typed in stays, and the page says what waits.
    func testAFileWaitsForWhatIsTypedIn() {
        let app = launch("-fixture", "empty", "-route", "check:azumarill,4/14/11", "-share", "box")
        let notice = element("notice.text", in: app)
        XCTAssertTrue(notice.label.contains("when you close this page"), notice.label)
        XCTAssertTrue(notice.isHittable)
        let save = element("check.save", in: app)
        XCTAssertTrue(save.isHittable && !save.frame.intersects(notice.frame), "The notice covers the button")
        element("check.sentence.azumarill", in: app)
        element("close", in: app).tap()
        XCTAssertEqual(element("import.count", in: app).label, "60 Pokemon imported")
    }

    /// An alert and a sheet at the same time: both are there.
    func testAProblemIsSaidOverASheet() {
        for route in ["settings", "check:azumarill,4/14/11"] {
            let app = launch("-fixture", "box", "-route", route, "-import", "damaged")
            let alert = app.alerts.firstMatch
            XCTAssertTrue(alert.waitForExistence(timeout: 20), route)
            XCTAssertTrue(alert.staticTexts.element(boundBy: 1).label.contains("no Pokemon that this app can read"), route)
            alert.buttons["OK"].tap()
            XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
            element("close", in: app).tap()
            XCTAssertTrue(element("box.summary", in: app).isHittable)
        }
    }

    func testDamagedDataIsSaid() {
        for (fixture, text, pokemon) in [("lost", "set aside on this phone, not deleted", nil), ("previous", "Your last change may be missing", "63 Pokemon in your Box")] {
            let app = launch("-fixture", fixture)
            let alert = app.alerts.firstMatch
            XCTAssertTrue(alert.waitForExistence(timeout: 20), fixture)
            XCTAssertTrue(alert.staticTexts.element(boundBy: 1).label.contains(text), fixture)
            alert.buttons["OK"].tap()
            if let pokemon { XCTAssertTrue(element("box.summary", in: app).label.contains(pokemon)) } else { element("box.empty.check", in: app) }
        }
    }

    func testDataOfANewerVersionIsNotOpened() {
        let app = launch("-fixture", "newer-data")
        XCTAssertTrue(app.staticTexts["Nothing was changed. The data was saved by a newer version of this app. Update the app, then open it again."]
            .waitForExistence(timeout: 20))
    }

    /// With targets of the older app but no Pokemon, the Box is empty and still leads to what was brought over.
    func testAnEmptyBoxLeadsToWhatWasBroughtOver() {
        let app = launch("-fixture", "legacy-targets", "-route", "box")
        let button = element("box.empty.receipt", in: app)
        for _ in 0..<6 where !button.isHittable { app.swipeUp(velocity: .slow) }
        button.tap()
        XCTAssertTrue(element("oldapp.headline", in: app).label.hasPrefix("Brought over"))
    }

    func testOldDataIsBroughtOver() {
        let app = launch("-fixture", "legacy-damaged")
        XCTAssertEqual(element("oldapp.headline", in: app).label, "Brought over 8 targets, 8 imported Pokemon, and 4 you typed in")
        element("oldapp.unreadable", in: app).tap()
        XCTAssertTrue(element("oldapp.unreadable.0", in: app).label.contains("Azumarill"))
        app.navigationBars.buttons.firstMatch.tap()
        element("close", in: app).tap()
        XCTAssertTrue(element("box.summary", in: app).label.contains("12 Pokemon in your Box"))
    }

    /// From the targets tab, whatever the league, to what was not brought over.
    func testSetAsideTargetsAreInTheTargetsTab() {
        let app = launch("-fixture", "legacy-damaged", "-route", "targets:mine", "-league", "ultra")
        let row = element("targets.setaside", in: app)
        for _ in 0..<6 where !row.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(row.label.contains("could not be read."), row.label)
        XCTAssertTrue(row.label.contains("Nothing is checked against them."), row.label)
        row.tap()
        XCTAssertTrue(element("oldapp.unreadable.0", in: app).label.contains("Azumarill"))
    }

    func testOldDataThatChangedIsAskedAbout() {
        let app = launch("-fixture", "legacy-changed")
        element("oldapp.merge", in: app).tap()
        XCTAssertEqual(element("oldapp.headline", in: app).label, "Brought over 1 target")
    }
}
