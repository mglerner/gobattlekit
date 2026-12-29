import Foundation

/// A link to pvpivs.com's rank checker, filtered by a target's stat floors.
public struct PvPIVsLink: Hashable, Sendable {
    /// Shadow floors are lowered by this much, so that rounding can add a borderline spread but not hide one.
    private static let shadowMargin = 0.005

    public let url: URL
    /// The user still has to tick the site's Shadow box to see shadow stats. The spreads shown are right
    /// either way.
    public let needsShadowBox: Bool

    /// Nil if the target lists spreads, which the site cannot filter by.
    public init?(species: Species, league: League, target: Target, shadowDefense: ShadowDefense = .game) {
        guard target.ivs == nil else { return nil }
        var attack = target.attack, defense = target.defense
        if species.isShadow {
            // The site filters by the stats before the shadow bonus.
            if attack != 0 { attack = attack / (6.0 / 5.0) - Self.shadowMargin }
            if defense != 0 { defense = defense / shadowDefense.rawValue - Self.shadowMargin }
        }
        let cap = switch league {
        case .great: "1500"
        case .ultra: "2500"
        case .master: "ML"
        }
        var query = [("mon", Self.siteName(species)), ("cp", cap)]
        for (key, floor) in [("mA", attack), ("mD", defense), ("mHP", target.stamina)] where floor != 0 {
            query.append((key, Self.trimmed(floor)))
        }
        if let onlyTop = target.onlyTop { query.append(("r", String(onlyTop))) }
        if attack != 0 || defense != 0 { query.append(("dec", "2")) }

        // Python's quote() leaves exactly these characters as they are.
        let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_.-~/")
        let text = query.map { "\($0)=\($1.addingPercentEncoding(withAllowedCharacters: plain)!)" }
        guard let url = URL(string: "https://pvpivs.com/?" + text.joined(separator: "&")) else { return nil }
        self.url = url
        needsShadowBox = species.isShadow
    }

    /// "Stunfisk (Galarian)" is "Stunfisk_Galarian" on the site, and "Mr. Mime" is "Mr_Mime".
    private static func siteName(_ species: Species) -> String {
        let parts = species.unshadowedName.split(separator: "(", maxSplits: 1, omittingEmptySubsequences: false)
        let name = pythonStrip(String(parts[0]))
            .replacing(".", with: "").replacing("'", with: "").replacing(" ", with: "_")
        guard parts.count == 2 else { return name }
        var form = parts[1]
        while form.last == ")" { form.removeLast() }
        let trimmed = pythonStrip(String(form))
        return trimmed.isEmpty ? name : "\(name)_\(trimmed)"
    }

    /// Two decimals at most.
    private static func trimmed(_ value: Double) -> String {
        var text = String(format: "%.2f", value)
        while text.last == "0" { text.removeLast() }
        if text.last == "." { text.removeLast() }
        return text
    }
}
