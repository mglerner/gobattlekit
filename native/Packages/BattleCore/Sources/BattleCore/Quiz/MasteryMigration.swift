extension Mastery {
    /// What the quizzes before the rounds against a team leave behind: the facts that were missed, all due today, and the
    /// longest streak. What those quizzes had right was not kept item by item, so nothing is known yet.
    ///
    /// Left out is what no format asks now: four uses in a row, a type that no ranked Pokemon has alone, and moves that no
    /// ranked Pokemon has together. A type is not taken for a pair of types with it, because the answer may be another.
    /// - Parameter rankings: Of every league.
    public init(migrating history: PracticeHistory, moves: Moves, rankings: [Rankings], on today: PracticeDay) {
        let ranked = rankings.flatMap(\.top)
        let counts = Set(ranked.flatMap { CountableMoves($0, moves)?.items ?? [] })
        let typings = Set(ranked.compactMap { SortedTyping($0.types) })
        let records = PracticeQuiz.allCases.compactMap { history[$0] }

        let missed = records.flatMap(\.misses).compactMap { miss -> MasteryItem? in
            let ids = miss.item.ids
            switch miss.item.kind {
            case .firstCharge:
                guard ids.count == 3 else { return nil }
                let item = MasteryItem.count(fast: ids[1], charged: ids[2])
                return counts.contains(item) ? item : nil
            case .chargeSequence:
                return nil
            case .timing:
                let turns = ids.compactMap { moves.fast[$0]?.turns }.filter(ChargeTiming.turnCounts.contains)
                return ids.count == 2 && turns.count == 2 ? .timing(yours: turns[0], theirs: turns[1]) : nil
            case .typeEffectiveness:
                let types = ids.compactMap(PokemonType.init)
                guard ids.count == 2, types.count == 2, let typing = SortedTyping([types[1]]), typings.contains(typing) else { return nil }
                return .read(types[0], typing)
            }
        }
        self.init(missed: missed, bestStreak: records.map(\.bestStreak).max() ?? 0, moves: moves, on: today)
    }
}
