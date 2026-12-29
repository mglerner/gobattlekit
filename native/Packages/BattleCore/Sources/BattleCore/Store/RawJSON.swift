import Foundation

/// A JSON value kept as it was written: numbers stay text (143.0 is not 143) and members stay in order.
///
/// It reads what Python's json module reads, which is more than JSONDecoder does: NaN and Infinity are
/// numbers, and a repeated key takes its last value. In Codable data it is stored as a string of JSON text,
/// because NaN would make the surrounding document unreadable.
public indirect enum RawJSON: Sendable {
    public struct Member: Sendable {
        public let key: String
        public let value: RawJSON

        public init(key: String, value: RawJSON) {
            self.key = key
            self.value = value
        }
    }

    case null
    case bool(Bool)
    /// The literal, such as "143.0", "1e5" or "NaN".
    case number(String)
    case string(String)
    case array([RawJSON])
    case object([Member])

    /// Nil where Python's json.loads would raise, and also for data nested more than 200 deep.
    ///
    /// Python can read half of a surrogate pair, which a Swift string cannot hold. It becomes U+FFFD, and
    /// `replacedCharacters` is set.
    public init?(_ data: Data, replacedCharacters: inout Bool) {
        guard String(validating: data, as: UTF8.self) != nil else { return nil }
        var parser = Parser(bytes: Array(data))
        guard let value = parser.document() else { return nil }
        self = value
        replacedCharacters = parser.replacedCharacters
    }

    public init?(_ data: Data) {
        var ignored = false
        self.init(data, replacedCharacters: &ignored)
    }

    public init?(_ text: String) { self.init(Data(text.utf8)) }

    /// Integral values get no decimal point.
    static func number(_ value: Double) -> RawJSON { .number(numberText(value)) }

    static func numberText(_ value: Double) -> String { Int(exactly: value).map(String.init) ?? "\(value)" }

    public var members: [Member]? { if case .object(let members) = self { members } else { nil } }

    public subscript(key: String) -> RawJSON? {
        members?.last { $0.key.utf8.elementsEqual(key.utf8) }?.value
    }

    /// The value of a number. A finite literal too big for Double is infinite.
    public var double: Double? {
        guard case .number(let literal) = self else { return nil }
        return switch literal {
        case "NaN": .nan
        case "Infinity": .infinity
        case "-Infinity": -.infinity
        default: Double(literal)
        }
    }

    /// The value of a whole number. Nil also for one written with a decimal point or an exponent.
    var int: Int? { if case .number(let literal) = self { Int(literal) } else { nil } }

    var string: String? { if case .string(let value) = self { value } else { nil } }

    /// Compact ASCII text, members in order.
    public var text: String { write(sorted: false) }

    /// Compact ASCII text, members sorted by key. Two values are the same JSON if this is equal.
    public var canonical: String { write(sorted: true) }

    /// One line, spaced like Python's `json.dumps`, with characters beyond ASCII as they are. For people.
    var spacedText: String {
        switch self {
        case .null, .bool, .number: text
        case .string(let value): Self.quoted(value, escapesNonASCII: false)
        case .array(let values): "[" + values.map(\.spacedText).joined(separator: ", ") + "]"
        case .object(let members):
            "{" + members.map { "\(Self.quoted($0.key, escapesNonASCII: false)): \($0.value.spacedText)" }
                .joined(separator: ", ") + "}"
        }
    }

    private func write(sorted: Bool) -> String {
        switch self {
        case .null: return "null"
        case .bool(let value): return value ? "true" : "false"
        case .number(let literal): return literal
        case .string(let value): return Self.quoted(value)
        case .array(let values): return "[" + values.map { $0.write(sorted: sorted) }.joined(separator: ",") + "]"
        case .object(let members):
            var pairs = members.map { (Self.quoted($0.key), $0.value.write(sorted: sorted)) }
            if sorted { pairs.sort { $0.0 < $1.0 } }
            return "{" + pairs.map { $0 + ":" + $1 }.joined(separator: ",") + "}"
        }
    }

    /// As Python's json.dumps writes a string, with ensure_ascii or without.
    private static func quoted(_ text: String, escapesNonASCII: Bool = true) -> String {
        if !escapesNonASCII {
            // Runs of plain characters stay; only quotes, backslashes and control characters are escaped.
            return "\"" + text.unicodeScalars.map { scalar in
                scalar.value >= 0x7F ? String(scalar) : String(quoted(String(scalar)).dropFirst().dropLast())
            }.joined() + "\""
        }
        var result = "\""
        for unit in text.utf16 {
            switch unit {
            case 0x22: result += "\\\""
            case 0x5C: result += "\\\\"
            case 0x08: result += "\\b"
            case 0x09: result += "\\t"
            case 0x0A: result += "\\n"
            case 0x0C: result += "\\f"
            case 0x0D: result += "\\r"
            case 0x20...0x7E: result.unicodeScalars.append(Unicode.Scalar(UInt8(unit)))
            default:
                let hex = String(unit, radix: 16)
                result += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
            }
        }
        return result + "\""
    }

    /// Python's ==, by which 143 equals 143.0 and true equals 1. A NaN equals a NaN, as it does for two
    /// values from one json.loads call.
    func pythonEquals(_ other: RawJSON) -> Bool {
        func number(_ value: RawJSON) -> Double? {
            if case .bool(let flag) = value { flag ? 1 : 0 } else { value.double }
        }
        switch (self, other) {
        case (.null, .null): return true
        case (.string(let a), .string(let b)): return a.utf8.elementsEqual(b.utf8)
        case (.array(let a), .array(let b)):
            return a.count == b.count && zip(a, b).allSatisfy { $0.pythonEquals($1) }
        case (.object(let a), .object(let b)):
            return a.count == b.count && a.allSatisfy { member in
                other[member.key].map { member.value.pythonEquals($0) } ?? false
            }
        default:
            guard let a = number(self), let b = number(other) else { return false }
            return a == b || (a.isNaN && b.isNaN)
        }
    }
}

extension RawJSON: Hashable {
    public static func == (a: RawJSON, b: RawJSON) -> Bool { a.text == b.text }
    public func hash(into hasher: inout Hasher) { hasher.combine(text) }
}

extension RawJSON: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let value = RawJSON(Data(try container.decode(String.self).utf8)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not JSON text")
        }
        self = value
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
}

/// A recursive-descent parser with the rules of Python's json.loads. Every method returns nil on an error.
private struct Parser {
    let bytes: [UInt8]
    var position = 0
    var replacedCharacters = false

    init(bytes: [UInt8]) { self.bytes = bytes }

    private var next: UInt8? { position < bytes.count ? bytes[position] : nil }

    private mutating func skipSpace() {
        while let byte = next, [0x20, 0x09, 0x0A, 0x0D].contains(byte) { position += 1 }
    }

    private mutating func take(_ text: StaticString) -> Bool {
        let wanted = UnsafeBufferPointer(start: text.utf8Start, count: text.utf8CodeUnitCount)
        guard bytes[position...].starts(with: wanted) else { return false }
        position += wanted.count
        return true
    }

    mutating func document() -> RawJSON? {
        skipSpace()
        guard let value = value(depth: 0) else { return nil }
        skipSpace()
        return next == nil ? value : nil
    }

    private mutating func value(depth: Int) -> RawJSON? {
        guard depth <= 200, let byte = next else { return nil }
        switch byte {
        case UInt8(ascii: "\""): return string().map(RawJSON.string)
        case UInt8(ascii: "["): return array(depth: depth)
        case UInt8(ascii: "{"): return object(depth: depth)
        default: break
        }
        if take("null") { return .null }
        if take("true") { return .bool(true) }
        if take("false") { return .bool(false) }
        for literal: StaticString in ["NaN", "Infinity", "-Infinity"] where take(literal) {
            return .number(literal.description)
        }
        return number()
    }

    private mutating func array(depth: Int) -> RawJSON? {
        position += 1
        skipSpace()
        if take("]") { return .array([]) }
        var values: [RawJSON] = []
        while true {
            skipSpace()
            guard let value = value(depth: depth + 1) else { return nil }
            values.append(value)
            skipSpace()
            if take("]") { return .array(values) }
            guard take(",") else { return nil }
        }
    }

    private mutating func object(depth: Int) -> RawJSON? {
        position += 1
        skipSpace()
        if take("}") { return .object([]) }
        var members: [RawJSON.Member] = []
        // By bytes, because Swift takes two spellings of an accented letter as the same key.
        var indexes: [[UInt8]: Int] = [:]
        while true {
            skipSpace()
            guard next == UInt8(ascii: "\""), let key = string() else { return nil }
            skipSpace()
            guard take(":") else { return nil }
            skipSpace()
            guard let value = value(depth: depth + 1) else { return nil }
            let member = RawJSON.Member(key: key, value: value)
            if let index = indexes[Array(key.utf8)] {
                members[index] = member
            } else {
                indexes[Array(key.utf8)] = members.count
                members.append(member)
            }
            skipSpace()
            if take("}") { return .object(members) }
            guard take(",") else { return nil }
        }
    }

    private mutating func digits() -> Bool {
        let start = position
        while let byte = next, (0x30...0x39).contains(byte) { position += 1 }
        return position > start
    }

    private mutating func number() -> RawJSON? {
        let start = position
        _ = take("-")
        if !take("0") { guard digits() else { return nil } }
        var end = position
        if take("."), digits() { end = position }
        position = end
        if take("e") || take("E") {
            _ = take("+") || take("-")
            if digits() { end = position }
        }
        position = end
        return .number(String(decoding: bytes[start..<end], as: UTF8.self))
    }

    private mutating func string() -> String? {
        position += 1
        var units: [UInt16] = []
        var plain = position
        func copyPlain(to end: Int) -> String.UTF16View {
            String(decoding: bytes[plain..<end], as: UTF8.self).utf16
        }
        while let byte = next {
            switch byte {
            case UInt8(ascii: "\""):
                units += copyPlain(to: position)
                position += 1
                let result = String(decoding: units, as: UTF16.self)
                if String(validating: units, as: UTF16.self) == nil { replacedCharacters = true }
                return result
            case UInt8(ascii: "\\"):
                units += copyPlain(to: position)
                position += 1
                guard let unit = escape() else { return nil }
                units.append(unit)
                plain = position
            case ..<0x20:
                return nil
            default:
                position += 1
            }
        }
        return nil
    }

    private mutating func escape() -> UInt16? {
        guard let byte = next else { return nil }
        position += 1
        switch byte {
        case UInt8(ascii: "\""), UInt8(ascii: "\\"), UInt8(ascii: "/"): return UInt16(byte)
        case UInt8(ascii: "b"): return 0x08
        case UInt8(ascii: "f"): return 0x0C
        case UInt8(ascii: "n"): return 0x0A
        case UInt8(ascii: "r"): return 0x0D
        case UInt8(ascii: "t"): return 0x09
        case UInt8(ascii: "u"):
            guard position + 4 <= bytes.count else { return nil }
            var unit: UInt16 = 0
            for byte in bytes[position..<position + 4] {
                guard let digit = Character(Unicode.Scalar(byte)).hexDigitValue else { return nil }
                unit = unit * 16 + UInt16(digit)
            }
            position += 4
            return unit
        default: return nil
        }
    }
}
