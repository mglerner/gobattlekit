@testable import BattleCore
import Foundation
import Testing

/// A box judged as the app does it, with the files that ship in it.
struct KeepDesk {
    let table: SpeciesTable
    private let engines: [League: VerdictEngine]
    /// Without average scores, as where newer game data hides them.
    var hasDives = true

    init(hasDives: Bool = true) throws {
        let table = try gopvpsimSpecies(), dex = try #require(DexNumbers(gamemaster: goldenData("gopvpsim_gamemaster"), species: table))
        let targets = try #require(BundledTargets(species: table))
        engines = Dictionary(uniqueKeysWithValues: League.allCases.map {
            ($0, VerdictEngine(species: table, dex: dex, league: $0, bestBuddy: false, sources: [TargetSource(targets)]))
        })
        (self.table, self.hasDives) = (table, hasDives)
    }

    func id(_ name: String) -> SpeciesID { table.id(named: name)! }

    /// - Parameter changed: The opponents that changed since, by league and species.
    func list(_ name: String, _ box: [OwnedCopy], changed: (League, String) -> ChangedOpponents? = { _, _ in nil }) throws -> (list: KeepList, pages: [KeepList.Page]) {
        let id = id(name), line = SpeciesLine(of: id, in: table), copies = line.copies(in: box, table)
        let pages = try League.allCases.flatMap { league -> [KeepList.Page] in
            let engine = engines[league]!
            return try line.pages(in: engine, first: id) { bundledBuilds.builds(for: $0, in: league) != nil }.map { form in
                let builds = bundledBuilds.builds(for: form, in: league), files = hasDives ? try builds.map { try AppFiles.dive($0, in: league) } : nil
                let page = try OrderedPage(engine, form, engine.copies(of: form, in: copies), builds: builds, vintage: bundledBuilds.vintage,
                                           core: files?.core, averages: files?.averages, table: table)
                return KeepList.Page(page.verdict, page.ranking, isJudged: line.finals.contains(form) || builds != nil, changedOpponents: changed(league, page.verdict.species.name))
            }
        }
        return (KeepList(copies, pages: pages, in: table), pages)
    }

    /// Made up: IVs, and level or nothing.
    func copy(_ name: String, _ ivs: IVs, level: Double, isLucky: Bool = false) throws -> OwnedCopy {
        let species = try #require(table[id(name)])
        let cp = CPMultiplier.table.first { $0.level == level }.map { IVMath.cp(species.base, ivs, at: $0) } ?? 100
        return OwnedCopy(updatedAt: .distantPast, pokemon: OwnedPokemon(name: species.unshadowedName, form: "", cp: cp, ivs: ivs, level: level,
                                                                       isShadow: species.isShadow, isLucky: isLucky, gender: nil))
    }

    func pile(_ names: [String], _ count: Int, seed: UInt64) throws -> [OwnedCopy] {
        var random = SeededGenerator(seed: seed)
        return try (0..<count).map { index in
            let level = index % 17 == 16 ? .nan : Double(Int.random(in: 2...78, using: &random)) / 2
            return try copy(names[index % names.count], IVs.all.randomElement(using: &random)!, level: level, isLucky: index % 23 == 22)
        }
    }
}

@Suite struct KeepListTests {
    private static let piles: [(page: String, names: [String], count: Int)] = [
        ("Tinkaton", ["Tinkatink", "Tinkatink", "Tinkatink", "Tinkatuff", "Tinkatink", "Tinkaton"], 300), ("Sableye (Mega)", ["Sableye"], 27),
        ("Sableye (Shadow)", ["Sableye (Shadow)"], 30), ("Kommo-o", ["Jangmo-o"], 60), ("Charjabug", ["Grubbin", "Charjabug"], 60),
        ("Azumarill", ["Marill"], 2), ("Lapras", ["Lapras"], 1), ("Umbreon", ["Eevee", "Eevee", "Eevee", "Umbreon"], 60),
    ]

    /// Every copy is in one group, every reason is so, and a list made of what was kept and not checked is the same.
    @Test(arguments: [true, false]) func holdsForEveryPile(hasDives: Bool) throws {
        let desk = try KeepDesk(hasDives: hasDives)
        var kinds: Set<String> = []
        for (seed, pile) in Self.piles.enumerated() {
            let box = try desk.pile(pile.names, pile.count, seed: UInt64(seed + 1)), (list, pages) = try desk.list(pile.page, box)
            let groups = [list.kept, list.others, list.unchecked].map { $0.map(\.id) }
            #expect(groups.joined().count == box.count && Set(groups.joined()) == Set(box.map(\.uid)) && list.count == box.count, "\(pile.page)")
            #expect(list.kept.allSatisfy { !$0.reasons.isEmpty && !list.phrases($0).isEmpty })
            #expect((list.others + list.unchecked).allSatisfy { $0.reasons.isEmpty })
            #expect(Set(list.kept.flatMap { item in list.phrases(item).map { "\(item.id) \($0.text)" } }).count == list.kept.reduce(0) { $0 + list.phrases($1).count })
            for item in list.kept {
                for reason in item.reasons {
                    #expect(isTrue(reason, of: item.copy, box, pages, desk.table), "\(pile.page) \(item.copy.pokemon.ivs.text): \(reason)")
                    kinds.insert(String("\(reason)".prefix { $0 != "(" }))
                }
            }
            for item in list.others {
                #expect(!item.isLevelUnknown && pages.contains { page in
                    page.league != .master && page.ranking.orders[.allShields]!.verdicts.contains { $0.id == item.id.uuidString && $0.place != nil }
                }, "\(item.state) is among the others, and nothing was checked")
            }
            let again = try desk.list(pile.page, list.kept.map(\.copy).shuffled()).list
            #expect(again.kept.map(\.id) == list.kept.map(\.id) && again.others.isEmpty && again.unchecked.isEmpty, "\(pile.page)")
            #expect(zip(again.kept, list.kept).allSatisfy { $0.reasons == $1.reasons })
            let withUnchecked = try desk.list(pile.page, (list.kept + list.unchecked).map(\.copy)).list
            #expect(withUnchecked.kept.map(\.id) == list.kept.map(\.id) && withUnchecked.unchecked.count == list.unchecked.count)
            #expect((list.withoutScoresText == nil) == (hasDives && ["Tinkaton", "Lapras"].contains(pile.page)), "\(pile.page): \(list.withoutScoresText ?? "")")
            if !hasDives { #expect(list.kept.flatMap { list.phrases($0) }.allSatisfy { !$0.text.contains("score") }) }
            check(list, pages)
        }
        #expect(kinds == Set(["evolved", "lucky", "level", "ivRank", "target", "highestAttack", "mostBulk"] + (hasDives ? ["score"] : [])))
    }

    /// Worked out again, in another way than the list does.
    private func isTrue(_ reason: KeepList.Reason, of copy: OwnedCopy, _ box: [OwnedCopy], _ pages: [KeepList.Page], _ table: SpeciesTable) -> Bool {
        let ivs = copy.pokemon.ivs
        switch reason {
        case .evolved: return !["Tinkatink", "Sableye", "Jangmo-o", "Grubbin", "Marill", "Lapras", "Eevee"].contains(copy.pokemon.name)
        case .lucky: return copy.pokemon.isLucky
        case .level(let level): return level > 35 && level == copy.pokemon.level
        default: break
        }
        let facts = reason.facts!, page = pages.first { $0.league == facts.league && $0.species.id == facts.species.id }!
        let orders = page.ranking.orders, fits = orders[.allShields]!.verdicts.filter { $0.place != nil && $0.copy.level != nil }
        guard fits.contains(where: { $0.id == copy.uid.uuidString }) else { return false }
        let spreads = Set(fits.map(\.copy.ivs)), mine = page.ranking.spreads[ivs]!, all = spreads.map { page.ranking.spreads[$0]! }
        switch reason {
        case .evolved, .lucky, .level: return false
        case .score(_, let preset, let place):
            return place <= (preset == .allShields ? 5 : 1) && facts.score == mine.scores[.allShields] && all.count { $0.scores[preset]!.rank < mine.scores[preset]!.rank } < place
        case .ivRank(_, let place): return place <= (page.league == .master ? 3 : 5) && all.count { $0.ivRank! < mine.ivRank! } == place - 1
        case .target(_, let target): return page.checks[copy.uid.uuidString]!.outcome(of: target.id) == .met
        case .highestAttack: return page.league != .master && all.allSatisfy { $0.built!.stats.attack <= mine.built!.stats.attack }
        case .mostBulk: return page.league != .master && all.allSatisfy { $0.built!.stats.defense * Double($0.built!.stats.stamina) <= mine.built!.stats.defense * Double(mine.built!.stats.stamina) }
        }
    }

    /// What is given up, and the words.
    private func check(_ list: KeepList, _ pages: [KeepList.Page]) {
        let kept = Set(list.kept.map(\.id.uuidString)), others = Set(list.others.map(\.id.uuidString))
        for given in list.givenUp {
            let page = pages.first { $0.league == given.facts.league && $0.species.id == given.facts.species.id }!
            let fits = page.ranking.orders[.allShields]!.verdicts.filter { $0.place != nil }, keptHere = Set(fits.filter { kept.contains($0.id) }.map(\.copy.ivs))
            let left = fits.filter { others.contains($0.id) && !keptHere.contains($0.copy.ivs) }
            if let score = given.facts.score {
                #expect(score.rank == left.map { $0.score!.rank }.min() && given.gap! >= 0)
                #expect(abs(given.gap! - (fits.filter { $0.copy.level != nil }.map { $0.score!.mean.value }.max()! - score.mean.value)) < 1e-9)
            } else { #expect(given.facts.ivRank == left.compactMap(\.rank).min() && given.gap == nil) }
        }
        #expect(list.givenUpTexts.allSatisfy { $0.contains(/^(Great|Ultra|Master)( as .+)?: (score|IV) rank #[0-9]+ at best[.,]/) })
        let text = ([list.headline, list.withoutScoresText ?? ""] + list.givenUpTexts + list.notes + KeepList.rules + list.kept.flatMap { list.phrases($0).map(\.text) }).joined(separator: " ")
        for word in ["safe", "worthless", "bad "] { #expect(!text.contains(word), "\(word)") }
        for item in list.kept { for phrase in list.phrases(item) where phrase.kind == .hedge { #expect(phrase.text.contains(/^(Highest attack|Most bulk), (Great|Ultra)/)) } }
    }

    /// The card says of which league's scores some opponents changed since, and of which form if that differs. Without scores it says nothing of it.
    @Test func changedOpponents() throws {
        func changed(_ count: Int) -> ChangedOpponents? { ChangedOpponents(Array(repeating: "Medicham", count: count), of: 67, simulatedOn: "Dec 19, 2026") }
        func text(_ count: Int) -> String { "Simulated Dec 19, 2026. \(count) of 67 opponents have changed since." }
        let desk = try KeepDesk(), box = try desk.pile(["Sableye"], 12, seed: 5)
        #expect(try desk.list("Sableye", box).list.changedOpponentsTexts.isEmpty)
        #expect(try desk.list("Sableye", box) { league, _ in league == .great ? changed(12) : nil }.list.changedOpponentsTexts == ["Great: " + text(12)])
        #expect(try desk.list("Sableye", box) { league, name in league == .great ? changed(name == "Sableye" ? 2 : 3) : nil }.list.changedOpponentsTexts.sorted()
            == ["Great as Sableye (Mega): " + text(3), "Great as Sableye: " + text(2)])
        #expect(try KeepDesk(hasDives: false).list("Sableye", box) { _, _ in changed(12) }.list.changedOpponentsTexts.isEmpty)
    }

    @Test func oneAndTwoCopiesAreAllKept() throws {
        let desk = try KeepDesk()
        for count in [1, 2] {
            let list = try desk.list("Azumarill", desk.pile(["Azumarill"], count, seed: 3)).list
            #expect(list.kept.count == count && list.headline == (count == 1 ? "Keep it." : "Keep both.") && list.givenUp.isEmpty && list.notes.isEmpty)
        }
    }

    @Test func sameIVsCountOnce() throws {
        let desk = try KeepDesk(), top = IVs(0, 15, 15)!
        func list(_ copies: [OwnedCopy]) throws -> KeepList { try desk.list("Tinkaton", copies).list }
        // The one at the higher level takes less stardust.
        let low = try desk.copy("Tinkatink", top, level: 5), high = try desk.copy("Tinkatink", top, level: 15)
        var made = try list([low, high, low].enumerated().map { OwnedCopy(updatedAt: .distantPast, pokemon: $1.pokemon) })
        #expect(made.kept.map(\.copy.pokemon.level) == [15] && made.twins == 2 && made.others.allSatisfy { $0.isTwin })
        #expect(made.notes == ["2 of the others have the same IVs as a copy on the list."])
        // One that is kept anyway stands for it, though it costs more.
        for own in [try desk.copy("Tinkaton", top, level: 5), try desk.copy("Tinkatink", top, level: 5, isLucky: true)] {
            made = try list([high, own])
            #expect(made.kept.map(\.id) == [own.id] && made.kept[0].reasons.count > 1, "\(own.pokemon.species)")
        }
        // But not in a league that it is too high for.
        let ultra = try desk.copy("Tinkaton", top, level: 40)
        made = try list([high, ultra])
        #expect(Set(made.kept.map(\.id)) == [high.id, ultra.id])
    }

    @Test func shadowsAreApart() throws {
        let desk = try KeepDesk(), box = try desk.pile(["Sableye", "Sableye (Shadow)"], 40, seed: 5)
        let plain = try desk.list("Sableye", box).list, mega = try desk.list("Sableye (Mega)", box).list, shadow = try desk.list("Sableye (Shadow)", box).list
        #expect(plain.count == 20 && shadow.count == 20 && Set(plain.kept.map(\.id)) == Set(mega.kept.map(\.id)))
        #expect((shadow.kept + shadow.others + shadow.unchecked).allSatisfy { $0.copy.pokemon.isShadow })
        #expect(plain.hasForms && !shadow.hasForms)
        #expect(plain.kept.flatMap { plain.phrases($0) }.contains { $0.text.contains("Great as Sableye (Mega)") })
        #expect(!shadow.kept.flatMap { shadow.phrases($0) }.contains { $0.text.contains("Mega") })
    }

    @Test func linesAndStages() throws {
        let desk = try KeepDesk()
        func line(_ name: String) -> SpeciesLine { SpeciesLine(of: desk.id(name), in: desk.table) }
        for name in ["Tinkatink", "Tinkatuff", "Tinkaton"] { #expect(line(name).members.count == 3 && line(name).finals == [desk.id("Tinkaton")], "\(name)") }
        #expect(line("Umbreon").finals.count == 8 && line("Eevee").members == line("Umbreon").members)
        #expect(line("Sableye (Mega)").members == [desk.id("Sableye")])
        #expect(line("Munchlax").members == [desk.id("Munchlax"), desk.id("Snorlax")])
        func isEvolved(_ name: String) -> Bool { KeepList.isEvolved(desk.id(name), desk.table) }
        for name in ["Tinkatuff", "Tinkaton", "Azumarill", "Umbreon", "Melmetal", "Mothim"] { #expect(isEvolved(name), "\(name)") }
        // What hatches from an egg and grows into one that is caught, a shadow without an earlier one, and a cloak of Burmy.
        for name in ["Tinkatink", "Marill", "Snorlax (Shadow)", "Sableye", "Lapras", "Burmy (Sandy)"] { #expect(!isEvolved(name), "\(name)") }
    }

    /// Over the limit of both leagues, or without a level: never among the others.
    @Test func whatCannotBeJudgedIsNotAmongTheOthers() throws {
        let desk = try KeepDesk()
        let low = try desk.copy("Dialga", IVs(0, 15, 15)!, level: 15), top = try desk.copy("Dialga", IVs(15, 15, 15)!, level: 30)
        let high = try desk.copy("Dialga", IVs(10, 10, 10)!, level: 30), unknown = try desk.copy("Dialga", IVs(1, 2, 3)!, level: .nan)
        // Master League keeps its first 3 by IV rank, so two more stand between the top and the one that is too high.
        let next = try [IVs(15, 15, 14)!, IVs(15, 14, 15)!].map { try desk.copy("Dialga", $0, level: 30) }
        let list = try desk.list("Dialga", [low, top, high, unknown] + next).list
        #expect(Set(list.kept.map(\.id)) == Set([low.id, top.id] + next.map(\.id)) && Set(list.unchecked.map(\.id)) == [high.id, unknown.id] && list.others.isEmpty)
        #expect(Set(list.unchecked.map(\.uncheckedText)) == ["Too high for Great and Ultra League.", "Its level is not known."])
        #expect(list.notes == ["2 were not checked. Look at them yourself."])
    }
}
