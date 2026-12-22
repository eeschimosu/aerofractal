@testable import AppBundle
import AppKit
import XCTest

@MainActor
private final class FakeTapSource: EventTapSource {
    var installs: [(mask: CGEventMask, active: Bool)] = []
    var uninstalls = 0
    var reenables = 0
    var refuse = false
    var callback: (@MainActor (CGEventType, CGEvent) -> Bool)?

    func install(mask: CGEventMask, active: Bool, callback: @escaping @MainActor (CGEventType, CGEvent) -> Bool) -> Bool {
        if refuse { return false }
        installs.append((mask, active))
        self.callback = callback
        return true
    }

    func uninstall() {
        uninstalls += 1
        callback = nil
    }

    func reenable() { reenables += 1 }
}

@MainActor
private final class Switch {
    var on = true
}

@MainActor
final class EventTapTest: XCTestCase {
    private func event(_ type: CGEventType) -> CGEvent {
        let event = CGEvent(source: nil)!
        event.type = type
        return event
    }

    func testDispositionRouting() {
        let source = FakeTapSource()
        let tap = EventTap(source: source)
        let enabled = Switch()
        tap.isEnabled = { enabled.on }
        assertEquals(source.installs.count, 0) // no handler, no tap

        var seen: [String] = []
        let listener = tap.add(matching: [.scrollWheel], consumes: false) { _ in seen.append("listener"); return .consume }
        assertEquals(source.installs.last?.active, false) // listen-only while nothing may consume
        assertEquals(tap.route(.scrollWheel, event(.scrollWheel)), .pass) // a listen-only tap can't drop events

        let downs = tap.add(matching: [.leftMouseDown, .gesture]) { _ in seen.append("downs"); return .consume }
        tap.add(matching: [.leftMouseDown]) { _ in seen.append("second"); return .pass }
        assertEquals(source.installs.last?.active, true) // promoted while a consuming handler is registered
        let mask = source.installs.last!.mask
        assertTrue(mask & (1 << CGEventType.leftMouseDown.rawValue) != 0)
        assertTrue(mask & (1 << 29) != 0)
        assertTrue(mask & (1 << CGEventType.scrollWheel.rawValue) != 0)
        assertTrue(mask & (1 << CGEventType.leftMouseUp.rawValue) == 0)

        seen = []
        assertEquals(tap.route(.leftMouseDown, event(.leftMouseDown)), .consume)
        assertEquals(seen, ["downs"]) // the first consumer ends the routing
        seen = []
        assertEquals(tap.route(.leftMouseUp, event(.leftMouseUp)), .pass)
        assertEquals(seen, [])
        assertEquals(source.callback?(.gesture, event(.gesture)), true) // the real callback drops consumed events

        let replayed = event(.leftMouseDown) // a click a handler posted back passes every handler
        replayed.setIntegerValueField(.eventSourceUserData, value: EventTap.replayMarker)
        seen = []
        assertEquals(tap.route(.leftMouseDown, replayed), .pass)
        assertEquals(seen, [])

        tap.remove(downs)
        seen = []
        assertEquals(tap.route(.leftMouseDown, event(.leftMouseDown)), .pass)
        assertEquals(seen, ["second"])

        // macOS switched the tap off: it comes back, and the event passes
        assertEquals(source.callback?(.tapDisabledByTimeout, event(.null)), false)
        assertEquals(source.reenables, 1)

        enabled.on = false // gestures.enabled = false: no tap at all
        tap.sync()
        assertNil(tap.installed)
        enabled.on = true
        tap.sync()
        assertNotNil(tap.installed)
        tap.remove(listener)
    }

    func testRefusedTapIsNotInstalled() {
        let source = FakeTapSource()
        source.refuse = true
        let tap = EventTap(source: source)
        tap.isEnabled = { true }
        tap.add(matching: [.leftMouseDown]) { _ in .consume }
        assertNil(tap.installed)
        assertEquals(tap.route(.leftMouseDown, event(.leftMouseDown)), .pass)
    }
}
