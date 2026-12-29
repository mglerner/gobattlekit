/// Who a target says its numbers came from.
public enum TargetClass: String, Sendable {
    /// Picked by a person.
    case expert
    /// Produced by the threshold pipeline.
    case generated
}

/// What a Pokemon must have, once powered up under the league's cap, to be worth building for one purpose.
/// All conditions must hold.
///
/// A missing condition and an empty one differ: `ivs` nil and `onlyTop` nil accept every spread, `ivs` []
/// and `onlyTop` 0 accept none.
public struct Target: Hashable, Sendable {
    /// Lowest acceptable stats, shadow bonus included. 0 is no condition.
    public var attack: Double
    public var defense: Double
    public var stamina: Double
    /// The only acceptable spreads.
    public var ivs: [IVs]?
    /// Lowest acceptable stat product rank.
    public var onlyTop: Int?
    /// As declared; see `TargetSet.Item.provenance`.
    public var targetClass: TargetClass?
    public var source: String?
    /// What the target beats.
    public var summary: String?

    public init(attack: Double = 0, defense: Double = 0, stamina: Double = 0, ivs: [IVs]? = nil,
                onlyTop: Int? = nil, targetClass: TargetClass? = nil, source: String? = nil,
                summary: String? = nil) {
        self.attack = attack
        self.defense = defense
        self.stamina = stamina
        self.ivs = ivs
        self.onlyTop = onlyTop
        self.targetClass = targetClass
        self.source = source
        self.summary = summary
    }

    /// `rank` is only looked at if the target has `onlyTop`; nil then fails.
    public func matches(_ stats: StatTriple, _ ivs: IVs, rank: Int?) -> Bool {
        guard stats.attack >= attack, stats.defense >= defense, Double(stats.stamina) >= stamina else { return false }
        if let allowed = self.ivs, !allowed.contains(ivs) { return false }
        if let onlyTop {
            guard let rank, rank <= onlyTop else { return false }
        }
        return true
    }

    /// The conditions in short, such as "145.1D, top20". "any" if there are none.
    public var conditions: String {
        var parts: [String] = []
        for (floor, letter) in [(attack, "A"), (defense, "D"), (stamina, "S")] where floor != 0 {
            parts.append(OrderedJSON.numberText(floor) + letter)
        }
        if let onlyTop, onlyTop != 0 { parts.append("top\(onlyTop)") }
        if let ivs, !ivs.isEmpty { parts.append("\(ivs.count) IV spread\(ivs.count == 1 ? "" : "s")") }
        return parts.isEmpty ? "any" : parts.joined(separator: ", ")
    }
}

extension Target {
    /// Reads a stored target as the Python app does: unknown keys, and a class, source or description of the
    /// wrong kind, are ignored. Nil if a condition cannot be read; such a target must match nothing.
    ///
    /// Two cases are stricter than in Python: `true` is not the number 1, and one bad spread in `ivs` makes
    /// the whole target unreadable.
    public init?(stored json: OrderedJSON) {
        guard json.members != nil else { return nil }
        func floor(_ key: String) -> Double? { json[key].map(\.doubleValue) ?? 0 }
        guard let attack = floor("attack"), let defense = floor("defense"), let stamina = floor("stamina")
        else { return nil }
        self.init(attack: attack, defense: defense, stamina: stamina,
                  targetClass: json["class"]?.stringValue.flatMap(TargetClass.init),
                  source: json["source"]?.stringValue, summary: json["desc"]?.stringValue)
        if let top = json["onlytop"] {
            guard let value = top.doubleValue, !value.isNaN else { return nil }
            onlyTop = Self.clamped(value.rounded(.down))
        }
        if let list = json["ivs"] {
            guard case .array(let spreads) = list else { return nil }
            var ivs: [IVs] = []
            for spread in spreads {
                guard case .array(let values) = spread, values.count == 3 else { return nil }
                let numbers = values.compactMap { $0.doubleValue.flatMap(Int.init(exactly:)) }
                guard numbers.count == 3, let spread = IVs(numbers[0], numbers[1], numbers[2]) else { return nil }
                ivs.append(spread)
            }
            self.ivs = ivs
        }
    }

    /// The form that is stored and shared.
    public var json: OrderedJSON {
        var members: [OrderedJSON.Member] = [
            .init(key: "attack", value: .number(attack)),
            .init(key: "defense", value: .number(defense)),
            .init(key: "stamina", value: .number(stamina)),
        ]
        if let onlyTop { members.append(.init(key: "onlytop", value: .number(String(onlyTop)))) }
        if let ivs { members.append(.init(key: "ivs", value: Self.json(ivs))) }
        if let targetClass { members.append(.init(key: "class", value: .string(targetClass.rawValue))) }
        if let source { members.append(.init(key: "source", value: .string(source))) }
        if let summary { members.append(.init(key: "desc", value: .string(summary))) }
        return .object(members)
    }

    static func json(_ ivs: [IVs]) -> OrderedJSON {
        .array(ivs.map { spread in
            .array([spread.attack, spread.defense, spread.stamina].map { .number(String($0)) })
        })
    }

    /// `value` must be integral or infinite.
    static func clamped(_ value: Double) -> Int { Int(exactly: value) ?? (value < 0 ? .min : .max) }
}
