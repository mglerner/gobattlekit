@testable import BattleCore
import Foundation
import Testing

@Suite struct SharedTargetTests {
    struct Golden: Decodable {
        struct Outcome: Decodable {
            struct Entry: Decodable {
                let species, league, name: String
                let spec: GoldenSpec
            }
            let text: String
            let error: String?
            let entries: [Entry]?
        }
        struct Format: Decodable {
            let spec, reread: GoldenSpec
            let text, summary: String
        }
        let json, text: [Outcome]
        let format: [Format]
    }

    /// The message if it was rejected.
    private func check(_ c: Golden.Outcome, _ parse: (String) throws -> [SharedTarget]) throws {
        let label: Comment = "\(c.text)"
        do {
            let shared = try parse(c.text)
            let want = try #require(c.entries, label).map { entry in
                SharedTarget(species: entry.species, league: try #require(League(rawValue: entry.league)),
                             name: entry.name, target: entry.spec.target)
            }
            #expect(shared == want, label)
        } catch let error as TargetImportError {
            #expect(error.message == c.error, label)
        }
    }

    @Test func json() throws {
        let cases = try golden("target_sharing", as: Golden.self).json
        #expect(cases.count > 80)
        #expect(cases.count { $0.error == nil } > 20)
        for c in cases { try check(c) { try SharedTarget.parse(json: $0) } }
    }

    @Test func text() throws {
        let cases = try golden("target_sharing", as: Golden.self).text
        #expect(cases.count > 70)
        #expect(cases.count { $0.error == nil } > 25)
        for c in cases { try check(c) { [try SharedTarget(text: $0)] } }
    }

    @Test func format() throws {
        let cases = try golden("target_sharing", as: Golden.self).format
        #expect(cases.count == 9)
        for c in cases {
            let shared = SharedTarget(species: "Azumarill", league: .ultra, name: "N", target: c.spec.target)
            #expect(shared.text == c.text)
            #expect(shared.target.conditions == c.summary)
            #expect(try SharedTarget(text: shared.text).target == c.reread.target)
            // The JSON format loses nothing.
            let json = "{\"Azumarill\": {\"Ultra\": {\"N\": \(shared.target.json.text)}}}"
            #expect(try SharedTarget.parse(json: json) == [shared])
        }
    }

    @Test func explainsAnUnknownField() throws {
        let error = #expect(throws: TargetImportError.self) {
            try SharedTarget.parse(json: #"{"Medicham": {"Great": {"Bulk": {"defence": 139.5}}}}"#)
        }
        #expect(error?.explanation == "Medicham, Great, Bulk: 'defence' is not a field. Use attack, defense or stamina.")
    }

    /// Where Python accepts a boolean as a number, or raises an error that its caller does not expect.
    @Test func stricterThanPython() {
        for target in ["{\"ivs\": [[true, 0, 0]]}", "{\"attack\": 1\(String(repeating: "0", count: 400))}",
                       String(repeating: "[", count: 100_000)] {
            #expect(throws: TargetImportError.self) {
                try SharedTarget.parse(json: "{\"A\": {\"Great\": {\"X\": \(target)}}}")
            }
        }
    }
}
