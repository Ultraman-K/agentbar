import Foundation

public struct WorkBuddyExpiry: Codable, Equatable, Sendable {
    public let at: Date
    public let amount: Decimal

    public func display(now: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        let date = formatter.string(from: at)
        let value = NSDecimalNumber(decimal: amount).doubleValue.formatted(.number.precision(.fractionLength(0...2)))
        let interval = at.timeIntervalSince(now)
        guard interval > 0 else { return "\(value) 积分已于 \(date) 过期" }
        let days = Int(ceil(interval / 86_400))
        return "\(value) 积分将于 \(date) 过期 · \(days) 天后"
    }
}

public struct WorkBuddyExpiryProvider: Sendable {
    private let client: any DeepSeekHTTPClient
    private static let paidCodes = ["TCACA_code_002_AkiJS3ZHF5", "TCACA_code_005_maRGyrHhw1", "TCACA_code_003_FAnt7lcmRT", "TCACA_code_023_4xbGhMrE6q", "TCACA_code_026_BaESVICNoi", "TCACA_code_027_0FCGVA6vSa", "TCACA_code_009_0XmEQc2xOf", "TCACA_code_038_OhvqZtiPKr", "TCACA_code_036_lupO5WgNdG"]
    private static let freeCodes = ["TCACA_code_001_PqouKr6QWV", "TCACA_code_008_cfWoLwvjU4", "TCACA_code_035_ArVxJcGDsm", "TCACA_code_006_DbXS0lrypC", "TCACA_code_039_KRcQj7wUat", "TCACA_code_040_mi9rCYg46x", "TCACA_code_007_nzdH5h4Nl0", "TCACA_code_028_NtpWi0jzXs", "TCACA_code_037_WxOD3MpI2o", "TCACA_code_029_6wCGEWquYy", "TCACA_code_030_BjSt89qTvr"]
    private static let dailyCode = "TCACA_code_001_PqouKr6QWV"

    public init(client: any DeepSeekHTTPClient = URLSessionDeepSeekHTTPClient()) { self.client = client }

    public func fetch(credentials: WorkBuddyCredentials, packageCodes: [String], now: Date = Date()) async throws -> WorkBuddyExpiry? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        formatter.dateFormat = "yyyy-MM-dd"
        let day = formatter.string(from: now)
        let requests: [(String, [String: Any])] = [
            ("paid", ["PackageCodes": Self.paidCodes, "NeedRenewInfo": true]),
            ("free", ["PackageCodes": Self.freeCodes, "SlicePeriodStartTime": day + " 00:00:00", "SlicePeriodEndTime": day + " 23:59:59"])
        ]
        var result: WorkBuddyExpiry?
        for (kind, extra) in requests {
            for page in 1...10 {
                var body = extra
                body["PageNumber"] = page
                body["PageSize"] = 200
                body["Status"] = [0, 3]
                let url = URL(string: "https://copilot.tencent.com/billing/meter/get-user-resource-\(kind)-packages")!
                var request = URLRequest(url: url, timeoutInterval: 20)
                request.httpMethod = "POST"
                request.httpBody = try JSONSerialization.data(withJSONObject: body)
                for (key, value) in ["Content-Type": "application/json", "Accept": "application/json", "User-Agent": "WorkBuddy/5.9.3", "Authorization": "Bearer " + credentials.accessToken, "X-User-Id": credentials.userID, "X-Domain": (credentials.domain?.isEmpty == false ? credentials.domain! : "copilot.tencent.com"), "X-Product": "SaaS", "X-IDE-Type": "WorkBuddy"] { request.setValue(value, forHTTPHeaderField: key) }
                let (data, response) = try await client.data(for: request)
                if response.statusCode == 401 { throw WorkBuddyBalanceError.unauthorized }
                guard (200..<300).contains(response.statusCode) else { throw WorkBuddyBalanceError.server(response.statusCode) }
                let envelope: ExpiryResponse
                do { envelope = try JSONDecoder().decode(ExpiryResponse.self, from: data) }
                catch { throw WorkBuddyBalanceError.invalidResponse }
                guard envelope.code == 0 else { throw WorkBuddyBalanceError.business(envelope.code) }
                guard let payload = envelope.data, let accounts = payload.accounts else { throw WorkBuddyBalanceError.invalidResponse }
                for item in accounts {
                    guard let code = item.code else { throw WorkBuddyBalanceError.invalidResponse }
                    guard packageCodes.contains(code), code != Self.dailyCode else { continue }
                    guard let capacityType = item.capacityType else { throw WorkBuddyBalanceError.invalidResponse }
                    if capacityType == "4" { continue }
                    guard let left = item.preciseRemaining?.value ?? item.remaining?.value, left >= 0 else { throw WorkBuddyBalanceError.invalidResponse }
                    if left == 0 { continue }
                    guard let date = item.endDate else { throw WorkBuddyBalanceError.invalidResponse }
                    guard date > now else { continue }
                    if result == nil || date < result!.at { result = .init(at: date, amount: left) }
                    else if date == result!.at { result = .init(at: date, amount: result!.amount + left) }
                }
                if accounts.count < 200 { break }
                guard let totalCount = payload.totalCount else { throw WorkBuddyBalanceError.invalidResponse }
                if page * 200 >= totalCount { break }
                if page == 10 { throw WorkBuddyBalanceError.invalidResponse }
            }
        }
        return result
    }
}

private struct ExpiryResponse: Decodable { let code: Int; let data: ExpiryPayload? }
private struct ExpiryPayload: Decodable {
    let accounts: [ExpiryPackage]?
    let totalCount: Int?
    enum CodingKeys: String, CodingKey { case accounts = "Accounts", totalCount = "TotalCount" }
}
private struct ExpiryPackage: Decodable {
    let code: String?
    let capacityType: String?
    let preciseRemaining: ExpiryDecimal?
    let remaining: ExpiryDecimal?
    let deductionEndTime: Double?
    let expiredTime: String?
    let cycleEndTime: String?
    enum CodingKeys: String, CodingKey {
        case code = "PackageCode", capacityType = "CapacityType", preciseRemaining = "CycleCapacityRemainPrecise", remaining = "CycleCapacityRemain", deductionEndTime = "DeductionEndTime", expiredTime = "ExpiredTime", cycleEndTime = "CycleEndTime"
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = try c.decodeIfPresent(String.self, forKey: .code)
        if let type = try? c.decode(String.self, forKey: .capacityType) { capacityType = type }
        else if let type = try? c.decode(Int.self, forKey: .capacityType) { capacityType = String(type) }
        else { capacityType = nil }
        preciseRemaining = try c.decodeIfPresent(ExpiryDecimal.self, forKey: .preciseRemaining)
        remaining = try c.decodeIfPresent(ExpiryDecimal.self, forKey: .remaining)
        if let number = try? c.decode(Double.self, forKey: .deductionEndTime) { deductionEndTime = number }
        else if let string = try? c.decode(String.self, forKey: .deductionEndTime) { deductionEndTime = Double(string) }
        else { deductionEndTime = nil }
        expiredTime = try c.decodeIfPresent(String.self, forKey: .expiredTime)
        cycleEndTime = try c.decodeIfPresent(String.self, forKey: .cycleEndTime)
    }
    var endDate: Date? {
        if let ms = deductionEndTime, ms > 0 { return Date(timeIntervalSince1970: ms / 1000) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 8 * 3600)
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        for value in [expiredTime, cycleEndTime].compactMap({ $0 }) {
            if let date = formatter.date(from: value) ?? ISO8601DateFormatter().date(from: value) { return date }
        }
        return nil
    }
}
private struct ExpiryDecimal: Decodable {
    let value: Decimal
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self), let n = Decimal(string: s, locale: Locale(identifier: "en_US_POSIX")) { value = n }
        else { value = try c.decode(Decimal.self) }
    }
}
