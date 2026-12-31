/// Where a species of the box stands among the published builds, best first. Targets are another fact, beside it.
public enum BuildStanding: Int, CaseIterable, Sendable {
    /// At least one copy that fits the league, or may, is in a build proper.
    case inBuild
    /// Copies that fit, and none of them in a build. Build 1 wide is not one.
    case notInBuild
    /// No builds for this species, league and preset, but targets.
    case targetsOnly
    /// Builds exist but are not shown, because the game data changed since the simulations.
    case withheld
    /// Builds exist, and every copy is above the level that they are for.
    case noneFits
    /// No builds, and the only targets are switched off.
    case switchedOff
    case nothing

    public var title: String {
        switch self {
        case .inBuild: "In a build"
        case .notInBuild: "Still looking"
        case .targetsOnly: "Targets only"
        case .withheld: "Builds not shown"
        case .noneFits: "All too high"
        case .switchedOff: "Targets switched off"
        case .nothing: "Nothing to check against"
        }
    }

    /// What the title means.
    /// - Parameter isFirst: It is the first header of the Box, which also says what a build and a target are.
    public func note(in league: League, isFirst: Bool = false) -> String {
        let note: String? = switch self {
        case .inBuild: isFirst ? nil : "At least one copy is in a build."
        case .notInBuild: "None of your copies has the IVs for a build."
        case .targetsOnly: "The app has no builds for these, only targets."
        case .withheld: "The game changed since they were simulated."
        case .noneFits: "Every copy is over \(league.maxCP) CP or above level \(levelText(league.maxLevel))."
        case .switchedOff: "The app has no builds for these, and simulated targets are off."
        case .nothing: "The app has no builds or targets for these in this league."
        }
        let glosses: [String] = !isFirst || self == .nothing || self == .switchedOff ? [] : self == .targetsOnly ? [Gloss.target] : [Gloss.build, Gloss.target]
        return ([note].compactMap(\.self) + glosses).joined(separator: " ")
    }
}

/// The species of the box by `BuildStanding`: the order in which the Box lists them.
public struct BoxStandings: Sendable {
    public struct Group: Sendable, Identifiable {
        public let standing: BuildStanding
        public let species: [SpeciesVerdict]
        public var id: BuildStanding { standing }
    }

    /// Without the empty ones. By name, but those that meet a target first where there are only targets.
    public let groups: [Group]
    /// Species with builds that are shown.
    public let withBuilds: Int
    /// Those of them with a copy in a build.
    public let inBuild: Int
    /// Those of `inBuild` whose copies in a build all have an unknown level, so that they may not fit any more.
    public let unsure: Int
    private let withoutBuilds, notShown: Int

    /// - Parameters:
    ///   - builds: From `BundledBuilds`, for the box's league.
    ///   - isWithheld: Whether the page of a species with builds holds them back.
    public init(_ box: BoxVerdict, preset: BuildPreset, builds: (SpeciesID) -> SpeciesBuilds?, isWithheld: (SpeciesID) -> Bool) {
        var found: [BuildStanding: [SpeciesVerdict]] = [:], unsure = 0
        for verdict in box.all {
            let standing: BuildStanding
            if let builds = builds(verdict.id), isWithheld(verdict.id) || builds.presets[preset] != nil {
                if isWithheld(verdict.id) {
                    standing = .withheld
                } else {
                    let regions = builds.presets[preset]!
                    let usable = verdict.copies.map(\.diveCopy).filter { !BuildRecommendation.isTooHigh($0, as: verdict.species, in: box.league) }
                    let placed = usable.filter { regions.placement(of: $0.ivs).tier.isBuild }
                    standing = !placed.isEmpty ? .inBuild : usable.isEmpty ? .noneFits : .notInBuild
                    if !placed.isEmpty, placed.allSatisfy({ $0.level == nil }), !verdict.copies.contains(where: \.alwaysFits) { unsure += 1 }
                }
            } else {
                standing = !verdict.targets.isEmpty ? .targetsOnly : verdict.switchedOffCount > 0 ? .switchedOff : .nothing
            }
            found[standing, default: []].append(verdict)
        }
        groups = BuildStanding.allCases.compactMap { standing in
            found[standing].map { species in
                func order(_ verdict: SpeciesVerdict) -> Int {
                    standing != .targetsOnly || verdict.hitCount > 0 ? 0 : verdict.possibleCount > 0 ? 1 : 2
                }
                return Group(standing: standing, species: species.sorted { (order($0), $0.species.name) < (order($1), $1.species.name) })
            }
        }
        inBuild = found[.inBuild]?.count ?? 0
        withBuilds = inBuild + (found[.notInBuild]?.count ?? 0) + (found[.noneFits]?.count ?? 0)
        self.unsure = unsure
        notShown = found[.withheld]?.count ?? 0
        withoutBuilds = box.all.count - withBuilds - notShown
    }

    public subscript(standing: BuildStanding) -> [SpeciesVerdict] { groups.first { $0.standing == standing }?.species ?? [] }

    /// "6 of 14". Nil if there is no species with builds.
    public var figure: String? { withBuilds == 0 ? nil : "\(inBuild) of \(withBuilds)" }
    /// What `figure` counts. Nil without it, so that no other number is shown with these words.
    public var figureText: String? { withBuilds == 0 ? nil : "species \(inBuild == 1 ? "has" : "have") a copy in a build" }
    /// The species that `figure` leaves out: "5 more species have no builds; 3 have builds that are not shown". Nil if there are none, or
    /// without a figure.
    public var restText: String? {
        guard withBuilds > 0 else { return nil }
        let parts = [withoutBuilds == 0 ? nil : "\(withoutBuilds) more species \(withoutBuilds == 1 ? "has" : "have") no builds",
                     notShown == 0 ? nil : "\(notShown) \(withoutBuilds == 0 ? "more species " : "")\(notShown == 1 ? "has" : "have") builds that are not shown"].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: "; ")
    }
    /// Beside numbers that are about some of the Box only.
    public var wholeBoxText: String? {
        guard let figure, let figureText else { return nil }
        return "In your whole Box, \(figure) \(figureText)."
    }
    /// "1 only if it still fits". Nil if all fit for certain.
    public var unsureText: String? { unsure == 0 ? nil : "\(unsure) only if \(unsure == 1 ? "it still fits" : "they still fit"): level unknown" }
}

extension CopyVerdict {
    /// For builds and matchups. Without a CP, or with one that no level has, its level is unknown.
    public var diveCopy: DiveCopy {
        // One that the game scales down is at the level that it plays at.
        DiveCopy(id: id.uuidString, ivs: ivs, level: scaledFrom != nil ? stats?.level : build != .unknownLevel && !copy.pokemon.hasNoCP ? copy.pokemon.level : nil)
    }
}
