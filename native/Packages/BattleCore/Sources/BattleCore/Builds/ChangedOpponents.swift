/// The opponents of a simulation whose data in PvPoke changed since. What was simulated is shown all the same, with this beside it.
/// (If the species itself changed, nothing of it is shown: `MissingWins.gameDataChanged`.)
public struct ChangedOpponents: Hashable, Sendable {
    public let names: [String]
    /// Of how many opponents.
    public let total: Int
    /// When the battles were simulated, for the eye.
    let date: String?

    /// Nil if none changed.
    public init?(_ names: [String], of total: Int, simulatedOn date: String?) {
        if names.isEmpty { return nil }
        (self.names, self.total, self.date) = (names, total, date)
    }

    private var count: String { "\(names.count) of \(total) opponents" }
    private var have: String { names.count == 1 ? "has" : "have" }

    /// "Simulated Dec 19, 2026. 12 of 67 opponents have changed since."
    public var sentence: String { date.map { "Simulated \($0). \(count) \(have) changed since." } ?? "\(count) \(have) changed since the battles were simulated." }
    /// Where there is little room: "12 of 67 opponents changed since Dec 19, 2026."
    public var short: String { "\(count) changed since \(date ?? "the battles were simulated")." }
    /// "PvPoke's data has changed since for Medicham, Azumarill, Clodsire, and 9 more."
    public var namesText: String { "PvPoke's data has changed since for \(KeepList.names(names))." }
}
