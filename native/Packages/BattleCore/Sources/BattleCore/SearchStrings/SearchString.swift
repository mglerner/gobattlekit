/// A string for Pokemon GO's storage search that finds every Pokemon that could meet some targets.
///
/// The game can search IVs only by appraisal bar (0, 1-5, 6-10, 11-14, 15), so most of what it finds does not
/// qualify. ALWAYS show `qualifyingCount` and `matchedCount` next to `text`. The string finds any level, so it
/// misses nothing. Ported from src/gobattlekit/data/search_strings.py.
public struct SearchString: Hashable, Sendable {
    public let text: String
    /// How many spreads meet a target.
    public let qualifyingCount: Int
    /// How many spreads the string finds.
    public let matchedCount: Int
    /// The appraisal bars it asks for in each stat, 0 to 4, ascending.
    let attackBars, defenseBars, staminaBars: [Int]

    /// The appraisal bar of each IV.
    static let bars = [0] + [1, 1, 1, 1, 1] + [2, 2, 2, 2, 2] + [3, 3, 3, 3] + [4]

    init?(species: Species, dex: Int?, qualifying: [IVs]) {
        guard !qualifying.isEmpty else { return nil }
        func bars(_ stat: (IVs) -> Int) -> [Int] { Set(qualifying.map { Self.bars[stat($0)] }).sorted() }
        attackBars = bars(\.attack)
        defenseBars = bars(\.defense)
        staminaBars = bars(\.stamina)

        // The game does not reliably find names with spaces, digits or punctuation. A number finds the
        // species without its family.
        let name = species.baseName
        guard let prefix = name.isAlphabetic ? "+\(name.lowercased())" : dex.map(String.init) else { return nil }

        // "&" binds tighter than "," and there are no parentheses: "+x&0attack,2attack" would also find every
        // other species with 2attack. So bars that are not adjacent get a complete clause each.
        var clauses: [String] = []
        for attack in Self.terms(attackBars, "attack") {
            for defense in Self.terms(defenseBars, "defense") {
                for stamina in Self.terms(staminaBars, "hp") {
                    clauses.append(([prefix, attack, defense, stamina] + (species.isShadow ? ["shadow"] : []))
                        .joined(separator: "&"))
                }
            }
        }
        text = clauses.joined(separator: ",")
        qualifyingCount = qualifying.count
        matchedCount = [attackBars, defenseBars, staminaBars]
            .map { bars in Self.bars.count(where: bars.contains) }
            .reduce(1, *)
    }

    /// One term, such as "0-2attack", for each run of adjacent bars.
    private static func terms(_ bars: [Int], _ stat: String) -> [String] {
        var runs: [ClosedRange<Int>] = []
        for bar in bars {
            if let last = runs.last, last.upperBound + 1 == bar {
                runs[runs.count - 1] = last.lowerBound...bar
            } else {
                runs.append(bar...bar)
            }
        }
        return runs.map { $0.count == 1 ? "\($0.lowerBound)\(stat)" : "\($0.lowerBound)-\($0.upperBound)\(stat)" }
    }
}

extension TargetChecker {
    /// The string for Pokemon that could meet at least one of the targets. Nil if no spread does, or if the
    /// species has to be searched by number and `dex` does not have it.
    public func searchString(for id: SpeciesID, targets: [Target], dex: DexNumbers) -> SearchString? {
        guard let entry = species[id] else { return nil }
        return SearchString(species: entry, dex: dex[id], qualifying: qualifying(anyOf: targets, for: id))
    }
}

extension Species {
    /// The name without " (Shadow)" and without the form.
    fileprivate var baseName: String {
        pythonStrip(String(unshadowedName.prefix { $0 != "(" }))
    }
}

extension String {
    /// Python's str.isalpha().
    fileprivate var isAlphabetic: Bool {
        !isEmpty && unicodeScalars.allSatisfy {
            switch $0.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: true
            default: false
            }
        }
    }
}
