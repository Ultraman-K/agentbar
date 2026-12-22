import AppKit
import CodexQuotaCore

enum QuotaVisualColor {
    static func foreground(for alert: QuotaAlert?) -> NSColor {
        switch alert {
        case .warning: .systemYellow
        case .danger: .systemRed
        case .unknown, nil: .secondaryLabelColor
        case .normal: .labelColor
        }
    }
}

enum QuotaRingRenderer {
    /// One `ring + text` line of the stacked status bar metric.
    struct MetricRow {
        let remainingPercent: Int?
        let alert: QuotaAlert?
        let text: String
        var countdown: String? = nil
        var isDetail = false
    }

    private static let rowSpacing: CGFloat = 1
    private static let ringTextGap: CGFloat = 2

    /// Draws the rows top-to-bottom, each row being an optional ring with its text to the right.
    /// A status bar button renders a single line, so the stack has to be baked into one image.
    static func stackedImage(rows: [MetricRow], muted: Bool, showsRing: Bool = true, fontSize: CGFloat, ringSize: CGFloat) -> NSImage {
        let rowHeight = max(fontSize, showsRing ? ringSize : 0)
        let font = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .regular)
        let timed = rows.contains { $0.countdown != nil }
        let leading = showsRing ? ringSize + (timed ? 1.5 : ringTextGap) : 0
        func width(_ text: String) -> CGFloat {
            (text as NSString).size(withAttributes: [.font: font]).width
        }
        let percentWidth = timed ? rows.map { width($0.text) }.max() ?? 0 : 0
        let gap: CGFloat = percentWidth > 0 ? 2 : 0
        let times = rows.map { $0.countdown?.components(separatedBy: "\u{2009}") ?? [] }
        let firstWidth = times.filter { $0.count == 2 }.map { width($0[0]) }.max() ?? 0
        let space = ("\u{2009}" as NSString).size(withAttributes: [.font: font]).width
        let contentWidth: CGFloat
        if timed {
            let timeWidth = firstWidth > 0 ? firstWidth + space + width("59m") : width("<1m")
            contentWidth = ceil(leading + percentWidth + gap + timeWidth)
        } else {
            contentWidth = ceil(rows.map { ($0.isDetail ? 0 : leading) + width($0.text) }.max() ?? 0)
        }
        let size = NSSize(
            width: contentWidth,
            height: rowHeight * CGFloat(rows.count) + rowSpacing * CGFloat(max(0, rows.count - 1))
        )
        let image = NSImage(size: size, flipped: false) { _ in
            for (index, row) in rows.enumerated() {
                // Row 0 is the top row, and the context is bottom-origin (`flipped: false`).
                let rowBottom = size.height - rowHeight * CGFloat(index + 1) - rowSpacing * CGFloat(index)
                let centerY = rowBottom + rowHeight / 2
                if showsRing && !row.isDetail {
                    drawRing(
                        in: NSRect(
                            x: 0,
                            y: centerY - ringSize / 2,
                            width: ringSize,
                            height: ringSize
                        ),
                        remainingPercent: row.remainingPercent,
                        alert: row.alert,
                        muted: muted
                    )
                }
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: font,
                    .foregroundColor: muted || (row.isDetail && row.alert == .unknown) ? NSColor.secondaryLabelColor : QuotaVisualColor.foreground(for: row.alert)
                ]
                // `draw(at:)` takes the line box origin, one descender below the baseline.
                let baseline = centerY - font.capHeight / 2
                let y = baseline + font.descender
                if let countdown = row.countdown {
                    let x = leading + percentWidth - width(row.text)
                    (row.text as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: attributes)
                    let start = leading + percentWidth + gap
                    let parts = times[index]
                    if parts.count == 2 {
                        (parts[0] as NSString).draw(at: NSPoint(x: start + firstWidth - width(parts[0]), y: y), withAttributes: attributes)
                        (parts[1] as NSString).draw(at: NSPoint(x: start + firstWidth + space, y: y), withAttributes: attributes)
                    } else {
                        (countdown as NSString).draw(at: NSPoint(x: start, y: y), withAttributes: attributes)
                    }
                } else {
                    (row.text as NSString).draw(at: NSPoint(x: row.isDetail ? 0 : leading, y: y), withAttributes: attributes)
                }
            }
            return true
        }
        image.isTemplate = false
        return image
    }

    private static func drawRing(in rect: NSRect, remainingPercent: Int?, alert: QuotaAlert?, muted: Bool) {
        let lineWidth = max(1.2, rect.width * 0.18)
        let radius = rect.width / 2 - lineWidth / 2 - rect.width * 0.05
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let color = muted ? NSColor.secondaryLabelColor : QuotaVisualColor.foreground(for: alert)
        let track = NSBezierPath()
        track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360, clockwise: false)
        track.lineWidth = lineWidth
        color.withAlphaComponent(0.28).setStroke()
        track.stroke()

        guard let remainingPercent else { return }
        let progress = max(0, min(100, remainingPercent))
        guard progress > 0 else { return }
        let arc = NSBezierPath()
        arc.appendArc(
            withCenter: center,
            radius: radius,
            startAngle: 90,
            endAngle: 90 - CGFloat(progress) * 3.6,
            clockwise: true
        )
        arc.lineCapStyle = .round
        arc.lineWidth = lineWidth
        color.setStroke()
        arc.stroke()
    }
}
