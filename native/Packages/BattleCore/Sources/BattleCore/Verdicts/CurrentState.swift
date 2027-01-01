// What a copy is in the game today, by which the player finds it there. Its CP is the one that the game shows, never one that it
// would reach: wherever it stands beside such a one, the word "now" is with it.

extension OwnedPokemon {
    /// "804 CP, level 20"
    public var cpAndLevel: String {
        if hasNoCP { return "CP and level not known" }
        return "\(cpText), " + (level.isFinite ? "level \(levelText(level))" : "level not known")
    }

    /// "0/14/11 (1432 CP now)". Only the IVs without a CP.
    public var ivsNow: String { ivs.text + (hasNoCP ? "" : " (\(cpText) now)") }
}

extension CopyVerdict {
    /// "804 CP, level 20", "Tinkatink, 377 CP, level 18", "804 CP, level 20, shadow". With its name if that is not the page's.
    public var now: String {
        let pokemon = copy.pokemon
        return [evolvesFrom, pokemon.cpAndLevel, evolvesFrom == nil && builtAs.isShadow ? "shadow" : nil, pokemon.isLucky ? "lucky" : nil]
            .compactMap(\.self).joined(separator: ", ")
    }

    /// For a line of its own: "Now 804 CP, level 20"
    public var nowLine: String { nowShort == nil ? now : "Now \(now)" }

    /// The user says that the file has its shadow mark wrong.
    public var isCorrected: Bool { copy.isCorrected }

    /// "804 CP", "Tinkatink, 377 CP". Nil without a CP.
    public var nowShort: String? {
        copy.pokemon.hasNoCP ? nil : [evolvesFrom, copy.pokemon.cpText].compactMap(\.self).joined(separator: ", ")
    }
}
