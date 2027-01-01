import BattleCore
import Foundation
import SwiftUI

/// The simulated matchups of one species, not decoded yet.
struct ProvidedDive: Sendable {
    /// Another one whenever the content is another: the file's name.
    let id: String
    /// The average battle scores that go with it. Nil if there are none: a downloaded dive has no file of them.
    var averages: @Sendable () -> DiveAverages? = { nil }
    let load: @Sendable () async throws -> DiveCore
}

enum DiveState: Sendable {
    case ready(ProvidedDive)
    case missing(MissingWins)
}

/// Where simulated matchups come from. The page shows each state as it comes, so the first one must not wait for
/// the network: give `.missing(.downloading)` and then `.ready` or a reason.
protocol DiveProviding: Sendable {
    /// - Parameter builds: The page of builds that the matchups must go with. Nil if there is none.
    func dive(for id: SpeciesID, in league: League, builds: SpeciesBuilds?) -> AsyncStream<DiveState>
}

/// The files that ship in the app: every Great and Ultra League dive; see tools/bundle_dives.py. No network.
struct BundledDives: DiveProviding {
    private static let manifest = Bundle.main.url(forResource: "dives_manifest", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { try? DiveManifest($0) }

    func dive(for id: SpeciesID, in league: League, builds: SpeciesBuilds?) -> AsyncStream<DiveState> {
        AsyncStream { continuation in
            continuation.yield(Self.state(in: league, builds))
            continuation.finish()
        }
    }

    static func state(in league: League, _ builds: SpeciesBuilds?) -> DiveState {
        guard let builds else { return .missing(.notPublished) }
        guard let file = manifest?.file(league: league, species: builds.diveSpecies, isShadow: builds.isShadow) else { return .missing(.notOnPhone) }
        return .ready(ProvidedDive(id: file.name, averages: { Bundle.main.resourceURL.flatMap { try? DiveAverages.read(for: file, in: $0) } }) {
            guard let url = Bundle.main.url(forResource: file.name, withExtension: nil) else { throw CocoaError(.fileNoSuchFile) }
            return try await DiveCore.decode(Data(contentsOf: url), publishedAs: file)
        })
    }
}

/// The app's own files first, then those on this phone from before, then a download.
struct AppDives: DiveProviding {
    let model: AppModel

    func dive(for id: SpeciesID, in league: League, builds: SpeciesBuilds?) -> AsyncStream<DiveState> {
        let bundled = BundledDives.state(in: league, builds)
        // Every published dive has builds in the app, so without builds there is nothing to ask for.
        if case .missing(.notOnPhone) = bundled {} else {
            return AsyncStream { $0.yield(bundled); $0.finish() }
        }
        return AsyncStream { continuation in
            let work = Task { @MainActor in
                // A file that is here already takes no time worth mentioning.
                let notice = Task {
                    try await Task.sleep(for: .milliseconds(200))
                    continuation.yield(.missing(.downloading))
                }
                let answer = await model.dive(for: id, league: league)
                notice.cancel()
                continuation.yield(Self.state(answer))
                continuation.finish()
            }
            continuation.onTermination = { if case .cancelled = $0 { work.cancel() } }
        }
    }

    private static func state(_ answer: DiveAvailability) -> DiveState {
        switch answer {
        case .bundled(let core), .cached(let core):
            let name = "\(core.species) \(core.isShadow) \(core.league) \(core.moveset) \(core.stamps)"
            return .ready(ProvidedDive(id: name) { core })
        case .notPublished: return .missing(.notPublished)
        case .unavailable(.offlineOnly), .unavailable(.noConnection): return .missing(.offline)
        case .unavailable(.serverProblem): return .missing(.notOnPhone)
        case .unavailable(.unreadable): return .missing(.unreadable)
        }
    }
}

extension EnvironmentValues {
    /// `AppDives` in the app; see `diveProvider`.
    @Entry var dives: any DiveProviding = BundledDives()
}

extension AppModel {
    /// To put in the environment above every screen.
    var diveProvider: any DiveProviding {
        #if DEBUG
        if let stub = StubbedDives() { return stub }
        #endif
        return AppDives(model: self)
    }
}

/// What the player looks at on every Pokemon page. The shields are kept on this phone; the order of the list only until the app is closed.
@MainActor @Observable
final class BuildChoices {
    static let shared = BuildChoices()
    var preset = BuildPreset.allShields {
        didSet { if Self.isKept { UserDefaults.standard.set(preset.rawValue, forKey: Self.key) } }
    }
    /// The list of copies by what they are ranked by, or by build.
    enum Order: String, CaseIterable { case rank, build }
    var order = Order.rank

    private static let key = "shieldsThatCount"
    private static var isKept: Bool {
        #if DEBUG
        // Else a picture or a test would depend on the one before.
        return Harness.value("-fixture") == nil || Harness.isSet("-keepPreset")
        #else
        return true
        #endif
    }

    private init() {
        if Self.isKept, let preset = UserDefaults.standard.string(forKey: Self.key).flatMap(BuildPreset.init) { self.preset = preset }
        #if DEBUG
        if let name = Harness.value("-preset") {
            if let preset = BuildPreset(rawValue: name) { self.preset = preset } else { Harness.complain("unknown preset \(name)") }
        }
        if let name = Harness.value("-order") {
            if let order = Order(rawValue: name) { self.order = order } else { Harness.complain("unknown order \(name)") }
        }
        #endif
    }
}

#if DEBUG
/// `-dive STATE`: a state that the bundled files never show.
struct StubbedDives: DiveProviding {
    private enum Kind: String { case downloading, arriving, offline, notPublished, notOnPhone, unreadable, noAverages }
    private let kind: Kind

    init?() {
        guard let name = Harness.value("-dive") else { return nil }
        if let kind = Kind(rawValue: name) { self.kind = kind } else {
            Task { @MainActor in Harness.complain("unknown dive state \(name)") }
            return nil
        }
    }

    func dive(for id: SpeciesID, in league: League, builds: SpeciesBuilds?) -> AsyncStream<DiveState> {
        AsyncStream { continuation in
            switch kind {
            case .downloading, .arriving: continuation.yield(.missing(.downloading))
            case .offline: continuation.yield(.missing(.offline))
            case .notPublished: continuation.yield(.missing(.notPublished))
            case .notOnPhone: continuation.yield(.missing(.notOnPhone))
            case .noAverages:
                if case .ready(let dive) = BundledDives.state(in: league, builds) { continuation.yield(.ready(ProvidedDive(id: "\(dive.id) without averages", load: dive.load))) }
            case .unreadable: continuation.yield(.ready(ProvidedDive(id: "broken") { try DiveCore(Data("broken".utf8)) }))
            }
            guard kind == .arriving else { return continuation.finish() }
            Task {
                try? await Task.sleep(for: .seconds(2))
                continuation.yield(BundledDives.state(in: league, builds))
                continuation.finish()
            }
        }
    }
}
#endif
