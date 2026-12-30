import Foundation

/// Which target is meant. The user's own is found by its uid, so it can be renamed while it is on screen.
public enum TargetRef: Hashable, Sendable {
    /// By its name in the file.
    case bundled(SpeciesID, League, name: String)
    case mine(UUID)
}

/// A target as the library shows it.
public struct LibraryTarget: Sendable, Identifiable {
    public enum Use: Hashable, Sendable {
        /// Pokemon are checked against it.
        case checked
        /// It is marked as simulated, and simulated targets are off. Nothing is checked against it.
        case hidden
        /// The gamemaster has no species by this name, so nothing can be checked against it.
        case unknownSpecies
    }

    public let ref: TargetRef
    /// As in the file; `species` has the same name if it is known.
    public let speciesName: String
    public let species: Species?
    public let league: League
    public let checked: CheckedTarget
    /// The name in the file, which a shared target needs. `checked.name` is for the screen.
    public let storedName: String
    /// Only for a bundled target.
    public var label: BundledTargets.Label? { checked.label }
    /// Said wherever the target is, if it may no longer hold.
    public var warning: String? {
        if label?.isPossiblyOutdated == true { return "It may be out of date: moves have changed since." }
        return checked.mayBeOutdated ? "It may be out of date: the stats or types of \(speciesName) have changed since." : nil
    }
    /// How many of the 4096 spreads meet it, powered up to `maxLevel`. Nil if it cannot be read or the species is
    /// not known.
    public let qualifying: Int?
    public let maxLevel: Double
    public let use: Use
    let json: RawJSON

    public var id: TargetRef { ref }
    public var isMine: Bool { if case .mine = ref { true } else { false } }

    /// "Strict stat floor: 3 of 4096 IV spreads qualify." ALWAYS shown with a target, because most bundled ones are
    /// out of reach of a typical copy.
    public var rarity: String? {
        qualifying.map { checked.rarity($0, maxLevel: maxLevel) }
    }

    static func rarity(_ qualifying: Int, maxLevel: Double) -> String {
        switch qualifying {
        case 0: "No IV spread qualifies at level \(levelText(maxLevel))."
        case 1: "Only 1 of 4096 IV spreads qualifies."
        default: "\(qualifying) of 4096 IV spreads qualify."
        }
    }

    /// For sharing. Nil if it cannot be read. The text has one line per field, so a line break in a name goes.
    public var shared: SharedTarget? {
        checked.target.map {
            SharedTarget(species: speciesName, league: league,
                         name: storedName.split(whereSeparator: \.isNewline).joined(separator: " "), target: $0)
        }
    }
}

public enum TargetFilter: String, CaseIterable, Sendable {
    case all, mine, simulated, handwritten

    public func includes(_ target: LibraryTarget) -> Bool {
        switch self {
        case .all: true
        case .mine: target.isMine
        case .simulated: target.checked.provenance == .generated
        case .handwritten: !target.isMine && target.checked.provenance != .generated
        }
    }
}

/// Everything there is to show about one target.
public struct TargetDetail: Sendable {
    public let target: LibraryTarget
    /// Best rank first.
    public let spreads: [QualifyingSpread]
    /// Nil if the target cannot be read or the species is not known.
    public let search: SearchVerdict?
    /// What the search string finds besides this species. Shown with it.
    public let searchNotes: [String]
    /// Nil for a target that lists spreads, which the site cannot filter by.
    public let link: PvPIVsLink?
    /// Something about this species that the numbers leave out.
    public let caveat: String?
}

/// All targets, bundled and the user's own, whichever league is selected. Nothing here is about the player's
/// copies: that is `VerdictEngine`'s.
public struct TargetLibrary: Sendable {
    public let species: SpeciesTable
    public let own: [UserTarget]
    public let preferences: Preferences
    private let dex: DexNumbers
    private let bundled: BundledTargets
    private let bundledSource: TargetSource
    /// The labels count spreads as they were in one gamemaster. With any other, spreads are counted again.
    private let labelsHold: Bool

    /// - Parameters:
    ///   - gamemasterHash: Of the gamemaster that `species` is from, as in `BundledTargets.Vintage`.
    ///   - changed: Species whose stats or types are not those of the bundled gamemaster.
    public init(species: SpeciesTable, dex: DexNumbers, bundled: BundledTargets, own: [UserTarget], preferences: Preferences,
                gamemasterHash: String?, changed: Set<SpeciesID> = []) {
        bundledSource = TargetSource(bundled, changed: changed)
        labelsHold = !bundled.vintages.isEmpty && bundled.vintages.values.allSatisfy { $0.gamemasterHash == gamemasterHash }
        self.species = species
        self.dex = dex
        self.bundled = bundled
        self.own = own
        self.preferences = preferences
    }

    /// By species name; within a species the user's own first. Bundled targets that are switched off are left out;
    /// the user's own are always there.
    public func targets(in league: League) -> [LibraryTarget] {
        var all = own(in: league)
        let engine = engine(league, [bundledSource])
        for entry in bundled.targets.entries {
            if let id = entry.id { all += targets(of: id, engine).filter { $0.use == .checked } }
        }
        return all.enumerated()
            .sorted { ($0.element.speciesName, $0.offset) < ($1.element.speciesName, $1.offset) }
            .map(\.element)
    }

    /// Nil if there is no such target.
    public func target(_ ref: TargetRef) -> LibraryTarget? {
        switch ref {
        case .bundled(let id, let league, _):
            targets(of: id, engine(league, [bundledSource])).first { $0.ref == ref }
        case .mine(let uid):
            own.first { $0.uid == uid }.flatMap { target in own(in: target.league).first { $0.ref == ref } }
        }
    }

    /// Where to find a target of a verdict for this species and league. Nil if it is not there anymore.
    public func ref(of checked: CheckedTarget, for id: SpeciesID, in league: League) -> TargetRef? {
        let bundled = "\(TargetSet.Origin.bundled)."
        if checked.id.hasPrefix(bundled) { return .bundled(id, league, name: String(checked.id.dropFirst(bundled.count))) }
        return own.first { $0.league == league && "\(TargetSet.Origin.user).\($0.name)" == checked.id && species.id(named: $0.species) == id }
            .map { .mine($0.uid) }
    }

    public func detail(_ ref: TargetRef) -> TargetDetail? {
        guard let entry = target(ref) else { return nil }
        guard let species = entry.species, let target = entry.checked.target else {
            return TargetDetail(target: entry, spreads: [], search: nil, searchNotes: [], link: nil, caveat: nil)
        }
        let engine = engine(entry.league, [])
        let search = engine.search(for: species.id, targets: [entry.checked])
        var notes: [String] = []
        if case .found(let string) = search { notes = self.species.searchNotes(for: species, string) }
        return TargetDetail(
            target: entry, spreads: engine.checker.qualifying(target, for: species.id), search: search, searchNotes: notes,
            link: PvPIVsLink(species: species, league: entry.league, target: target),
            caveat: VerdictEngine.caveat(for: species.id))
    }

    func engine(_ league: League, _ sources: [TargetSource]) -> VerdictEngine {
        VerdictEngine(species: species, dex: dex, league: league, bestBuddy: preferences.bestBuddy, sources: sources)
    }

    private func use(_ target: CheckedTarget) -> LibraryTarget.Use {
        target.provenance == .generated && !preferences.showGeneratedTargets ? .hidden : .checked
    }

    private func targets(of id: SpeciesID, _ engine: VerdictEngine) -> [LibraryTarget] {
        guard let species = species[id], let items = bundled.targets[id]?.items(in: engine.league) else { return [] }
        // The labels count at the normal level cap too.
        let counts = labelsHold && engine.checker.maxLevel == engine.league.maxLevel ? nil : engine.verdict(for: id, copies: [])?.qualifyingCounts
        return zip(items, engine.targets(for: id)).map { item, checked in
            LibraryTarget(
                ref: .bundled(id, engine.league, name: item.name), speciesName: species.name, species: species,
                league: engine.league, checked: checked, storedName: item.name,
                qualifying: checked.target == nil ? nil : counts.map { $0[checked.id] ?? 0 } ?? checked.label?.qualifying,
                maxLevel: engine.checker.maxLevel, use: use(checked), json: item.json)
        }
    }

    private func own(in league: League) -> [LibraryTarget] {
        let own = own.filter { $0.league == league }
        let engine = engine(league, [TargetSource(user: own, species: species)])
        var verdicts: [SpeciesID: SpeciesVerdict] = [:]
        return own.map { stored in
            let known = species.id(named: stored.species).flatMap { species[$0] }
            if let known, verdicts[known.id] == nil { verdicts[known.id] = engine.verdict(for: known.id, copies: []) }
            let verdict = known.flatMap { verdicts[$0.id] }
            let target = Target(stored: stored.spec)
            let checked = verdict?.targets.first { $0.id == "user.\(stored.name)" }
                ?? CheckedTarget(id: "user.\(stored.name)", name: stored.name, target: target, provenance: .user,
                                 source: target?.source, vintage: nil)
            return LibraryTarget(
                ref: .mine(stored.uid), speciesName: stored.species, species: known, league: league, checked: checked,
                storedName: stored.name, qualifying: target == nil ? nil : verdict?.qualifyingCounts[checked.id],
                maxLevel: engine.checker.maxLevel, use: known == nil ? .unknownSpecies : use(checked), json: stored.spec)
        }
    }
}

extension SpeciesTable {
    /// What a search string finds besides the species it is for. It can ask neither for a form nor for "not a
    /// shadow".
    func searchNotes(for species: Species, _ search: SearchString) -> [String] {
        func isMega(_ species: Species) -> Bool { species.name.contains("(Mega") }  // only during a battle or a raid
        func list(_ names: [String]) -> String {
            let shown = names.count > 4 ? names.prefix(3) + ["\(names.count - 3) others"] : names[...]
            return shown.formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
        }
        let sameName = all.filter { $0.baseName == species.baseName && $0.id != species.id && !isMega($0) }
        let forms = sameName.filter { $0.isShadow == species.isShadow }.map(\.name)
        let shadows = !species.isShadow && sameName.contains(where: \.isShadow) ? ["shadow \(species.baseName)"] : []
        var notes: [String] = []
        if !forms.isEmpty {
            notes.append("This string ignores the form, so it also finds \(list(forms + shadows)).")
        } else if !shadows.isEmpty {
            notes.append("This string also finds \(shadows[0]), whose stats differ.")
        }

        var family: [Species] = []
        for line in evolution.lines.values where line.contains(species.id) {
            for member in line.compactMap({ self[$0] })
            where member.baseName != species.baseName && member.isShadow == species.isShadow && !isMega(member)
                && !family.contains(member) {
                family.append(member)
            }
        }
        let names = Set(family.map(\.name)).sorted()
        if !names.isEmpty {
            notes.append(search.text.hasPrefix("+")
                ? "This string finds the whole evolution family, so also \(list(names))."
                : "This string goes by number, so it does not find \(list(names)).")
        }
        return notes
    }

    /// A simulated target's description with its opponents named as elsewhere: "... vs altaria shadow, azumarill +2
    /// more." becomes "... vs Altaria (Shadow), Azumarill and 2 more." Any other text stays as it is.
    public func tidied(_ summary: String) -> String {
        guard let match = summary.wholeMatch(of: /(.*? vs )(.*?)(?: \+(\d+) more)?\./) else { return summary }
        var isKnown = false
        let opponents = match.2.split(separator: ", ").map { token -> String in
            guard let known = self[SpeciesID(rawValue: String(token).replacing(" ", with: "_"))] else { return String(token) }
            isKnown = true
            return known.name
        }
        guard isKnown else { return summary }
        let list = (opponents + (match.3.map { ["\($0) more"] } ?? [])).formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
        return "\(match.1)\(list)."
    }
}
