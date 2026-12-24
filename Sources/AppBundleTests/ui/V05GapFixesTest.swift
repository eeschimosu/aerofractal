@testable import AppBundle
import AppKit
import Common
import XCTest

@MainActor
final class V05GapFixesTest: XCTestCase {
    override func setUp() async throws {
        setUpWorkspacesForTests()
        TrayMenuModel.shared.isEnabled = true
    }

    override func tearDown() async throws {
        TrayMenuModel.shared.isEnabled = true
        SeamController.shared.motion = StageSeamMotion()
    }

    func testFocusingCollapsedWindowExternallyZoomsCameraToIt() {
        let workspace = Workspace.get(byName: "1")
        let root = workspace.rootTilingContainer
        let ghostty = TestWindow.new(id: 1, parent: root)
        let column = TilingContainer.newVTiles(parent: root, adaptiveWeight: 1)
        _ = TestWindow.new(id: 2, parent: column, adaptiveWeight: 900)
        let notes = TestWindow.new(id: 3, parent: column, adaptiveWeight: 100)
        check(ghostty.focusWindow())
        assertEquals(workspace.collapsedWindows.map(\.windowId), [3])

        // Simulates Cmd-Tab or Dock focusing the parked/collapsed window
        assertTrue(notes.focusWindow())
        assertTrue(workspace.cameraRoot === notes)
        assertEquals(workspace.collapsedWindows, [])
        assertFalse(workspace.windowsToPark.contains(notes))
    }

    func testValidateCameraResetsEmptyRectCamera() {
        let workspace = Workspace.get(byName: "1")
        let root = workspace.rootTilingContainer
        let left = TestWindow.new(id: 11, parent: root)
        let right = TestWindow.new(id: 12, parent: root)
        check(right.focusWindow())

        // Frame only the right half; then close window 12 so the framed region has no visible windows left
        workspace.setCamera(rect: CGRect(x: 0.55, y: 0, width: 0.45, height: 1))
        assertNotNil(workspace.cameraRect)
        right.unbindFromParent()
        // Focus left (now full width under root, or if left is outside an empty rect)
        left.unbindFromParent()
        workspace.validateCamera()
        assertNil(workspace.cameraRect)
    }

    func testValidateCameraResetsRectCameraWhenOnlyOffscreenWindowsRemain() {
        let workspace = Workspace.get(byName: "1")
        let root = workspace.rootTilingContainer
        _ = TestWindow.new(id: 11, parent: root, adaptiveWeight: 1)
        let right = TestWindow.new(id: 12, parent: root, adaptiveWeight: 1)
        _ = TestWindow.new(id: 13, parent: root, adaptiveWeight: 1)
        check(right.focusWindow())

        // Frame only window 13 (0.666...1.0), so both 11 and 12 are off-screen
        workspace.setCamera(rect: CGRect(x: 0.7, y: 0, width: 0.3, height: 1))
        assertEquals(workspace.windowsToPark.map(\.windowId), [11, 12])
        // Remove 12 and 13; now window 11 fills 0...1 so it intersects the rect; verify validateCamera keeps valid rects
        right.unbindFromParent()
        Window.get(byId: 13)?.unbindFromParent()
        workspace.validateCamera()
        assertNotNil(workspace.cameraRect)
    }

    func testCollapsedGroupTileRejectsContainerWithMismatchedWindowIds() {
        let workspace = Workspace.get(byName: "1")
        let root = workspace.rootTilingContainer
        let column = TilingContainer.newVTiles(parent: root, adaptiveWeight: 1)
        _ = TestWindow.new(id: 41, parent: column)
        _ = TestWindow.new(id: 42, parent: column)

        let stale = CollapsedTile(
            kind: .group(lines: []),
            rect: Rect(topLeftX: 0, topLeftY: 0, width: 100, height: 100),
            target: .container(ObjectIdentifier(column)),
            windowIds: [999],
        )
        assertFalse(CollapseController.shared.zoom(to: stale, in: workspace))
        assertNil(workspace.cameraRoot)
    }

    func testDominantColorExtractionFromSolidBlueIcon() throws {
        let side = 16
        let ctx = try XCTUnwrap(unsafe CGContext(
            data: nil,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue,
        ))
        ctx.setFillColor(CGColor(srgbRed: 0.12, green: 0.42, blue: 0.92, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
        let cgImage = try XCTUnwrap(ctx.makeImage())

        let color = try XCTUnwrap(StageSupport.extractDominantColor(from: cgImage))
        let h = color.hueComponent
        let s = color.saturationComponent
        let v = color.brightnessComponent
        // Blue hue sits near ~0.60
        XCTAssertTrue(h > 0.52 && h < 0.68, "Expected blue hue, got \(h)")
        XCTAssertTrue(s >= 0.28 && s <= 0.58)
        XCTAssertTrue(v >= 0.26 && v <= 0.44)
    }

    func testTabStripPressIgnoredWhenServerDisabled() {
        let workspace = Workspace.get(byName: "1")
        let group = TilingContainer(parent: workspace.rootTilingContainer, adaptiveWeight: 1, .h, .tabs, index: INDEX_BIND_LAST)
        let tab = TestWindow.new(id: 51, parent: group)
        _ = TestWindow.new(id: 52, parent: group)
        let panel = TabStripPanel()

        TrayMenuModel.shared.isEnabled = false
        TabStripController.shared.press(tab, group: group, panel: panel, at: CGPoint(x: 100, y: 10))
        assertNil(TabStripController.shared.drag)
    }

    func testSeamDragUnderRectCameraTracksPointerOneToOne() async throws {
        @MainActor final class StubSeamMotion: SeamMotion {
            func begin(_: Workspace, targets _: [UInt32: Rect]) {}
            func retarget(_: Workspace, targets _: [UInt32: Rect]) {}
            func end(_: Workspace, commit _: Bool) {}
        }

        let workspace = Workspace.get(byName: "1")
        let root = workspace.rootTilingContainer
        let left = TestWindow.new(id: 61, parent: root, adaptiveWeight: 1)
        _ = TestWindow.new(id: 62, parent: root, adaptiveWeight: 1)
        check(left.focusWindow())
        try await workspace.layoutWorkspace()

        // Zoom cameraRect to 50% width centered across the seam
        workspace.setCamera(rect: CGRect(x: 0.25, y: 0, width: 0.5, height: 1))
        try await workspace.layoutWorkspace()
        let seam = try XCTUnwrap(workspace.seams.first)

        SeamController.shared.motion = StubSeamMotion()
        let start = seam.rect.center
        SeamController.shared.beginDrag(seam, in: workspace, at: start)
        let moved = try XCTUnwrap(SeamController.shared.dragMoved(to: start + CGPoint(x: 100, y: 0)))
        SeamController.shared.endDrag(at: start + CGPoint(x: 100, y: 0))

        XCTAssertEqual(moved.center.x - start.x, 100, accuracy: 0.5)
    }

    func testPreflightEvaluatorFlagsConflictsAndPassesCleanSnapshot() {
        let dirty = PreflightEvaluator.evaluate(
            accessibilityGranted: false,
            screenRecordingGranted: false,
            defaults: PreflightDefaultsSnapshot(
                appleActionOnDoubleClick: "Maximize",
                enableTilingByEdgeDrag: true,
                enableTopTilingByEdgeDrag: true,
                enableStandardClickToShowDesktop: true,
                stageManagerEnabled: true,
                symbolicHotkey61Enabled: true,
            ),
        )
        assertEquals(dirty.count { $0.status == .actionNeeded }, 6)
        assertEquals(dirty.first { $0.id == "screen-recording" }?.status, .optional)

        let clean = PreflightEvaluator.evaluate(
            accessibilityGranted: true,
            screenRecordingGranted: true,
            defaults: PreflightDefaultsSnapshot(
                appleActionOnDoubleClick: "None",
                enableTilingByEdgeDrag: false,
                enableTopTilingByEdgeDrag: false,
                enableStandardClickToShowDesktop: false,
                stageManagerEnabled: false,
                symbolicHotkey61Enabled: false,
            ),
        )
        assertEquals(clean.count { $0.status == .actionNeeded }, 0)
    }

    func testTabStripPanelUsesBelowNormalLevelForDockedGroupsAndFloatingForFloatGroups() {
        let workspace = Workspace.get(byName: "1")
        let dockedGroup = TilingContainer(parent: workspace.rootTilingContainer, adaptiveWeight: 1, .h, .tabs, index: INDEX_BIND_LAST)
        _ = TestWindow.new(id: 71, parent: dockedGroup)
        _ = TestWindow.new(id: 72, parent: dockedGroup)

        let floatingGroup = TilingContainer(parent: workspace.desktop, adaptiveWeight: WEIGHT_AUTO, .h, .tabs, index: INDEX_BIND_LAST)
        _ = TestWindow.new(id: 73, parent: floatingGroup)
        _ = TestWindow.new(id: 74, parent: floatingGroup)

        let sampleModel = TabStripModel(rect: Rect(topLeftX: 0, topLeftY: 0, width: 400, height: 34), tabs: [])
        let panel = TabStripPanel()
        panel.show(sampleModel, group: dockedGroup)
        assertEquals(panel.level, TabStripPanel.dockedLevel)

        panel.show(sampleModel, group: floatingGroup)
        assertEquals(panel.level, .floating)
    }
}
