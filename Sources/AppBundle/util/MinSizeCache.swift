import AppKit
import Common

/// Per app (bundle id), the smallest size its windows take (plan v0.4 §11, "Apps refuse frames"). Learnt at the stage's
/// settle and kept in `StateStore`, so it survives a restart. Collapse and seams read it
@MainActor
final class MinSizeCache {
    static let shared = MinSizeCache(store: .shared)

    private let store: StateStore

    init(store: StateStore) {
        self.store = store
    }

    func minSize(bundleId: String?) -> CGSize? {
        bundleId.flatMap { store.state.minSizes[$0] }
    }

    var all: [String: CGSize] { store.state.minSizes }

    func minSize(of window: Window) -> CGSize? {
        minSize(bundleId: window.app.rawAppBundleId)
    }

    /// `target` is the rect the layout applied, `actual` what the window reads back once settled. A side read back
    /// larger than the target raises the app's minimum to it; a refusal never lowers it, so two windows of one app with
    /// different minimums can't take turns. A side taken below the cached minimum proves that minimum stale, so it is
    /// forgotten, never lowered. A window the app did not move to the target's origin ignored the frame (busy or slow), which
    /// says nothing about its minimum. True: the cache changed
    @discardableResult
    func record(bundleId: String?, target: Rect, actual: Rect, tolerance: CGFloat = StageController.settleTolerance) -> Bool {
        guard let bundleId, abs(actual.minX - target.minX) <= tolerance, abs(actual.minY - target.minY) <= tolerance else {
            return false
        }
        func learn(cached: CGFloat, target: CGFloat, actual: CGFloat) -> CGFloat {
            if actual > target + tolerance { return max(cached, actual) }
            return cached > actual + tolerance ? 0 : cached
        }
        let old = store.state.minSizes[bundleId] ?? .zero
        let new = CGSize(
            width: learn(cached: old.width, target: target.width, actual: actual.width),
            height: learn(cached: old.height, target: target.height, actual: actual.height),
        )
        if new == old { return false }
        store.update { $0.minSizes[bundleId] = new == .zero ? nil : new }
        return true
    }
}
