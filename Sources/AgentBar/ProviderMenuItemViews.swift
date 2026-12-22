import AppKit
import CodexQuotaCore

@MainActor
final class QuotaMenuSectionView: NSView {
    private let cardsView: QuotaCardMenuItemView
    private let resetTitle = NSTextField(labelWithString: "完整重置")
    private let resetExpiry = NSTextField(labelWithString: "")
    private let resetCount = NSTextField(labelWithString: "")
    private let freshness = NSTextField(labelWithString: "")
    private let freshnessDot = NSView()

    init(title: String, cards: [QuotaCardDisplay], resetCredits: RateLimitResetCredits?, displayState: QuotaDisplayState, freshnessText: String?, width: CGFloat = MenuLayout.minimumWidth, now: Date = .now, hover: Bool = false) {
        cardsView = QuotaCardMenuItemView(cards: cards, leadingInset: 14, hover: hover)
        let summary = QuotaPresentation.resetSummary(resetCredits, now: now)
        let cardsBottom: CGFloat = summary == nil ? 42 : 96
        let headerBottom = cardsBottom + cardsView.frame.height + 6
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: headerBottom + 44))

        let heading = textLabel(title, size: 16, weight: .medium)
        let meta = textLabel("额度与重置", size: 12, weight: .regular)
        let header = NSView(frame: .zero)
        header.addSubview(heading)
        header.addSubview(meta)
        addSubview(header)
        addSubview(cardsView)

        if let summary {
            resetTitle.font = .systemFont(ofSize: 13, weight: .medium)
            resetTitle.textColor = .labelColor
            resetExpiry.stringValue = summary.nearestExpiry.map { "最近 \($0) 到期" } ?? "到期时间未知"
            resetExpiry.font = .systemFont(ofSize: 12)
            resetExpiry.textColor = .secondaryLabelColor
            resetCount.stringValue = "\(summary.count) 次"
            resetCount.font = .systemFont(ofSize: 13, weight: .medium)
            resetCount.alignment = .right
            addSubview(resetTitle)
            addSubview(resetExpiry)
            addSubview(resetCount)
        }

        freshness.stringValue = freshnessText ?? (displayState == .live ? "实时" : "数据暂不可用")
        freshness.font = .systemFont(ofSize: 12)
        freshness.textColor = displayState == .live ? .systemGreen : .secondaryLabelColor
        freshnessDot.wantsLayer = true
        freshnessDot.layer?.cornerRadius = 4
        freshnessDot.layer?.backgroundColor = (displayState == .live ? NSColor.systemGreen : NSColor.secondaryLabelColor).cgColor
        addSubview(freshnessDot)
        addSubview(freshness)

        header.frame = NSRect(x: 0, y: headerBottom, width: bounds.width, height: 44)
        heading.frame = NSRect(x: 14, y: 20, width: bounds.width - 28, height: 20)
        meta.frame = NSRect(x: 14, y: 2, width: bounds.width - 28, height: 17)
        cardsView.frame = NSRect(x: 0, y: cardsBottom, width: bounds.width, height: cardsView.frame.height)
        resetTitle.frame = NSRect(x: 14, y: 70, width: 92, height: 18)
        resetExpiry.frame = NSRect(x: 14, y: 49, width: bounds.width - 28, height: 17)
        resetCount.frame = NSRect(x: bounds.width - 58, y: 70, width: 44, height: 18)
        freshnessDot.frame = NSRect(x: 14, y: 18, width: 8, height: 8)
        freshness.frame = NSRect(x: 29, y: 13, width: bounds.width - 43, height: 18)
    }

    required init?(coder: NSCoder) { nil }
}

@MainActor
final class DeepSeekMenuItemView: NSView {
    init(snapshot: DeepSeekBalanceSnapshot?, state: DeepSeekDisplayState, width: CGFloat = MenuLayout.minimumWidth, hover: Bool = false) {
        let breakdown = hover ? snapshot?.cnyBalance : nil
        let extra: CGFloat = breakdown == nil ? 0 : 48
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 142 + extra))
        let heading = textLabel("DeepSeek", size: 16, weight: .medium)
        let meta = textLabel("API 余额", size: 12, weight: .regular)
        let value = textLabel(snapshot?.cnyBalance.map { "¥\($0.total.formatted(.number.precision(.fractionLength(2))))" } ?? "配置 API Key 后显示余额", size: snapshot == nil ? 13 : 24, weight: .medium)
        value.textColor = snapshot == nil ? .secondaryLabelColor : .labelColor
        addSubview(heading)
        addSubview(meta)
        addSubview(value)
        heading.frame = NSRect(x: 14, y: 105 + extra, width: bounds.width - 28, height: 20)
        meta.frame = NSRect(x: 14, y: 87 + extra, width: bounds.width - 28, height: 17)
        value.frame = NSRect(x: 14, y: 49 + extra, width: bounds.width - 28, height: 28)

        if let breakdown {
            for (index, item) in [("充值余额", breakdown.toppedUp), ("赠送余额", breakdown.granted)].enumerated() {
                let label = textLabel("\(item.0)  ¥\(item.1.formatted(.number.precision(.fractionLength(2))))", size: 13, weight: .regular)
                label.frame = NSRect(x: 14, y: 73 - CGFloat(index * 23), width: width - 28, height: 18)
                addSubview(label)
            }
        }
        let freshness = textLabel(freshnessText(snapshot: snapshot, state: state), size: 12, weight: .regular)
        freshness.textColor = state == .live ? .systemGreen : .secondaryLabelColor
        let dot = NSView(frame: NSRect(x: 14, y: 20, width: 8, height: 8))
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 4
        dot.layer?.backgroundColor = (state == .live ? NSColor.systemGreen : NSColor.secondaryLabelColor).cgColor
        addSubview(dot)
        freshness.frame = NSRect(x: 29, y: 15, width: bounds.width - 43, height: 18)
        addSubview(freshness)
    }

    required init?(coder: NSCoder) { nil }

    private func freshnessText(snapshot: DeepSeekBalanceSnapshot?, state: DeepSeekDisplayState) -> String {
        guard let updatedAt = snapshot?.updatedAt else { return "数据暂不可用" }
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.dateFormat = state == .live && Calendar.current.isDateInToday(updatedAt) ? "'实时 · 今天' HH:mm" : "'上次更新' M月d日 HH:mm"
        return formatter.string(from: updatedAt)
    }
}

@MainActor
private func textLabel(_ text: String, size: CGFloat, weight: NSFont.Weight) -> NSTextField {
    let label = NSTextField(labelWithString: text)
    label.font = .systemFont(ofSize: size, weight: weight)
    label.lineBreakMode = .byTruncatingTail
    return label
}

@MainActor
final class WorkBuddyMenuItemView: NSView {
    init(result: WorkBuddyResult, width: CGFloat, hover: Bool = false) {
        let balance = hover ? result.snapshot : nil
        let extra: CGFloat = balance == nil ? 0 : 66
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 190 + extra))
        if let balance {
            let progress = NSProgressIndicator(frame: NSRect(x: 14, y: 179, width: width - 28, height: 14))
            progress.isIndeterminate = false
            progress.doubleValue = Double(balance.remainingPercent ?? 0)
            if balance.remainingPercent != nil { addSubview(progress) }
            for (index, item) in [("总积分", balance.total), ("已使用", balance.used)].enumerated() {
                let label = textLabel("\(item.0)  \(item.1.formatted(.number.precision(.fractionLength(0...2))))", size: 12, weight: .regular)
                label.frame = NSRect(x: 14, y: 159 - CGFloat(index * 22), width: width - 28, height: 20)
                addSubview(label)
            }
        }
        let amount = result.snapshot.map { NSDecimalNumber(decimal: $0.remaining).doubleValue.formatted(.number.precision(.fractionLength(0...2))) } ?? "--"
        let used = result.usage?.today().map { NSDecimalNumber(decimal: $0).doubleValue.formatted(.number.precision(.fractionLength(0...2))) } ?? "--"
        let expiry = result.expiry.map { $0.display() } ?? "到期信息暂不可用"
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.dateFormat = "M/d HH:mm"
        let since = result.usage?.since.map { "本机估算 · 自 \(formatter.string(from: $0))" } ?? "尚未开始统计"
        let rows = ["WorkBuddy", "剩余积分  \(amount)", "今日使用约  \(used)", expiry, since]
        let positions: [CGFloat] = [163 + extra, 139 + extra, 115, 71, 47]
        for (index, text) in rows.enumerated() {
            let label = textLabel(text, size: index == 0 ? 16 : 12, weight: index == 0 ? .medium : .regular)
            label.frame = NSRect(x: 14, y: positions[index], width: width - 28, height: index == 3 ? 40 : 20)
            if index == 3 {
                label.maximumNumberOfLines = 2
                label.lineBreakMode = .byWordWrapping
            }
            if index > 0 { label.textColor = .secondaryLabelColor }
            addSubview(label)
        }

        let freshnessText: String
        if let updatedAt = result.snapshot?.updatedAt {
            formatter.dateFormat = Calendar.current.isDateInToday(updatedAt) ? "'今天' HH:mm" : "M月d日 HH:mm"
            let prefix = result.state == .live ? "实时" : (result.state == .signInRequired ? "需重新登录" : "上次更新")
            freshnessText = "\(prefix) · \(formatter.string(from: updatedAt))"
        } else {
            freshnessText = result.state == .signInRequired ? "登录已失效，请重新登录" : "登录后查看积分"
        }
        let freshness = textLabel(freshnessText, size: 12, weight: .regular)
        freshness.textColor = result.state == .live ? .systemGreen : .secondaryLabelColor
        let dot = NSView(frame: NSRect(x: 14, y: 20, width: 8, height: 8))
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 4
        dot.layer?.backgroundColor = (result.state == .live ? NSColor.systemGreen : NSColor.secondaryLabelColor).cgColor
        addSubview(dot)
        freshness.frame = NSRect(x: 29, y: 15, width: bounds.width - 43, height: 18)
        addSubview(freshness)
    }
    required init?(coder: NSCoder) { nil }
}
