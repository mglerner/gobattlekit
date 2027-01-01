/// What kind of place among the builds a spread has: the builds in the order in which pogodives.com lists them, then what is in none
/// of them. `wide` is one of those: Build 1 wide is a loose region around Build 1. None is better than another.
public enum BuildTier: Int, CaseIterable, Sendable {
    case primary, fork, rankOne, wide, family, outside

    /// Whether it means being in a build proper.
    public var isBuild: Bool { rawValue < Self.wide.rawValue }

    init(_ role: Build.Role) {
        switch role {
        case .primary: self = .primary
        case .wide: self = .wide
        case .fork: self = .fork
        case .rankOne: self = .rankOne
        }
    }
}

/// Where one spread sits among the builds of a preset.
public struct BuildPlacement: Hashable, Sendable {
    public let tier: BuildTier
    /// The region that `tier` means. Nil if the spread is in none.
    ///
    /// For `.wide` and `.family` the spread is in no build proper.
    public let region: BuildRegion?
    /// Every build proper that has the spread: they overlap. In the order of the site, so `region` is the first of them.
    public let builds: [BuildRegion]

    /// The heading that pogodives.com lists the spread under.
    public var heading: String {
        guard let region else { return "In no build" }
        return tier == .wide || tier == .family ? region.name + " only" : region.name
    }
}

extension PresetBuilds {
    /// What the app calls builds: all but Build 1 wide.
    public var proper: [Build] { builds.filter { $0.role != .wide } }

    /// The first of these that has the spread: a build, Build 1 wide, a family. As on pogodives.com.
    public func placement(of ivs: IVs) -> BuildPlacement {
        let proper = proper.filter { $0.region.spreads.contains(ivs) }
        if let build = proper.first { return BuildPlacement(tier: BuildTier(build.role), region: build.region, builds: proper.map(\.region)) }
        if let wide = builds.first(where: { $0.role == .wide && $0.region.spreads.contains(ivs) }) {
            return BuildPlacement(tier: .wide, region: wide.region, builds: [])
        }
        if let family = families.first(where: { $0.spreads.contains(ivs) }) {
            return BuildPlacement(tier: .family, region: family, builds: [])
        }
        return BuildPlacement(tier: .outside, region: nil, builds: [])
    }
}
