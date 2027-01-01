import XCTest

/// Which copy to build and why, on the Pokemon and Compare screens.
@MainActor
final class BuildTests: XCTestCase {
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
        XCTAssertTrue(found.waitForExistence(timeout: 20), "\(id) is not on screen", line: line)
        if !text.isEmpty { XCTAssertTrue(found.label.contains(text), "\(id): \(found.label)", line: line) }
        return found
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication, line: UInt = #line) {
        for _ in 0..<20 where !element.exists || !element.isHittable || element.frame.maxY > app.frame.maxY - 120 { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(element.isHittable, line: line)
    }

    private func keep(_ name: String, of app: XCUIApplication) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// Box, species, the recommendation, another preset, and why one copy beats the next.
    func testRecommendsAndExplains() {
        let app = launch("-fixture", "builds")
        let row = expect("box.row.quagsire", in: app)
        reveal(row, in: app)
        row.tap()
        let all = expect("pokemon.answer", contains: "copies, all shields. ", in: app).label
        expect("pokemon.answer.score", contains: "of 4096 IV spreads.", in: app)
        expect("pokemon.answer.wins", contains: "of 603 simulated battles", in: app)
        expect("pokemon.answer.shields", in: app)

        let even = app.buttons["Even shields"].firstMatch
        reveal(even, in: app)
        even.tap()
        XCTAssertNotEqual(element("pokemon.answer", in: app).label, all)
        XCTAssertTrue(element("pokemon.answer.wins", in: app).label.contains("201 simulated battles"), element("pokemon.answer.wins", in: app).label)

        let compare = expect("pokemon.compare", contains: "Compare", in: app)
        reveal(compare, in: app)
        compare.tap()
        expect("compare.summary", contains: "simulated battles", in: app)
        XCTAssertTrue(expect("compare.assumptions", in: app).label.contains("no switching"))
        expect("compare.assumptions", contains: "battle AI, simulated Dec 19, 2026.", in: app)
        let difference = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'compare.opponent.'")).firstMatch
        reveal(difference, in: app)
        XCTAssertTrue(difference.label.contains("instead of"), difference.label)
        XCTAssertTrue(difference.label.contains("IVs") || difference.label.contains("Same in every setup tested."), difference.label)
        keep("a named difference", of: app)
    }

    /// From the page of a line with hundreds of copies to the list, its rule, and the copies on none of the lists.
    func testWhichToKeep() {
        var app = launch("-fixture", "many", "-route", "pokemon:tinkaton")
        let button = expect("pokemon.keep", in: app)
        reveal(button, in: app)
        button.tap()
        expect("keep.answer", contains: "Your 620 Tinkatink and Tinkaton. Keep ", in: app)
        expect("keep.givenup", contains: "Great: score rank #", in: app)
        XCTAssertFalse(element("keep.rules", in: app).exists)
        let how = element("keep.how", in: app)
        reveal(how, in: app)
        how.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Check those yourself'")).firstMatch.waitForExistence(timeout: 10))
        keep("which to keep", of: app)

        app = launch("-fixture", "many", "-route", "keep:sableye", "-scroll", "20000")
        let others = expect("keep.others", contains: "Others (", in: app)
        reveal(others, in: app)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Before you transfer any, check for shinies'")).firstMatch.exists)
        // A kept copy always ends with a reason, any other with its IV rank.
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'keep.copy.' AND label MATCHES '.*IV rank #[0-9]+[.]'")).firstMatch
        XCTAssertFalse(row.exists)
        others.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 10))

        // Two copies raise no such question.
        app = launch("-fixture", "many", "-route", "pokemon:azumarill")
        expect("pokemon.answer", in: app)
        XCTAssertFalse(element("pokemon.keep", in: app).exists)
    }

    /// The Box row, the page and Check answer from the same recommendation.
    func testBoxPageAndCheckAgree() {
        for (fixture, species) in [("builds", ["azumarill", "clodsire", "corviknight", "lapras", "quagsire", "stunfisk_galarian"]), ("box", ["medicham", "altaria"])] {
            for id in species {
                var app = launch("-fixture", fixture, "-route", "box")
                expect("box.summary", in: app)
                let row = element("box.row.\(id)", in: app)
                for _ in 0..<30 where !row.exists { app.swipeUp(velocity: .slow) }
                XCTAssertTrue(row.waitForExistence(timeout: 5), id)
                let shown = row.label
                app = launch("-fixture", fixture, "-route", "pokemon:\(id)")
                let answer = expect("pokemon.answer", in: app).label
                // After what it is about: "Of your 4 copies, all shields."
                let sentences = answer.split(separator: ". ").map { $0.hasSuffix(".") ? String($0.dropLast()) : String($0) }
                let headline = sentences[sentences[0].hasSuffix("hields") ? 1 : 0]
                XCTAssertTrue(shown.contains(headline), "\(id): the Box says \(shown), the page \(answer)")
            }
        }
        let app = launch("-fixture", "builds", "-route", "check:quagsire,0/15/11")
        let place = expect("check.place.quagsire", contains: "of your", in: app).label
        let number = place.firstMatch(of: /(\d+)(?:st|nd|rd|th) of your (\d+)/)?.output.1 ?? "?"
        element("check.save", in: app).tap()
        expect("check.saved", in: app)
        element("close", in: app).tap()
        let row = element("box.row.quagsire", in: app)
        reveal(row, in: app)
        row.tap()
        expect("pokemon.answer", in: app)
        let copy = element("pokemon.copy.0/15/11", in: app)
        reveal(copy, in: app)
        XCTAssertTrue(copy.label.contains("Place \(number)"), "Check: \(place). The page: \(copy.label)")
    }

    /// The shields that count are those of the last time, and the Box says so.
    func testKeepsTheShields() {
        var app = launch("-fixture", "builds", "-route", "pokemon:quagsire", "-keepPreset")
        let picker = expect("pokemon.preset", in: app)
        reveal(picker, in: app)
        app.buttons["1v1"].firstMatch.tap()
        expect("pokemon.preset.explanation", contains: "1 shield on each side", in: app)
        app = launch("-fixture", "builds", "-route", "box", "-keepPreset")
        let coverage = element("box.coverage", in: app)
        expect("box.summary", in: app)
        reveal(coverage, in: app)
        XCTAssertTrue(coverage.label.contains("here are for 1v1"), coverage.label)
    }

    /// A Sableye counts for its Mega form too, with the CP that it has as that. A shadow does not.
    func testMegaListsThePlainCopies() {
        var app = launch("-fixture", "builds", "-route", "pokemon:sableye_mega")
        let answer = expect("pokemon.answer", contains: "Your best by score: 14/3/8.", in: app).label
        XCTAssertFalse(answer.contains("You have no"), answer)
        expect("pokemon.form", contains: "keeps IVs and level", in: app)
        expect("pokemon.form", contains: "this app assumes to the highest level that fits", in: app)
        // What the game shows for it today, in the card and on every row.
        expect("pokemon.answer.now", contains: "Now Sableye, 981 CP, level 25.", in: app)
        expect("pokemon.copy.14/3/8", contains: "Now Sableye, 981 CP, level 25", in: app)
        for (ivs, text) in [("1/14/14", "Level 40, plays at level "), ("14/3/8", "CP as Sableye (Mega)"), ("4/15/14", "CP as Sableye (Mega)"),
                            ("0/14/11", "Level 51, plays at level ")] {
            let copy = element("pokemon.copy.\(ivs)", in: app)
            for _ in 0..<20 where !copy.exists { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(copy.label.contains(text), "\(ivs): \(copy.label)")
        }
        XCTAssertFalse(element("pokemon.copy.2/15/13", in: app).exists)

        // Both have a row in the Box, and the page of the one leads to the other.
        app = launch("-fixture", "builds", "-route", "box")
        expect("box.summary", in: app)
        for id in ["sableye", "sableye_mega"] {
            let row = element("box.row.\(id)", in: app)
            for _ in 0..<30 where !row.exists { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(row.exists, id)
        }
        app = launch("-fixture", "builds", "-route", "pokemon:sableye")
        let link = expect("pokemon.form.sableye_mega", contains: "Its Mega Evolution", in: app)
        reveal(link, in: app)
        link.tap()
        expect("pokemon.form", contains: "every other CP here is as Sableye (Mega).", in: app)

        app = launch("-fixture", "empty", "-route", "pokemon:sableye_mega")
        expect("pokemon.answer", contains: "You have no Sableye that can Mega Evolve. A shadow cannot.", in: app)
    }

    /// The file has a shadow as a plain Sableye. Corrected on its row, it leaves the Mega's page for that of the shadow, until undone.
    func testCorrectsAShadow() {
        var app = launch("-fixture", "builds", "-route", "pokemon:sableye_mega")
        expect("pokemon.copy.14/3/8", in: app)
        let button = expect("pokemon.copy.correct", contains: "Not right? This one is a shadow", in: app)
        reveal(button, in: app)
        button.tap()
        expect("notice.text", contains: "14/3/8, 981 CP, counts as Sableye (Shadow) now.", in: app)
        XCTAssertTrue(element("pokemon.copy.14/3/8", in: app).waitForNonExistence(timeout: 20))
        keep("corrected", of: app)
        element("notice.button", in: app).tap()
        XCTAssertTrue(element("pokemon.copy.14/3/8", in: app).waitForExistence(timeout: 20))

        app = launch("-fixture", "builds", "-correct", "sableye:14/3/8", "-route", "pokemon:sableye_shadow")
        expect("pokemon.copy.14/3/8", contains: "Corrected by you", in: app)
        expect("pokemon.copy.correct", contains: "This one is not a shadow", in: app)
        app = launch("-fixture", "builds", "-correct", "sableye:14/3/8", "-route", "entries", "-textSize", "AX5")
        let remove = element("entries.correction.remove", in: app)
        reveal(remove, in: app)
        keep("corrections AX5", of: app)
        remove.tap()
        XCTAssertTrue(remove.waitForNonExistence(timeout: 20))

        // A file without that copy.
        app = launch("-fixture", "builds", "-correct", "sableye:14/3/8", "-share", "box")
        let fact = expect("import.corrections", contains: "No correction of yours applied", in: app)
        XCTAssertTrue(fact.label.contains("1 found no copy"), fact.label)
        reveal(fact, in: app)
        keep("corrections after an import", of: app)
    }

    /// Ultra League has the same with builds and wins of its own, without a download.
    func testUltraLeague() {
        var app = launch("-fixture", "builds", "-route", "box", "-league", "ultra")
        expect("box.summary", contains: " species", in: app)
        let row = element("box.row.talonflame", in: app)
        reveal(row, in: app)
        let shown = row.label
        row.tap()
        let answer = expect("pokemon.answer", in: app).label
        expect("pokemon.answer.wins", contains: "of 684 simulated battles", in: app)
        XCTAssertTrue(answer.contains(" 12/13/13. In Build 1.") && shown.contains(" 12/13/13 (Build 1)."), "\(shown) / \(answer)")
        XCTAssertFalse(element("pokemon.wins.missing", in: app).exists)
        let compare = expect("pokemon.compare", in: app)
        reveal(compare, in: app)
        compare.tap()
        expect("compare.summary", contains: "of 684 simulated battles", in: app)

        app = launch("-fixture", "builds", "-route", "pokemon:florges", "-league", "ultra")
        let high = expect("pokemon.copy.15/15/15", in: app)
        XCTAssertTrue(high.label.contains("Over 2500 CP"), high.label)
        // A species without a dive in this league.
        app = launch("-fixture", "builds", "-route", "pokemon:baxcalibur", "-league", "ultra")
        expect("pokemon.answer", contains: "The app has no builds for Baxcalibur in Ultra League.", in: app)
        app = launch("-fixture", "builds", "-route", "check:talonflame,13/13/13", "-league", "ultra")
        expect("check.place.talonflame", contains: "of your", in: app)
    }

    func testPicksCopiesToCompare() {
        let app = launch("-fixture", "builds", "-route", "pokemon:quagsire")
        expect("pokemon.answer", in: app)
        let choose = expect("pokemon.compare.choose", in: app)
        reveal(choose, in: app)
        choose.tap()
        expect("pokemon.pick.hint", contains: "Pick 2 to 6 copies", in: app)
        for copy in ["0/14/6", "0/13/0"] {
            let row = expect("pokemon.copy.\(copy)", in: app)
            for _ in 0..<10 where !row.isHittable || row.frame.minY < 120 { app.swipeDown(velocity: .slow) }
            reveal(row, in: app)  // above the bar with the buttons
            row.tap()
            XCTAssertEqual(row.value as? String, "Picked")
        }
        keep("two copies picked", of: app)
        expect("pokemon.pick.compare", contains: "Compare 2 copies", in: app).tap()
        expect("compare.copy.0/14/6", contains: "wins", in: app)
        XCTAssertFalse(expect("compare.copy.0/13/0", contains: "wins", in: app).label.contains("In Build"))
    }

    /// Every state says what it is and never fills in for what is missing.
    func testStates() {
        var app = launch("-fixture", "builds", "-route", "pokemon:quagsire", "-dive", "offline")
        expect("pokemon.answer", contains: "Your best by IV rank: ", in: app)
        XCTAssertFalse(element("pokemon.answer.wins", in: app).exists)
        XCTAssertFalse(element("pokemon.order", in: app).exists)
        expect("pokemon.wins.missing", contains: "not available offline", in: app)
        XCTAssertFalse(element("pokemon.compare", in: app).exists)

        app = launch("-fixture", "builds", "-route", "pokemon:quagsire", "-dive", "arriving")
        expect("pokemon.wins.missing", contains: "being downloaded", in: app)
        XCTAssertTrue(element("pokemon.wins.missing", in: app).waitForNonExistence(timeout: 20))
        expect("pokemon.answer.wins", contains: "simulated battles", in: app)

        app = launch("-fixture", "builds", "-route", "pokemon:quagsire", "-gameDataChanged")
        expect("pokemon.wins.missing", contains: "not shown", in: app)
        XCTAssertFalse(element("pokemon.answer", in: app).label.contains("Build 1"))

        app = launch("-fixture", "builds", "-route", "pokemon:clodsire")
        XCTAssertFalse(expect("pokemon.answer", in: app).label.contains("Build"))

        // Wins without average scores.
        app = launch("-fixture", "builds", "-route", "pokemon:quagsire", "-dive", "noAverages")
        expect("pokemon.winsonly", contains: "ordered by wins", in: app)
        XCTAssertFalse(element("pokemon.answer.score", in: app).exists)

        app = launch("-fixture", "builds", "-route", "pokemon:florges", "-league", "master")
        expect("pokemon.wins.missing", contains: "No battle results are published for Master League.", in: app)
    }

    /// Hundreds of copies: a few at first, all on request, and by build. Each row has both ranks.
    func testManyCopiesAndTheOrderByBuild() {
        let app = launch("-fixture", "many", "-route", "pokemon:tinkaton")
        expect("pokemon.answer", contains: "Of your 620 copies, all shields.", in: app)
        let first = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'pokemon.copy.' AND label CONTAINS 'Place 1,'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 20))
        XCTAssertTrue(first.label.contains("Score rank ") && first.label.contains("IV rank "), first.label)
        let order = app.segmentedControls["pokemon.order"].firstMatch
        reveal(order, in: app)
        order.buttons["Build"].tap()
        expect("pokemon.section.Build 1 (main)", contains: "Any IVs here win ", in: app)
        order.buttons["Score"].tap()
        first.tap()  // closes it
        let all = element("pokemon.copies.all", in: app)
        reveal(all, in: app)
        all.tap()
        XCTAssertTrue(all.waitForNonExistence(timeout: 20))
        keep("all 620 copies", of: app)
    }

    /// Newer game data withholds builds and wins only of a species that changed. Where only opponents did, they are dated.
    func testNewerGameDataWithholdsBySpecies() {
        var app = launch("-fixture", "builds", "-route", "pokemon:quagsire", "-network", "newerElsewhere")
        let older = expect("pokemon.older", in: app)
        XCTAssertTrue(older.label.contains("but not for Quagsire or these opponents"), older.label)
        expect("pokemon.answer.wins", contains: "simulated battles", in: app)
        XCTAssertFalse(element("pokemon.wins.missing", in: app).exists)

        // Medicham is one of its opponents.
        let dated = "1 of 67 opponents has changed since."
        app = launch("-fixture", "builds", "-route", "pokemon:quagsire", "-network", "newer")
        expect("pokemon.changedopponents", contains: dated, in: app)
        expect("pokemon.answer.wins", contains: "simulated battles", in: app)
        XCTAssertFalse(element("pokemon.wins.missing", in: app).exists)
        XCTAssertTrue(expect("pokemon.older", in: app).label.contains("for Medicham."))
        keep("dated page", of: app)
        app = launch("-fixture", "builds", "-route", "compare:quagsire:0/14/6,0/13/0", "-network", "newer")
        expect("compare.changedopponents", contains: dated, in: app)
        app = launch("-fixture", "builds", "-route", "check:quagsire,4/13/15", "-network", "newer")
        expect("check.changedopponents.quagsire", contains: dated, in: app)
        app = launch("-fixture", "many", "-route", "keep:tinkaton", "-network", "newer")
        expect("keep.changedopponents", contains: "Great: Simulated ", in: app)

        app = launch("-fixture", "box", "-route", "pokemon:medicham", "-network", "newer")
        expect("pokemon.wins.missing", contains: "PvPoke's data for Medicham changed since ", in: app)
        XCTAssertFalse(element("pokemon.compare", in: app).exists)
        app = launch("-fixture", "box", "-route", "compare:medicham:7/15/13,9/15/10", "-network", "newer")
        expect("compare.problem", contains: "PvPoke's data for Medicham changed since ", in: app)
        // The row of the Box, and with newer data why it has no score. Master League has none to hide.
        for (arguments, species) in [(["-network", "newer"], "medicham"), (["-league", "master"], "florges")] {
            app = launch("-fixture", "box", "-route", "box", arguments[0], arguments[1])
            // The newer data arrives while the Box is on screen, and so does the league of the launch argument.
            let row = expect("box.row.\(species)", in: app)
            reveal(row, in: app)
            let isThere = expectation(for: NSPredicate(format: "label CONTAINS 'by IV rank: '"), evaluatedWith: row)
            XCTAssertEqual(XCTWaiter.wait(for: [isThere], timeout: 20), .completed, row.label)
            XCTAssertEqual(row.label.contains("Old battle results are not shown."), arguments[0] == "-network", row.label)
        }
    }

    /// The row says so when the target that a copy meets is one of before the moves changed.
    func testTheBoxSaysThatATargetMayBeOutdated() {
        let app = launch("-fixture", "builds", "-route", "box", "-league", "ultra")
        expect("box.summary", in: app)
        let row = element("box.row.baxcalibur", in: app)
        reveal(row, in: app)
        XCTAssertTrue(row.label.contains("may be out of date."), row.label)
        keep("outdated in the box", of: app)
    }

    /// The play chosen in the settings is the one that Compare counts.
    func testPlayIsASetting() {
        let app = launch("-fixture", "box", "-route", "settings")
        let choice = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'PvPoke, Both sides'")).firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 20))
        choice.tap()
        element("close", in: app).tap()
        let row = expect("box.row.azumarill", in: app)
        reveal(row, in: app)
        row.tap()
        let compare = expect("pokemon.compare", in: app)
        reveal(compare, in: app)
        compare.tap()
        expect("compare.assumptions", contains: "PvPoke battle AI", in: app)
    }

    /// What was typed in is changed and deleted from the page as well, and a deletion taken back.
    func testChangesAndDeletesATypedInCopy() {
        let app = launch("-fixture", "box", "-route", "pokemon:medicham")
        let row = expect("pokemon.copy.7/15/13", in: app)
        reveal(row, in: app)
        XCTAssertTrue(row.label.contains("Typed in."), row.label)
        if row.value as? String == "Closed" { row.tap() }  // the first one is open
        let change = expect("pokemon.copy.edit", in: app)
        reveal(change, in: app)
        change.tap()
        expect("check.save", in: app)
        element("close", in: app).tap()
        let delete = expect("pokemon.copy.delete", in: app)
        reveal(delete, in: app)
        delete.tap()
        expect("notice.text", contains: "Deleted Medicham 7/15/13", in: app)
        XCTAssertTrue(row.waitForNonExistence(timeout: 20))
        element("notice.button", in: app).tap()
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        let check = expect("pokemon.check", in: app)
        reveal(check, in: app)
        check.tap()
        expect("check.waiting", in: app)
    }
}
