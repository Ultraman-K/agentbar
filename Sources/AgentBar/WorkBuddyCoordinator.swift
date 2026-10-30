import Foundation
import CodexQuotaCore

struct WorkBuddyResult: Sendable {
    enum State: Sendable { case signedOut, live, lastKnown, unavailable, signInRequired }
    let snapshot: WorkBuddyBalanceSnapshot?
    let usage: WorkBuddyDailyUsage?
    var expiry: WorkBuddyExpiry? = nil
    let state: State
}

private struct WorkBuddyCache: Codable {
    let userID: String
    var snapshot: WorkBuddyBalanceSnapshot
    var usage: WorkBuddyDailyUsage
    var expiry: WorkBuddyExpiry?
}

protocol WorkBuddyCredentialStorage: Sendable {
    func read() throws -> String?
    func save(_ value: String) throws
    func remove() throws
}

struct WorkBuddyKeychainStorage: WorkBuddyCredentialStorage {
    private func store() -> DeepSeekCredentialStore { DeepSeekCredentialStore(service: "com.codex.quota-menu.workbuddy") }
    func read() throws -> String? { try store().read() }
    func save(_ value: String) throws { try store().save(value) }
    func remove() throws { try store().remove() }
}

actor WorkBuddyCoordinator {
    private let store: any WorkBuddyCredentialStorage
    private let cacheURL: URL
    private let auth: WorkBuddyAuthProvider
    private let balance: WorkBuddyBalanceProvider
    private let expiryProvider: WorkBuddyExpiryProvider
    private var credentials: WorkBuddyCredentials?
    private var cache: WorkBuddyCache?
    private var inFlight = false
    private var generation = 0

    init(client: any DeepSeekHTTPClient, cacheURL: URL, store: any WorkBuddyCredentialStorage = WorkBuddyKeychainStorage()) throws {
        self.store = store
        self.auth = WorkBuddyAuthProvider(client: client)
        self.balance = WorkBuddyBalanceProvider(client: client)
        self.expiryProvider = WorkBuddyExpiryProvider(client: client)
        self.cacheURL = cacheURL
        if let value = try store.read() {
            let saved = try JSONDecoder().decode(WorkBuddyCredentials.self, from: Data(value.utf8))
            credentials = saved
            if FileManager.default.fileExists(atPath: cacheURL.path) {
                let cached = try JSONDecoder().decode(WorkBuddyCache.self, from: Data(contentsOf: cacheURL))
                if cached.userID == saved.userID { cache = cached }
            }
        }
    }

    func current() -> WorkBuddyResult {
        guard credentials != nil else { return .init(snapshot: nil, usage: nil, state: .signedOut) }
        return .init(snapshot: cache?.snapshot, usage: cache?.usage, expiry: cache?.expiry, state: cache == nil ? .unavailable : .lastKnown)
    }

    func signIn(_ value: WorkBuddyCredentials) throws {
        let data = try JSONEncoder().encode(value)
        guard let encoded = String(data: data, encoding: .utf8) else { throw WorkBuddyAuthError.invalidResponse }
        if credentials?.userID != value.userID {
            if FileManager.default.fileExists(atPath: cacheURL.path) { try FileManager.default.removeItem(at: cacheURL) }
            cache = nil
        }
        try store.save(encoded)
        generation += 1
        credentials = value
    }

    func signOut() throws {
        generation += 1
        try store.remove()
        credentials = nil
        cache = nil
        if FileManager.default.fileExists(atPath: cacheURL.path) { try FileManager.default.removeItem(at: cacheURL) }
    }

    func refresh() async -> WorkBuddyResult {
        guard var value = credentials else { return current() }
        guard !inFlight else { return current() }
        inFlight = true
        defer { inFlight = false }
        let started = generation
        do {
            if let expiry = value.expiresAt, expiry.timeIntervalSinceNow < 60 {
                value = try await auth.refresh(value)
                try Task.checkCancellation()
                guard started == generation else { return current() }
                try saveRefreshed(value)
            }
            let snapshot: WorkBuddyBalanceSnapshot
            do {
                snapshot = try await balance.fetch(credentials: value)
            } catch WorkBuddyBalanceError.unauthorized {
                value = try await auth.refresh(value)
                try Task.checkCancellation()
                guard started == generation else { return current() }
                try saveRefreshed(value)
                snapshot = try await balance.fetch(credentials: value)
            }
            try Task.checkCancellation()
            guard started == generation else { return current() }
            let expiry: WorkBuddyExpiry?
            do { expiry = try await expiryProvider.fetch(credentials: value, packageCodes: snapshot.packageCodes) }
            catch { expiry = nil }
            try Task.checkCancellation()
            guard started == generation else { return current() }
            var usage = cache?.usage ?? WorkBuddyDailyUsage()
            usage.record(used: snapshot.used, at: snapshot.updatedAt)
            let next = WorkBuddyCache(userID: value.userID, snapshot: snapshot, usage: usage, expiry: expiry)
            try FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(next).write(to: cacheURL, options: .atomic)
            cache = next
            return .init(snapshot: snapshot, usage: usage, expiry: expiry, state: .live)
        } catch WorkBuddyBalanceError.unauthorized {
            guard started == generation else { return current() }
            return .init(snapshot: cache?.snapshot, usage: cache?.usage, expiry: cache?.expiry, state: .signInRequired)
        } catch WorkBuddyAuthError.noRefreshToken {
            guard started == generation else { return current() }
            return .init(snapshot: cache?.snapshot, usage: cache?.usage, expiry: cache?.expiry, state: .signInRequired)
        } catch WorkBuddyAuthError.server(let status, _) where status == 401 {
            guard started == generation else { return current() }
            return .init(snapshot: cache?.snapshot, usage: cache?.usage, expiry: cache?.expiry, state: .signInRequired)
        } catch {
            return current()
        }
    }

    private func saveRefreshed(_ value: WorkBuddyCredentials) throws {
        let data = try JSONEncoder().encode(value)
        guard let encoded = String(data: data, encoding: .utf8) else { throw WorkBuddyAuthError.invalidResponse }
        try store.save(encoded)
        credentials = value
    }
}
