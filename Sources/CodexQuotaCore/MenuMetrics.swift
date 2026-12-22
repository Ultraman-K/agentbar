import Foundation

public enum MenuMetrics {
    public static func countdown(to reset: Date?, now: Date = .now) -> String {
        guard let reset else { return "--" }
        let seconds = reset.timeIntervalSince(now)
        guard seconds > 0 else { return "↻" }
        let minutes = Int(seconds / 60)
        if minutes < 1 { return "<1m" }
        let hours = minutes / 60
        if hours >= 24 { return String(format: "%dd\u{2009}%02dh", hours / 24, hours % 24) }
        return String(format: "%dh\u{2009}%02dm", hours, minutes % 60)
    }

    public static func workBuddyDetail(usage: WorkBuddyDailyUsage?, expiry: WorkBuddyExpiry?, now: Date = .now) -> (text: String, alert: QuotaAlert) {
        let format = Decimal.FormatStyle.number.precision(.fractionLength(0...2))
        if let expiry {
            let seconds = expiry.at.timeIntervalSince(now)
            if seconds > 0 && seconds <= 72 * 3600 {
                let time: String
                if seconds > 86400 { time = "\(Int(ceil(seconds / 86400)))d" }
                else if seconds >= 3600 { time = "\(Int(ceil(seconds / 3600)))h" }
                else { time = "\(Int(ceil(seconds / 60)))m" }
                return ("⚠︎ \(expiry.amount.formatted(format))/\(time)", seconds <= 86400 ? .danger : .warning)
            }
        }
        return ("↓ " + (usage?.today(at: now)?.formatted(format) ?? "--"), .unknown)
    }
}
