@testable import BattleCore
import Foundation
import Testing

@Suite struct TargetSetTests {
    /// Everything odd that a hand-edited file could hold, next to good targets.
    private let messy = #"""
        {"Medicham": {"Great": {"zeta": {"attack": 105.10, "extra": [1, {"a": null}]}, "bad": {"attack": "x"},
        "alpha": {"stamina": 1e2, "class": "other"}, "text": "hello", "nan": {"defense": NaN}},
        "Little": {"L": {"attack": 1}}, "Ultra": 5, "sources": "me"},
        "Nobody": {"Great": {"N": {"attack": 1}}}, "Azumarill": [true, false], "Tinkaton": {}}
        """#

    @Test func oneBadTargetDoesNotLoseTheRest() throws {
        let table = try gopvpsimSpecies()
        let set = try #require(TargetSet(stored: messy, species: table))
        #expect(set.entries.map(\.key) == ["Medicham", "Nobody", "Azumarill", "Tinkaton"])
        #expect(set.entries.map { $0.id?.rawValue } == ["medicham", nil, "azumarill", "tinkaton"])
        let medicham = try #require(set[SpeciesID(rawValue: "medicham")])
        let items = try #require(medicham.items(in: .great))
        #expect(items.map(\.name) == ["zeta", "bad", "alpha", "text", "nan"])
        #expect(items[0].target == Target(attack: 105.1))
        #expect(items[1].target == nil)
        #expect(items[2].target == Target(stamina: 100))
        #expect(items[3].target == nil)
        #expect(items[4].target?.defense.isNaN == true)
        #expect(items.map { $0.provenance(in: .user) } == [.user, .user, .user, .user, .user])
        #expect(medicham.items(in: .ultra) == nil && medicham.items(in: .master) == nil)
        #expect(medicham.sources == "me")
    }

    /// Unreadable targets, unknown keys, leagues and species, order and number spellings all survive.
    @Test func storedTextSurvives() throws {
        let set = try #require(TargetSet(stored: messy, species: gopvpsimSpecies()))
        #expect(set.json == OrderedJSON(messy))
        #expect(set.json.text == messy.replacing("\n", with: " "))
    }

    @Test func notAnObjectIsNil() throws {
        let table = try gopvpsimSpecies()
        for text in ["", "[]", "{", "null", "{} {}"] { #expect(TargetSet(stored: text, species: table) == nil) }
        #expect(TargetSet(stored: "{}", species: table)?.entries.isEmpty == true)
    }

    @Test func droppingGenerated() throws {
        let text = #"""
            {"Medicham": {"sources": "s", "Great": {"a": {"class": "generated"}, "b": {}}, "Ultra": {}},
            "Azumarill": {"sources": "s", "Great": {"broken": {"attack": "x", "class": "generated"}}},
            "Tinkaton": {"Great": {"e": {"class": "expert"}, "u": {"class": "user"}, "text": "t"}}, "Nobody": {}}
            """#
        let set = try #require(TargetSet(stored: text, species: gopvpsimSpecies()))
        #expect(set.hasGenerated)
        let kept = set.droppingGenerated()
        #expect(!kept.hasGenerated)
        #expect(kept.json == OrderedJSON(#"""
            {"Medicham": {"sources": "s", "Great": {"b": {}}},
            "Tinkaton": {"Great": {"e": {"class": "expert"}, "u": {"class": "user"}, "text": "t"}}}
            """#))
        let items = try #require(kept[SpeciesID(rawValue: "tinkaton")]?.items(in: .great))
        #expect(items.map { $0.provenance(in: .user) } == [.expert, .user, .user])
        #expect(items.map { $0.provenance(in: .bundled) } == [.expert, .expert, .expert])
    }

    @Test func missingAndEmptyConditionsDiffer() {
        let stats = StatTriple(attack: 100, defense: 120, stamina: 130), ivs = IVs([1, 15, 14])
        #expect(Target().matches(stats, ivs, rank: nil))
        #expect(Target(attack: 100, defense: 120, stamina: 130).matches(stats, ivs, rank: nil))
        #expect(!Target(attack: 100.1).matches(stats, ivs, rank: 1))
        #expect(!Target(defense: 120.1).matches(stats, ivs, rank: 1))
        #expect(!Target(stamina: 130.1).matches(stats, ivs, rank: 1))
        #expect(!Target(ivs: []).matches(stats, ivs, rank: 1))
        #expect(Target(ivs: [ivs]).matches(stats, ivs, rank: 1))
        #expect(!Target(onlyTop: 0).matches(stats, ivs, rank: 1))
        #expect(Target(onlyTop: 10).matches(stats, ivs, rank: 10))
        #expect(!Target(onlyTop: 10).matches(stats, ivs, rank: 11))
        #expect(!Target(onlyTop: 10).matches(stats, ivs, rank: nil))
        #expect(!Target(attack: .nan).matches(stats, ivs, rank: 1))
    }

    /// Stricter than Python, which takes `true` for 1 and matches the good spreads of a list with a bad one.
    @Test func unreadableTargets() throws {
        for text in [#"{"attack": true}"#, #"{"ivs": [[1, 2, 3], [1, 2]]}"#, #"{"ivs": [[16, 0, 0]]}"#,
                     #"{"ivs": [[1.5, 0, 0]]}"#, #"{"onlytop": NaN}"#, #"{"attack": null}"#, "[]", "5"] {
            #expect(Target(stored: try #require(OrderedJSON(text))) == nil, "\(text)")
        }
        let odd = try #require(OrderedJSON(#"{"onlytop": 1e99, "ivs": [[1.0, 2, 3]]}"#))
        #expect(Target(stored: odd) == Target(ivs: [IVs([1, 2, 3])], onlyTop: .max))
    }

    @Test func orderedJSON() {
        for text in [#"{"b": 1.50, "a": -0, "": [NaN, -Infinity, 1E+5, true, null]}"#, #""\u0001\"\\\n""#, "[]",
                     "{}"] {
            #expect(OrderedJSON(text)?.text == text)
        }
        #expect(OrderedJSON(#"{"a": 1, "b": 2, "a": 3}"#)?.text == #"{"a": 3, "b": 2}"#)
        #expect(OrderedJSON(#""\ud83d\ude00\u00e9\ud800x\/""#) == .string("\u{1F600}\u{E9}\u{FFFD}x/"))
        for text in ["01", "1.", ".5", "+1", "-", "1e", "nul", "[1,]", "{\"a\"}", "{a: 1}", "\"\t\"", "\"\\x\"",
                     "\"\\u12\"", "\"\\u+123\"", "\"open", "[1", "1 2", "'a'"] {
            #expect(OrderedJSON(text) == nil, "\(text)")
        }
        #expect(OrderedJSON(String(repeating: "[", count: 1_000_000)) == nil)
    }
}
