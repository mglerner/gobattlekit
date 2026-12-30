@testable import BattleCore
import Testing

@Suite struct PowerUpCostTests {
    private func numbers(_ from: Double, _ to: Double, _ kind: PowerUpCost.Kind = .normal, lucky: Bool = false) -> [Int]? {
        PowerUpCost(from: from, to: to, kind: kind, isLucky: lucky).map { [$0.stardust, $0.candy, $0.xlCandy] }
    }

    /// The totals that dittobase.com's calculator gives for level 20 to 50, read on 29 December 2026.
    @Test func publishedTotals() {
        #expect(numbers(20, 50) == [475_000, 248, 296])
        #expect(numbers(20, 50, lucky: true) == [237_500, 248, 296])
        #expect(numbers(20, 50, .shadow) == [570_000, 312, 360])
        #expect(numbers(20, 50, .purified) == [427_500, 238, 272])
        #expect(numbers(20, 50, .purified, lucky: true) == [213_750, 238, 272])
        #expect(numbers(40, 50) == [250_000, 0, 296])
        #expect(numbers(1, 40) == [270_000, 304, 0])
    }

    @Test func steps() {
        #expect(numbers(1, 1.5) == [200, 1, 0])
        #expect(numbers(10.5, 11.5) == [2300, 3, 0])  // over a change of price
        #expect(numbers(39.5, 40.5) == [20_000, 15, 10])  // candy, then XL candy
        #expect(numbers(1, 1.5, .shadow) == [240, 2, 0])  // 1.2 candy is 2
        #expect(numbers(1, 1.5, .purified) == [180, 1, 0])
        #expect(numbers(49.5, 50, .shadow) == [18_000, 0, 24])
        // Two parts cost what the whole does.
        for kind in PowerUpCost.Kind.allCases {
            let whole = numbers(1, 50, kind)!, a = numbers(1, 23.5, kind)!, b = numbers(23.5, 50, kind)!
            #expect(zip(a, b).map(+) == whole)
        }
    }

    @Test func nothingToPayFor() {
        #expect(numbers(30, 30) == [0, 0, 0] && PowerUpCost(from: 30, to: 30)!.isNothing)
        #expect(numbers(30, 29) == nil && numbers(30, 51) == nil && numbers(50.5, 51) == nil)
        #expect(numbers(.nan, 30) == nil && numbers(20.3, 30) == nil)
        #expect(!PowerUpCost.isKnown(for: SpeciesID(rawValue: "eternatus")) && PowerUpCost.isKnown(for: SpeciesID(rawValue: "medicham")))
    }

    @Test func text() {
        #expect(PowerUpCost(from: 20, to: 43.5)!.text == "301,000 stardust, 248 candy and 76 XL candy")
        #expect(PowerUpCost(from: 20, to: 21)!.text == "5,000 stardust and 4 candy")
        #expect(PowerUpCost.grouped(1_234_567) == "1,234,567" && PowerUpCost.grouped(200) == "200")
    }
}
