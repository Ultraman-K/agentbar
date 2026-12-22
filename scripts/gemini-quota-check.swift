import Foundation

@main struct Check {
    static func main() async throws {
        let json = """
        {"status":"SUCCESS","command":{"data":{"groups":[
          {"buckets":[{"id":"other-weekly","remaining_fraction":0}]},
          {"buckets":[{"id":"gemini-weekly","remaining_fraction":0.951457,"reset_time":"2026-12-28T01:56:12Z"},
                      {"id":"gemini-5h","remaining_fraction":1,"reset_time":"2026-12-22T07:02:16Z"}]}
        ]}}}
        """
        let raw = try GeminiQuotaProvider.parse(Data(json.utf8))
        let snapshot = QuotaNormalizer.normalize(raw, source: .gemini)
        let display = QuotaPresentation.make(snapshot: snapshot)
        precondition(display.cards.map(\.remainingPercent) == [100, 95])
        let reset = try Date("2026-12-22T07:02:16Z", strategy: .iso8601)
        precondition(snapshot.fiveHour?.resetsAt == reset)
        for invalid in [json.replacingOccurrences(of: "SUCCESS", with: "ERROR"),
                        json.replacingOccurrences(of: "0.951457", with: "1.5"),
                        json.replacingOccurrences(of: "gemini-", with: "other-")] {
            precondition((try? GeminiQuotaProvider.parse(Data(invalid.utf8))) == nil)
        }
        let old = Data(#"{"showCodexRing":true,"showCodexQuota":true,"showDeepSeekBalance":true}"#.utf8)
        var preferences = try JSONDecoder().decode(StatusBarPreferences.self, from: old)
        precondition(preferences.showGeminiRing && preferences.showGeminiQuota)
        preferences.showGeminiRing = false
        let restored = try JSONDecoder().decode(StatusBarPreferences.self, from: JSONEncoder().encode(preferences))
        precondition(restored == preferences && restored.showCodexRing)
        print("Gemini checks passed")
        if CommandLine.arguments.contains("--live") {
            guard let provider = GeminiQuotaProvider() else { throw RateLimitProviderError.noQuotaData }
            let live = try await provider.fetch()
            let result = QuotaPresentation.make(snapshot: QuotaNormalizer.normalize(live, source: .gemini))
            print(result.tooltip)
        }
    }
}
