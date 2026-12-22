@testable import AppBundle
import Common
import XCTest

@MainActor
final class UrlSchemeTest: XCTestCase {
    func testAllowlistMapsEachUrlToOneCommand() {
        let expected: [String: UrlSchemeAction] = [
            "aerofractal://arrange": .arrange,
            "aerofractal://float-all": .floatAll,
            "aerofractal://back": .back,
            "aerofractal://forward/": .forward,
            "aerofractal://zoom-out": .zoomOut,
            "aerofractal://zoom-in": .zoomIn,
            "aerofractal://everything": .everything,
            "AeroFractal://Desktop": .desktop,
            "aerofractal://view/3": .view(3),
        ]
        for (url, action) in expected {
            assertEquals(UrlSchemeAction.parse(url), action)
        }
        assertEquals(UrlSchemeAction.everything.command.info.kind, .zoomReset)
        assertEquals(UrlSchemeAction.desktop.command.info.kind, .desktop)
        assertEquals((UrlSchemeAction.view(3).command as? GotoViewCommand)?.args.slot.val, 3)
    }

    func testAnythingElseIsRejected() {
        for url in [
            "aerofractal://exec-and-forget",
            "aerofractal://exec-and-forget?cmd=open%20-a%20Calculator",
            "aerofractal://reload-config",
            "aerofractal://layout%20floating",
            "aerofractal://arrange/now",
            "aerofractal://arrange?x=1",
            "aerofractal://arrange#x",
            "aerofractal://user@arrange",
            "aerofractal://arrange:80",
            "aerofractal://",
            "aerofractal:arrange",
            "https://arrange",
            "",
        ] {
            XCTAssertNil(UrlSchemeAction.parse(url), url)
        }
    }

    func testViewSlotBounds() {
        assertEquals(UrlSchemeAction.parse("aerofractal://view/1"), .view(1))
        assertEquals(UrlSchemeAction.parse("aerofractal://view/9"), .view(9))
        for url in ["aerofractal://view/0", "aerofractal://view/10", "aerofractal://view/-1", "aerofractal://view/x", "aerofractal://view", "aerofractal://view/1/2"] {
            XCTAssertNil(UrlSchemeAction.parse(url), url)
        }
    }
}
