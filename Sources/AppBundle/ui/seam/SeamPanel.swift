import AppKit
import Common

/// A transparent panel exactly over one seam (plan §4.2). A real panel takes the click, so Finder never sees a click on
/// the wallpaper and no event tap is needed
final class SeamPanel: NSPanelHud {
    private let seamView = SeamView()

    override init() {
        super.init()
        hasShadow = false
        ignoresMouseEvents = false
        becomesKeyOnlyIfNeeded = true
        contentView = seamView
    }

    var seam: Seam? { seamView.seam }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    @MainActor
    func show(_ seam: Seam, in workspace: Workspace) {
        seamView.seam = seam
        seamView.workspace = workspace
        place(seam.rect)
        orderFrontRegardless()
    }

    @MainActor
    func place(_ rect: Rect) {
        // AeroSpace rects have a top-left origin; AppKit frames have a bottom-left origin on the main monitor
        setFrame(NSRect(x: rect.topLeftX, y: mainMonitor.height - rect.topLeftY - rect.height, width: rect.width, height: rect.height), display: true)
    }
}

/// The resize cursor, the site's white pill on hover (7 x 64 pt, `#fffffff2`), and the drag
private final class SeamView: NSView {
    var seam: Seam? {
        didSet {
            setAccessibilityRole(.splitter)
            setAccessibilityOrientation(seam?.orientation == .v ? .horizontal : .vertical)
            setAccessibilityLabel("Resize adjacent tiles")
            needsDisplay = true
        }
    }
    weak var workspace: Workspace?
    private var hovered = false { didSet { needsDisplay = true } }

    override func isAccessibilityElement() -> Bool { true }
    override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    private var cursor: NSCursor { seam?.orientation == .v ? .resizeUpDown : .resizeLeftRight }

    override func mouseEntered(with _: NSEvent) {
        hovered = true
        cursor.set()
    }

    override func mouseExited(with _: NSEvent) {
        hovered = false
        if SeamController.shared.drag == nil { NSCursor.arrow.set() }
    }

    override func mouseDown(with _: NSEvent) {
        guard let seam, let workspace else { return }
        cursor.set()
        SeamController.shared.beginDrag(seam, in: workspace, at: mouseLocation)
    }

    override func mouseDragged(with _: NSEvent) {
        if let rect = SeamController.shared.dragMoved(to: mouseLocation) {
            unsafe (window as? SeamPanel)?.place(rect)
        }
    }

    override func mouseUp(with _: NSEvent) {
        SeamController.shared.endDrag(at: mouseLocation)
        if !hovered { NSCursor.arrow.set() }
    }

    override func draw(_: NSRect) {
        guard hovered || SeamController.shared.drag != nil, let seam else { return }
        let (w, h): (CGFloat, CGFloat) = seam.orientation == .h ? (7, 64) : (64, 7)
        let pill = NSRect(x: bounds.midX - w / 2, y: bounds.midY - h / 2, width: w, height: h)
        NSColor.white.withAlphaComponent(CGFloat(0xF2) / 255).setFill()
        let path = NSBezierPath(roundedRect: pill, xRadius: min(w, h) / 2, yRadius: min(w, h) / 2)
        path.fill()
        // Keeps the white pill visible between two light windows
        NSColor.black.withAlphaComponent(0.25).setStroke()
        path.lineWidth = 0.5
        path.stroke()
    }
}
