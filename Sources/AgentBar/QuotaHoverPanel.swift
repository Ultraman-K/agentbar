import AppKit

@MainActor
final class QuotaHoverPanel: NSObject {
    enum Provider { case codex, gemini, deepSeek, workBuddy }
    var regions: [(Provider, NSRange)] = []
    private weak var button: NSStatusBarButton?
    private var content: ((Provider) -> NSView?)?
    private var pending: Timer?
    private var target: Provider?
    private var shown: Provider?
    private lazy var panel: NSPanel = {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .popUpMenu
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        let background = NSVisualEffectView()
        background.material = .popover
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 12
        background.layer?.masksToBounds = true
        panel.contentView = background
        return panel
    }()

    func install(on button: NSStatusBarButton, content: @escaping (Provider) -> NSView?) {
        self.button = button
        self.content = content
        button.addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited, .mouseMoved], owner: self))
    }

    @objc func mouseEntered(_ event: NSEvent) { mouseMoved(event) }
    @objc func mouseExited(_ event: NSEvent) { select(nil) }
    @objc func mouseMoved(_ event: NSEvent) {
        guard let button, !button.isHighlighted else { return }
        select(region(at: button.convert(event.locationInWindow, from: nil))?.0)
    }

    private func region(at point: NSPoint) -> (Provider, NSRect)? {
        guard let button, button.bounds.contains(point) else { return nil }
        let title = button.attributedTitle
        let origin = button.cell?.titleRect(forBounds: button.bounds).minX ?? 0
        for (provider, range) in regions {
            let start = title.attributedSubstring(from: NSRange(location: 0, length: range.location)).size().width
            let width = title.attributedSubstring(from: range).size().width
            let rect = NSRect(x: origin + start, y: 0, width: width, height: button.bounds.height)
            if rect.contains(point) { return (provider, rect) }
        }
        return nil
    }

    private func select(_ provider: Provider?) {
        guard provider != target else { return }
        pending?.invalidate()
        target = provider
        if provider != nil, shown != nil { refresh(); return }
        pending = Timer.scheduledTimer(withTimeInterval: provider == nil ? 0.15 : 0.25, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.target == provider else { return }
                if let provider {
                    self.shown = provider
                    self.refresh()
                } else {
                    self.hide()
                }
            }
        }
    }

    func refresh() {
        guard shown != nil, target != nil else { return }
        guard let button, let window = button.window, let screen = window.screen,
              !button.isHighlighted,
              let (provider, rect) = region(at: button.convert(window.mouseLocationOutsideOfEventStream, from: nil)),
              let view = content?(provider) else { hide(); return }
        shown = provider
        target = provider
        let anchor = window.convertToScreen(button.convert(rect, to: nil))
        let bounds = screen.visibleFrame.insetBy(dx: 5, dy: 5)
        let size = view.frame.size
        let x = min(max(anchor.midX - size.width / 2, bounds.minX), bounds.maxX - size.width)
        let y = max(bounds.minY, min(anchor.minY - 4, bounds.maxY) - size.height)
        panel.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: size), display: false)
        panel.contentView?.subviews = [view]
        panel.orderFrontRegardless()
    }

    func hide() {
        pending?.invalidate()
        target = nil
        if shown != nil { panel.orderOut(nil) }
        shown = nil
    }
}
