import AppKit
import Common

/// The last left mouse-down (plan §4.1): where, and the window under it with its frame at that moment.
/// Rects and points are in the top-left-origin space of `lastAppliedLayoutPhysicalRect`
struct MouseDown: Equatable {
    let point: CGPoint
    let windowId: UInt32?
    let windowFrame: Rect?
}

@MainActor
final class MouseDownTracker {
    static let shared = MouseDownTracker()

    private(set) var last: MouseDown?
    var windowUnder: @MainActor (CGPoint) -> (windowId: UInt32, frame: Rect)? = cgWindowUnder
    private var monitor: Any?

    private init() {}

    func start() {
        if monitor != nil { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { _ in
            let point = mouseLocation
            Task.startUnstructured { @MainActor in MouseDownTracker.shared.record(at: point) }
        }
    }

    func record(at point: CGPoint) {
        let hit = windowUnder(point)
        last = MouseDown(point: point, windowId: hit?.windowId, windowFrame: hit?.frame)
    }

    /// A mouse-down one of our own panels took, which the global monitor never sees: a drag out of a tab strip
    func record(_ down: MouseDown) { last = down }
}

/// Topmost normal-layer on-screen window containing `point`. CGWindowList bounds share the top-left origin of AX rects
@MainActor
private func cgWindowUnder(_ point: CGPoint) -> (windowId: UInt32, frame: Rect)? {
    guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
        return nil
    }
    for info in list {
        guard (info[kCGWindowLayer as String] as? Int) == 0,
              let id = info[kCGWindowNumber as String] as? UInt32,
              let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
              bounds.contains(point)
        else { continue }
        return (id, Rect(topLeftX: bounds.minX, topLeftY: bounds.minY, width: bounds.width, height: bounds.height))
    }
    return nil
}
