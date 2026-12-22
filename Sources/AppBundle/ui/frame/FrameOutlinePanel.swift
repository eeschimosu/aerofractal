import AppKit
import Common
import QuartzCore

/// The ⌘⇧ rectangle (film 1:37.75-1:39.5): a green outline over the spaces it will frame, with the hint at its top.
/// Never key, and clicks pass through
final class FrameOutlinePanel: NSPanel {
    static let green = NSColor(srgbRed: 0.35, green: 0.85, blue: 0.35, alpha: 1)
    private static let hintHeight: CGFloat = 24
    private static let hintInset: CGFloat = 8

    private let outline = CALayer()
    private let hint = CATextLayer()
    private let hintBackground = CALayer()

    @MainActor
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        // Under the stage, above every window
        level = NSWindow.Level(rawValue: StagePanel.stageLevel.rawValue - 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        hasShadow = false
        isOpaque = false
        backgroundColor = .clear
        let view = NSView()
        view.wantsLayer = true
        contentView = view
        outline.borderColor = Self.green.cgColor
        outline.borderWidth = 2
        outline.cornerRadius = 10
        outline.backgroundColor = Self.green.withAlphaComponent(0.12).cgColor
        hintBackground.backgroundColor = Self.green.withAlphaComponent(0.9).cgColor
        hintBackground.cornerRadius = Self.hintHeight / 2
        hint.fontSize = 12
        hint.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        hint.foregroundColor = NSColor.black.withAlphaComponent(0.85).cgColor
        hint.alignmentMode = .center
        hint.truncationMode = .end
        view.layer?.addSublayer(outline)
        view.layer?.addSublayer(hintBackground)
        hintBackground.addSublayer(hint)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// `rect` in global top-left points
    @MainActor
    func show(_ rect: Rect, hint text: String, mainMonitorHeight: CGFloat = mainMonitor.height) {
        setFrame(StageSupport.appKitFrame(rect, mainMonitorHeight: mainMonitorHeight), display: false)
        let scale = backingScaleFactor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let bounds = CGRect(origin: .zero, size: rect.size)
        outline.frame = bounds
        let width = min(CGFloat(text.count) * 6.6 + 24, max(bounds.width - 2 * Self.hintInset, 0))
        // Layer y grows upward: the hint sits at the top edge, inside the outline
        hintBackground.frame = CGRect(x: (bounds.width - width) / 2, y: bounds.height - Self.hintHeight - Self.hintInset, width: width, height: Self.hintHeight)
        hint.frame = CGRect(x: 8, y: 4, width: max(width - 16, 0), height: Self.hintHeight - 8)
        hint.string = text
        hint.contentsScale = scale
        hintBackground.isHidden = text.isEmpty || width < 40
        CATransaction.commit()
        orderFrontRegardless()
    }

    @MainActor
    func hide() {
        orderOut(nil)
    }
}
