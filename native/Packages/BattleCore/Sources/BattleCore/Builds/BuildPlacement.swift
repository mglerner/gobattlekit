/// How good a place among the builds is, best first: the builds in the order of pogodives.com, then what is in none
/// of them. `wide` is one of those: Build 1 wide is a loose region around Build 1.
public enum BuildTier: Int, CaseIterable, Comparable, Sendable {
    case primary, fork, rankOne, wide, family, outside

    /// Whether it means being in a build proper.
    public var isBuild: Bool { self < .wide }

    public static func < (a: BuildTier, b: BuildTier) -> Bool { a.rawValue < b.rawValue }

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

    /// The heading that pogodives.com lists the spread under.
    public var heading: String {
        guard let region else { return "In no build" }
        return tier == .wide || tier == .family ? region.name + " only" : region.name
    }
}

extension PresetBuilds {
    /// The first of these that has the spread: a build, Build 1 wide, a family. As on pogodives.com.
    public func placement(of ivs: IVs) -> BuildPlacement {
        let proper = builds.filter { $0.role != .wide }, wide = builds.filter { $0.role == .wide }
        if let build = (proper + wide).first(where: { $0.region.spreads.contains(ivs) }) {
            return BuildPlacement(tier: BuildTier(build.role), region: build.region)
        }
        if let family = families.first(where: { $0.spreads.contains(ivs) }) {
            return BuildPlacement(tier: .family, region: family)
        }
        return BuildPlacement(tier: .outside, region: nil)
    }
}
