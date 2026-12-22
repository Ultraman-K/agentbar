import Foundation

@main struct Check {
    static func main() throws {
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        for (seconds, expected) in [(547200, "6d8h"), (86400, "1d0h"), (86399, "23:59"),
                                    (14880, "4:08"), (60, "0:01"), (59, "<1m"), (0, "↻"), (-60, "↻")] {
            precondition(MenuMetrics.countdown(to: now.addingTimeInterval(Double(seconds)), now: now) == expected)
        }
        precondition(MenuMetrics.countdown(to: nil, now: now) == "--")

        var usage = WorkBuddyDailyUsage()
        usage.record(used: 20, at: now)
        usage.record(used: 152, at: now)
        func detail(_ seconds: TimeInterval) -> (String, QuotaAlert) {
            let expiry = WorkBuddyExpiry(at: now.addingTimeInterval(seconds), amount: 500)
            return MenuMetrics.workBuddyDetail(usage: usage, expiry: expiry, now: now)
        }
        precondition(detail(72 * 3600 + 1) == ("↓ 132", .unknown))
        precondition(detail(72 * 3600) == ("⚠︎ 500/3d", .warning))
        precondition(detail(24 * 3600 + 1) == ("⚠︎ 500/2d", .warning))
        precondition(detail(24 * 3600) == ("⚠︎ 500/24h", .danger))
        precondition(detail(61) == ("⚠︎ 500/2m", .danger))
        precondition(detail(0) == ("↓ 132", .unknown))
        precondition(MenuMetrics.workBuddyDetail(usage: usage, expiry: nil, now: now.addingTimeInterval(86400)).text == "↓ --")

        let old = Data(#"{"showCodexRing":false,"showCodexQuota":false,"showGeminiQuota":true}"#.utf8)
        var prefs = try JSONDecoder().decode(StatusBarPreferences.self, from: old)
        precondition(!prefs.showCodexCountdown && prefs.showGeminiCountdown && prefs.showWorkBuddyDetail)
        prefs.showWorkBuddyDetail = false
        prefs.showCodexCountdown = true
        prefs.showGeminiCountdown = false
        let restored = try JSONDecoder().decode(StatusBarPreferences.self, from: JSONEncoder().encode(prefs))
        precondition(restored == prefs)
        print("Menu metrics checks passed")
    }
}
