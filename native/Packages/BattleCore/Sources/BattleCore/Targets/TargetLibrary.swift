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

    /// "Strict: only 3 of 4096 IV spreads meet it." ALWAYS shown with a target, because most bundled ones are
    /// out of reach of a typical copy.
    public var rarity: String? {
        qualifying.map { checked.rarity($0, maxLevel: maxLevel) }
    }

    static func rarity(_ qualifying: Int, maxLevel: Double) -> String {
        switch qualifying {
        case 0: "No IV spread meets it at level \(levelText(maxLevel))."
        case 1: "Only 1 of 4096 IV spreads meets it."
        case ...40: "Only \(qualifying) of 4096 IV spreads meet it."  // under 1%
        default: "\(qualifying) of 4096 IV spreads meet it."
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

/// How many targets of a list at least one of the player's copies meets.
public struct TargetsMet: Sendable {
    /// Which copies meet a target, best first. Only of targets that one meets.
    public let copies: [TargetRef: [String]]
    /// Of the targets that something can be checked against.
    public let met, checkable: Int
    /// Met only by copies that may be past the cap.
    public let possible: Int
    /// Of those that are met.
    let outdated: Int
    /// No species by that name, or it cannot be read.
    let uncheckable: Int

    /// - Parameter box: In the league of the targets.
    public init(_ targets: [LibraryTarget], in box: BoxVerdict) {
        let verdicts = Dictionary(box.all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var copies: [TargetRef: [String]] = [:], possible = 0, outdated = 0
        for target in targets {
            guard let verdict = target.species.flatMap({ verdicts[$0.id] }) else { continue }
            let outcomes = verdict.copies.map { copy in (copy.ivText, copy.targets.first { $0.id == target.checked.id }?.outcome) }
            let met = outcomes.filter { $0.1 == .met }.map(\.0)
            if !met.isEmpty {
                copies[target.ref] = met
                if target.warning != nil { outdated += 1 }
            } else if outcomes.contains(where: { $0.1 == .metIfUnderCap }) { possible += 1 }
        }
        (self.copies, met, self.possible, self.outdated) = (copies, copies.count, possible, outdated)
        checkable = targets.count { $0.use == .checked && $0.checked.target != nil }
        uncheckable = targets.count - checkable
    }

    /// "12 of 345"
    public var figure: String { "\(met) of \(checkable)" }
    /// What `figure` counts.
    public var text: String { "\(checkable == 1 ? "target" : "targets") met by a Pokemon of yours" }
    public var share: Double { checkable == 0 ? 0 : Double(met) / Double(checkable) }
    /// What the figure depends on and leaves out. Nil if there is nothing.
    public var doubt: String? {
        let parts = [possible == 0 ? nil : "\(possible) more if a copy still fits the CP limit",
                     outdated == 0 ? nil : "\(outdated) of those met may be out of date",
                     uncheckable == 0 ? nil : "\(uncheckable) \(uncheckable == 1 ? "target" : "targets") cannot be checked"].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: "; ")
    }
    /// "Met by 7/15/13 and 2 more". Nil if none does.
    public func sentence(_ ref: TargetRef) -> String? {
        copies[ref].map { "Met by " + ($0.count > 3 ? "\($0[0]), \($0[1]) and \($0.count - 2) more" : CopyVerdict.list($0)) }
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
    ///
    /// For a Mega or Primal form it finds the Pokemon that takes it, so the notes are those of that one.
    func searchNotes(for species: Species, _ search: SearchString) -> [String] {
        if let base = (species.temporary?.base).flatMap({ self[$0] }) { return searchNotes(for: base, search) }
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

    /// A simulated target's description in plain words, with its opponents named as elsewhere: "Clears strongest in-range
    /// bulkpoints vs altaria shadow, azumarill +2 more." says what that does to Altaria (Shadow), Azumarill, and 2 more. Of any
    /// other text only the names change.
    ///
    /// "At least one attack of each", because the exporter keeps one bulkpoint for each opponent.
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
        let start = match.1.hasPrefix("Clears strongest in-range bulkpoints") ? "With this much Defense, at least one attack of each of these does 1 less damage per hit: "
            : match.1.hasPrefix("Clears strongest in-range breakpoints/CMP")
                ? "With this much Attack, at least one of your attacks does 1 more damage per hit to each of these, or you win charge-move ties against it: " : nil
        return start.map { "\($0)\(list). That can change a battle, but does not win it by itself." } ?? "\(match.1)\(list)."
    }
}
