@testable import AppBundle
import Common
import XCTest

@MainActor
final class MinSizeCacheTest: XCTestCase {
    private var stage: StageController { StageController.shared }
    private var layoutRequests = 0

    override func setUp() async throws {
        setUpWorkspacesForTests()
        stage.tearDown()
        layoutRequests = 0
        stage.presenter = FakeStagePresenter()
        stage.provider = FakeStagePictureProvider()
        stage.requestLayoutAfterAbort = { [unowned self] in layoutRequests += 1 }
    }

    override func tearDown() async throws {
        stage.tearDown()
        stage.presenter = nil
        stage.provider = nil
        stage.applyLayout = StageController.runRealLayout
        stage.requestLayoutAfterAbort = { scheduleCancellableCompleteRefreshSession(.stage) }
    }

    /// One stage transition to the current tree, through the settle poll
    private func transition() async {
        assertTrue(stage.interceptLayout())
        await stage.task?.value
        (stage.presenter as? FakeStagePresenter)?.animations.last?.completion()
        await stage.task?.value
    }

    func testRecordsAtSettleOnlyWhenLarger() async throws {
        let workspace = Workspace.get(byName: "1")
        let root = workspace.rootTilingContainer
        let left = TestWindow.new(id: 1, parent: root)
        let right = TestWindow.new(id: 2, parent: root)
        check(left.focusWindow())
        let minWidth: CGFloat = 600
        // An app that refuses frames narrower than its minimum, but still moves the window where it is told
        stage.applyLayout = {
            try? await workspace.layoutWorkspace()
            for window in [left, right] {
                guard let rect = try? await window.getAxRect(.nonCancellable), rect.width < minWidth else { continue }
                window.setAxFrame(nil, CGSize(width: minWidth, height: rect.height))
            }
        }
        assertFalse(stage.interceptLayout())
        try await workspace.layoutWorkspace()
        let bundleId = TestApp.shared.rawAppBundleId

        // Both take their frames: nothing is learnt
        left.setWeight(.h, 1200)
        right.setWeight(.h, 720)
        await transition()
        assertNil(MinSizeCache.shared.minSize(bundleId: bundleId))
        assertEquals(layoutRequests, 0)

        // The right one gets 400 pt and reads back 600 at the timeout: that is the app's minimum, and the layout runs again
        left.setWeight(.h, 1520)
        right.setWeight(.h, 400)
        await transition()
        assertEquals(MinSizeCache.shared.minSize(bundleId: bundleId), CGSize(width: minWidth, height: 0))
        assertEquals(layoutRequests, 1)
        assertEquals(workspace.collapsedWindows, [right])
    }

    /// A float of the same app, smaller than the docked window's minimum, must not make the cache forget it: that would
    /// re-lay out, un-collapse the docked window, re-teach the minimum and loop
    func testFloatsNeverTeachTheCache() async throws {
        let workspace = Workspace.get(byName: "1")
        let root = workspace.rootTilingContainer
        let left = TestWindow.new(id: 1, parent: root)
        let right = TestWindow.new(id: 2, parent: root)
        let desktop = workspace.desktop
        let float = TestWindow.new(id: 3, parent: desktop)
        float.floatPlacement = FloatPlacement(x: 0.1, y: 0.1, width: 0.5, height: 0.3)
        check(left.focusWindow())
        let minWidth: CGFloat = 600
        stage.applyLayout = {
            try? await workspace.layoutWorkspace()
            for window in [left, right] {
                guard let rect = try? await window.getAxRect(.nonCancellable), rect.width < minWidth else { continue }
                window.setAxFrame(nil, CGSize(width: minWidth, height: rect.height))
            }
        }
        assertFalse(stage.interceptLayout())
        try await workspace.layoutWorkspace()
        let bundleId = TestApp.shared.rawAppBundleId

        left.setWeight(.h, 1100)
        right.setWeight(.h, 400)
        desktop.setWeight(.h, 420)
        await transition()
        assertEquals(MinSizeCache.shared.minSize(bundleId: bundleId), CGSize(width: minWidth, height: 0))
        assertEquals(layoutRequests, 1)
        assertEquals(workspace.collapsedWindows, [right])

        // The Desktop moves its float, which takes a frame far below 600 pt: no forgetting, no second layout
        left.setWeight(.h, 1000)
        desktop.setWeight(.h, 520)
        await transition()
        assertTrue(try XCTUnwrap(float.lastAppliedLayoutPhysicalRect).width < minWidth)
        assertEquals(MinSizeCache.shared.minSize(bundleId: bundleId), CGSize(width: minWidth, height: 0))
        assertEquals(layoutRequests, 1)
    }

    func testMinSizesPersistAsTheirOwnField() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "aerofractal-state-\(UUID().uuidString)/state.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = StateStore(url: url)
        let cache = MinSizeCache(store: store)
        let target = Rect(topLeftX: 10, topLeftY: 20, width: 300, height: 200)
        assertTrue(cache.record(bundleId: "com.apple.dt.Xcode", target: target, actual: Rect(topLeftX: 10, topLeftY: 20, width: 800, height: 500)))
        // Not moved to the target: the app ignored the frame, which says nothing about its minimum
        assertFalse(cache.record(bundleId: "com.apple.Notes", target: target, actual: Rect(topLeftX: 400, topLeftY: 20, width: 800, height: 500)))
        store.update { $0.dontArrange = ["com.apple.Notes"] }
        store.flush()
        assertEquals(MinSizeCache(store: StateStore(url: url)).minSize(bundleId: "com.apple.dt.Xcode"), CGSize(width: 800, height: 500))
        assertNil(MinSizeCache(store: StateStore(url: url)).minSize(bundleId: "com.apple.Notes"))

        // A corrupt neighbour leaves the minimum sizes alone, and a corrupt minimum leaves the neighbours alone
        try Data(#"{"dontArrange": 5, "minSizes": {"com.apple.dt.Xcode": [800, 500]}}"#.utf8).write(to: url)
        assertEquals(MinSizeCache(store: StateStore(url: url)).minSize(bundleId: "com.apple.dt.Xcode"), CGSize(width: 800, height: 500))
        try Data(#"{"dontArrange": ["com.apple.Notes"], "minSizes": "corrupt"}"#.utf8).write(to: url)
        let reloaded = StateStore(url: url)
        assertEquals(reloaded.state.dontArrange, ["com.apple.Notes"])
        assertTrue(reloaded.state.minSizes.isEmpty)

        // A smaller refusal (another window of the app) never lowers it; taking a frame below it forgets it
        let lower = MinSizeCache(store: StateStore(url: url))
        lower.record(bundleId: "com.apple.dt.Xcode", target: target, actual: Rect(topLeftX: 10, topLeftY: 20, width: 900, height: 600))
        assertFalse(lower.record(bundleId: "com.apple.dt.Xcode", target: target, actual: Rect(topLeftX: 10, topLeftY: 20, width: 700, height: 400)))
        assertEquals(lower.minSize(bundleId: "com.apple.dt.Xcode"), CGSize(width: 900, height: 600))
        assertTrue(lower.record(bundleId: "com.apple.dt.Xcode", target: target, actual: target))
        assertNil(lower.minSize(bundleId: "com.apple.dt.Xcode"))
    }

    func testSeamMinimumUsesTheCachedMinimum() async throws {
        let workspace = Workspace.get(byName: "1")
        let root = workspace.rootTilingContainer
        let left = TestWindow.new(id: 1, parent: root)
        let right = TestWindow.new(id: 2, parent: root)
        check(left.focusWindow())
        try await workspace.layoutWorkspace()
        let seam = try XCTUnwrap(workspace.seams.first)
        assertEquals(SeamDrag(seam, innerGap: 0).weights(forDelta: 10000).after, SeamDrag.minLength)

        MinSizeCache.shared.record(
            bundleId: TestApp.shared.rawAppBundleId,
            target: Rect(topLeftX: 0, topLeftY: 0, width: 300, height: 500),
            actual: Rect(topLeftX: 0, topLeftY: 0, width: 700, height: 500),
        )
        let drag = SeamDrag(seam, innerGap: 0)
        assertEquals(drag.weights(forDelta: 10000).after, 700)
        assertEquals(drag.weights(forDelta: -10000).before, 700)

        // A side already below its minimum (collapsed) starts at its own length: a small move doesn't jump it to 700
        left.setWeight(.h, 1520)
        right.setWeight(.h, 400)
        let collapsedSide = SeamDrag(seam, innerGap: 0)
        assertEquals(collapsedSide.weights(forDelta: -1).after, 401)
        assertEquals(collapsedSide.weights(forDelta: 10000).after, 400)
    }
}
