/// The random draws a quiz makes. Tests replay recorded ones.
public protocol QuizRandomness {
    /// Uniform in 0..<1.
    mutating func unit() -> Double
    /// Uniform in 0..<count.
    mutating func index(below count: Int) -> Int
}

extension QuizRandomness {
    mutating func pick<Element>(_ items: [Element]) -> Element { items[index(below: items.count)] }

    mutating func shuffled<Element>(_ items: [Element]) -> [Element] {
        var items = items
        for last in stride(from: items.count - 1, to: 0, by: -1) { items.swapAt(last, index(below: last + 1)) }
        return items
    }
}

public struct QuizRandom<Generator: RandomNumberGenerator>: QuizRandomness {
    private var generator: Generator

    public init(_ generator: Generator) { self.generator = generator }

    public mutating func unit() -> Double { .random(in: 0..<1, using: &generator) }
    public mutating func index(below count: Int) -> Int { .random(in: 0..<count, using: &generator) }
}

extension QuizRandom<SystemRandomNumberGenerator> {
    public init() { self.init(SystemRandomNumberGenerator()) }
}

extension QuizRandom: Sendable where Generator: Sendable {}
