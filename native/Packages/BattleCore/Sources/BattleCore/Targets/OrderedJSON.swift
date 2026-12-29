/// JSON as it was written: object members keep their order and numbers keep their spelling.
///
/// Foundation's decoders lose both, and give up on the whole document at the first surprise. Targets are
/// shown in the order they were saved, and a saved target that cannot be read must survive being saved again.
public enum OrderedJSON: Hashable, Sendable {
    public struct Member: Hashable, Sendable {
        public let key: String
        public let value: OrderedJSON

        public init(key: String, value: OrderedJSON) {
            self.key = key
            self.value = value
        }
    }

    case null
    case bool(Bool)
    /// The literal, such as `145.10`; also `NaN`, `Infinity` and `-Infinity`, as in Python.
    case number(String)
    case string(String)
    case array([OrderedJSON])
    /// No key occurs twice: the last value wins, in the place of the first.
    case object([Member])

    /// Accepts what Python's `json.loads` accepts, except nesting over 200 levels. An unpaired surrogate
    /// escape, which a Swift string cannot hold, becomes U+FFFD.
    public init?(_ text: String) {
        var parser = Parser(bytes: Array(text.utf8))
        guard let value = parser.document() else { return nil }
        self = value
    }

    /// The members of an object, else nil.
    public var members: [Member]? {
        if case .object(let members) = self { members } else { nil }
    }

    /// The value of an object's member, else nil.
    public subscript(key: String) -> OrderedJSON? { members?.first { $0.key == key }?.value }

    /// One line, spaced like Python's `json.dumps`. Characters beyond ASCII are not escaped.
    public var text: String {
        switch self {
        case .null: "null"
        case .bool(let value): value ? "true" : "false"
        case .number(let literal): literal
        case .string(let value): Self.quoted(value)
        case .array(let values): "[" + values.map(\.text).joined(separator: ", ") + "]"
        case .object(let members):
            "{" + members.map { "\(Self.quoted($0.key)): \($0.value.text)" }.joined(separator: ", ") + "}"
        }
    }

    /// Integral values get no decimal point.
    static func number(_ value: Double) -> OrderedJSON { .number(numberText(value)) }

    static func numberText(_ value: Double) -> String {
        Int(exactly: value).map(String.init) ?? "\(value)"
    }

    var stringValue: String? {
        if case .string(let value) = self { value } else { nil }
    }

    var doubleValue: Double? {
        if case .number(let literal) = self { Double(literal) } else { nil }
    }

    /// Nil also for a number written with a decimal point or an exponent.
    var intValue: Int? {
        if case .number(let literal) = self { Int(literal) } else { nil }
    }

    private static func quoted(_ text: String) -> String {
        var result = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": result += "\\\""
            case "\\": result += "\\\\"
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            case "\0"..<" ":
                let hex = String(scalar.value, radix: 16)
                result += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result + "\""
    }
}

private struct Parser {
    let bytes: [UInt8]
    var position = 0

    init(bytes: [UInt8]) { self.bytes = bytes }

    mutating func document() -> OrderedJSON? {
        guard let value = value(depth: 0) else { return nil }
        skipSpace()
        return position == bytes.count ? value : nil
    }

    private var next: UInt8? { position < bytes.count ? bytes[position] : nil }

    private mutating func take(_ character: Unicode.Scalar) -> Bool {
        guard next == UInt8(ascii: character) else { return false }
        position += 1
        return true
    }

    private mutating func take(word: String) -> Bool {
        guard bytes[position...].starts(with: word.utf8) else { return false }
        position += word.utf8.count
        return true
    }

    private mutating func skipSpace() {
        while let byte = next, [0x20, 0x09, 0x0A, 0x0D].contains(byte) { position += 1 }
    }

    private mutating func value(depth: Int) -> OrderedJSON? {
        guard depth < 200 else { return nil }
        skipSpace()
        switch next {
        case UInt8(ascii: "{"): return object(depth: depth)
        case UInt8(ascii: "["): return array(depth: depth)
        case UInt8(ascii: "\""): return string().map(OrderedJSON.string)
        default: break
        }
        if take(word: "null") { return .null }
        if take(word: "true") { return .bool(true) }
        if take(word: "false") { return .bool(false) }
        for literal in ["NaN", "Infinity", "-Infinity"] where take(word: literal) { return .number(literal) }
        return number()
    }

    private mutating func object(depth: Int) -> OrderedJSON? {
        position += 1
        var members: [OrderedJSON.Member] = []
        // By bytes, because Swift's == would merge keys that differ only in Unicode normalization.
        var places: [[UInt8]: Int] = [:]
        skipSpace()
        if take("}") { return .object([]) }
        while true {
            skipSpace()
            guard next == UInt8(ascii: "\""), let key = string() else { return nil }
            skipSpace()
            guard take(":"), let value = value(depth: depth + 1) else { return nil }
            let member = OrderedJSON.Member(key: key, value: value)
            if let place = places[Array(key.utf8)] {
                members[place] = member
            } else {
                places[Array(key.utf8)] = members.count
                members.append(member)
            }
            skipSpace()
            if take("}") { return .object(members) }
            guard take(",") else { return nil }
        }
    }

    private mutating func array(depth: Int) -> OrderedJSON? {
        position += 1
        var values: [OrderedJSON] = []
        skipSpace()
        if take("]") { return .array([]) }
        while true {
            guard let value = value(depth: depth + 1) else { return nil }
            values.append(value)
            skipSpace()
            if take("]") { return .array(values) }
            guard take(",") else { return nil }
        }
    }

    private mutating func digits() -> Bool {
        let start = position
        while let byte = next, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) { position += 1 }
        return position > start
    }

    private mutating func number() -> OrderedJSON? {
        let start = position
        _ = take("-")
        if !take("0") { guard digits() else { return nil } }
        if take(".") { guard digits() else { return nil } }
        if take("e") || take("E") {
            if !take("+") { _ = take("-") }
            guard digits() else { return nil }
        }
        return .number(String(decoding: bytes[start..<position], as: UTF8.self))
    }

    private mutating func string() -> String? {
        position += 1
        var utf8: [UInt8] = []
        while let byte = next {
            position += 1
            switch byte {
            case UInt8(ascii: "\""): return String(decoding: utf8, as: UTF8.self)
            case 0..<0x20: return nil
            case UInt8(ascii: "\\"):
                guard let scalar = escape() else { return nil }
                utf8 += Array(String(scalar).utf8)
            default: utf8.append(byte)
            }
        }
        return nil
    }

    private mutating func escape() -> Unicode.Scalar? {
        guard let byte = next else { return nil }
        position += 1
        switch byte {
        case UInt8(ascii: "\""), UInt8(ascii: "\\"), UInt8(ascii: "/"): return Unicode.Scalar(byte)
        case UInt8(ascii: "b"): return "\u{8}"
        case UInt8(ascii: "f"): return "\u{C}"
        case UInt8(ascii: "n"): return "\n"
        case UInt8(ascii: "r"): return "\r"
        case UInt8(ascii: "t"): return "\t"
        case UInt8(ascii: "u"): break
        default: return nil
        }
        guard let unit = hexUnit() else { return nil }
        if (0xD800...0xDBFF).contains(unit) {
            let start = position
            if take(word: "\\u") {
                guard let low = hexUnit() else { return nil }
                if (0xDC00...0xDFFF).contains(low) {
                    return Unicode.Scalar(0x10000 + (unit - 0xD800) << 10 + (low - 0xDC00))
                }
            }
            position = start
        }
        return Unicode.Scalar(unit) ?? "\u{FFFD}"
    }

    private mutating func hexUnit() -> UInt32? {
        guard position + 4 <= bytes.count else { return nil }
        let digits = bytes[position..<position + 4]
        guard digits.allSatisfy({ Character(Unicode.Scalar($0)).isHexDigit }) else { return nil }
        position += 4
        return UInt32(String(decoding: digits, as: UTF8.self), radix: 16)
    }
}
