import AppKit
import Common
import QuartzCore

/// The zone chip for one display: a label naming the zone next to the pointer. The slot itself is the stage's frosted
/// after-layout preview (plan §3.2), so nothing here tints the screen
@MainActor
final class DockOverlayLayerTree {
    static let chipOffset: CGFloat = 14
    static let chipFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
    static let chipPadding = CGSize(width: 8, height: 4)

    let root = CALayer()
    let chip = CATextLayer()

    init() {
        chip.backgroundColor = NSColor.black.withAlphaComponent(0.72).cgColor
        chip.foregroundColor = NSColor.white.cgColor
        chip.font = Self.chipFont
        chip.fontSize = Self.chipFont.pointSize
        chip.alignmentMode = .center
        chip.cornerRadius = 6
        chip.isHidden = true

        root.addSublayer(chip)
    }

    /// `frame`: the panel's rect in AeroSpace's global top-left space
    func render(_ update: DragUpdate, frame: Rect, scale: CGFloat = 2) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let label = Self.label(for: update.zone) else {
            chip.isHidden = true
            return
        }
        let text = NSString(string: label).size(withAttributes: [.font: Self.chipFont])
        let size = CGSize(width: ceil(text.width) + 2 * Self.chipPadding.width, height: ceil(text.height) + 2 * Self.chipPadding.height)
        let x = update.point.x - frame.minX + Self.chipOffset
        let top = update.point.y - frame.minY + Self.chipOffset
        chip.frame = CGRect(
            x: min(max(x, 0), frame.width - size.width),
            y: min(max(frame.height - top - size.height, 0), frame.height - size.height),
            width: size.width,
            height: size.height,
        )
        chip.contentsScale = scale
        chip.string = label
        chip.isHidden = false
    }

    static func label(for zone: DropZone) -> String? {
        switch zone {
            case .split(.window, let side): "Split \(name(side))"
            case .split(.desktop, let side): "Desktop \(name(side))"
            case .tab: "Tab"
            case .dockRoot(let side): "Dock \(name(side))"
            case .float: "Float"
            case .none: nil
        }
    }

    private static func name(_ side: CardinalDirection) -> String {
        switch side {
            case .left: "left"
            case .right: "right"
            case .up: "top"
            case .down: "bottom"
        }
    }
}

/// One per display while a window is dragged. Click-through, never key, transparent: macOS keeps routing the
/// native title-bar drag to the window underneath. One level above the stage, so the chip shows over the pictures
final class DockOverlayPanel: NSPanel, DockOverlaySurface {
    static let level = NSWindow.Level(rawValue: StagePanel.stageLevel.rawValue + 1)

    let tree: DockOverlayLayerTree

    @MainActor
    init(tree: DockOverlayLayerTree = DockOverlayLayerTree()) {
        self.tree = tree
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = Self.level
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isMovableByWindowBackground = false
        hasShadow = false
        isOpaque = false
        backgroundColor = .clear
        contentView = DockOverlayContentView(tree: tree)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    @MainActor
    func show(_ update: DragUpdate, on monitor: any Monitor) {
        let frame = monitor.visibleRect
        let appKit = StageSupport.appKitFrame(frame, mainMonitorHeight: mainMonitor.height)
        if self.frame != appKit { setFrame(appKit, display: false) }
        tree.render(update, frame: frame, scale: backingScaleFactor)
        if !isVisible { orderFrontRegardless() }
    }

    @MainActor
    func hide() { orderOut(nil) }
}

private final class DockOverlayContentView: NSView {
    let tree: DockOverlayLayerTree

    @MainActor
    init(tree: DockOverlayLayerTree) {
        self.tree = tree
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(tree.root)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tree.root.frame = bounds
        CATransaction.commit()
    }
}
