import BattleCore
import Foundation
import Observation

/// What the targets tab remembers while the app runs. Whether simulated targets are used at all is not here: that
/// is `Preferences.showGeneratedTargets`.
@MainActor @Observable
final class TargetsState {
    enum Notice: Equatable {
        case deleted(UserTarget, position: Int)
        case saved(String)
    }

    var filter = TargetFilter.all
    /// Shown until it is answered or some seconds have passed.
    var notice: Notice?
}

/// What the editor opens with.
enum TargetEditorStart: Hashable {
    /// A species' display name, if it is known already.
    case new(species: String?)
    case edit(UUID)
    case copy(TargetRef)
}

extension AppModel {
    var targetLibrary: TargetLibrary? {
        game.map {
            TargetLibrary(species: $0.species, dex: $0.dex, bundled: $0.bundled, own: data.targets, preferences: data.preferences)
        }
    }

    /// Nil if it was saved; otherwise the reason, for the sheet that asked: an alert of the root view would be
    /// behind it.
    private func changeTargets(_ change: @escaping @Sendable (inout UserData) throws -> Void) async -> String? {
        await self.change(change)
        defer { problem = nil }
        return problem
    }

    /// - Parameters:
    ///   - uid: The target that is edited. Nil adds one.
    ///   - replaced: One of the same name, which the user agreed to replace.
    func save(_ draft: TargetDraft, editing uid: UUID?, replacing replaced: UUID?) async -> String? {
        guard let spec = draft.spec else { return "A condition cannot be read." }
        let name = draft.trimmedName
        let reason = await changeTargets { data in
            if let uid {
                if let replaced { data.removeTarget(replaced) }
                try data.editTarget(uid, species: draft.species, league: draft.league, name: name, spec: spec)
            } else {
                data.setTarget(species: draft.species, league: draft.league, name: name, spec: spec)
            }
        }
        if reason == nil {
            router.targets.notice = .saved("Saved \"\(name)\"" + (draft.league == league ? "." : " in \(draft.league.label) League."))
        }
        return reason
    }

    func add(_ targets: [ImportedTarget]) async -> String? {
        let reason = await changeTargets { data in
            for target in targets {
                let shared = target.shared
                data.setTarget(species: shared.species, league: shared.league, name: shared.name, spec: shared.target.json)
            }
        }
        if reason == nil {
            router.targets.notice = .saved(targets.count == 1 ? "Imported 1 target." : "Imported \(targets.count) targets.")
        }
        return reason
    }

    /// Without asking, because it can be undone.
    func deleteTarget(_ uid: UUID) async {
        guard let position = data.targets.firstIndex(where: { $0.uid == uid }) else { return }
        let target = data.targets[position]
        await change { $0.removeTarget(uid) }
        if problem == nil { router.targets.notice = .deleted(target, position: position) }
    }

    func restore(_ target: UserTarget, at position: Int) async {
        router.targets.notice = nil
        let isTaken = data.targets.contains { ($0.species, $0.league, $0.name) == (target.species, target.league, target.name) }
        if isTaken {
            problem = "You have another target called \"\(target.name)\" now, so the deleted one was not put back."
        } else {
            await change { $0.targets.insert(target, at: min(position, $0.targets.count)) }
        }
    }

    /// For the harness: whether a sheet's target is there.
    func targetExists(for sheet: Sheet) -> Bool {
        switch sheet {
        case .targetEditor(.edit(let uid)): data.targets.contains { $0.uid == uid }
        case .targetEditor(.copy(let ref)): targetLibrary?.target(ref) != nil
        case .targetEditor(.new(let species?)): game?.species.id(named: species) != nil
        default: true
        }
    }
}

extension Destination {
    /// The places of this folder: `targets:FILTER`, `target:LEAGUE/ID/NAME`, `target:mine/UID`, `target-new`,
    /// `target-new:SPECIES NAME`, `target-edit:UID`, `target-copy:LEAGUE/ID/NAME` and `target-import:TEXT`.
    static func targetsPlace(_ text: String) -> Destination? {
        let parts = text.split(separator: ":", maxSplits: 1).map(String.init)
        let argument = parts.count > 1 ? parts[1] : nil
        func ref(_ text: String) -> TargetRef? {
            let parts = text.split(separator: "/", maxSplits: 2).map(String.init)
            if parts.count == 2, parts[0] == "mine" { return UUID(uuidString: parts[1]).map(TargetRef.mine) }
            guard parts.count == 3, let league = League(rawValue: parts[0]) else { return nil }
            return .bundled(SpeciesID(rawValue: parts[1]), league, name: parts[2])
        }
        switch (parts.first, argument) {
        case ("targets", let filter?): return TargetFilter(rawValue: filter).map(Destination.targets)
        case ("target", let text?): return ref(text).map { .push(.targets, [.target($0)]) }
        case ("target-new", let species): return .sheet(.targetEditor(.new(species: species)))
        case ("target-edit", let uid?): return UUID(uuidString: uid).map { .sheet(.targetEditor(.edit($0))) }
        case ("target-copy", let text?): return ref(text).map { .sheet(.targetEditor(.copy($0))) }
        case ("target-import", let text): return .sheet(.targetImport(text ?? ""))
        default: return nil
        }
    }
}

extension TargetFilter {
    var label: String {
        switch self {
        case .all: "All"
        case .mine: "Mine"
        case .simulated: "Simulated"
        case .handwritten: "Hand-written"
        }
    }
}

extension LibraryTarget {
    /// Who says so and as of when: "Simulated, Dec 19, 2026", "Hand-written, June 2026 or earlier".
    var provenance: String {
        switch (isMine, checked.provenance) {
        case (true, .generated): "Your own, marked as simulated, date unknown"
        case (true, .expert): "Your own, marked as an expert's"
        case (true, .user): "Your own"
        case (false, .generated): "Simulated, " + (checked.vintage.map { dateText($0.blobDate) } ?? "date unknown")
        case (false, _): "Hand-written, " + (label?.dated.map(Self.monthText) ?? "date unknown")
        }
    }

    /// Said wherever the target is, if it may no longer hold.
    var warning: String? {
        label?.isPossiblyOutdated == true ? "It may be out of date: moves have changed since." : nil
    }

    /// Why nothing is checked against it.
    var disuse: String? {
        if checked.target == nil { return "This target cannot be read, so nothing is checked against it." }
        return switch use {
        case .checked: nil
        case .hidden: "Not used: it is marked as simulated, and simulated targets are off."
        case .unknownSpecies: "Not used: the game data in this app has no Pokemon by this name."
        }
    }

    /// "June 2026 or earlier" from "2026-06 or earlier". The text itself if it does not start with a month.
    private static func monthText(_ text: String) -> String {
        let style = Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day()
        guard let date = try? Date(text.prefix(7) + "-01", strategy: style) else { return text }
        var month = Date.FormatStyle().month(.wide).year()
        month.timeZone = .gmt
        return date.formatted(month) + text.dropFirst(7)
    }
}
