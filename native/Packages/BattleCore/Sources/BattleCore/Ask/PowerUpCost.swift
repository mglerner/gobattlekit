/// What powering up costs, in the game's own numbers.
///
/// Source: `POKEMON_UPGRADE_SETTINGS` in the game master of 28 August 2026, as published by PokeMiners at
/// github.com/PokeMiners/game_masters (latest/latest.json), read on 29 December 2026. Its lists have one entry for each
/// whole level from 1, and each of the two half-level steps from there costs that much. From level 40 on, XL candy
/// takes the place of candy. The game rounds the candy of each step up; the totals from level 20 to 50 agree with
/// those of dittobase.com's calculator, for normal, shadow, purified and lucky Pokemon.
public struct PowerUpCost: Hashable, Sendable {
    public enum Kind: CaseIterable, Sendable {
        case normal, shadow, purified

        /// The game master's `shadowStardustMultiplier` and so on, the same for candy, in tenths.
        fileprivate var tenths: Int {
            switch self {
            case .normal: 10
            case .shadow: 12
            case .purified: 9
            }
        }
    }

    /// The last level that can be paid for. The one above it is lent to a best buddy.
    public static let maxLevel = 50.0

    public let stardust, candy, xlCandy: Int

    private static let stardust = [
        200, 200, 400, 400, 600, 600, 800, 800, 1000, 1000,  // from level 1
        1300, 1300, 1600, 1600, 1900, 1900, 2200, 2200, 2500, 2500,  // 11
        3000, 3000, 3500, 3500, 4000, 4000, 4500, 4500, 5000, 5000,  // 21
        6000, 6000, 7000, 7000, 8000, 8000, 9000, 9000, 10000, 10000,  // 31
        11000, 11000, 12000, 12000, 13000, 13000, 14000, 14000, 15000,  // 41
    ]
    private static let candy = [
        1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2,  // from level 1
        3, 3, 3, 3, 3, 4, 4, 4, 4, 4, 6, 6, 8, 8, 10, 10, 12, 12, 15,  // 21
    ]
    private static let xlCandy = [10, 10, 12, 12, 15, 15, 17, 17, 20, 20]  // from level 40

    /// Nil for a level that cannot be paid for or that does not exist, or if there is nothing to go up to.
    ///
    /// - Parameter isLucky: Half the stardust, the same candy.
    public init?(from: Double, to: Double, kind: Kind = .normal, isLucky: Bool = false) {
        guard let first = CPMultiplier.index(of: from), let last = CPMultiplier.index(of: to), first <= last, to <= Self.maxLevel else { return nil }
        var (stardust, candy, xlCandy) = (0, 0, 0)
        func roundedUp(_ cost: Int) -> Int { (cost * kind.tenths + 9) / 10 }
        for step in first..<last {
            let level = step / 2  // 0 for level 1 and 1.5
            stardust += Self.stardust[level] * kind.tenths / 10 / (isLucky ? 2 : 1)
            if level < Self.candy.count { candy += roundedUp(Self.candy[level]) } else { xlCandy += roundedUp(Self.xlCandy[level - Self.candy.count]) }
        }
        (self.stardust, self.candy, self.xlCandy) = (stardust, candy, xlCandy)
    }

    /// Eternatus has a dearer table of its own in the game master, which is not here.
    public static func isKnown(for id: SpeciesID) -> Bool { !id.rawValue.hasPrefix("eternatus") }

    public var isNothing: Bool { stardust == 0 }

    /// "225,000 stardust, 248 candy and 80 XL candy"
    public var text: String { CopyVerdict.list(parts).replacing(", and ", with: " and ") }

    var parts: [String] {
        [Self.grouped(stardust) + " stardust", candy > 0 ? "\(candy) candy" : nil, xlCandy > 0 ? "\(xlCandy) XL candy" : nil].compactMap(\.self)
    }

    static func grouped(_ number: Int) -> String {
        let digits = String(number)
        return digits.enumerated().map { ($0.offset > 0 && (digits.count - $0.offset) % 3 == 0 ? "," : "") + String($0.element) }.joined()
    }
}

/// What a cost leaves out.
public enum CostNotes {
    static func unknowns(_ species: Species) -> String {
        species.isShadow ? "One that is your best buddy now costs more than this. The app does not know whether it is."
            : "A purified one costs about a tenth less than this, and one that is your best buddy now costs more. The app knows neither."
    }
    static let lucky = "A lucky one costs half the stardust. The app does not know whether one that was typed in is lucky."
    static func lastLevel(_ level: Double) -> String { "The last level, to \(levelText(level)), cannot be paid for: only your best buddy gets it." }
    static func evolving(_ from: String? = nil) -> String { "Evolving\(from.map { " from \($0)" } ?? "") costs candy too, which is not counted." }
    static func form(_ form: TemporaryForm) -> String { "The \(form.noun) itself costs \(form.isPrimal ? "Primal" : "Mega") Energy, which is not counted." }

    /// Under a list of copies with what they cost, each once. Empty if no cost is shown.
    /// - Parameter typedIn: The ids of the copies that the player typed in.
    public static func all(_ order: BuildRecommendation, _ page: SpeciesVerdict, typedIn: Set<String>) -> [String] {
        let paid = order.verdicts.filter { $0.cost?.isNothing == false }, species = page.species
        guard !paid.isEmpty else { return [] }
        return [
            unknowns(species),
            !species.isShadow && paid.contains { typedIn.contains($0.id) } ? lucky : nil,
            paid.first { $0.built!.level > PowerUpCost.maxLevel }.map { lastLevel($0.built!.level) },
            paid.contains(where: \.hasToEvolve) ? evolving() : nil,
            species.temporary.map(form),
        ].compactMap(\.self)
    }
}
