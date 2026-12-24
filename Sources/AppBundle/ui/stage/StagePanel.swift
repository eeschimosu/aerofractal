import AppKit
import Common
import ImageIO
import QuartzCore

/// The opaque per-display cover that shows window pictures while the real windows stay put. Above every window,
/// never key, and clicks pass through so a native title-bar drag continues underneath
final class StagePanel: NSPanel {
    static let fadeDuration: TimeInterval = 0.09
    static let reducedMotionDuration: TimeInterval = 0.12
    static let stageLevel = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue - 1)

    let tree: StageLayerTree
    private let after: (TimeInterval, @escaping @MainActor () -> Void) -> Void
    private let reduceMotion: @MainActor () -> Bool
    /// Bumped by every show/animate/fade so a superseded completion never fires
    private var generation = 0

    @MainActor
    init(
        tree: StageLayerTree = StageLayerTree(),
        after: @escaping (TimeInterval, @escaping @MainActor () -> Void) -> Void = { delay, body in
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { MainActor.assumeIsolated { body() } }
        },
        reduceMotion: @escaping @MainActor () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion },
    ) {
        self.tree = tree
        self.after = after
        self.reduceMotion = reduceMotion
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = Self.stageLevel
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isMovableByWindowBackground = false
        hasShadow = false
        isOpaque = true
        backgroundColor = .black
        contentView = StageContentView(tree: tree)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Tiles at their current rects: the screen looks unchanged
    @MainActor
    func show(monitor: any Monitor, tiles: [StageTile], wallpaper: CGImage?, mainMonitorHeight: CGFloat = mainMonitor.height) {
        generation += 1
        let frame = monitor.visibleRect
        setFrame(StageSupport.appKitFrame(frame, mainMonitorHeight: mainMonitorHeight), display: false)
        tree.root.removeAllAnimations()
        tree.root.opacity = 1
        tree.render(tiles: tiles, wallpaper: wallpaper, displayRect: monitor.rect, frame: frame, scale: backingScaleFactor)
        orderFrontRegardless()
    }

    /// `completion` runs once the tiles rest, unless a later animate/fade/show supersedes it
    @MainActor
    func animate(to targets: [UInt32: Rect], duration: TimeInterval = StageSpring.defaultDuration, completion: @escaping @MainActor () -> Void = {}) {
        generation += 1
        let current = generation
        if reduceMotion() {
            let effective = min(duration, Self.reducedMotionDuration)
            tree.crossFade(to: targets, duration: effective)
            after(effective) { [weak self] in
                if self?.generation == current { completion() }
            }
            return
        }
        tree.animate(to: targets, duration: duration)
        after(duration) { [weak self] in
            if self?.generation == current { completion() }
        }
    }

    /// Interactive mode: springs the listed tiles (no completion: the controller ends the mode), the dragged tile
    /// follows the pointer and the frosted preview sits under it
    @MainActor
    func retarget(to targets: [UInt32: Rect], preview: Rect?, thumbnail: (windowId: UInt32, rect: Rect)?, duration: TimeInterval) {
        generation += 1
        if !targets.isEmpty { tree.animate(to: targets, duration: duration) }
        if let thumbnail { tree.place(thumbnail.windowId, at: thumbnail.rect) }
        tree.setPreview(preview, below: thumbnail?.windowId)
    }

    /// After the real windows land
    @MainActor
    func fadeOut(completion: @escaping @MainActor () -> Void = {}) {
        generation += 1
        let current = generation
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = tree.root.opacity
        fade.toValue = 0
        fade.duration = Self.fadeDuration
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tree.root.opacity = 0
        tree.root.add(fade, forKey: "opacity")
        CATransaction.commit()
        after(Self.fadeDuration) { [weak self] in
            guard let self, generation == current else { return }
            orderOut(nil)
            completion()
        }
    }

    /// By file, then by dark mode. Decoding a 5K wallpaper takes longer than the key-to-motion budget, so each picture
    /// is decoded once
    @MainActor private static var wallpapers: [URL: [Bool: CGImage]] = [:]

    /// The desktop picture macOS shows on this display; no permission needed
    @MainActor
    static func wallpaper(for monitor: any Monitor) -> CGImage? {
        let screens = NSScreen.screens
        let screen = monitor.monitorAppKitNsScreenScreensId - 1
        guard screens.indices.contains(screen), let url = NSWorkspace.shared.desktopImageURL(for: screens[screen]) else { return nil }
        let isDark = StageSupport.isDarkMode()
        if let cached = wallpapers[url]?[isDark] { return cached }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let image = CGImageSourceCreateImageAtIndex(source, frameIndex(in: source, isDark: isDark), nil)
        wallpapers[url, default: [:]][isDark] = image
        return image
    }

    /// A light/dark wallpaper is one HEIC with both pictures; `apple_desktop:apr` says which is which
    static func frameIndex(in source: CGImageSource, isDark: Bool) -> Int {
        guard let metadata = CGImageSourceCopyMetadataAtIndex(source, 0, nil),
              let encoded = CGImageMetadataCopyStringValueWithPath(metadata, nil, "apple_desktop:apr" as CFString) as String?,
              let data = Data(base64Encoded: encoded),
              let frames = try? PropertyListDecoder().decode([String: Int].self, from: data),
              let index = frames[isDark ? "d" : "l"], (0 ..< CGImageSourceGetCount(source)).contains(index)
        else { return 0 }
        return index
    }
}

private final class StageContentView: NSView {
    let tree: StageLayerTree

    @MainActor
    init(tree: StageLayerTree) {
        self.tree = tree
        super.init(frame: .zero)
        wantsLayer = true
        // The frosted preview blurs the pictures under it with a background filter
        layerUsesCoreImageFilters = true
        layer?.addSublayer(tree.root)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tree.root.frame = bounds
        CATransaction.commit()
    }
}
