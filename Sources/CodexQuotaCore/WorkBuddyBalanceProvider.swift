import Foundation

public struct WorkBuddyBalanceSnapshot: Codable, Equatable, Sendable {
    public let remaining: Decimal
    public let total: Decimal
    public let used: Decimal
    public let updatedAt: Date
    public let packageCodes: [String]

    public var remainingPercent: Int? {
        guard total > 0, remaining >= 0, remaining <= total else { return nil }
        var percentage = remaining * 100 / total
        var rounded = Decimal()
        NSDecimalRound(&rounded, &percentage, 0, .down)
        return NSDecimalNumber(decimal: rounded).intValue
    }
}

public enum WorkBuddyBalanceError: Error, Equatable {
    case invalidResponse
    case unauthorized
    case server(Int)
    case business(Int)
}

public struct WorkBuddyBalanceProvider: Sendable {
    private let client: any DeepSeekHTTPClient

    public init(client: any DeepSeekHTTPClient = URLSessionDeepSeekHTTPClient()) {
        self.client = client
    }

    public func fetch(credentials: WorkBuddyCredentials) async throws -> WorkBuddyBalanceSnapshot {
        var request = URLRequest(url: URL(string: "https://copilot.tencent.com/billing/meter/get-user-resource-summary")!, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.httpBody = Data("{}".utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("WorkBuddy/5.9.3", forHTTPHeaderField: "User-Agent")
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(credentials.userID, forHTTPHeaderField: "X-User-Id")
        request.setValue((credentials.domain?.isEmpty == false ? credentials.domain! : "copilot.tencent.com"), forHTTPHeaderField: "X-Domain")
        request.setValue("SaaS", forHTTPHeaderField: "X-Product")
        request.setValue("WorkBuddy", forHTTPHeaderField: "X-IDE-Type")
        let (data, response) = try await client.data(for: request)
        if response.statusCode == 401 { throw WorkBuddyBalanceError.unauthorized }
        guard (200..<300).contains(response.statusCode) else { throw WorkBuddyBalanceError.server(response.statusCode) }
        let envelope: Response
        do { envelope = try JSONDecoder().decode(Response.self, from: data) }
        catch { throw WorkBuddyBalanceError.invalidResponse }
        guard envelope.code == 0 else { throw WorkBuddyBalanceError.business(envelope.code) }
        guard let packages = envelope.data?.packages, !packages.isEmpty else { throw WorkBuddyBalanceError.invalidResponse }
        var remaining: Decimal = 0
        var total: Decimal = 0
        var used: Decimal = 0
        var codes: [String] = []
        for package in packages {
            guard let r = package.remaining?.value, let t = package.total?.value, let u = package.used?.value,
                  r >= 0, t >= 0, u >= 0 else { throw WorkBuddyBalanceError.invalidResponse }
            guard let code = package.code, !code.isEmpty else { throw WorkBuddyBalanceError.invalidResponse }
            codes.append(code)
            remaining += r
            total += t
            used += u
        }
        return .init(remaining: remaining, total: total, used: used, updatedAt: Date(), packageCodes: codes)
    }
}

private struct Response: Decodable {
    let code: Int
    let data: Payload?
}
private struct Payload: Decodable {
    let packages: [Package]?
    enum CodingKeys: String, CodingKey { case packages = "Packages" }
}
private struct Package: Decodable {
    let code: String?
    let remaining: WireDecimal?
    let total: WireDecimal?
    let used: WireDecimal?
    enum CodingKeys: String, CodingKey {
        case code = "PackageCode"
        case remaining = "CycleRemainCapacity"
        case total = "CycleTotalCapacity"
        case used = "CycleUsedCapacity"
    }
}
private struct WireDecimal: Decodable {
    let value: Decimal
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let string = try? container.decode(String.self),
           let number = Decimal(string: string, locale: Locale(identifier: "en_US_POSIX")) {
            value = number
        } else {
            value = try container.decode(Decimal.self)
        }
    }
}
