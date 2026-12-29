// Python's str.strip(), int() and float(), whose accepted spellings differ from Swift's.

/// str.strip() removes Unicode White_Space plus the four control characters U+001C to U+001F.
func pythonStrip(_ text: String, controls: Bool = true) -> String {
    func isSpace(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isWhitespace || (controls && (0x1C...0x1F).contains(scalar.value))
    }
    let scalars = text.unicodeScalars
    guard let first = scalars.firstIndex(where: { !isSpace($0) }),
          let last = scalars.lastIndex(where: { !isSpace($0) }) else { return "" }
    return String(scalars[first...last])
}

/// Nil where int() would raise, and also for values that do not fit in Int.
func pythonInt(_ text: String) -> Int? {
    guard let number = normalizedNumber(text), number.wholeMatch(of: /[+-]?[0-9]+/) != nil else { return nil }
    return Int(number)
}

/// Nil where float() would raise.
func pythonFloat(_ text: String) -> Double? {
    guard let number = normalizedNumber(text) else { return nil }
    // Double() alone would also take hexadecimal and "nan(...)".
    let decimal = /[+-]?([0-9]+\.?[0-9]*|\.[0-9]+)([eE][+-]?[0-9]+)?/
    let special = /[+-]?(inf|infinity|nan)/.ignoresCase()
    guard number.wholeMatch(of: decimal) != nil || number.wholeMatch(of: special) != nil else { return nil }
    return Double(number)
}

/// Strips whitespace, turns any script's decimal digits into 0-9, and removes underscores between
/// digits. Nil if an underscore is anywhere else.
private func normalizedNumber(_ text: String) -> String? {
    var result = ""
    var previousIsDigit = false
    var pendingUnderscore = false
    // Unlike strip(), int() and float() do not accept the control characters as whitespace.
    for scalar in pythonStrip(text, controls: false).unicodeScalars {
        if scalar == "_" {
            guard previousIsDigit else { return nil }
            previousIsDigit = false
            pendingUnderscore = true
            continue
        }
        let properties = scalar.properties
        let digit = properties.numericType == .decimal ? properties.numericValue.map { Int($0) } : nil
        if pendingUnderscore, digit == nil { return nil }
        pendingUnderscore = false
        previousIsDigit = digit != nil
        if let digit { result += String(digit) } else { result.unicodeScalars.append(scalar) }
    }
    return pendingUnderscore ? nil : result
}
