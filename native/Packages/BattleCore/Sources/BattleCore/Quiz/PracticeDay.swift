import Foundation

/// A calendar day where the user is, without a time or a time zone. Days are compared and stored as such, so a flight or
/// a change to summer time moves nothing that is due.
public struct PracticeDay: Hashable, Comparable, Sendable {
    /// Days since 1970-01-01.
    private let number: Int

    private init(number: Int) { self.number = number }

    /// The day of a moment in the calendar's time zone. Always a Gregorian day, whichever calendar the phone uses.
    public init(_ date: Date, in calendar: Calendar) {
        let day = Self.gregorian(calendar.timeZone).dateComponents([.year, .month, .day], from: date)
        number = Self.number(of: day)!
    }

    /// Nil unless it is a real day written like "2026-12-30".
    public init?(_ text: String) {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
        guard text.utf8.count == 10, parts.count == 3, let year = parts[0], let month = parts[1], let day = parts[2],
              let number = Self.number(of: DateComponents(year: year, month: month, day: day)) else { return nil }
        self.number = number
        guard self.text == text else { return nil }
    }

    /// "2026-12-30"
    public var text: String {
        let day = Self.gregorian(.gmt).dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: Double(number) * 86400))
        func padded(_ value: Int?, _ length: Int) -> String {
            let digits = String(value!)
            return String(repeating: "0", count: max(length - digits.count, 0)) + digits
        }
        return [padded(day.year, 4), padded(day.month, 2), padded(day.day, 2)].joined(separator: "-")
    }

    public func adding(_ days: Int) -> PracticeDay { PracticeDay(number: number + days) }
    /// Negative if this day is the earlier one.
    public func days(since other: PracticeDay) -> Int { number - other.number }

    public static func < (a: PracticeDay, b: PracticeDay) -> Bool { a.number < b.number }

    private static func gregorian(_ zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    private static func number(of day: DateComponents) -> Int? {
        gregorian(.gmt).date(from: day).map { Int(($0.timeIntervalSince1970 / 86400).rounded(.down)) }
    }
}

extension PracticeDay: Codable {
    public init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer(), text = try value.decode(String.self)
        guard let day = PracticeDay(text) else { throw DecodingError.dataCorruptedError(in: value, debugDescription: "Not a day: \(text)") }
        self = day
    }

    public func encode(to encoder: any Encoder) throws {
        var value = encoder.singleValueContainer()
        try value.encode(text)
    }
}
