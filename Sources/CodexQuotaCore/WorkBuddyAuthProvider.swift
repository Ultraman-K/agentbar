import Foundation

public struct WorkBuddyCredentials: Codable, Sendable {
    public var accessToken: String
    public var refreshToken: String?
    public var expiresAt: Date?
    public var refreshExpiresAt: Date?
    public var domain: String?
    public var userID: String
}

public struct WorkBuddyLoginRequest: Sendable {
    public let url: URL
    public let state: String
}

public enum WorkBuddyAuthError: Error, Equatable {
    case invalidResponse
    case server(status: Int, code: Int)
    case timeout
    case pending
    case noRefreshToken
}

public struct WorkBuddyAuthProvider: Sendable {
    private let client: any DeepSeekHTTPClient
    private let base = "https://copilot.tencent.com"

    public init(client: any DeepSeekHTTPClient = URLSessionDeepSeekHTTPClient()) {
        self.client = client
    }

    public func begin() async throws -> WorkBuddyLoginRequest {
        let data: LoginState = try await request("/v2/plugin/auth/state?platform=workbuddy", method: "POST", headers: [
            "X-No-Authorization": "true", "X-No-User-Id": "true",
            "X-No-Enterprise-Id": "true", "X-No-Department-Info": "true"
        ])
        guard !data.state.isEmpty, var components = URLComponents(string: data.authUrl),
              components.scheme?.lowercased() == "https", components.host != nil else { throw WorkBuddyAuthError.invalidResponse }
        var query = components.queryItems ?? []
        query.removeAll { $0.name == "version" || $0.name == "loginSessionId" }
        query += [URLQueryItem(name: "version", value: "2.0.0"), URLQueryItem(name: "loginSessionId", value: UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased())]
        components.queryItems = query
        guard let url = components.url else { throw WorkBuddyAuthError.invalidResponse }
        return .init(url: url, state: data.state)
    }

    public func finish(_ login: WorkBuddyLoginRequest, timeout: Duration = .seconds(300), pollInterval: Duration = .seconds(1)) async throws -> WorkBuddyCredentials {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        var query = URLComponents()
        query.queryItems = [URLQueryItem(name: "state", value: login.state)]
        guard let encoded = query.percentEncodedQuery else { throw WorkBuddyAuthError.invalidResponse }
        let token: Token = try await poll("/v2/plugin/auth/token?\(encoded)", retryCode: 11217, deadline: deadline, interval: pollInterval, ready: { !($0.accessToken ?? "").isEmpty })
        guard let access = token.accessToken, !access.isEmpty else { throw WorkBuddyAuthError.invalidResponse }
        let account: Account = try await poll("/v2/plugin/login/account?\(encoded)", headers: [
            "Authorization": "Bearer \(access)", "X-Domain": (token.domain?.isEmpty == false ? token.domain! : "copilot.tencent.com"),
            "X-No-User-Id": "true", "X-No-Enterprise-Id": "true"
        ], retryCode: 12151, deadline: deadline, interval: pollInterval, ready: { !($0.uid ?? "").isEmpty })
        guard let uid = account.uid, !uid.isEmpty else { throw WorkBuddyAuthError.invalidResponse }
        return .init(accessToken: access, refreshToken: token.refreshToken, expiresAt: token.expiration, refreshExpiresAt: token.refreshExpiration, domain: token.domain, userID: uid)
    }

    public func refresh(_ credentials: WorkBuddyCredentials) async throws -> WorkBuddyCredentials {
        guard let refreshToken = credentials.refreshToken, !refreshToken.isEmpty,
              credentials.refreshExpiresAt.map({ $0 > Date() }) ?? true else { throw WorkBuddyAuthError.noRefreshToken }
        let token: Token = try await request("/v2/plugin/auth/token/refresh", method: "POST", headers: [
            "X-Refresh-Token": refreshToken,
            "X-Auth-Refresh-Source": "plugin",
            "X-Domain": (credentials.domain?.isEmpty == false ? credentials.domain! : "copilot.tencent.com")
        ])
        guard let access = token.accessToken, !access.isEmpty else { throw WorkBuddyAuthError.invalidResponse }
        var result = credentials
        result.accessToken = access
        if let value = token.refreshToken, !value.isEmpty { result.refreshToken = value }
        if let value = token.expiration { result.expiresAt = value }
        if let value = token.refreshExpiration { result.refreshExpiresAt = value }
        if let value = token.domain, !value.isEmpty { result.domain = value }
        return result
    }

    private func poll<T: Decodable>(_ path: String, headers: [String: String] = [:], retryCode: Int, deadline: ContinuousClock.Instant, interval: Duration, ready: (T) -> Bool) async throws -> T {
        let clock = ContinuousClock()
        while clock.now < deadline {
            try Task.checkCancellation()
            do {
                let result: T = try await request(path, headers: headers)
                if ready(result) { return result }
                try await Task.sleep(for: interval)
            } catch WorkBuddyAuthError.pending {
                try await Task.sleep(for: interval)
            } catch WorkBuddyAuthError.server(let status, let code) where code == retryCode || status == 408 || status == 429 {
                try await Task.sleep(for: interval)
            }
        }
        throw WorkBuddyAuthError.timeout
    }

    private func request<T: Decodable>(_ path: String, method: String = "GET", headers: [String: String] = [:]) async throws -> T {
        guard let url = URL(string: base + path) else { throw WorkBuddyAuthError.invalidResponse }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("WorkBuddy/5.9.3", forHTTPHeaderField: "User-Agent")
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        if method == "POST" { request.httpBody = Data("{}".utf8) }
        let (body, response) = try await client.data(for: request)
        let status = (try? JSONDecoder().decode(ResponseStatus.self, from: body).code) ?? 0
        guard (200..<300).contains(response.statusCode), status == 0 else { throw WorkBuddyAuthError.server(status: response.statusCode, code: status) }
        let envelope = try JSONDecoder().decode(Envelope<T>.self, from: body)
        guard let result = envelope.data else { throw WorkBuddyAuthError.pending }
        return result
    }
}

private struct ResponseStatus: Decodable { let code: Int }
private struct Envelope<T: Decodable>: Decodable { let code: Int; let data: T? }
private struct LoginState: Decodable { let state: String; let authUrl: String }
private struct Account: Decodable { let uid: String? }
private struct Token: Decodable {
    let accessToken: String?
    let refreshToken: String?
    let domain: String?
    let expiresAt: Double?
    let expiresIn: Double?
    let refreshExpiresAt: Double?
    let refreshExpiresIn: Double?
    var expiration: Date? { date(expiresAt, expiresIn) }
    var refreshExpiration: Date? { date(refreshExpiresAt, refreshExpiresIn) }
    private func date(_ absolute: Double?, _ seconds: Double?) -> Date? {
        if let absolute, absolute > 0 { return Date(timeIntervalSince1970: absolute / 1000) }
        if let seconds, seconds > 0 { return Date().addingTimeInterval(seconds) }
        return nil
    }
}
