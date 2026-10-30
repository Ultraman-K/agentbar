import Foundation

/// Local estimates from consecutive successful readings of a credit window.
public struct WorkBuddyDailyUsage: Codable, Equatable, Sendable {
    public private(set) var since: Date?
    public private(set) var previousUsed: Decimal?
    public private(set) var day: String?
    public private(set) var usedToday: Decimal = 0

    public init() {}

    public func today(at date: Date = Date(), calendar: Calendar = .current) -> Decimal? {
        day == Self.dayKey(date, calendar: calendar) ? usedToday : nil
    }

    private static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    public mutating func record(used: Decimal, at date: Date, calendar: Calendar = .current) {
        let currentDay = Self.dayKey(date, calendar: calendar)
        if day != currentDay {
            day = currentDay
            usedToday = 0
        }
        if since == nil { since = date }
        if let previousUsed, used >= previousUsed { usedToday += used - previousUsed }
        previousUsed = used
    }
}
