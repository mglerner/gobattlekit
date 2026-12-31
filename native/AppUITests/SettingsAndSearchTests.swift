import XCTest

/// Search, the data states, and taking everything out and back in.
@MainActor
final class SettingsAndSearchTests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private func launch(_ arguments: String...) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }

    private func element(_ id: String, in app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func wait(for id: String, containing text: String = "", in app: XCUIApplication, line: UInt = #line) {
        let element = element(id, in: app)
        XCTAssertTrue(element.waitForExistence(timeout: 20), "\(id) is not on screen", line: line)
        if text.isEmpty { return }
        let shown = expectation(for: NSPredicate(format: "label CONTAINS %@", text), evaluatedWith: element)
        XCTAssertEqual(XCTWaiter().wait(for: [shown], timeout: 20), .completed, element.label, line: line)
    }

    private func keep(_ name: String, of app: XCUIApplication) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    func testSearchFindsASpeciesAndOpensIt() {
        // Nobody has a Tinkaton here: the page opens all the same.
        let app = launch("-fixture", "empty", "-route", "search")
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        field.tap()
        field.typeText("tinkaton")
        let row = element("search.species.tinkaton", in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        XCTAssertTrue(row.label.contains("No copies"), row.label)
        keep("typed search", of: app)
        row.tap()
        wait(for: "pokemon", in: app)
        XCTAssertTrue(app.navigationBars["Tinkaton"].waitForExistence(timeout: 20))
    }

    func testSearchWithoutAnswerAndRecentOnes() {
        let app = launch("-fixture", "box", "-route", "search")
        wait(for: "search.recent.medicham", in: app)
        element("search.recent.medicham", in: app).tap()
        wait(for: "search.species.medicham", containing: "9 copies", in: app)
        app.searchFields.firstMatch.tap()
        app.searchFields.firstMatch.typeText(" xyzzy")
        wait(for: "search.none", in: app)
    }

    func testOfflineIsSaidAndTheAppWorks() {
        let app = launch("-fixture", "box", "-network", "offline", "-route", "settings:data")
        wait(for: "settings.data.state", containing: "could not be reached", in: app)
        XCTAssertTrue(element("settings.data.gamemaster", in: app).label.contains("came with the app"))
        for league in ["great", "ultra"] {
            let simulated = element("settings.data.simulated.\(league)", in: app)
            for _ in 0..<6 where !simulated.exists { app.swipeUp() }
            XCTAssertTrue(simulated.label.contains("Simulated Dec 19, 2026, for level 50"), simulated.label)
        }
        XCTAssertFalse(element("settings.data.simulated.master", in: app).exists)
        let refresh = element("settings.data.refresh", in: app)
        for _ in 0..<6 where !refresh.exists || !refresh.isHittable { app.swipeDown() }
        element("settings.data.refresh", in: app).tap()
        wait(for: "settings.data.state", containing: "could not be reached", in: app)

        app.switches["settings.data.offline"].firstMatch.switches.firstMatch.tap()
        wait(for: "settings.data.state", containing: "Offline only is on", in: app)
        XCTAssertFalse(element("settings.data.refresh", in: app).isEnabled)
        element("close", in: app).tap()
        wait(for: "box.row.azumarill", containing: "met by 2 of the 8 copies that fit", in: app)
    }

    /// The app was in the background for days: coming back to it asks again.
    func testComingBackChecksTheGameData() {
        let app = launch("-fixture", "box", "-network", "returning", "-route", "settings:data")
        wait(for: "settings.data.state", containing: "could not be reached", in: app)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10) || app.state == .runningBackgroundSuspended)
        app.activate()
        wait(for: "settings.data.state", containing: "Up to date", in: app)
    }

    func testNewerGameDataIsSaid() {
        let app = launch("-fixture", "box", "-network", "newer", "-route", "settings:data")
        wait(for: "settings.data.outdated", containing: "older game data", in: app)
        XCTAssertTrue(element("settings.data.gamemaster", in: app).label.contains("downloaded"))
    }

    func testExportThenImportBringsEverythingBack() {
        let app = launch("-fixture", "box", "-backupFile", "backup.json", "-route", "settings:backup")
        wait(for: "settings.backup.contents", containing: "63 Pokemon and 1 target", in: app)
        element("settings.backup.export", in: app).tap()
        wait(for: "settings.backup.result", containing: "Exported", in: app)

        // Another phone, with nothing on it. The file is outside the fixture's folder, so it is still there.
        let other = launch("-fixture", "empty", "-backupFile", "backup.json", "-route", "settings:backup")
        wait(for: "settings.backup.contents", containing: "0 Pokemon", in: other)
        element("settings.backup.import", in: other).tap()
        XCTAssertTrue(other.alerts.firstMatch.waitForExistence(timeout: 20))
        keep("import question", of: other)
        other.alerts.buttons["Cancel"].tap()
        wait(for: "settings.backup.contents", containing: "0 Pokemon", in: other)
        element("settings.backup.import", in: other).tap()
        XCTAssertTrue(other.alerts.firstMatch.waitForExistence(timeout: 20))
        other.alerts.buttons["Replace"].tap()
        wait(for: "settings.backup.result", containing: "Imported 63 Pokemon and 1 target", in: other)
        element("close", in: other).tap()
        wait(for: "box.row.azumarill", containing: "met by 2 of the 8 copies that fit", in: other)
    }

    func testAMissingFileChangesNothing() {
        let app = launch("-fixture", "box", "-backupFile", "no-such-file.json", "-route", "settings:backup")
        wait(for: "settings.backup.contents", in: app)
        element("settings.backup.import", in: app).tap()
        wait(for: "settings.backup.result", containing: "Nothing was changed", in: app)
        wait(for: "settings.backup.contents", containing: "63 Pokemon", in: app)
    }

    /// As far as another app's screen: the file has its name, and it is handed over. Then it is not saved.
    func testExportOpensTheShareSheet() {
        let app = launch("-fixture", "box", "-route", "settings:backup")
        wait(for: "settings.backup.export", in: app)
        element("settings.backup.export", in: app).tap()
        let sheet = app.otherElements["ActivityListView"].firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 20))
        keep("share sheet", of: app)
        let name = NSPredicate(format: "label MATCHES %@ OR value MATCHES %@", ".*20[0-9-]{8}(\\.json)?", ".*20[0-9-]{8}(\\.json)?")
        XCTAssertTrue(sheet.descendants(matching: .any).matching(name).firstMatch.waitForExistence(timeout: 20))
        sheet.cells["Save to Files"].firstMatch.tap()
        let field = app.textFields.matching(name).firstMatch
        let isThere = field.waitForExistence(timeout: 20)
        keep("save to files", of: app)
        if !isThere { print("SHEET", app.debugDescription) }
        XCTAssertTrue(isThere)
        app.buttons["Cancel"].firstMatch.tap()
        wait(for: "settings.backup.contents", containing: "63 Pokemon", in: app)
    }
}
