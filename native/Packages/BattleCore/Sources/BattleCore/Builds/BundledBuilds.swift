import Foundation

/// Which shield scenarios builds are chosen for: the page's "Build criteria". The raw value is the page's.
public enum BuildPreset: String, CaseIterable, Sendable {
    /// All nine equally. What pogodives.com shows first.
    case allShields = "flat"
    /// 0v0, 1v1 and 2v2.
    case evenShields = "even"
    /// Only 1v1.
    case oneShield = "one_one"

    public func counts(_ shields: DiveShields) -> Bool {
        switch self {
        case .allShields: true
        case .evenShields: shields.own == shields.opponent
        case .oneShield: shields.own == 1 && shields.opponent == 1
        }
    }
}

/// A set of IV spreads.
public struct SpreadSet: Hashable, Sendable {
    /// One bit per spread in the order of `IVs.all`, lowest bit first.
    private let bits: [UInt8]
    public let count: Int

    init?(base64 text: String) {
        guard let data = Data(base64Encoded: text), data.count * 8 == IVs.all.count else { return nil }
        bits = Array(data)
        count = bits.reduce(0) { $0 + $1.nonzeroBitCount }
    }

    public func contains(_ ivs: IVs) -> Bool { bits[ivs.index / 8] >> (ivs.index % 8) & 1 == 1 }
}

/// Spreads that all win the same matchups. The texts are pogodives.com's own.
///
/// This is a REACHABLE region, not a strict target. Being in it says nothing about a `Target`; only
/// `TargetChecker` can say that a spread meets one.
public struct BuildRegion: Hashable, Sendable {
    public struct Step: Hashable, Sendable {
        /// At this stamina and above, `defense` is the floor.
        public let stamina, defense: Double
    }

    /// Such as "Build 1 (primary)" or "Family around 5/5/12".
    public let name: String
    /// The region itself. `rule` only describes it.
    public let spreads: SpreadSet
    /// Such as "Def >= 130.20 and HP >= 186". It can say that no rule fits.
    public let rule: String
    /// How far the rule is off, such as "96% of the same spreads (0 extra, 17 missed)". Show it with the rule,
    /// which is otherwise untrue for some spreads. Nil if the rule is exact or there is none.
    public let ruleCaveat: String?
    /// The steps of a rule that names a Def/HP staircase.
    public let steps: [Step]
    public let notes: [String]
    /// Such as "18 of 37 in 0v0 / 1v1 / 2v2 shields; 33 of 69 overall, 0 of them material; ...".
    public let guarantees: String
    /// The guaranteed matchup that the fewest other spreads win.
    public let rarestWin: String?
    /// What another build of the preset guarantees and this one does not.
    public let givesUp: String?
    /// How many decision matchups every member wins, over all shield scenarios.
    public let guaranteed: Int
}

public struct Build: Hashable, Sendable {
    public enum Role: String, Sendable {
        /// Build 1.
        case primary
        /// Build 2: shares no spread with Build 1.
        case fork
        /// Build 3, with the bulkiest spreads.
        case rankOne = "rank1"
        /// Build 1 wide: all of Build 1 and more, for fewer guarantees.
        case wide
    }

    public struct Best: Hashable, Sendable {
        public let ivs: IVs
        /// In the shield scenarios that the preset counts.
        public let wins, total: Int
    }

    public let role: Role
    public let region: BuildRegion
    /// Of `region.guaranteed`, those in the shield scenarios that the preset counts.
    public let guaranteedInPreset: Int
    /// Of `region.guaranteed`, those that no single stat decides.
    public let guaranteedMaterial: Int
    /// Of `region.guaranteed`, those that hold in each of the `settings` combinations of opponent IVs and baiting.
    public let guaranteedInEverySetting: Int
    public let settings: Int
    /// The member that wins the most.
    public let best: Best
}

/// The builds of one species under one preset.
public struct PresetBuilds: Hashable, Sendable {
    public let preset: BuildPreset
    /// Such as "Even shields (0v0, 1v1, 2v2)".
    public let label: String
    /// The page's answer in a few sentences.
    public let summary: String
    /// Matchups, in the shield scenarios that the preset counts, that the IVs decide.
    public let decisionMatchups: Int
    /// In the page's order: Build 1 first, the wide one last.
    public let builds: [Build]
    /// Spreads much like one that wins or scores the most. Not builds.
    public let families: [BuildRegion]

    /// Nil for a preset that found no such build.
    public subscript(role: Build.Role) -> Build? { builds.first { $0.role == role } }
}

/// What one dive page says about which spread to build.
public struct SpeciesBuilds: Hashable, Sendable {
    /// As the dive names it; see `Species.unshadowedName`.
    public let diveSpecies: String
    public let isShadow: Bool
    public let moveset: DiveMoveset
    /// The page's folder at pogodives.com, such as "azumarill-great-league".
    public let page: String
    public let opponents: Int
    /// Matchups, over all shield scenarios, that the IVs decide.
    public let decisionMatchups: Int
    public let presets: [BuildPreset: PresetBuilds]
}

/// What the builds were computed from.
public struct BuildVintage: Hashable, Sendable {
    /// Equal to those of the .pgdx files that show the same battles.
    public let stamps: DiveStamps
    /// The gopvpsim checkout the builds were read with, which can be newer than the one that made them.
    public let gopvpsimCommit: String
    /// ISO date of PvPoke's rankings.
    public let rankingsDate: String
    /// ISO date on which the last page was written.
    public let renderedDate: String
    public let levelCap: Double
}

/// The builds that ship with the app, for each dive's primary moveset in Great and Ultra League, written by
/// tools/golden/extract_builds.py.
public struct BundledBuilds: Sendable {
    public let vintage: BuildVintage
    /// Pages and presets that could not be read and were left out.
    public let unreadable: Int
    private let leagues: [League: [SpeciesID: [SpeciesBuilds]]]

    /// Nil only if the app was built wrongly.
    public init?() {
        guard let url = Bundle.module.url(forResource: "bundled_builds", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        self.init(data)
    }

    /// Nil if the file is cut off, is something else or has a newer version.
    ///
    /// A page that cannot be read is left out. So is a whole preset if one of its regions cannot be: without
    /// that region, its spreads would be placed wrongly.
    public init?(_ json: Data) {
        guard let head = try? JSONDecoder().decode(Head.self, from: json), head.format == "gobattlekit-builds",
              head.version == 1, let file = try? JSONDecoder().decode(File.self, from: json) else { return nil }
        let vintage = file.vintage
        self.vintage = BuildVintage(
            stamps: DiveStamps(engineHash: vintage.engine_hash, gamemasterHash: vintage.gamemaster_hash),
            gopvpsimCommit: vintage.gopvpsim_commit, rankingsDate: vintage.rankings_date,
            renderedDate: vintage.rendered_date, levelCap: vintage.level_cap)
        var unreadable = 0
        var leagues: [League: [SpeciesID: [SpeciesBuilds]]] = [:]
        for (name, species) in file.leagues {
            guard let league = League(rawValue: name) else { unreadable += species.count; continue }
            for (id, pages) in species {
                let builds = (pages.value ?? [Lossy(value: nil)]).compactMap { page -> SpeciesBuilds? in
                    let decoded = page.value?.decoded
                    unreadable += decoded?.unreadable ?? 1
                    return decoded.flatMap { $0.builds.presets.isEmpty ? nil : $0.builds }
                }
                if !builds.isEmpty { leagues[league, default: [:]][SpeciesID(rawValue: id)] = builds }
            }
        }
        self.leagues = leagues
        self.unreadable = unreadable
    }

    /// Nil if there is no dive of this species in this league.
    ///
    /// There are two for Minior (Core), of which this is the one that starts in its Meteor form.
    public func builds(for id: SpeciesID, in league: League) -> SpeciesBuilds? { all(for: id, in: league).first }

    /// More than one if gopvpsim splits the species, as it does Minior (Core).
    public func all(for id: SpeciesID, in league: League) -> [SpeciesBuilds] { leagues[league]?[id] ?? [] }

    /// Sorted by id.
    public func species(in league: League) -> [SpeciesID] {
        (leagues[league] ?? [:]).keys.sorted { $0.rawValue < $1.rawValue }
    }

    /// What a Pokemon of this species could be built as: itself or anything it can still evolve into, if that
    /// has builds in this league. Sorted by id, itself first.
    ///
    /// Never a Mega or Primal form, which nothing evolves into for good, unless `id` is one. A plain Pokemon
    /// gives no shadows. Gender is not looked at; no species with builds depends on it today.
    public func buildable(from id: SpeciesID, in league: League, species table: SpeciesTable) -> [SpeciesID] {
        var later: Set<SpeciesID> = []
        for line in table.evolution.lines.values {
            guard let position = line.firstIndex(of: id) else { continue }
            later.formUnion(line[(position + 1)...].filter {
                table[$0]?.isShadow == table[id]?.isShadow && !$0.isTemporaryForm
            })
        }
        later.remove(id)
        return ([id] + later.sorted { $0.rawValue < $1.rawValue }).filter { !all(for: $0, in: league).isEmpty }
    }
}

extension SpeciesID {
    /// A Mega or Primal form, such as `charizard_mega_x`.
    var isTemporaryForm: Bool {
        rawValue.split(separator: "_").contains { $0 == "mega" || $0 == "primal" }
    }
}

// MARK: - The file

private struct Head: Decodable {
    let format: String
    let version: Int
}

/// Nil instead of an error.
private struct Lossy<Value: Decodable>: Decodable {
    let value: Value?
    init(value: Value?) { self.value = value }
    init(from decoder: any Decoder) throws { value = try? Value(from: decoder) }
}

private struct File: Decodable {
    struct Vintage: Decodable {
        let gopvpsim_commit, engine_hash, gamemaster_hash, rankings_date, rendered_date: String
        let level_cap: Double
    }

    /// A build or a family.
    struct Region: Decodable {
        let role, name, rule, guarantees: String
        let size, mask, sure: Int
        let approx, rarest, gives_up: String?
        let steps: [[Double]]?
        let notes: [String]?
        // Only builds have these.
        let sure_counted, sure_material, sure_all_modes, modes: Int?
        let best: [Int]?

        func region(_ masks: [SpreadSet?]) -> BuildRegion? {
            guard masks.indices.contains(mask), let spreads = masks[mask], spreads.count == size else { return nil }
            var steps: [BuildRegion.Step] = []
            for step in self.steps ?? [] {
                guard step.count == 2 else { return nil }
                steps.append(.init(stamina: step[0], defense: step[1]))
            }
            // gopvpsim rounds the share, so a rule that is off by a few spreads comes as "100% of the same
            // spreads (1 extra, 3 missed)". A caveat is only there when the rule is not exact: never say 100%.
            let caveat = approx.map { $0.hasPrefix("100% ") ? "over 99% " + $0.dropFirst(5) : $0 }
            return BuildRegion(name: name, spreads: spreads, rule: rule, ruleCaveat: caveat, steps: steps,
                               notes: notes ?? [], guarantees: guarantees, rarestWin: rarest, givesUp: gives_up,
                               guaranteed: sure)
        }

        func build(_ masks: [SpreadSet?]) -> Build? {
            guard let role = Build.Role(rawValue: role), let region = region(masks), let sure_counted,
                  let sure_material, let sure_all_modes, let modes, let best, best.count == 3,
                  IVs.all.indices.contains(best[0]) else { return nil }
            return Build(role: role, region: region, guaranteedInPreset: sure_counted,
                         guaranteedMaterial: sure_material, guaranteedInEverySetting: sure_all_modes,
                         settings: modes, best: .init(ivs: IVs.all[best[0]], wins: best[1], total: best[2]))
        }
    }

    struct Preset: Decodable {
        let label, summary: String
        let decisions_counted: Int
        let builds: [Region]
        let families: [Region]?

        func decoded(_ preset: BuildPreset, _ masks: [SpreadSet?]) -> PresetBuilds? {
            let builds = builds.compactMap { $0.build(masks) }
            let families = (families ?? []).compactMap { $0.region(masks) }
            guard !builds.isEmpty, builds.count == self.builds.count, families.count == self.families?.count ?? 0,
                  Set(builds.map(\.role)).count == builds.count else { return nil }
            return PresetBuilds(preset: preset, label: label, summary: summary, decisionMatchups: decisions_counted,
                                builds: builds, families: families)
        }
    }

    struct Page: Decodable {
        let dive_species, moveset, page: String
        let shadow: Bool
        let opponents, decisions: Int
        let presets: [String: Lossy<Preset>]
        let masks: [String]

        var decoded: (builds: SpeciesBuilds, unreadable: Int) {
            let masks = masks.map(SpreadSet.init(base64:))
            var readable: [BuildPreset: PresetBuilds] = [:]
            for (key, preset) in presets {
                guard let known = BuildPreset(rawValue: key) else { continue }
                readable[known] = preset.value?.decoded(known, masks)
            }
            let builds = SpeciesBuilds(diveSpecies: dive_species, isShadow: shadow,
                                       moveset: DiveMoveset(label: moveset), page: page, opponents: opponents,
                                       decisionMatchups: decisions, presets: readable)
            return (builds, presets.count - readable.count)
        }
    }

    let vintage: Vintage
    let leagues: [String: [String: Lossy<[Lossy<Page>]>]]
}
