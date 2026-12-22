@testable import AppBundle
import AppKit
import Common
import XCTest

@MainActor
private final class NullTapSource: EventTapSource {
    func install(mask _: CGEventMask, active _: Bool, callback _: @escaping @MainActor (CGEventType, CGEvent) -> Bool) -> Bool { true }
    func uninstall() {}
    func reenable() {}
}

/// Sessions that wait for an event the tap may lose: a gesture's end, a mouse-up
@MainActor
final class GestureSessionTest: XCTestCase {
    private var workspace: Workspace!
    private var tap: EventTap!
    private let enabled = Box(true)

    private final class Box {
        var value: Bool
        init(_ value: Bool) { self.value = value }
    }

    override func setUp() async throws {
        setUpWorkspacesForTests()
        workspace = Workspace.get(byName: name)
        TestWindow.new(id: 11, parent: workspace.rootTilingContainer)
        TestWindow.new(id: 12, parent: workspace.rootTilingContainer)
        assertTrue(Window.get(byId: 11)!.focusWindow())
        try await workspace.layoutWorkspace()
        tap = EventTap(source: NullTapSource())
        tap.isEnabled = { [enabled] in enabled.value }
        GestureControllers.register(tap)
        PinchController.shared.relayout = {}
        FrameController.shared.switchMode = { _ in }
    }

    override func tearDown() async throws {
        PinchController.shared.cancel()
        FrameController.shared.reset()
        GreenButtonController.shared.swallowUp = false
        PinchController.shared.relayout = { scheduleCancellableCompleteRefreshSession(.globalObserver("pinch")) }
        FrameController.shared.switchMode = { await activateMode_nonCancellable($0) }
    }

    private func mouse(_ type: CGEventType, at point: CGPoint, flags: CGEventFlags = []) -> CGEvent {
        let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)!
        event.flags = flags
        return event
    }

    func testGestureWithoutEndEventSettlesAfterWatchdog() async throws {
        let pinch = PinchController.shared
        assertNotNil(pinch.start(.pan, at: workspace.layoutRect.center))
        assertTrue(pinch.isActive)
        try await Task.sleep(for: PinchController.watchdog + .milliseconds(200))
        assertFalse(pinch.isActive) // settled although no ended/cancelled event came
        assertNil(workspace.cameraRoot) // the unit camera fits the root best
    }

    func testUninstallingTheTapEndsTheGesture() {
        let pinch = PinchController.shared
        assertNotNil(pinch.start(.pinch, at: workspace.layoutRect.center))
        assertTrue(pinch.isActive)
        enabled.value = false // gestures.enabled switched off by a reload
        tap.sync()
        assertFalse(pinch.isActive)
    }

    func testLostMouseUpDoesNotArmTheNextClick() {
        let point = workspace.layoutRect.center
        assertEquals(tap.route(.leftMouseDown, mouse(.leftMouseDown, at: point, flags: [.maskCommand, .maskShift])), .consume)
        assertTrue(FrameController.shared.isArmed)
        // The mouse-up never came. The next plain click is the app's: its drag and up pass
        assertEquals(tap.route(.leftMouseDown, mouse(.leftMouseDown, at: point)), .pass)
        assertFalse(FrameController.shared.isArmed)
        assertEquals(tap.route(.leftMouseDragged, mouse(.leftMouseDragged, at: CGPoint(x: point.x + 200, y: point.y))), .pass)
        assertEquals(tap.route(.leftMouseUp, mouse(.leftMouseUp, at: CGPoint(x: point.x + 200, y: point.y))), .pass)
        assertNil(workspace.cameraRect)
    }

    func testLostGreenButtonMouseUpIsNotSwallowedLater() {
        let point = workspace.layoutRect.center
        GreenButtonController.shared.swallowUp = true // a consumed green click whose up was lost
        assertEquals(tap.route(.leftMouseDown, mouse(.leftMouseDown, at: point)), .pass)
        assertEquals(tap.route(.leftMouseUp, mouse(.leftMouseUp, at: point)), .pass)
    }

    func testRectCameraIsValidated() {
        workspace.setCamera(rect: CGRect(x: 0.5, y: -0.5, width: 1, height: 1))
        assertEquals(workspace.cameraRect, CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)) // clamped into the root
        workspace.setCamera(rect: CGRect(x: CGFloat.nan, y: 0, width: 0.5, height: 0.5))
        assertNil(workspace.cameraRect)
        workspace.setCamera(rect: CGRect(x: 0.2, y: 0.2, width: 0, height: 0.5))
        assertNil(workspace.cameraRect)
        workspace.setCamera(rect: CGRect(x: 0, y: 0, width: 0.5, height: 1))
        workspace.floatAll()
        assertNil(workspace.cameraRect) // float-all resets a rect camera too
    }
}
