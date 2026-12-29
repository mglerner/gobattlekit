import Foundation

/// One Pokemon from a PokeGenie export, or from the app's own file in the same format.
public struct OwnedPokemon: Hashable, Sendable {
    public enum Gender: String, Sendable { case male, female }

    public let name: String
    public let form: String
    public let cp: Int
    public let ivs: IVs
    /// As written in the file; not checked to be a real level, and may be infinite or NaN.
    public let level: Double
    public let isShadow: Bool
    public let isLucky: Bool
    /// Nil if blank, unrecognized, or the export has no Gender column.
    public let gender: Gender?

    public var species: String { speciesName(name: name, form: form, isShadow: isShadow) }
}

/// The readable rows of a PokeGenie CSV export.
public struct PokeGenieCSV: Sendable {
    public let pokemon: [OwnedPokemon]
    /// Non-blank data rows that could not be read. Python skips these silently, and fails on the whole
    /// file if a row is cut off after Level Min; here such a row is only skipped.
    public let skippedRows: Int

    /// Nil if the data is not UTF-8.
    public init?(_ data: Data) {
        let bom: [UInt8] = [0xEF, 0xBB, 0xBF]
        let bytes = data.starts(with: bom) ? data.dropFirst(bom.count) : data
        guard let text = String(validating: bytes, as: UTF8.self) else { return nil }

        let records = Self.records(in: text.unicodeScalars)
        // A repeated column name refers to its last column.
        let columns = Dictionary((records.first ?? []).enumerated().map { ($1, $0) }, uniquingKeysWith: { $1 })
        let rows = records.dropFirst().filter { !$0.isEmpty }
        pokemon = rows.compactMap { row in
            OwnedPokemon { column in
                columns[column].flatMap { $0 < row.count ? row[$0] : nil }
            }
        }
        skippedRows = rows.count - pokemon.count
    }

    /// Splits text into records the way Python's csv module does. A blank line is an empty record.
    ///
    /// Works on scalars, because Swift treats CR LF as a single Character.
    private static func records(in text: String.UnicodeScalarView) -> [[String]] {
        enum State { case recordStart, fieldStart, unquoted, quoted, quoteInQuoted }
        var records: [[String]] = []
        var record: [String] = []
        var field = String.UnicodeScalarView()
        var state = State.recordStart
        var previous: Unicode.Scalar?

        func endField() {
            record.append(String(field))
            field = String.UnicodeScalarView()
        }
        func endRecord() {
            if state != .recordStart { endField() }
            records.append(record)
            record = []
            state = .recordStart
        }

        for scalar in text {
            defer { previous = scalar }
            switch (state, scalar) {
            case (.quoted, "\""):
                state = .quoteInQuoted
            case (.quoted, _):
                field.append(scalar)
            case (.recordStart, "\n") where previous == "\r":
                break  // second half of CR LF
            case (_, "\n"), (_, "\r"):
                endRecord()
            case (_, ","):
                endField()
                state = .fieldStart
            case (.recordStart, "\""), (.fieldStart, "\""):
                state = .quoted
            case (.quoteInQuoted, "\""):
                field.append(scalar)
                state = .quoted
            default:
                field.append(scalar)
                state = .unquoted
            }
        }
        if state != .recordStart { endRecord() }
        return records
    }
}

extension OwnedPokemon {
    /// Nil if a required column is missing or unreadable.
    fileprivate init?(_ value: (String) -> String?) {
        guard let attack = value("Atk IV").flatMap(pythonInt),
              let defense = value("Def IV").flatMap(pythonInt),
              let stamina = value("Sta IV").flatMap(pythonInt),
              let ivs = IVs(attack, defense, stamina),
              let cp = value("CP").flatMap(pythonInt), cp > 0,
              let name = value("Name"), let form = value("Form"),
              let level = value("Level Min").flatMap(pythonFloat),
              let shadow = value("Shadow/Purified"), let lucky = value("Lucky")
        else { return nil }
        self.name = pythonStrip(name)
        self.form = pythonStrip(form)
        self.cp = cp
        self.ivs = ivs
        self.level = level
        isShadow = pythonStrip(shadow) == "1"
        isLucky = pythonStrip(lucky) == "1"
        gender = switch pythonStrip(value("Gender") ?? "") {
        case "\u{2642}": .male
        case "\u{2640}": .female
        default: nil
        }
    }
}
