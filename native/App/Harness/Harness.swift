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
///     -preset even         flat or one_one: the shields that count on a Pokemon page; see `BuildPreset`
///     -play pvpoke         or pogodives
///     -dive STATE          downloading, arriving, offline, notPublished, notOnPhone, unreadable; see `StubbedDives`
///     -gameDataChanged     as if the game data changed since the builds were computed
///     -timings             write how long the Pokemon page's work took to tmp/timings.txt
///     -scroll POINTS       open a Pokemon page scrolled down; `-scroll end` the settings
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
        while model.phase != .ready {
            if case .failed(let reason) = model.phase { return report("the data did not open: \(reason)") }
            try? await Task.sleep(for: .milliseconds(30))
        }
        if let name = value("-league") {
            if let league = League(rawValue: name) {
                await model.change { $0.preferences.selectedLeague = league }
            } else {
                complaints.append("unknown league \(name)")
            }
        }
        if let text = value("-route") {
            if let destination = Destination(text), exists(destination, model) {
                model.router.go(destination)
            } else {
                complaints.append("unknown route \(text)")
            }
        }
        guard value("-ready") != nil else { return }
        // Let the new screen appear first, so that it can place its holds.
        repeat { try? await Task.sleep(for: .milliseconds(700)) } while !model.isSettled || holds > 0
        report(complaints.joined(separator: "; "))
    }

    /// For a screen's own scroll position, once it has something to scroll.
    static func scroll(_ position: Binding<ScrollPosition>) {
        guard let text = value("-scroll") else { return }
        guard let y = Double(text) else { return complaints.append("unknown scroll \(text)") }
        settle { position.wrappedValue.scrollTo(y: y) }
    }

    /// For a form, which cannot scroll by points: `-scroll end`.
    static func scrollToEnd(_ scroll: @escaping @MainActor () -> Void) {
        guard let text = value("-scroll") else { return }
        guard text == "end" else { return complaints.append("settings only scroll to the end, not \(text)") }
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
        guard case .push(_, let routes) = destination else { return true }
        return routes.allSatisfy { route in
            switch route {
            case .pokemon(let id): model.game?.species[id] != nil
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

    func body(content: Content) -> some View {
        #if DEBUG
        content
            .onAppear { if isLoading { Harness.holds += 1 } }
            .onDisappear { if isLoading { Harness.holds -= 1 } }
            .onChange(of: isLoading) { Harness.holds += isLoading ? 1 : -1 }
        #else
        content
        #endif
    }
}
