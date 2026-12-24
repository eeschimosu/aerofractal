@testable import AppBundle
import AppKit
import Common
import ImageIO
import UniformTypeIdentifiers
import XCTest

private struct FixtureMonitor: Monitor {
    var monitorAppKitNsScreenScreensId = 1
    var name = "fixture"
    var rect = Rect(topLeftX: 0, topLeftY: 0, width: 1920, height: 1080)
    var visibleRect = Rect(topLeftX: 0, topLeftY: 25, width: 1920, height: 1055)
    var width: CGFloat { rect.width }
    var height: CGFloat { rect.height }
    var isMain = true
}

/// Two docked windows side by side plus a float; the target is a zoom into the left window
private enum StageFixture {
    static let display = Rect(topLeftX: 0, topLeftY: 0, width: 1920, height: 1080)
    static let frame = Rect(topLeftX: 0, topLeftY: 25, width: 1920, height: 1055)
    static let image = makeTestImage(width: 4, height: 4)
    static let tiles = [
        StageTile(windowId: 1, rect: Rect(topLeftX: 0, topLeftY: 25, width: 960, height: 1055), bundleId: "com.mitchellh.ghostty", image: image),
        StageTile(windowId: 2, rect: Rect(topLeftX: 960, topLeftY: 25, width: 960, height: 1055), bundleId: "com.google.Chrome", image: nil),
        StageTile(windowId: 3, rect: Rect(topLeftX: 700, topLeftY: 300, width: 400, height: 300), bundleId: nil, image: nil),
    ]
    static let zoomed: [UInt32: Rect] = [
        1: Rect(topLeftX: 0, topLeftY: 25, width: 1920, height: 1055),
        2: Rect(topLeftX: 1920, topLeftY: 25, width: 1920, height: 1055), // flies off to the right
    ]
}

private final class FakeClock {
    var t: CFTimeInterval = 0
}

@MainActor
final class StagePanelTest: XCTestCase {
    private var iconLoads: [String?] = []
    private var scheduled: [(delay: TimeInterval, body: @MainActor () -> Void)] = []

    private func makeTree(_ clock: FakeClock = FakeClock()) -> StageLayerTree {
        let tree = StageLayerTree(now: { clock.t }, loadIcon: { [unowned self] in
            iconLoads.append($0)
            return NSImage(size: NSSize(width: 16, height: 16))
        })
        tree.render(tiles: StageFixture.tiles, wallpaper: StageFixture.image, displayRect: StageFixture.display, frame: StageFixture.frame, scale: 2)
        return tree
    }

    private func makePanel(_ clock: FakeClock = FakeClock()) -> StagePanel {
        StagePanel(tree: makeTree(clock), after: { [unowned self] in scheduled.append(($0, $1)) })
    }

    func testLayerTreeFromFixture() {
        let tree = makeTree()
        assertEquals(tree.order, [1, 2, 3])
        // backdrop, then tiles in drawing order
        assertEquals(tree.root.sublayers?.count, 1 + 3)
        XCTAssertTrue(tree.root.sublayers?.first === tree.backdrop)
        XCTAssertTrue(tree.root.sublayers?.last === tree.tileLayers[3]!.tile)
        assertEquals(tree.root.backgroundColor?.alpha, 1)

        // The wallpaper spans the whole display, the menu bar strip sits above the panel
        assertEquals(tree.backdrop.frame, CGRect(x: 0, y: 0, width: 1920, height: 1080))
        XCTAssertTrue((tree.backdrop.contents as! CGImage) === StageFixture.image)
        assertEquals(tree.backdrop.contentsGravity, .resizeAspectFill)

        let ghostty = tree.tileLayers[1]!
        assertEquals(ghostty.tile.frame, CGRect(x: 0, y: 0, width: 960, height: 1055))
        assertEquals(ghostty.tile.contentsGravity, .resize)
        assertEquals(ghostty.tile.contentsScale, 2)
        XCTAssertTrue((ghostty.tile.contents as! CGImage) === StageFixture.image)
        XCTAssertTrue(ghostty.icon.isHidden)
        XCTAssertNil(ghostty.tile.backgroundColor)

        let chrome = tree.tileLayers[2]!
        XCTAssertNil(chrome.tile.contents)
        XCTAssertFalse(chrome.icon.isHidden) // no picture: colour + icon
        assertEquals(chrome.tile.backgroundColor, StageSupport.tileColor(for: "com.google.Chrome", icon: nil, alpha: 1).cgColor)
        assertEquals(chrome.tile.cornerRadius, CollapsedPanel.cornerRadius)
        assertEquals(chrome.icon.position, CGPoint(x: 480, y: 527.5))
        assertEquals(tree.tileLayers[3]!.tile.frame, CGRect(x: 700, y: 480, width: 400, height: 300))
        assertEquals(iconLoads.count, 3)
    }

    func testSetImageAndRerender() {
        let tree = makeTree()
        XCTAssertTrue(tree.setImage(StageFixture.image, for: 2))
        XCTAssertTrue(tree.tileLayers[2]!.icon.isHidden)
        XCTAssertFalse(tree.setImage(StageFixture.image, for: 99))

        tree.render(tiles: [StageFixture.tiles[2]], wallpaper: nil, displayRect: StageFixture.display, frame: StageFixture.frame, scale: 1)
        assertEquals(tree.root.sublayers?.count, 1 + 1)
        assertEquals(Array(tree.tileLayers.keys), [3])
        XCTAssertNil(tree.backdrop.contents)
    }

    func testSpringSettlesWithinDuration() {
        for duration in [StageSpring.defaultDuration, 0.25] {
            let spring = StageSpring(duration: duration)
            assertEquals(spring.progress(at: 0), 0)
            assertEquals(spring.progress(at: duration), 1)
            XCTAssertGreaterThan(spring.progress(at: duration * 0.999), 1 - StageSpring.settleFraction - 1e-5)
            XCTAssertLessThan(spring.progress(at: duration * 0.999), 1)
            var last = 0.0
            for i in 1 ... 100 {
                let p = spring.progress(at: duration * Double(i) / 100)
                XCTAssertGreaterThanOrEqual(p, last) // critically damped: no overshoot
                last = p
            }
            assertEquals(spring.damping, 2 * spring.stiffness.squareRoot()) // critical
        }
        assertEquals(StageSpring.defaultDuration, 0.46)
    }

    func testAnimateSetsModelToTargetsAndAddsSprings() {
        let tree = makeTree()
        tree.animate(to: StageFixture.zoomed, duration: 0.25)
        let ghostty = tree.tileLayers[1]!.tile
        assertEquals(ghostty.frame, CGRect(x: 0, y: 0, width: 1920, height: 1055))
        assertEquals(tree.tileLayers[2]!.tile.frame, CGRect(x: 1920, y: 0, width: 1920, height: 1055))
        assertEquals(tree.tileLayers[3]!.tile.frame, CGRect(x: 700, y: 480, width: 400, height: 300)) // no target: stays

        let position = ghostty.animation(forKey: "position") as! CASpringAnimation
        assertEquals(position.fromValue as? CGPoint, CGPoint(x: 480, y: 527.5))
        assertEquals(position.toValue as? CGPoint, CGPoint(x: 960, y: 527.5))
        assertEquals(position.duration, 0.25)
        assertEquals(position.stiffness, StageSpring(duration: 0.25).stiffness)
        assertEquals(position.damping, StageSpring(duration: 0.25).damping)
        let bounds = ghostty.animation(forKey: "bounds") as! CASpringAnimation
        assertEquals(bounds.fromValue as? CGRect, CGRect(x: 0, y: 0, width: 960, height: 1055))
        assertEquals(bounds.toValue as? CGRect, CGRect(x: 0, y: 0, width: 1920, height: 1055))
        let icon = tree.tileLayers[1]!.icon.animation(forKey: "position") as! CASpringAnimation
        assertEquals(icon.toValue as? CGPoint, CGPoint(x: 960, y: 527.5))
        XCTAssertNil(tree.tileLayers[3]!.tile.animation(forKey: "position"))
    }

    func testRetargetStartsFromCurrentFrames() {
        let clock = FakeClock()
        let tree = makeTree(clock)
        tree.animate(to: StageFixture.zoomed) // 460 ms
        assertEquals(tree.currentFrame(1), CGRect(x: 0, y: 0, width: 960, height: 1055))

        clock.t += 0.1
        let p = CGFloat(StageSpring(duration: 0.46).progress(at: 0.1))
        let mid = tree.currentFrame(1)!
        assertEquals(mid.width, 960 + 960 * p)
        XCTAssertGreaterThan(mid.width, 960)
        XCTAssertLessThan(mid.width, 1920)

        // Zoom back out mid-flight
        tree.animate(to: [1: StageFixture.tiles[0].rect, 2: StageFixture.tiles[1].rect])
        let bounds = tree.tileLayers[1]!.tile.animation(forKey: "bounds") as! CASpringAnimation
        assertEquals(bounds.fromValue as? CGRect, CGRect(origin: .zero, size: mid.size))
        assertEquals(bounds.toValue as? CGRect, CGRect(x: 0, y: 0, width: 960, height: 1055))
        assertEquals(tree.currentFrame(1), mid) // no jump at the retarget

        clock.t += 1
        assertEquals(tree.currentFrame(1), CGRect(x: 0, y: 0, width: 960, height: 1055))
        assertEquals(tree.currentFrame(99), nil)
    }

    func testPanelConfiguration() {
        let panel = makePanel()
        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertTrue(panel.styleMask.contains(.borderless))
        XCTAssertTrue(panel.ignoresMouseEvents)
        XCTAssertTrue(panel.isOpaque)
        XCTAssertFalse(panel.hasShadow)
        XCTAssertGreaterThan(panel.level.rawValue, NSWindow.Level.popUpMenu.rawValue)
        assertEquals(panel.collectionBehavior, [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle])
    }

    func testCompletionsAndFade() {
        let panel = makePanel()
        panel.show(monitor: FixtureMonitor(), tiles: StageFixture.tiles, wallpaper: nil, mainMonitorHeight: 1080)
        assertEquals(panel.tree.order, [1, 2, 3])
        XCTAssertTrue(panel.isVisible)

        var log: [String] = []
        panel.animate(to: StageFixture.zoomed) { log.append("first") }
        panel.animate(to: StageFixture.zoomed, duration: 0.25) { log.append("second") }
        assertEquals(scheduled.map(\.delay), [0.46, 0.25])
        for s in scheduled { s.body() }
        assertEquals(log, ["second"]) // the retarget superseded the first completion

        scheduled = []
        panel.fadeOut { log.append("faded") }
        assertEquals(panel.tree.root.opacity, 0)
        XCTAssertNotNil(panel.tree.root.animation(forKey: "opacity"))
        assertEquals(scheduled.map(\.delay), [StagePanel.fadeDuration])
        scheduled[0].body()
        assertEquals(log, ["second", "faded"])
        XCTAssertFalse(panel.isVisible)

        // A show during the fade cancels it
        scheduled = []
        panel.fadeOut { log.append("stale fade") }
        panel.show(monitor: FixtureMonitor(), tiles: StageFixture.tiles, wallpaper: nil, mainMonitorHeight: 1080)
        scheduled[0].body()
        assertEquals(log, ["second", "faded"])
        XCTAssertTrue(panel.isVisible)
        assertEquals(panel.tree.root.opacity, 1)
        panel.orderOut(nil)
    }

    /// The moving strip matches the rest-time one, which follows the system appearance
    func testStripFollowsAppearance() {
        let tabs = StageTabStrip(bundleIds: [nil, nil], titles: ["Inbox", "Notes"], activeIndex: 0)
        func colours(isDark: Bool) -> (band: CGFloat, title: CGFloat) {
            let tree = StageLayerTree(loadIcon: { _ in nil }, tabRole: { $0 == 1 ? .active(tabs) : .none }, isDark: { isDark })
            tree.render(tiles: StageFixture.tiles, wallpaper: nil, displayRect: StageFixture.display, frame: StageFixture.frame, scale: 2)
            let strip = tree.tileLayers[1]!.strip!
            let title = strip.sublayers![0].sublayers!.lazy.compactMap { $0 as? CATextLayer }.first!
            return (strip.backgroundColor!.components![0], title.foregroundColor!.components![0])
        }
        let light = colours(isDark: false)
        XCTAssertGreaterThan(light.band, 0.9)
        assertEquals(light.title, 0)
        let dark = colours(isDark: true)
        XCTAssertLessThan(dark.band, 0.2)
        assertEquals(dark.title, 1)
    }

    func testWallpaperFrameFollowsAppearance() throws {
        // l = 1, d = 0: the reverse of file order, so picking frame 0 by default would fail
        let twoFrames = try makeWallpaper(frames: 2, light: 1, dark: 0)
        assertEquals(StagePanel.frameIndex(in: twoFrames, isDark: false), 1)
        assertEquals(StagePanel.frameIndex(in: twoFrames, isDark: true), 0)
        // An index past the last frame, and a picture without the metadata, fall back to the first frame
        assertEquals(StagePanel.frameIndex(in: try makeWallpaper(frames: 1, light: 0, dark: 5), isDark: true), 0)
        assertEquals(StagePanel.frameIndex(in: try makeWallpaper(frames: 1, light: nil, dark: nil), isDark: true), 0)
    }

    private func makeWallpaper(frames: Int, light: Int?, dark: Int?) throws -> CGImageSource {
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.heic.identifier as CFString, frames, nil))
        let metadata = CGImageMetadataCreateMutable()
        if let light, let dark {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            let value = try encoder.encode(["l": light, "d": dark]).base64EncodedString()
            XCTAssertTrue(CGImageMetadataRegisterNamespaceForPrefix(metadata, "http://ns.apple.com/namespace/1.0/" as CFString, "apple_desktop" as CFString, nil))
            XCTAssertTrue(CGImageMetadataSetValueWithPath(metadata, nil, "apple_desktop:apr" as CFString, value as CFString))
        }
        for _ in 0 ..< frames {
            CGImageDestinationAddImageAndMetadata(destination, makeTestImage(width: 64, height: 64), metadata, nil)
        }
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return try XCTUnwrap(CGImageSourceCreateWithData(data, nil))
    }
}
