@testable import AppBundle
import AppKit
import Common
import os
import XCTest

@MainActor
final class StageCaptureTest: XCTestCase {
    private let retina = StageDisplay(frame: CGRect(x: 0, y: 0, width: 1000, height: 600), backingScale: 2)
    private var url: URL!

    override func setUp() async throws {
        url = FileManager.default.temporaryDirectory.appending(path: "aerofractal-capture-\(UUID().uuidString)/state.json")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    func testCropsScaleByBackingScale() {
        let crops = stageTileCrops([(1, CGRect(x: 0, y: 0, width: 500, height: 600)), (2, CGRect(x: 510, y: 10, width: 490, height: 290.25))], in: retina)
        assertEquals(crops[1], CGRect(x: 0, y: 0, width: 1000, height: 1200))
        assertEquals(crops[2], CGRect(x: 1020, y: 20, width: 980, height: 581))
    }

    func testCropsAreRelativeToTheDisplayOrigin() {
        // A second display left of and above the main one, at backing scale 1 (DeskPad)
        let left = StageDisplay(frame: CGRect(x: -1920, y: -200, width: 1920, height: 1080), backingScale: 1)
        let crops = stageTileCrops([(1, CGRect(x: -1900, y: -180, width: 900, height: 1000))], in: left)
        assertEquals(crops[1], CGRect(x: 20, y: 20, width: 900, height: 1000))
        let right = StageDisplay(frame: CGRect(x: 1000, y: 0, width: 800, height: 600), backingScale: 2)
        assertEquals(stageTileCrops([(1, CGRect(x: 1100, y: 50, width: 100, height: 100))], in: right)[1], CGRect(x: 200, y: 100, width: 200, height: 200))
    }

    func testCropsClipToTheDisplayAndDropWindowsElsewhere() {
        let crops = stageTileCrops([
            (1, CGRect(x: 900, y: 500, width: 300, height: 300)), // half off the bottom-right corner
            (2, CGRect(x: 1200, y: 0, width: 300, height: 300)), // other display
            (3, CGRect(x: 10, y: 10, width: 0, height: 100)), // empty
        ], in: retina)
        assertEquals(crops[1], CGRect(x: 1800, y: 1000, width: 200, height: 200))
        XCTAssertNil(crops[2])
        XCTAssertNil(crops[3])
    }

    func testNoPermissionGivesFallbackWithoutTouchingSck() async {
        let calls = OSAllocatedUnfairLock(initialState: 0)
        let p = provider(granted: false, calls: calls)
        let pictures = await p.pictures([req(1, docked: true), req(2, docked: false)], on: retina)
        XCTAssertTrue(pictures[1]!.isFallback)
        XCTAssertTrue(pictures[2]!.isFallback)
        assertEquals(calls.withLock { $0 }, 0)
    }

    func testNoPermissionAsksOnceEver() async {
        let store = StateStore(url: url)
        let requests = OSAllocatedUnfairLock(initialState: 0)
        let p = provider(granted: false, requests: requests, store: store)
        _ = await p.pictures([req(1, docked: true)], on: retina)
        _ = await p.pictures([req(2, docked: true)], on: retina)
        assertEquals(requests.withLock { $0 }, 1)
        // A relaunch remembers that it asked
        store.flush()
        let relaunched = provider(granted: false, requests: requests, store: StateStore(url: url))
        let pictures = await relaunched.pictures([req(3, docked: true)], on: retina)
        assertEquals(requests.withLock { $0 }, 1)
        XCTAssertTrue(pictures[3]!.isFallback)
    }

    func testGrantedNeverAsks() async {
        let requests = OSAllocatedUnfairLock(initialState: 0)
        let p = provider(granted: true, requests: requests)
        _ = await p.pictures([req(1, docked: true)], on: retina)
        assertEquals(requests.withLock { $0 }, 0)
    }

    func testDockedWindowsAreCutFromOneDisplayShotFloatsCapturedPerWindow() async {
        let displayShots = OSAllocatedUnfairLock(initialState: [CGSize]())
        let windowShots = OSAllocatedUnfairLock(initialState: [StageCaptureRequest]())
        let p = StageCaptureProvider(backend: StageCaptureBackend(
            preflight: { true },
            request: {},
            makeSession: { { r in windowShots.withLock { $0.append(r) }; return makeTestImage(width: 4, height: 4, white: 0.5) } },
            captureDisplay: { _, size in
                displayShots.withLock { $0.append(size) }
                return makeTestImage(width: Int(size.width), height: Int(size.height), white: 0.5)
            },
        ))
        let pictures = await p.pictures([
            StagePictureRequest(windowId: 1, generation: 0, rect: CGRect(x: 0, y: 0, width: 500, height: 600), isFloating: false),
            StagePictureRequest(windowId: 2, generation: 0, rect: CGRect(x: 500, y: 0, width: 500, height: 300), isFloating: false),
            StagePictureRequest(windowId: 3, generation: 0, rect: CGRect(x: 100, y: 100, width: 150.2, height: 100), isFloating: true),
        ], on: retina)
        assertEquals(displayShots.withLock { $0 }, [CGSize(width: 2000, height: 1200)])
        assertEquals(windowShots.withLock { $0.map(\.windowId) }, [3])
        assertEquals(windowShots.withLock { $0.first?.pixelSize }, CGSize(width: 300, height: 200))
        assertEquals(pictures[1]!.image.map { CGSize(width: $0.width, height: $0.height) }, CGSize(width: 1000, height: 1200))
        assertEquals(pictures[2]!.image.map { CGSize(width: $0.width, height: $0.height) }, CGSize(width: 1000, height: 600))
        XCTAssertNotNil(pictures[3]!.image)
    }

    func testBlackTileFallsBackToCacheThenFallback() async {
        let white = OSAllocatedUnfairLock(initialState: CGFloat(0.5))
        let p = provider(granted: true, display: { size in makeTestImage(width: Int(size.width), height: Int(size.height), white: white.withLock { $0 }) })
        let first = await p.pictures([req(1, docked: true)], on: retina)
        let cached = first[1]!.image
        XCTAssertNotNil(cached)
        white.withLock { $0 = 0 }
        let second = await p.pictures([req(1, docked: true, generation: 1), req(2, docked: true)], on: retina)
        XCTAssertTrue(second[1]!.image === cached)
        XCTAssertTrue(second[2]!.isFallback)
    }

    func testCacheIsKeyedByWindowAndGeneration() async {
        let calls = OSAllocatedUnfairLock(initialState: 0)
        let p = provider(granted: true, calls: calls)
        _ = await p.pictures([req(1, docked: true), req(2, docked: false)], on: retina)
        assertEquals(calls.withLock { $0 }, 2)
        _ = await p.pictures([req(1, docked: true), req(2, docked: false)], on: retina)
        assertEquals(calls.withLock { $0 }, 2) // same generations: served from the cache
        _ = await p.pictures([req(1, docked: true, generation: 1), req(2, docked: false)], on: retina)
        assertEquals(calls.withLock { $0 }, 3)
        XCTAssertNotNil(p.cachedPicture(for: 1))
        p.forget(windowIds: [1])
        XCTAssertNil(p.cachedPicture(for: 1))
    }

    func testFallbackPictureHasTilePixelSizeAndIsNotBlack() {
        let image = stageFallbackPicture(info: StageTileInfo(title: "Doc", appName: "Finder", bundleId: nil), pointSize: CGSize(width: 120, height: 80), backingScale: 2)
        assertEquals(image.map { CGSize(width: $0.width, height: $0.height) }, CGSize(width: 240, height: 160))
        XCTAssertFalse(image!.isMostlyBlack)
        XCTAssertNil(stageFallbackPicture(info: nil, pointSize: .zero, backingScale: 2))
    }

    func testFakeProvider() async {
        let fake = FakeStagePictureProvider(hasPermission: true)
        fake.failingWindowIds = [2]
        let pictures = await fake.pictures([req(1, docked: true), req(2, docked: true)], on: retina)
        XCTAssertNotNil(pictures[1]!.image)
        XCTAssertTrue(pictures[2]!.isFallback)
        assertEquals(fake.calls.count, 1)
        fake.hasPermission = false
        let denied = await fake.pictures([req(1, docked: true)], on: retina)
        XCTAssertTrue(denied[1]!.isFallback)
    }

    private func req(_ id: UInt32, docked: Bool, generation: UInt64 = 0) -> StagePictureRequest {
        StagePictureRequest(windowId: id, generation: generation, rect: CGRect(x: 100 * CGFloat(id), y: 0, width: 100, height: 100), isFloating: !docked)
    }

    private func provider(
        granted: Bool,
        calls: OSAllocatedUnfairLock<Int> = .init(initialState: 0),
        requests: OSAllocatedUnfairLock<Int> = .init(initialState: 0),
        store: StateStore? = nil,
        display: @escaping @Sendable (CGSize) -> CGImage? = { size in makeTestImage(width: Int(size.width), height: Int(size.height), white: 0.5) },
    ) -> StageCaptureProvider {
        StageCaptureProvider(backend: StageCaptureBackend(
            preflight: { granted },
            request: { requests.withLock { $0 += 1 } },
            makeSession: { { _ in calls.withLock { $0 += 1 }; return makeTestImage(white: 0.5) } },
            captureDisplay: { _, size in calls.withLock { $0 += 1 }; return display(size) },
        ), store: store ?? StateStore(url: url))
    }
}
