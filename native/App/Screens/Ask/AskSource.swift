import BattleCore
import Foundation

/// What to ask about: a species, and the copies that the question is about unless it names others.
struct AskRequest: Hashable {
    let species: SpeciesID
    /// By id or, in a launch argument, by IVs.
    var copies: [String] = []

    init(species: SpeciesID, copies: [String] = []) { (self.species, self.copies) = (species, copies) }

    /// "quagsire" or "quagsire:0/14/6,1/15/8"
    init(_ text: String) {
        let parts = text.split(separator: ":").map(String.init)
        self.init(species: SpeciesID(rawValue: parts.first ?? ""), copies: parts.count > 1 ? parts[1].split(separator: ",").map(String.init) : [])
    }
}

/// What the pages know of one species, to make the facts for a question from.
struct AskSource: Sendable {
    let page: PokemonFacts
    let question: BuildDesk.Question
    let dive: ProvidedDive?
    let input: AskInput
    let play: DivePlay

    /// Nil without copies.
    init?(_ page: PokemonFacts, _ question: BuildDesk.Question, _ dive: ProvidedDive?, preset: BuildPreset, play: DivePlay, typedIn: Set<String>,
          about request: AskRequest) {
        let basis = page.builds.flatMap { builds in page.vintage.map { (builds, $0) } }.map { builds, vintage in
            "Simulated by pogodives.com with its own play, against \(builds.opponents) opponents, with the data of \(dateText(vintage.rankingsDate)), for level \(levelText(vintage.levelCap))."
                + (!page.isOlder ? "" : " PvPoke's data has changed since, but not for \(page.verdict.species.name)\(page.missing == nil ? " or these opponents" : ". Its opponents could not be checked").")
        }
        let focus = request.copies.compactMap { name in page.verdict.copies.first { $0.id.uuidString == name || $0.ivText == name }?.id.uuidString }
        guard !page.verdict.copies.isEmpty,
              let input = AskInput(page.verdict, page.recommendations, preset: preset, advice: page.advice, missing: page.missing,
                                   changedNames: namesText(page.changed), basis: basis, typedIn: typedIn, focus: focus) else { return nil }
        (self.page, self.question, self.dive, self.input, self.play) = (page, question, page.missing == nil ? dive : nil, input, play)
    }

    func facts(for text: String) async -> AskFacts {
        var matchups: AskInput.Matchups?
        if let dive, let pair = input.pair(for: text),
           let compared = await BuildDesk.shared.compare(CompareRequest(species: question.id, copies: [pair.0, pair.1]), question, dive, play: play),
           compared.changed.isEmpty {
            matchups = .init(compared.comparison, play: compared.play, moveset: compared.moveset)
        }
        return AskFacts(input, question: text, matchups: matchups)
    }
}
