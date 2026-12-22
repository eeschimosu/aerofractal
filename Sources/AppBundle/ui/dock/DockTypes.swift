import Common
import CoreGraphics

// The seam between the drag model (DragSession, DropZoneResolver) and its consumers: the zone chip and the stage
// preview follow `DragUpdate`s, the drop ops apply the `DropIntent`. All rects are in the monitorFrameNormalized space
// of `lastAppliedLayoutPhysicalRect` (top-left origin, y down)

/// What the pointer can be over. Everything the resolver needs, captured per pointer move
struct DockScene: Equatable {
    struct Tile: Equatable {
        let windowId: UInt32
        let rect: Rect
    }

    /// visibleRect of the monitor under the pointer
    let monitorRect: Rect
    /// Visible docked windows of that monitor's active workspace, the dragged window excluded. A tab group is one
    /// tile: its whole rect, strip included, under its active tab's id
    let tiles: [Tile]
    /// The Desktop node's laid-out rect; nil while it is hidden or off camera (plan §3)
    let desktopRect: Rect?
    /// Floats and floating groups on that Desktop, topmost first: their middle takes a tab drop (plan v0.5)
    var floats: [Tile] = []
}

/// The raw region under the pointer, before the middle-dwell rule
enum DropRegion: Equatable {
    case screenEdge(CardinalDirection)
    case windowEdge(windowId: UInt32, side: CardinalDirection)
    /// A docked window's middle, or a float's
    case windowMiddle(windowId: UInt32)
    /// The Desktop's edge band, `min(22 %, 120 pt)` of its rect
    case desktopEdge(CardinalDirection)
    case desktop
    /// A gap, or no Desktop to float on
    case empty
}

/// A split target: a docked window or the Desktop. Floats are never targets: they live inside the Desktop
enum DropTarget: Equatable {
    case window(UInt32)
    case desktop
}

enum DropZone: Equatable {
    /// Dock beside the target on `side`; both share the target's old space (plan §3.1)
    case split(target: DropTarget, side: CardinalDirection)
    /// Group with the target as tabs, or join the target's group; the dragged window becomes the active tab (`kit:zs`)
    case tab(targetWindowId: UInt32)
    /// Dock beside everything the camera shows, first (left/up) or last (right/down)
    case dockRoot(side: CardinalDirection)
    /// Float on the Desktop at the window's drop frame
    case float
    /// Dropping here puts the window back: a window's middle before the dwell, a gap, a hidden Desktop
    case none

    /// A float has no slot to go back to (it moved with the pointer): putting it back means floating where it was dropped
    func forDragged(isFloat: Bool) -> DropZone {
        isFloat && self == .none ? .float : self
    }
}

/// Sent on drag start, on every pointer move and when the middle dwell elapses
struct DragUpdate: Equatable {
    let draggedWindowId: UInt32
    let point: CGPoint
    let zone: DropZone
}

/// Sent once at mouse-up
struct DropIntent: Equatable {
    let draggedWindowId: UInt32
    let point: CGPoint
    let zone: DropZone
}

/// Raw pointer facts, from the AX move path + the mouse-up monitor in production, scripted in tests
enum DragEvent: Equatable {
    /// A window moved under the left button (`movedObs` + `isManipulatedWithMouse`). Repeats while dragging
    case windowMoved(windowId: UInt32, point: CGPoint)
    case pointerMoved(CGPoint)
    case mouseUp(CGPoint)
}

@MainActor
protocol DragEventSource: AnyObject {
    /// `handler` receives every event until `stop`
    func start(_ handler: @escaping @MainActor (DragEvent) -> Void)
    func stop()
}

/// The drop-zone overlay and the drop ops. Fakeable
@MainActor
protocol DockSink: AnyObject {
    func dragUpdated(_ update: DragUpdate)
    func dragEnded(_ intent: DropIntent)
}

/// `DragSession` holds one sink; this fans each event out to several, in order (overlay first, then the drop ops)
@MainActor
final class CompositeDockSink: DockSink {
    let sinks: [any DockSink]

    init(_ sinks: [any DockSink]) { self.sinks = sinks }

    func dragUpdated(_ update: DragUpdate) {
        for sink in sinks { sink.dragUpdated(update) }
    }

    func dragEnded(_ intent: DropIntent) {
        for sink in sinks { sink.dragEnded(intent) }
    }
}

struct DockMetrics: Equatable {
    /// Outer fraction of the window under the pointer that splits (plan §4.1)
    var edgeBandFraction: CGFloat = 0.22
    /// Distance from the monitor edge that docks at the camera root
    var screenEdgeBand: CGFloat = 24
    /// Hover in a window's middle this long to get tabs
    var middleDwell: Duration = .milliseconds(400)
    /// The Desktop's edge band: this fraction of its width or height, at most `desktopEdgeBandMax`. Narrower than a
    /// window's, so placing a float near the Desktop's edge doesn't dock it by accident (plan §3)
    var desktopEdgeBandFraction: CGFloat = 0.22
    var desktopEdgeBandMax: CGFloat = 120
    static let `default` = Self()
}

/// Where the dragged window stands now: its frame at mouse-down moved by the pointer's travel. Nil when the
/// mouse-down was not on this window
func dropFrame(of windowId: UInt32, at point: CGPoint, down: MouseDown?) -> Rect? {
    guard let down, down.windowId == windowId, let frame = down.windowFrame else { return nil }
    return Rect(
        topLeftX: frame.topLeftX + point.x - down.point.x,
        topLeftY: frame.topLeftY + point.y - down.point.y,
        width: frame.width,
        height: frame.height,
    )
}
