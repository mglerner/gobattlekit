/// A Mega or Primal form: what a Pokemon is for a while, not what it evolves into. It keeps its IVs and level and has the
/// stats of the form, and so another CP.
///
/// The gamemaster does not link the two: some Megas are in no family, some name the parent of their base, and Slowbro's names
/// Galarian Slowpoke. The id does: `sableye_mega`, `charizard_mega_x` and `kyogre_primal` are their base's id and a suffix. So a
/// regional form, an armored one or a shadow, which are other ids, is never the base of one.
public struct TemporaryForm: Hashable, Sendable {
    /// The Pokemon that takes this form.
    public let base: SpeciesID
    public let baseName: String
    public let isPrimal: Bool
    /// Something evolves into the base.
    let baseHasEarlier: Bool

    /// "Mega Evolution"
    var noun: String { isPrimal ? "Primal Reversion" : "Mega Evolution" }
    /// After "can": "Mega Evolve"
    var verb: String { isPrimal ? "undergo Primal Reversion" : "Mega Evolve" }

    /// For a link to it from the page of its base, or of what evolves into that. Only where there are builds.
    public func linkText(from id: SpeciesID) -> String {
        (id == base ? "Its \(noun)" : "The \(noun) of \(baseName)") + ", which has builds in this league"
    }
}

/// What the game does with a Pokemon whose CP as a Mega or Primal form is over the league's limit.
public enum FormOverLimit: Sendable {
    /// It is judged at the highest level at which the form fits, but not above its own. Those are the levels of the dives, too.
    case scaledDown
    /// It is shown with that CP, checked against nothing and in no build, and the words say that this is not known.
    case notKnown

    /// THE ONE PLACE to change it. The game's news says that in the Mega leagues it lowers such a CP for the battle, but not to what
    /// level: that it is the highest one under the limit is an assumption, which `Gloss.form` tells the player.
    public static let rule = Self.scaledDown

    static let notKnownText = "Whether the game scales that down is not known."
}

extension SpeciesID {
    private static let markers: Set<Substring> = ["mega", "primal"]

    /// A Mega or Primal form, such as `charizard_mega_x`.
    var isTemporaryForm: Bool { rawValue.split(separator: "_").contains(where: Self.markers.contains) }

    /// `charizard` for `charizard_mega_x`. Nil if this is no Mega or Primal form.
    var baseOfTemporaryForm: SpeciesID? {
        let parts = rawValue.split(separator: "_")
        return parts.firstIndex(where: Self.markers.contains).map { SpeciesID(rawValue: parts[..<$0].joined(separator: "_")) }
    }
}

extension Species {
    /// Where the player has no copy that is or can become this: "You have no Medicham yet", then "Nor anything that evolves into it."
    public var noCopies: (headline: String, detail: String) {
        guard let temporary else { return ("You have no \(name) yet", "Nor anything that evolves into it.") }
        return ("You have no \(temporary.baseName) that can \(temporary.verb)",
                (temporary.baseHasEarlier ? "Nor anything that evolves into one. " : "") + "A shadow cannot.")
    }

    /// The same in one sentence.
    var noneInBox: String {
        guard let temporary else { return "You have none in your box, nor anything that evolves into it." }
        return "You have no \(temporary.baseName) in your box that can \(temporary.verb)\(temporary.baseHasEarlier ? ", nor anything that evolves into one" : "")."
    }

    /// After a CP that is not what the game shows for the Pokemon now: " as Sableye (Mega)". Empty for all but Mega and Primal forms.
    var asForm: String { temporary == nil ? "" : " as \(name)" }
}
