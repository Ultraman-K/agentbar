import Foundation

public enum StatusBarMode: String, Codable, CaseIterable, Sendable {
    case recommended
    case codex
    case deepSeek
    case mixed
}

public struct StatusBarModeSettings: Codable, Equatable, Sendable {
    public var showRing: Bool
    public var showQuota: Bool
    public var showPotion: Bool
    public var showBalance: Bool

    public init(showRing: Bool, showQuota: Bool, showPotion: Bool, showBalance: Bool) {
        self.showRing = showRing
        self.showQuota = showQuota
        self.showPotion = showPotion
        self.showBalance = showBalance
    }

    public static let recommended = Self(showRing: true, showQuota: true, showPotion: false, showBalance: false)
    public static let codex = Self(showRing: true, showQuota: true, showPotion: true, showBalance: false)
    public static let deepSeek = Self(showRing: false, showQuota: false, showPotion: false, showBalance: true)
    public static let mixed = Self(showRing: true, showQuota: true, showPotion: false, showBalance: true)
}

public struct StatusBarPreferences: Codable, Equatable, Sendable {
    public static let fontRange = 8.0...10.5
    public static let ringRange = 7.0...10.5
    public static let defaultFontSize = 9.25
    public var fontSize = Self.defaultFontSize
    public var ringSize = 9.5
    public var showCodexRing: Bool
    public var showCodexQuota: Bool
    public var showCodexCountdown: Bool = true
    public var showGeminiRing: Bool
    public var showGeminiQuota: Bool
    public var showGeminiCountdown: Bool = true
    public var showDeepSeekBalance: Bool
    public var showWorkBuddyRing: Bool
    public var showWorkBuddyBalance: Bool
    public var showWorkBuddyDetail: Bool = true

    private static let key = "CodexQuotaMenu.statusBarPreferences.v1"
    private static let migrationKey = "CodexQuotaMenu.statusBarPreferences.migrated"

    private enum CodingKeys: String, CodingKey {
        case fontSize, ringSize
        case showCodexRing
        case showCodexQuota
        case showCodexCountdown
        case showGeminiRing
        case showGeminiQuota
        case showGeminiCountdown
        case showDeepSeekBalance
        case showWorkBuddyRing
        case showWorkBuddyBalance
        case showWorkBuddyDetail
        case mode
        case modes
    }

    public init(showCodexRing: Bool, showCodexQuota: Bool, showDeepSeekBalance: Bool) {
        self.showCodexRing = showCodexRing
        self.showCodexQuota = showCodexQuota
        self.showCodexCountdown = showCodexRing || showCodexQuota
        self.showGeminiCountdown = showCodexCountdown
        self.showGeminiRing = showCodexRing
        self.showGeminiQuota = showCodexQuota
        self.showDeepSeekBalance = showDeepSeekBalance
        self.showWorkBuddyRing = false
        self.showWorkBuddyBalance = false
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let value = try container.decodeIfPresent(Double.self, forKey: .fontSize), Self.fontRange.contains(value) {
            fontSize = value
        }
        if let value = try container.decodeIfPresent(Double.self, forKey: .ringSize), Self.ringRange.contains(value) {
            ringSize = value
        }
        showGeminiRing = try container.decodeIfPresent(Bool.self, forKey: .showGeminiRing) ?? true
        showGeminiQuota = try container.decodeIfPresent(Bool.self, forKey: .showGeminiQuota) ?? true
        showWorkBuddyRing = try container.decodeIfPresent(Bool.self, forKey: .showWorkBuddyRing) ?? false
        showWorkBuddyBalance = try container.decodeIfPresent(Bool.self, forKey: .showWorkBuddyBalance) ?? false
        showWorkBuddyDetail = try container.decodeIfPresent(Bool.self, forKey: .showWorkBuddyDetail) ?? true
        showGeminiCountdown = try container.decodeIfPresent(Bool.self, forKey: .showGeminiCountdown) ?? (showGeminiRing || showGeminiQuota)
        if let ring = try container.decodeIfPresent(Bool.self, forKey: .showCodexRing) {
            showCodexRing = ring
            showCodexQuota = try container.decodeIfPresent(Bool.self, forKey: .showCodexQuota) ?? true
            showCodexCountdown = try container.decodeIfPresent(Bool.self, forKey: .showCodexCountdown) ?? (showCodexRing || showCodexQuota)
            showDeepSeekBalance = try container.decodeIfPresent(Bool.self, forKey: .showDeepSeekBalance) ?? false
            return
        }

        let mode = try container.decodeIfPresent(StatusBarMode.self, forKey: .mode) ?? .recommended
        let modes = try container.decodeIfPresent([StatusBarMode: StatusBarModeSettings].self, forKey: .modes) ?? [:]
        let legacy = modes[mode] ?? .recommended
        showCodexRing = legacy.showRing
        showCodexQuota = legacy.showQuota
        showCodexCountdown = legacy.showRing || legacy.showQuota
        showDeepSeekBalance = legacy.showBalance
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(fontSize, forKey: .fontSize)
        try container.encode(ringSize, forKey: .ringSize)
        try container.encode(showCodexRing, forKey: .showCodexRing)
        try container.encode(showCodexQuota, forKey: .showCodexQuota)
        try container.encode(showCodexCountdown, forKey: .showCodexCountdown)
        try container.encode(showGeminiRing, forKey: .showGeminiRing)
        try container.encode(showGeminiQuota, forKey: .showGeminiQuota)
        try container.encode(showGeminiCountdown, forKey: .showGeminiCountdown)
        try container.encode(showDeepSeekBalance, forKey: .showDeepSeekBalance)
        try container.encode(showWorkBuddyRing, forKey: .showWorkBuddyRing)
        try container.encode(showWorkBuddyBalance, forKey: .showWorkBuddyBalance)
        try container.encode(showWorkBuddyDetail, forKey: .showWorkBuddyDetail)
    }

    public static func load(from defaults: UserDefaults = .standard) -> Self {
        if let data = defaults.data(forKey: key), let value = try? JSONDecoder().decode(Self.self, from: data) {
            return value
        }
        let legacyCompact = defaults.object(forKey: "CodexQuotaMenu.compactStatusBar") as? Bool
        let value = Self(
            showCodexRing: true,
            showCodexQuota: legacyCompact != true,
            showDeepSeekBalance: false
        )
        save(value, to: defaults)
        defaults.set(true, forKey: migrationKey)
        return value
    }

    public static func save(_ value: Self, to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key)
    }
}
