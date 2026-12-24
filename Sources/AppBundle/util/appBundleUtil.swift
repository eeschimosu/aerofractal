import AppKit
import Common
import Foundation
import os

let signposter = OSSignposter(subsystem: aeroSpaceAppId, category: .pointsOfInterest)

let myPid = NSRunningApplication.current.processIdentifier
let lockScreenAppBundleId = "com.apple.loginwindow"

func interceptTermination(_ _signal: Int32) {
    signal(_signal, { (signal: Int32) in
        check(Thread.current.isMainThread)
        Task.startUnstructured { @MainActor in
            terminationHandler?.beforeTermination()
            exit(signal)
        }
    } as sig_t)
}

@MainActor
func initTerminationHandler() {
    unsafe _terminationHandler = AppServerTerminationHandler()
}

private struct AppServerTerminationHandler: TerminationHandler {
    @MainActor
    func beforeTermination() {
        ArrangementStore.shared.flush()
        StageController.shared.tearDown()
        StateStore.shared.flush()
        // Plan §7: every window gets a visible frame. The frames are cached at each refresh, because this may run when
        // something went wrong (e.g. some windows are unbound), so it's not allowed to use `.parent` in here
        for window in MacWindow.allWindowsMap.values {
            if let frame = quitFrames[window.windowId] {
                window.macApp.setAxFrameForTermination(window.windowId, frame.topLeftCorner, frame.size)
                continue
            }
            // Popups, dialogs and minimized windows stay where macOS has them, unless we parked them
            guard window.isHiddenInCorner else { continue }
            let monitor = window.macApp.getAxRectForTermination(window.windowId)?.center.monitorApproximation ?? mainMonitor
            let visible = monitor.visibleRect
            let size = window.lastFloatingSize ?? visible.size
            let frame = Rect(
                topLeftX: visible.topLeftX + (visible.width - size.width) / 2,
                topLeftY: visible.topLeftY + (visible.height - size.height) / 2,
                width: size.width,
                height: size.height,
            ).clamped(into: visible)
            window.macApp.setAxFrameForTermination(window.windowId, frame.topLeftCorner, frame.size)
        }
        if isDebug {
            let semaphore = DispatchSemaphore(value: 0)
            // Use Task.detached to avoid inheriting @MainActor.
            // If @MainActor was inherited, it would cause a deadlock
            Task.detached {
                await toggleReleaseServerIfDebug(.on)
                semaphore.signal()
            }
            semaphore.wait()
        }
    }
}

/// Each window's visible frame at quit, by window id (plan §7)
@MainActor private var quitFrames: [UInt32: Rect] = [:]

/// Called at every refresh, while the tree is consistent
@MainActor func cacheQuitFrames() { quitFrames = computeQuitFrames() }

/// Floats get their placement rect, docked windows their rect in the whole layout (camera nil), both clamped into
/// their display. A hidden Desktop's floats get their placement in the visible rect
@MainActor func computeQuitFrames() -> [UInt32: Rect] {
    var result: [UInt32: Rect] = [:]
    for workspace in Workspace.all {
        let visible = workspace.workspaceMonitor.visibleRect
        for (windowId, rect) in workspace.canvasGeometry.windowFrames {
            result[windowId] = rect.clamped(into: visible)
        }
        guard let desktop = workspace.existingDesktop, desktop.isHidden else { continue }
        for float in desktop.floats {
            guard let placement = float.floatPlacement else { continue }
            result[float.windowId] = placement.rect(in: visible, readBackSize: float.floatReadBackSize).clamped(into: visible)
        }
    }
    return result
}

extension Rect {
    /// At most `bounds`' size, moved inside it
    func clamped(into bounds: Rect) -> Rect {
        let width = min(width, bounds.width)
        let height = min(height, bounds.height)
        return Rect(
            topLeftX: min(max(topLeftX, bounds.minX), bounds.maxX - width),
            topLeftY: min(max(topLeftY, bounds.minY), bounds.maxY - height),
            width: width,
            height: height,
        )
    }
}

@MainActor
func terminateApp() -> Never {
    NSApplication.shared.terminate(nil)
    die("Unreachable code")
}

func - (a: CGPoint, b: CGPoint) -> CGPoint {
    CGPoint(x: a.x - b.x, y: a.y - b.y)
}

func + (a: CGPoint, b: CGPoint) -> CGPoint {
    CGPoint(x: a.x + b.x, y: a.y + b.y)
}

extension CGPoint: ConvenienceMutable {}

extension CGPoint {
    func distance(toOuterFrame rect: Rect) -> CGFloat {
        // Subtract 1 from maxX/maxY because the right/bottom bounds are
        // exclusive.
        let dx = max(rect.minX - x, 0, x - (rect.maxX - 1))
        let dy = max(rect.minY - y, 0, y - (rect.maxY - 1))
        return CGPoint(x: dx, y: dy).vectorLength
    }

    func addingXOffset(_ offset: CGFloat) -> CGPoint { CGPoint(x: x + offset, y: y) }
    func addingYOffset(_ offset: CGFloat) -> CGPoint { CGPoint(x: x, y: y + offset) }
    func addingOffset(_ orientation: Orientation, _ offset: CGFloat) -> CGPoint { orientation == .h ? addingXOffset(offset) : addingYOffset(offset) }

    func getProjection(_ orientation: Orientation) -> Double { orientation == .h ? x : y }

    var vectorLength: CGFloat { sqrt(x * x + y * y) }

    @MainActor var monitorApproximation: Monitor { monitors.minBy { distance(toOuterFrame: $0.rect) } ?? mainMonitor }

    var withYAxisFlipped: CGPoint {
        consuming get {
            self.y = mainMonitor.height - self.y
            return self
        }
    }
}

extension CGFloat {
    func div(_ denominator: Int) -> CGFloat? {
        denominator == 0 ? nil : self / CGFloat(denominator)
    }
}

extension CGPoint: @retroactive Hashable { // todo migrate to self written Point
    public func hash(into hasher: inout Hasher) {
        hasher.combine(x)
        hasher.combine(y)
    }
}

#if DEBUG
    let isDebug = true
#else
    let isDebug = false
#endif

@inlinable
func checkCancellation(_ cm: CancellationMode = .cancellable) throws(CancellationError) {
    if cm == .cancellable && Task.isCancelled {
        throw CancellationError()
    }
}

public enum CancellationMode: Equatable, Sendable {
    case cancellable
    case nonCancellable
}
