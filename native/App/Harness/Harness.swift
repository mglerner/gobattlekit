#if DEBUG
import BattleCore
import SwiftUI

/// Puts the app in a known state on launch, for screenshots and UI tests. Not in release builds.
///
///     -fixture NAME        throwaway data instead of the app's own; see `Fixture`
///     -route PLACE         where to start; see `Destination`
///     -league NAME         great, ultra or master
///     -appearance dark     or light
///     -textSize AX5        XS S M L XL XXL XXXL AX1 to AX5
///     -scroll POINTS       open a Pokemon page scrolled down; `-scroll end` the settings or the wall
///     -seed NUMBER         the same quiz questions every time
///     -play right,next,... plays a round: right, wrong, show, next or end; few and many (the first and last answer); for a live
///                          question early and late, and in the still form move and ready. A step can be repeated: right*3. `on` is right,next
///     -team A,B,C          a round against these three, by their PvPoke ids
///     -laneTurn 3.5        holds a live question at so many turns; -2 at the 2 of the 3, 2, 1 before it
///     -floodAt 0.4         holds the color after a right call at this share of its way out, with the shader; -drainAt 0.4 on its way back
///     -rippleAt 0.3        holds the ring of a touch on every answer key; -finishAt 0.4 a flawless end
///     -stillCalls          live questions in their form without motion
///     -import NAME         share a file with the app before it is open; see `ImportFixture`
///     -share NAME          the same file, but once the first screen is up
///     -quizRunning         start in a quiz, before anything else arrives
///     -network NAME        what the servers do; see `StubNetwork`. Under a fixture there is never a real network
///     -backupFile NAME     export to and import from this file in tmp, without the system's file screens
///     -preset even         flat or one_one: the shields that count on a Pokemon page; see `BuildPreset`
///     -keepPreset          keep them for the next launch, as without a fixture
///     -openCopy 7/15/13    which copy's row is open on a Pokemon page
///     -correct ID:IVS      says of an imported copy that the file has its shadow mark wrong, as the button on its row does: sableye:14/3/8
///     -matchupPlay pvpoke  or pogodives, as in the settings
///     -dive STATE          downloading, arriving, offline, notPublished, notOnPhone, unreadable, noAverages; see `StubbedDives`
///     -order build         the copies of a Pokemon page by build; rank for the usual order
///     -keepOpen others,unchecked,how   what is open on the page "Which to keep"
///     -gameDataChanged     as if the game data changed since the builds were computed
///     -askQuestion TEXT    ask it on an `ask:ID` route; `-askModel NAME` picks the model, see `StubAskModel`
///     -timings             write how long the Pokemon page's work took to tmp/timings.txt
///     -noAnimations        for pictures
///     -ready TOKEN         write tmp/ready-TOKEN once everything is on screen
@MainActor
enum Harness {
    private nonisolated static let arguments = ProcessInfo.processInfo.arguments

    nonisolated static func value(_ name: String) -> String? {
        guard let i = arguments.firstIndex(of: name), arguments.indices.contains(i + 1) else { return nil }
        return arguments[i + 1]
    }

    nonisolated static func isSet(_ name: String) -> Bool { arguments.contains(name) }

    static func complain(_ problem: String) { complaints.append(problem) }

    /// With `-timings`, adds a line to tmp/timings.txt.
    nonisolated static func time(_ what: String, since start: ContinuousClock.Instant) {
        guard isSet("-timings") else { return }
        let line = "\(what): \(start.duration(to: .now).formatted(.units(allowed: [.milliseconds], fractionalPart: .show(length: 1))))\n"
        let url = FileManager.default.temporaryDirectory.appending(path: "timings.txt")
        try? (((try? Data(contentsOf: url)) ?? Data()) + Data(line.utf8)).write(to: url)
    }

    /// Problems with the arguments themselves. `make shot` fails with these rather than show a wrong picture.
    private static var complaints: [String] = []

    static var environment: AppEnvironment {
        var environment = dataEnvironment
        let name = value("-network")
        if name != nil || value("-fixture") != nil {
            let network = name.map(StubNetwork.init) ?? .ok
            if network == nil { complaints.append("unknown network \(name ?? "")") }
            environment.downloads = (network ?? .offline).environment(value("-fixture") ?? "none")
        }
        return environment
    }

    static var backupFile: URL? { value("-backupFile").map { FileManager.default.temporaryDirectory.appending(path: $0) } }

    private static var dataEnvironment: AppEnvironment {
        guard let name = value("-fixture") else { return .live }
        guard let fixture = Fixture(rawValue: name) else {
            // Never fall through to real data because of a typing mistake.
            complaints.append("unknown fixture \(name)")
            return Fixture.empty.environment
        }
        return fixture.environment
    }

    /// Views still loading something that belongs in the picture; see `View.holdsReadiness(while:)`.
    fileprivate(set) static var holds = 0

    static func run(_ model: AppModel) async {
        applyTraits()
        if arguments.contains("-noAnimations") { UIView.setAnimationsEnabled(false) }
        if arguments.contains("-quizRunning") { model.router.quiz = QuizRequest(kind: .drill(.types)) }
        if let name = value("-import") {
            if let file = ImportFixture(rawValue: name) { model.receive(file.write(in: model.environment.documents())) }
            else { complaints.append("unknown import \(name)") }
        }
        while model.phase != .ready {
            if case .failed(let reason) = model.phase {
                return report(value("-fixture") == Fixture.newerData.rawValue ? "" : "the data did not open: \(reason)")
            }
            try? await Task.sleep(for: .milliseconds(30))
        }
        if let name = value("-league") {
            if let league = League(rawValue: name) {
                await model.change { $0.preferences.selectedLeague = league }
            } else {
                complaints.append("unknown league \(name)")
            }
        }
        if let name = value("-matchupPlay") {
            if [DivePlay.pvpoke, .pogodives].contains(DivePlay(rawValue: name)) {
                await model.change { $0.preferences.play = DivePlay(rawValue: name) }
            } else {
                complaints.append("unknown play \(name)")
            }
        }
        if let text = value("-correct") {
            let parts = text.split(separator: ":").map(String.init), id = parts.first.map(SpeciesID.init)
            if let copy = model.data.imported.first(where: { $0.pokemon.ivs.text == parts.last && model.game?.species.id(named: $0.pokemon.species) == id }) {
                await model.change { try $0.correctShadow(copy.id) }
            } else {
                complaints.append("no copy \(text)")
            }
        }
        if let text = value("-route"), !EffectsGallery.open(text) {  // effects: see Effects/EffectsGallery.swift
            if let destination = Destination(text), exists(destination, model) {
                model.router.go(destination)
            } else {
                complaints.append("unknown route \(text)")
            }
        }
        if let name = value("-share") {
            if let file = ImportFixture(rawValue: name) {
                try? await Task.sleep(for: .seconds(1))  // the screen of the route
                model.receive(file.write(in: model.environment.documents()))
            } else {
                complaints.append("unknown import \(name)")
            }
        }
        guard value("-ready") != nil else { return }
        // Let the new screen appear first, so that it can place its holds.
        repeat { try? await Task.sleep(for: .milliseconds(700)) } while !model.isSettled || holds > 0 || !isQuizPlayed
            || (model.updates.isUpdating && value("-network") != StubNetwork.updating.rawValue)
        report(complaints.joined(separator: "; "))
    }

    static var quizSeed: UInt64? {
        guard let text = value("-seed") else { return nil }
        if UInt64(text) == nil { complaints.append("unknown seed \(text)") }
        return UInt64(text)
    }

    static func team(_ roster: Roster?) -> [Opponent]? {
        guard let ids = value("-team")?.split(separator: ",") else { return nil }
        let team = ids.compactMap { id in roster?.opponents.first { $0.id.rawValue == id } }
        guard team.count == 3 else { complaints.append("unknown team \(ids.joined(separator: ","))"); return nil }
        return team
    }

    /// Under `-play` a live question stands still at its start.
    static var laneTurn: Double? {
        guard let text = value("-laneTurn") else { return value("-play") == nil ? nil : 0 }
        if Double(text) == nil { complaints.append("unknown turn \(text)") }
        return Double(text)
    }

    static func share(_ name: String) -> Double? {
        guard let text = value(name) else { return nil }
        guard let share = Double(text), 0...1 ~= share else { complaints.append("unknown share \(text)"); return nil }
        return share
    }

    /// Where the color after a right call is held.
    static var flood: (progress: Double, isDraining: Bool)? {
        share("-floodAt").map { ($0, false) } ?? share("-drainAt").map { ($0, true) }
    }

    static var quizSteps: [String] {
        let steps = (value("-play") ?? "").split(separator: ",").flatMap { step -> [String] in
            let parts = step.split(separator: "*")
            return Array(repeating: parts[0] == "on" ? ["right", "next"] : [String(parts[0])], count: parts.count > 1 ? Int(parts[1]) ?? 1 : 1).flatMap(\.self)
        }
        for step in steps where !["right", "wrong", "next", "end", "show", "few", "many", "early", "late", "move", "ready"].contains(step) { complaints.append("unknown step \(step)") }
        return steps
    }

    /// Set once the steps of `-play` are done, which a picture must wait for.
    private static var isQuizPlayed = value("-play") == nil

    static func quizDidPlay() { isQuizPlayed = true }

    static func quizIsPlayed() async {
        while !isQuizPlayed { try? await Task.sleep(for: .milliseconds(50)) }
    }

    /// For a screen's own scroll position, once it has something to scroll.
    static func scroll(_ position: Binding<ScrollPosition>) {
        guard let text = value("-scroll") else { return }
        guard let y = Double(text) else { return complaints.append("unknown scroll \(text)") }
        settle { position.wrappedValue.scrollTo(y: y) }
    }

    /// For a form or the wall, which does not scroll by points: `-scroll end`.
    static func scrollToEnd(_ scroll: @escaping @MainActor () -> Void) {
        guard let text = value("-scroll") else { return }
        guard text == "end" else { return complaints.append("the settings and the wall only scroll to the end, not \(text)") }
        settle(scroll)
    }

    /// After layout, and after what loads further down has its place.
    private static func settle(_ scroll: @escaping @MainActor () -> Void) {
        holds += 1
        Task {
            for _ in 0..<3 {
                try? await Task.sleep(for: .milliseconds(400))
                scroll()
            }
            holds -= 1
        }
    }

    private static func report(_ message: String) {
        guard let token = value("-ready") else { return }
        try? Data(message.utf8).write(to: FileManager.default.temporaryDirectory.appending(path: "ready-" + token), options: .atomic)
    }

    /// A misspelled id would give a picture of an empty page that looks like a bug in it.
    private static func exists(_ destination: Destination, _ model: AppModel) -> Bool {
        if case .sheet(.check(let request)) = destination { return request.species.map { model.game?.species[$0] != nil } ?? true }
        if case .sheet(let sheet) = destination { return model.targetExists(for: sheet) }
        guard case .push(_, let routes) = destination else { return true }
        return routes.allSatisfy { route in
            switch route {
            case .pokemon(let id), .keep(let id): model.game?.species[id] != nil
            case .entries, .wall: true
            case .target(let ref): model.targetLibrary?.target(ref) != nil
            case .compare(let request): model.game?.species[request.species] != nil
            }
        }
    }

    /// Set on the scene, so that sheets, bars and UIKit views follow too.
    private static func applyTraits() {
        let isFixture = value("-fixture") != nil
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            // Under a fixture the picture must not depend on how the simulator happens to be set.
            if let style = value("-appearance") ?? (isFixture ? "light" : nil) {
                if !["light", "dark"].contains(style) { complaints.append("unknown appearance \(style)") }
                scene.traitOverrides.userInterfaceStyle = style == "dark" ? .dark : .light
            }
            if let size = value("-textSize") ?? (isFixture ? "L" : nil) {
                if sizes[size] == nil { complaints.append("unknown text size \(size)") }
                scene.traitOverrides.preferredContentSizeCategory = sizes[size] ?? .large
            }
        }
    }

    private static let sizes: [String: UIContentSizeCategory] = [
        "XS": .extraSmall, "S": .small, "M": .medium, "L": .large, "XL": .extraLarge, "XXL": .extraExtraLarge,
        "XXXL": .extraExtraExtraLarge, "AX1": .accessibilityMedium, "AX2": .accessibilityLarge, "AX3": .accessibilityExtraLarge,
        "AX4": .accessibilityExtraExtraLarge, "AX5": .accessibilityExtraExtraExtraLarge,
    ]
}
#endif

import SwiftUI

extension View {
    /// Delays the screenshot while this view loads something: `.holdsReadiness(while: image == nil)`.
    func holdsReadiness(while isLoading: Bool) -> some View { modifier(ReadinessHold(isLoading: isLoading)) }
}

private struct ReadinessHold: ViewModifier {
    let isLoading: Bool
    #if DEBUG
    @State private var isShown = false
    @State private var isHolding = false

    private func hold(_ holds: Bool) {
        guard holds != isHolding else { return }
        isHolding = holds
        Harness.holds += holds ? 1 : -1
    }
    #endif

    func body(content: Content) -> some View {
        #if DEBUG
        // Not while hidden: the Box behind another tab only loads once it is back.
        content
            .onAppear {
                isShown = true
                hold(isLoading)
            }
            .onDisappear {
                isShown = false
                hold(false)
            }
            .onChange(of: isLoading) { hold(isShown && isLoading) }
        #else
        content
        #endif
    }
}
