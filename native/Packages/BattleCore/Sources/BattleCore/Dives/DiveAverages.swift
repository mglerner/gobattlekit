import Foundation

/// The average battle score of one spread over some battles. Scores are 0 to 1000; above 500 is a win.
public struct DiveMean: Hashable, Sendable {
    /// Of the scores, exact. Compare two spreads over the same battles by this.
    public let sum: Int
    /// How many the mean is over, never 0: opponents times shield scenarios.
    public let battles: Int

    public var value: Double { Double(sum) / Double(battles) }
}

/// The sums of all 4096 spreads, sorted once, to look up places in.
public struct ScoreRanks: Sendable {
    fileprivate let falling: [Int]

    /// 1 and how many spreads have a higher average. Equal ones share a rank.
    public func rank(of mean: DiveMean) -> Int {
        var low = 0, high = falling.count
        while low < high {
            let middle = (low + high) / 2
            if falling[middle] > mean.sum { low = middle + 1 } else { high = middle }
        }
        return low + 1
    }
}

/// The average battle scores of every IV spread of one dive: the same battles, against every opponent, as
/// `BuildRecommendation` counts wins in, and those under PvPoke's play.
///
/// Written by native/tools/bundle_averages.py, which describes the file, from the SCORES file of the dive.
/// Each goes with one CORE file and is refused for any other. It takes about 600 kB of memory.
public struct DiveAverages: Sendable {
    public let opponents: Int
    public let shields: [DiveShields]
    public let plays: [DivePlay]
    /// ISO date on which the battles were simulated. Nil if the site does not know.
    public let simulatedDate: String?
    /// Sums over the opponents, [play][shields][`IVs.index`].
    private let sums: [Int]

    /// Such as "Azumarill_great.m0.averages.8b5d459d.pgdx" for "Azumarill_great.m0.core.8b5d459d.pgdx".
    public static func fileName(for dive: DiveFile) -> String {
        dive.name.replacing(".core.", with: ".averages.")
    }

    /// Nil if `folder` has no averages for this dive.
    public static func read(for dive: DiveFile, in folder: URL) throws(PgdxError) -> DiveAverages? {
        guard let data = try? Data(contentsOf: folder.appending(path: fileName(for: dive))) else { return nil }
        return try DiveAverages(data, for: dive)
    }

    /// - Parameter dive: The CORE file that these must go with, as its manifest lists it.
    public init(_ data: Data, for dive: DiveFile) throws(PgdxError) {
        let container = try PgdxContainer(data)
        guard container.format == "gobattlekit-averages", container.version == 1 else {
            throw .unsupportedFormat(container.format, version: container.version)
        }
        let header: Header
        do { header = try JSONDecoder().decode(Header.self, from: container.headerJSON) } catch {
            throw .badHeader("\(error)")
        }
        // The CRC is of a header that has the checksums of the spreads and outcomes, the stamps and the day.
        guard header.core_header_crc32 == dive.headerCRC, header.core_file == dive.name,
              header.league == dive.league.rawValue, header.species == dive.species, header.shadow == dive.isShadow,
              DiveMoveset(label: header.moveset_label) == dive.moveset, header.stamps.engine_hash == dive.stamps.engineHash,
              header.stamps.gamemaster_hash == dive.stamps.gamemasterHash
        else { throw .otherDive }
        guard DiveOpponentIVs(rawValue: header.opp_iv_setting) == BuildRecommendation.setting.opponentIVs,
              header.focal_baits == BuildRecommendation.setting.baits, header.n_opponents > 0,
              header.scenarios.allSatisfy({ $0.count == 2 }), Set(header.scenarios).count == header.scenarios.count,
              Set(header.plays).count == header.plays.count
        else { throw .inconsistent("the battles") }
        opponents = header.n_opponents
        shields = header.scenarios.map { DiveShields(own: $0[0], opponent: $0[1]) }
        plays = header.plays.map(DivePlay.init(rawValue:))
        simulatedDate = header.simulated_at.map { String($0.prefix(10)) }

        let spreads = IVs.all.count, size = shields.count * spreads
        let bytes = try container.integers("sums", "u8", shape: [plays.count, 2, shields.count, spreads], as: UInt8.self)
        var sums = [Int](repeating: 0, count: plays.count * size)
        for play in plays.indices {
            for cell in 0..<size {
                // Low bytes, then high bytes.
                var sum = bytes[2 * play * size + cell] + bytes[(2 * play + 1) * size + cell] << 8
                // Stored as the difference from the spread with one attack IV less, and that as the one from the first play.
                if cell % spreads >= 256 { sum += sums[play * size + cell - 256] }
                sums[play * size + cell] = sum % 65536
            }
        }
        for index in sums.indices.dropFirst(size) { sums[index] = (sums[index] + sums[index % size]) % 65536 }
        guard sums.allSatisfy({ $0 <= 1000 * header.n_opponents }) else { throw .inconsistent("a mean above 1000") }
        self.sums = sums
    }

    /// Over every opponent in one shield scenario. Nil if there are none for this play or scenario.
    public func mean(of ivs: IVs, shields: DiveShields, play: DivePlay = .pogodives) -> DiveMean? {
        mean(of: ivs, play) { $0 == shields }
    }

    /// Over every opponent in the shield scenarios that the preset counts, each battle equally: the battles of
    /// `BuildRecommendation.Verdict.record`. Nil if there are none for this play.
    public func mean(of ivs: IVs, _ preset: BuildPreset, play: DivePlay = .pogodives) -> DiveMean? {
        mean(of: ivs, play, where: preset.counts)
    }

    /// The place of an average among those of all spreads. Nil if there are none for this play.
    public func ranks(_ preset: BuildPreset, play: DivePlay = .pogodives) -> ScoreRanks? {
        let counted = shields.indices.filter { preset.counts(shields[$0]) }, count = IVs.all.count
        guard let play = plays.firstIndex(of: play), !counted.isEmpty else { return nil }
        var totals = [Int](repeating: 0, count: count)
        for scenario in counted {
            let start = (play * shields.count + scenario) * count
            for spread in 0..<count { totals[spread] += sums[start + spread] }
        }
        return ScoreRanks(falling: totals.sorted(by: >))
    }

    private func mean(of ivs: IVs, _ play: DivePlay, where counts: (DiveShields) -> Bool) -> DiveMean? {
        let counted = shields.indices.filter { counts(shields[$0]) }
        guard let play = plays.firstIndex(of: play), !counted.isEmpty else { return nil }
        let sum = counted.reduce(0) { $0 + sums[(play * shields.count + $1) * IVs.all.count + ivs.index] }
        return DiveMean(sum: sum, battles: counted.count * opponents)
    }
}

private struct Header: Decodable {
    struct Stamps: Decodable { let engine_hash, gamemaster_hash: String }

    let league, species, moveset_label, core_file, opp_iv_setting: String
    let simulated_at: String?
    let shadow, focal_baits: Bool
    let stamps: Stamps
    let core_header_crc32: UInt32
    let n_opponents: Int
    /// Own shields and the opponent's.
    let scenarios: [[Int]]
    let plays: [String]
}
