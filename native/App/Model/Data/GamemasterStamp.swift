import BattleCore
import CryptoKit
import Foundation

/// Which gamemaster a file is.
struct GamemasterStamp: Codable, Hashable, Sendable {
    /// PvPoke's own, such as "2026-12-13 21:54:36", so that later is greater.
    let timestamp: String
    /// As in the vintage of the bundled targets and the stamps of the dives.
    let hash: String

    init(timestamp: String, hash: String) { (self.timestamp, self.hash) = (timestamp, hash) }

    /// The hash is gopvpsim's `gamemaster_hash`: the MD5 of Python's sorted compact JSON of what its simulator
    /// reads. For a file as PvPoke has it, not for the trimmed one in the app. Takes a second or so.
    init?(gamemaster: Data) {
        guard let json = RawJSON(gamemaster), case .string(let timestamp)? = json["timestamp"],
              case .array(let species)? = json["pokemon"], case .array(let moves)? = json["moves"] else { return nil }
        func without(_ fields: Set<String>, _ entries: [RawJSON]) -> RawJSON {
            .array(entries.map { .object(($0.members ?? []).filter { !fields.contains($0.key) }) })
        }
        let simulated = RawJSON.object([.init(key: "moves", value: without(SimulationChanges.ignoredMoveFields, moves)),
                                        .init(key: "pokemon", value: without(SimulationChanges.ignoredSpeciesFields, species))])
        let digest = Insecure.MD5.hash(data: Data(simulated.canonical.utf8))
        self.init(timestamp: timestamp, hash: String(digest.map { String(format: "%02x", $0) }.joined().prefix(12)))
    }
}
