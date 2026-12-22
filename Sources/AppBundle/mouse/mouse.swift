import AppKit
import Common
import os

let dockLog = Logger(subsystem: aeroSpaceAppId, category: "dock")

@MainActor var currentlyManipulatedWithMouseWindowId: UInt32? = nil
var isLeftMouseButtonDown: Bool { NSEvent.pressedMouseButtons == 1 }

@MainActor
func isManipulatedWithMouse(_ window: Window) async throws -> Bool {
    try await (!window.isHiddenInCorner && // Don't allow to resize/move windows of hidden workspaces
        isLeftMouseButtonDown &&
        (currentlyManipulatedWithMouseWindowId == nil || window.windowId == currentlyManipulatedWithMouseWindowId))
        .andAsync { @Sendable @MainActor in try await getNativeFocusedWindow(.cancellable) == window }
}

/// Same motivation as in monitorFrameNormalized
var mouseLocation: CGPoint { NSEvent.mouseLocation.withYAxisFlipped }

/// Plan §11 "AX echo": our own `setAxFrame` produces `kAXMoved`/`kAXResized`. While the button is down for another reason
/// (a seam drag, a settle under a held button) the observers would read that echo as the user's move or resize. A
/// notification is ignored only when its rect matches the frame we applied (2 pt). The 500 ms lifetime only cleans up
final class ExpectedFrames: Sendable {
    static let shared = ExpectedFrames()
    static let lifetime: Duration = .milliseconds(500)
    static let tolerance: CGFloat = 2

    private struct Entry {
        let topLeft: CGPoint?
        let size: CGSize?
        let at: ContinuousClock.Instant
    }

    private let entries = OSAllocatedUnfairLock<[UInt32: Entry]>(initialState: [:])
    private let now: @Sendable () -> ContinuousClock.Instant

    init(now: @escaping @Sendable () -> ContinuousClock.Instant = { ContinuousClock.now }) {
        self.now = now
    }

    func record(_ windowId: UInt32, topLeft: CGPoint?, size: CGSize?) {
        let now = now()
        entries.withLock { entries in
            entries = entries.filter { now - $0.value.at < Self.lifetime }
            entries[windowId] = Entry(topLeft: topLeft, size: size, at: now)
        }
    }

    /// Cheap pre-check, so the observers read the AX rect only for windows we just moved
    func isRecent(_ windowId: UInt32) -> Bool {
        let now = now()
        return entries.withLock { $0[windowId].map { now - $0.at < Self.lifetime } ?? false }
    }

    func isEcho(_ windowId: UInt32, _ rect: Rect) -> Bool {
        let now = now()
        guard let entry = entries.withLock({ $0[windowId] }), now - entry.at < Self.lifetime else { return false }
        let t = Self.tolerance
        let originMatches = entry.topLeft.map { abs($0.x - rect.topLeftX) <= t && abs($0.y - rect.topLeftY) <= t } ?? true
        let sizeMatches = entry.size.map { abs($0.width - rect.width) <= t && abs($0.height - rect.height) <= t } ?? true
        return originMatches && sizeMatches
    }
}

/// True when the AX frame of `window` is one we applied ourselves a moment ago
@MainActor
func isOwnFrameEcho(_ window: Window, frames: ExpectedFrames = .shared) async throws -> Bool {
    guard frames.isRecent(window.windowId), let rect = try await window.getAxRect(.cancellable) else { return false }
    return frames.isEcho(window.windowId, rect)
}
