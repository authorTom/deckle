import Foundation

/// Dates as Deckle writes them: local "YYYY-MM-DD" strings, which compare
/// correctly as text and never shift with the time zone. Mirrors
/// `src/tasks/dates.ts`.
public enum Days {
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }

    public static func string(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    public static func today() -> String { string(Date()) }

    public static func isDay(_ s: String) -> Bool {
        let parts = s.split(separator: "-", omittingEmptySubsequences: false)
        return parts.map(\.count) == [4, 2, 2] && parts.allSatisfy { $0.allSatisfy { $0.isASCII && $0.isNumber } }
    }

    public static func date(_ s: String) -> Date? {
        guard isDay(s) else { return nil }
        let n = s.split(separator: "-").compactMap { Int($0) }
        return calendar.date(from: DateComponents(year: n[0], month: n[1], day: n[2]))
    }

    public static func adding(_ days: Int, to day: String) -> String {
        guard let d = date(day), let next = calendar.date(byAdding: .day, value: days, to: d) else { return day }
        return string(next)
    }

    /// Adds months keeping the day, clamped to the end of a shorter month.
    static func adding(months: Int, to day: String) -> String {
        guard let d = date(day), let next = calendar.date(byAdding: .month, value: months, to: d) else { return day }
        return string(next)
    }

    /// The next due date after completing a repeating task: always in the
    /// future, so an overdue daily task lands on tomorrow rather than on a
    /// backlog of missed days.
    public static func next(after due: String, _ repeats: Recurrence, today: String = Days.today()) -> String {
        guard date(due) != nil else { return due }
        let n = max(1, repeats.interval)
        var next = due
        repeat {
            switch repeats.frequency {
            case .daily: next = adding(n, to: next)
            case .weekly: next = adding(7 * n, to: next)
            case .monthly: next = adding(months: n, to: next)
            case .yearly: next = adding(months: 12 * n, to: next)
            }
        } while next <= today
        return next
    }

    /// "Today", "Tomorrow", "Yesterday", or "Fri 11 Jul", with the year when it isn't this one.
    public static func heading(_ day: String, today: String = Days.today(), locale: Locale = .current) -> String {
        if day == today { return "Today" }
        if day == adding(1, to: today) { return "Tomorrow" }
        if day == adding(-1, to: today) { return "Yesterday" }
        guard let d = date(day) else { return day }
        let f = DateFormatter()
        f.locale = locale
        f.setLocalizedDateFormatFromTemplate(day.prefix(4) == today.prefix(4) ? "EEEdMMM" : "EEEdMMMy")
        return f.string(from: d)
    }

    /// "2026-11-19 14:02", as a run log line is stamped.
    static func stamp(_ date: Date) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%@ %02d:%02d", string(date), c.hour!, c.minute!)
    }
}

public struct Recurrence: Equatable, Hashable, Sendable {
    public enum Frequency: String, CaseIterable, Sendable { case daily, weekly, monthly, yearly }
    public var frequency: Frequency
    public var interval: Int

    public init(_ frequency: Frequency, every interval: Int = 1) {
        self.frequency = frequency
        self.interval = interval
    }

    public var label: String {
        let unit = ["daily": "day", "weekly": "week", "monthly": "month", "yearly": "year"][frequency.rawValue]!
        return interval == 1 ? "Every \(unit)" : "Every \(interval) \(unit)s"
    }
}
