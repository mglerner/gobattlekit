import XCTest

/// The targets tab: finding, writing, importing and deleting targets.
@MainActor
final class TargetsTests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private func launch(_ arguments: String...) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }

    private func element(_ id: String, in app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    @discardableResult
    private func expect(_ id: String, in app: XCUIApplication, line: UInt = #line) -> XCUIElement {
        let found = element(id, in: app)
        if !found.waitForExistence(timeout: 20) {
            keep("without \(id)", of: app)
            XCTFail("\(id) is not on screen", line: line)
        }
        return found
    }

    /// For what a list only makes once it is near.
    private func scroll(to id: String, in app: XCUIApplication, line: UInt = #line) -> XCUIElement {
        let found = element(id, in: app)
        for _ in 0..<30 where !found.waitForExistence(timeout: 1) || found.frame.maxY > app.frame.maxY - 100 { app.swipeUp(velocity: .slow) }
        return expect(id, in: app, line: line)
    }

    private func wait(_ id: String, contains text: String, in app: XCUIApplication) {
        expectation(for: NSPredicate(format: "label CONTAINS %@", text), evaluatedWith: element(id, in: app))
        waitForExpectations(timeout: 20)
    }

    /// Until it can be tapped and has stopped moving, as in a sheet that is still coming up.
    private func waitUntilSettled(_ element: XCUIElement, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 20), line: line)
        var last = CGRect.null
        for _ in 0..<40 {
            let frame = element.frame
            if frame == last, element.isHittable { return }
            last = frame
            Thread.sleep(forTimeInterval: 0.25)
        }
        XCTFail("\(element) does not settle: \(last)", line: line)
    }

    private func keep(_ name: String, of app: XCUIApplication) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    func testWritesATargetAndTakesADeletionBack() {
        let app = launch("-fixture", "empty", "-route", "targets:mine")
        expect("targets.empty.new", in: app).tap()
        expect("editor.preview", in: app)

        expect("editor.species", in: app).tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 20))
        search.tap()
        search.typeText("medich")
        expect("editor.species.medicham", in: app).tap()

        let name = expect("editor.name", in: app)
        name.tap()
        name.typeText("My bulk")
        let defense = element("editor.defense", in: app)
        defense.tap()
        defense.typeText("140.33")
        wait("editor.preview", contains: "138 of 4096 IV spreads meet it", in: app)
        keep("preview", of: app)
        element("editor.save", in: app).tap()

        let row = expect("targets.row.Medicham.My bulk", in: app)
        XCTAssertTrue(row.label.contains("Defense 140.33 or more"), row.label)
        XCTAssertTrue(row.label.contains("138 of 4096 IV spreads meet it"), row.label)

        row.tap()
        expect("target.actions", in: app).tap()
        expect("target.delete", in: app).tap()
        XCTAssertEqual(expect("notice.text", in: app).label, "Deleted \"My bulk\".")
        XCTAssertFalse(row.exists)
        keep("deleted", of: app)
        element("notice.button", in: app).tap()
        XCTAssertTrue(row.waitForExistence(timeout: 20))
    }

    func testAsksBeforeReplacingByName() {
        // A copy of the user's own target under its own name.
        let app = launch("-fixture", "targets", "-route", "target-copy:mine/00000000-0000-0000-0000-000000000001")
        let name = expect("editor.name", in: app)
        XCTAssertEqual(name.value as? String, "The three I want copy")
        XCTAssertEqual(element("editor.ivs", in: app).value as? String, "7/15/13, 5/15/14, 9/15/10")
        name.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)).tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: " copy".count))
        element("editor.save", in: app).tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        XCTAssertTrue(alert.label.contains("already"), alert.label)
        keep("name taken", of: app)
        alert.buttons["Keep editing"].tap()
        XCTAssertTrue(name.exists)
    }

    func testImportsScannerJSON() {
        let json = #"{"Medicham": {"Great": {"Mirror bulk": {"defense": 139.5}, "The three I want": {"ivs": [[7,15,13]]}}}, "Medicham (Shiny)": {"Great": {"Other": {"defense": 1}}}}"#
        let app = launch("-fixture", "targets", "-route", "target-import:\(json)")
        XCTAssertTrue(expect("import.row.0", in: app).label.contains("of 4096 IV spreads meet it"))
        XCTAssertTrue(expect("import.row.1", in: app).label.contains("Yours by this name now: IVs 7/15/13, 5/15/14, 9/15/10"))
        let save = element("import.save", in: app)
        XCTAssertEqual(save.label, "Import 2")
        // One tap only: if the switch ignores it, that is a failure of the app and the test says so.
        let replace = app.switches["import.replace.1"].firstMatch.switches.firstMatch
        waitUntilSettled(replace)
        XCTAssertEqual(replace.value as? String, "1")
        replace.tap()
        wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '0'"), object: replace)], timeout: 10)
        wait("import.save", contains: "Import 1", in: app)
        let rejected = element("import.row.2", in: app)
        for _ in 0..<5 where !rejected.exists { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(rejected.label.contains("has no Pokemon called \"Medicham (Shiny)\""), rejected.label)
        save.tap()

        app.tabBars.buttons["Targets"].tap()
        let picker = expect("targets.filter", in: app)
        picker.buttons["Mine"].tap()
        XCTAssertTrue(scroll(to: "targets.row.Medicham.Mirror bulk", in: app).label.contains("Defense 139.50 or more"))
        XCTAssertTrue(scroll(to: "targets.row.Medicham.The three I want", in: app).label.contains("3 of 4096"))
    }

    func testFiltersAndSwitchesSimulatedTargetsOff() {
        let app = launch("-fixture", "targets", "-route", "targets")
        expect("targets.row.Altaria.Defense 158.04", in: app)
        let picker = element("targets.filter", in: app)
        picker.buttons["Mine"].tap()
        expect("targets.row.Azumarill.Bulk with a top rank", in: app)
        XCTAssertFalse(element("targets.row.Altaria.Defense 158.04", in: app).exists)

        picker.buttons["Simulated"].tap()
        expect("targets.simulated", in: app)
        app.switches["targets.simulated"].firstMatch.switches.firstMatch.tap()
        XCTAssertFalse(element("targets.row.Altaria.Defense 158.04", in: app).waitForExistence(timeout: 2))
        // It counts everywhere: only the user's own targets are left in the box.
        app.tabBars.buttons["Box"].tap()
        expect("box.summary", in: app)
        XCTAssertTrue(scroll(to: "box.coverage", in: app).label.contains("Targets cover 3 species in Great League"))
        for _ in 0..<5 { app.swipeDown(velocity: .fast) }
        keep("box without simulated", of: app)
        // The page of a Pokemon agrees with its row.
        let row = scroll(to: "box.row.medicham", in: app)
        XCTAssertTrue(row.label.contains("Targets: met by "), row.label)
        row.tap()
        XCTAssertTrue(scroll(to: "pokemon.target.user.The three I want", in: app).exists)
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'pokemon.target.bundled.'")).firstMatch.exists)
        keep("pokemon without simulated", of: app)
    }

    /// From a Pokemon's page to one of its targets, and the note on simulations that are older than the game data.
    func testPokemonPageLeadsToItsTargets() {
        let app = launch("-fixture", "box", "-network", "newer", "-route", "pokemon:medicham")
        let note = scroll(to: "pokemon.outdated", in: app)
        wait("pokemon.outdated", contains: "stats or types have changed since", in: app)
        keep("outdated note", of: app)
        XCTAssertTrue(note.label.contains("against older game data"), note.label)
        let target = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'pokemon.target.bundled.'")).firstMatch
        for _ in 0..<6 where !target.isHittable { app.swipeUp(velocity: .slow) }
        let row = target.label
        target.tap()
        let name = expect("target.name", in: app).label
        XCTAssertTrue(!name.isEmpty && row.hasPrefix(name), "\(row) led to \(name)")
    }

    /// The page of a Pokemon is where the user lands after a deletion there, so that is where it can be undone.
    func testADeletionIsUndoneWhereItWasMade() {
        let app = launch("-fixture", "box", "-route", "pokemon:medicham")
        let target = scroll(to: "pokemon.target.user.My bulky one", in: app)
        target.tap()
        expect("target.actions", in: app).tap()
        expect("target.delete", in: app).tap()
        XCTAssertEqual(expect("notice.text", in: app).label, "Deleted \"My bulky one\".")
        XCTAssertTrue(target.waitForNonExistence(timeout: 20))
        element("notice.button", in: app).tap()
        XCTAssertTrue(target.waitForExistence(timeout: 20))
    }

    /// New stats qualify other spreads, so the string to paste into the game must be another one.
    func testNewerGameDataMakesANewSearchString() {
        let before = scroll(to: "pokemon.search.honesty", in: launch("-fixture", "box", "-route", "pokemon:medicham")).label
        let app = launch("-fixture", "box", "-network", "newer", "-route", "pokemon:medicham")
        let after = scroll(to: "pokemon.search.honesty", in: app)
        expectation(for: NSPredicate(format: "label != %@", before), evaluatedWith: after)
        waitForExpectations(timeout: 20)
        keep("search string of newer data", of: app)
    }

    func testSearchFindsAPokemonAndItsTarget() {
        let app = launch("-fixture", "targets", "-route", "targets")
        expect("targets.summary", in: app)
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("stunfisk (g")
        let row = scroll(to: "targets.row.Stunfisk (Galarian).Defense 130.30", in: app)
        XCTAssertTrue(row.label.contains("Strict: only 3 of 4096 IV spreads meet it"), row.label)
        row.tap()
        XCTAssertTrue(expect("target.search.honesty", in: app).label.contains("meet the target"))
        XCTAssertTrue(expect("target.search.notes", in: app).label.contains("also finds Stunfisk"))
    }
}
