import AppKit
import Common

/// Stands in at rest for a collapsed window or group, exactly at its laid-out rect. A real panel takes the click, so no
/// event monitor is needed. One level below normal: ordering it in never covers another app's window, and a float or a
/// dialog dragged over it stays on top. Docked tiles never overlap, so nothing it should cover is lower
final class CollapsedPanel: NSPanelHud {
    static let cornerRadius: CGFloat = 8
    static let tileLevel = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 1)
    private let tileView = CollapsedTileView()

    override init() {
        super.init()
        level = Self.tileLevel
        hasShadow = false
        ignoresMouseEvents = false
        becomesKeyOnlyIfNeeded = true
        contentView = tileView
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    @MainActor
    func show(_ tile: CollapsedTile, in workspace: Workspace) {
        tileView.workspace = workspace
        if tileView.tile != tile {
            tileView.tile = tile
            let bundleId: String? = switch tile.kind {
                case .icon(let windowId): Window.get(byId: windowId)?.app.rawAppBundleId
                case .group: nil
            }
            let icon = switch tile.kind {
                case .icon: StageSupport.appIcon(bundleId: bundleId)
                case .group: nil as NSImage?
            }
            tileView.icon = icon
            tileView.tint = switch tile.kind {
                case .icon: Self.tint(bundleId: bundleId, icon: icon)
                case .group: NSColor(white: 0.16, alpha: 0.92)
            }
        }
        setFrame(StageSupport.appKitFrame(tile.rect, mainMonitorHeight: mainMonitor.height), display: true)
        orderFrontRegardless()
    }

    /// The stage's dominant icon-tile colour, so a tile looks the same in motion and at rest
    @MainActor
    static func tint(bundleId: String?, icon: NSImage? = nil) -> NSColor {
        StageSupport.tileColor(for: bundleId, icon: icon, alpha: 1)
    }
}

/// The app's colour and icon, or a dark tile lined with its splits
private final class CollapsedTileView: NSView {
    var tile: CollapsedTile? { didSet { needsDisplay = true } }
    weak var workspace: Workspace?
    var icon: NSImage?
    var tint: NSColor = .clear

    override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let tile, let workspace else { return }
        CollapseController.shared.clicked(tile, in: workspace, clickCount: event.clickCount)
    }

    override func draw(_: NSRect) {
        guard let tile else { return }
        tint.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: CollapsedPanel.cornerRadius, yRadius: CollapsedPanel.cornerRadius).fill()
        switch tile.kind {
            case .icon:
                let side = min(StageSupport.placeholderIconSize, bounds.width * 0.6, bounds.height * 0.6)
                icon?.draw(in: NSRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side))
            case .group(let lines):
                NSColor.white.withAlphaComponent(0.35).setFill()
                for strip in lines {
                    let local = StageSupport.localFrame(strip, in: tile.rect)
                    // The middle of the gap, 1 pt wide, whatever the gap is
                    let line = local.width < local.height
                        ? NSRect(x: local.midX - 0.5, y: local.minY, width: 1, height: local.height)
                        : NSRect(x: local.minX, y: local.midY - 0.5, width: local.width, height: 1)
                    line.fill()
                }
        }
    }
}
