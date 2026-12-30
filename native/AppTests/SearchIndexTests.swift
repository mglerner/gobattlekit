import BattleCore
import Foundation
import Testing

@Suite struct SearchIndexTests {
    private let index: SearchIndex

    init() throws { index = SearchIndex(try bundledSpecies()) }

    private func found(_ text: String) -> [String] { index.species(SearchIndex.Name(text)).map(\.name) }

    @Test(arguments: [
        ("medicham", "Medicham"), ("  MEDICHAM ", "Medicham"), ("Flab\u{E9}b\u{E9}", "Flabebe"), ("farfetchd", "Farfetch'd"),
        ("farfetch\u{2019}d", "Farfetch'd"), ("ho oh", "Ho-Oh"), ("hooh", "Ho-Oh"), ("mr mime", "Mr. Mime"), ("mr. mime", "Mr. Mime"),
        ("ninetales alolan", "Ninetales (Alolan)"), ("alolan ninetales", "Ninetales (Alolan)"),
        ("shadow swampert", "Swampert (Shadow)"), ("swampert sha", "Swampert (Shadow)"), ("alola nine shadow", "Ninetales (Alolan) (Shadow)"),
    ]) func finds(text: String, first: String) { #expect(found(text).first == first, "\(found(text).prefix(4))") }

    @Test func plainFormBeforeItsOthers() {
        #expect(Array(found("swampert").prefix(1)) == ["Swampert"])
        #expect(found("medi").contains("Medicham") && found("medi").contains("Meditite"))
        #expect(found("xyzzy").isEmpty && found("").isEmpty && found("()").isEmpty)
    }

    @Test func everySpeciesIsFoundByItsOwnName() throws {
        let species = try bundledSpecies()
        for one in species.all where !found(one.name).contains(one.name) { Issue.record("\(one.name)") }
    }

    @Test func ivsAreNotPartOfTheName() {
        let query = SearchQuery("medicham 7/15")
        #expect(query.name == SearchIndex.Name("medicham") && query.ivs == "7/15" && !query.isEmpty)
        #expect(SearchQuery(" ").isEmpty && !SearchQuery("7/").isEmpty)
    }

    @Test func recentSearches() {
        let folder = TemporaryFolder()
        let store = RecentSearches(folder: folder.url)
        #expect(store.load().isEmpty)
        store.save(RecentSearches.adding(" Medicham ", to: ["azu", "medicham"]))
        #expect(store.load() == ["Medicham", "azu"])
        #expect(RecentSearches.adding(" ", to: ["azu"]) == ["azu"])
        #expect(RecentSearches.adding("new", to: (1...8).map(String.init)).count == 8)
    }
}
