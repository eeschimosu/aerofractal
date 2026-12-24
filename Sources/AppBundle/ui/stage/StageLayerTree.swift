import AppKit
import Common
import CoreImage
import QuartzCore

/// One window picture on the stage. `rect` is where the real window is now, in AeroSpace's global top-left space
struct StageTile: Equatable {
    let windowId: UInt32
    let rect: Rect
    let bundleId: String?
    let image: CGImage?
}

/// A window's part in a tab group, for the stage (plan v0.5)
enum StageTabRole: Equatable {
    case none
    /// Behind its group's active tab: no picture
    case parked
    /// The active tab: the stage draws the group's strip on top of its picture
    case active(StageTabStrip)
}

struct StageTabStrip: Equatable {
    let bundleIds: [String?]
    let titles: [String]
    let activeIndex: Int
}

/// A critically damped spring tuned so the remaining distance is below `settleFraction` at `duration`. Pure, so
/// mid-flight frames can be computed without a render server (CASpringAnimation with the same parameters follows
/// the same curve)
struct StageSpring: Equatable {
    static let defaultDuration: TimeInterval = 0.46
    static let settleFraction = 0.001
    /// (1 + x) e^-x = settleFraction
    static let settleOmegaT = 9.233

    let duration: TimeInterval
    var omega: Double { Self.settleOmegaT / duration }
    var stiffness: Double { omega * omega }
    var damping: Double { 2 * omega }

    func progress(at t: TimeInterval) -> Double {
        if t <= 0 { return 0 }
        if t >= duration { return 1 }
        let x = omega * t
        return 1 - (1 + x) * exp(-x)
    }

    func animation(_ keyPath: String, from: Any, to: Any) -> CASpringAnimation {
        let a = CASpringAnimation(keyPath: keyPath)
        a.mass = 1
        a.stiffness = stiffness
        a.damping = damping
        a.initialVelocity = 0
        a.fromValue = from
        a.toValue = to
        a.duration = duration
        return a
    }
}

/// The stage's CALayer tree for one display: wallpaper + one picture layer per window. Builds and animates without
/// a window server; the panel only hosts `root`
@MainActor
final class StageLayerTree {
    static let iconSize: CGFloat = 48

    struct TileLayers {
        let tile: CALayer
        let icon: CALayer
        /// The tab strip above an active tab's picture (plan v0.5)
        let strip: CALayer?
    }

    /// One tile's spring: retargeting some tiles leaves the others' motions running
    struct Motion {
        let start: CFTimeInterval
        let spring: StageSpring
        let from: CGRect
        let to: CGRect
    }

    let root = CALayer()
    let backdrop = CALayer()
    private(set) var tileLayers: [UInt32: TileLayers] = [:]
    /// Drawing order: later tiles on top (floats last)
    private(set) var order: [UInt32] = []
    private(set) var motions: [UInt32: Motion] = [:]
    /// The frosted after-rect of a drop (plan §3.2); in the tree only while shown
    let preview = CALayer()
    private var frame = Rect(topLeftX: 0, topLeftY: 0, width: 0, height: 0)
    private let now: () -> CFTimeInterval
    private let loadIcon: (String?) -> NSImage?
    private let tabRole: @MainActor (UInt32) -> StageTabRole
    private let isDark: @MainActor () -> Bool

    init(
        now: @escaping () -> CFTimeInterval = CACurrentMediaTime,
        loadIcon: @escaping (String?) -> NSImage? = StageSupport.appIcon(bundleId:),
        tabRole: @escaping @MainActor (UInt32) -> StageTabRole = StageLayerTree.liveTabRole,
        isDark: @escaping @MainActor () -> Bool = StageSupport.isDarkMode,
    ) {
        self.now = now
        self.loadIcon = loadIcon
        self.tabRole = tabRole
        self.isDark = isDark
        root.backgroundColor = NSColor.black.cgColor
        root.masksToBounds = true
        backdrop.contentsGravity = .resizeAspectFill
        preview.backgroundColor = NSColor.white.withAlphaComponent(0.12).cgColor
        preview.borderWidth = 2
        preview.borderColor = NSColor.controlAccentColor.cgColor
        preview.cornerRadius = 10
        preview.masksToBounds = true
        preview.backgroundFilters = CIFilter(name: "CIGaussianBlur", parameters: [kCIInputRadiusKey: 24]).map { [$0] }
    }

    /// `frame` is the panel's rect (the display's visible rect); the wallpaper covers the whole `displayRect`, so its
    /// visible part lines up with the real desktop under the menu bar and Dock
    func render(tiles: [StageTile], wallpaper: CGImage?, displayRect: Rect, frame: Rect, scale: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        root.sublayers?.forEach { $0.removeFromSuperlayer() }
        tileLayers = [:]
        order = []
        motions = [:]
        self.frame = frame
        root.contentsScale = scale

        backdrop.frame = StageSupport.localFrame(displayRect, in: frame)
        backdrop.contents = wallpaper
        backdrop.contentsScale = scale
        root.addSublayer(backdrop)

        var icons: [String: NSImage] = [:]
        func appIcon(_ bundleId: String?) -> NSImage? {
            let key = bundleId ?? ""
            let image = icons[key] ?? loadIcon(bundleId)
            icons[key] = image
            return image
        }
        for tile in tiles {
            let role = tabRole(tile.windowId)
            if role == .parked { continue }
            let local = StageSupport.localFrame(tile.rect, in: frame)
            let layer = CALayer()
            layer.frame = local
            layer.contentsGravity = .resize
            layer.contentsScale = scale
            layer.cornerRadius = CollapsedPanel.cornerRadius
            layer.masksToBounds = true
            var strip: CALayer? = nil
            if case .active(let tabs) = role {
                // The strip hangs above the picture, so the tile can't clip its sublayers
                layer.masksToBounds = false
                strip = stripLayer(tabs, width: local.width, above: local.height, scale: scale, icon: appIcon)
            }
            let iconImage = appIcon(tile.bundleId)
            layer.backgroundColor = StageSupport.tileColor(for: tile.bundleId, icon: iconImage, fallbackKey: String(tile.windowId), alpha: 1).cgColor

            let icon = CALayer()
            icon.bounds = CGRect(x: 0, y: 0, width: Self.iconSize, height: Self.iconSize)
            icon.position = CGPoint(x: local.width / 2, y: local.height / 2)
            icon.contents = iconImage
            icon.contentsGravity = .resizeAspect
            icon.contentsScale = scale
            layer.addSublayer(icon)
            if let strip { layer.addSublayer(strip) }

            root.addSublayer(layer)
            tileLayers[tile.windowId] = TileLayers(tile: layer, icon: icon, strip: strip)
            order.append(tile.windowId)
            setImage(tile.image, for: tile.windowId)
        }
    }

    /// Returns false when the window has no tile here
    @discardableResult
    func setImage(_ image: CGImage?, for windowId: UInt32) -> Bool {
        guard let layers = tileLayers[windowId] else { return false }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layers.tile.contents = image
        layers.icon.isHidden = image != nil
        if image != nil {
            layers.tile.backgroundColor = nil
            layers.tile.cornerRadius = 0
        }
        CATransaction.commit()
        return true
    }

    /// Where the tile is drawn now: on the spring between the last motion's from and to, else its model frame
    func currentFrame(_ windowId: UInt32) -> CGRect? {
        guard let layer = tileLayers[windowId]?.tile else { return nil }
        guard let motion = motions[windowId] else { return layer.frame }
        let from = motion.from, to = motion.to
        let p = CGFloat(motion.spring.progress(at: now() - motion.start))
        return CGRect(
            x: from.minX + (to.minX - from.minX) * p,
            y: from.minY + (to.minY - from.minY) * p,
            width: from.width + (to.width - from.width) * p,
            height: from.height + (to.height - from.height) * p,
        )
    }

    /// Springs every listed tile from where it is drawn now to its target (global top-left rects). Called again
    /// mid-flight it retargets from the current frames. Tiles without a target stay put
    func animate(to targets: [UInt32: Rect], duration: TimeInterval = StageSpring.defaultDuration) {
        let spring = StageSpring(duration: duration)
        var from: [UInt32: CGRect] = [:]
        var to: [UInt32: CGRect] = [:]
        for (id, rect) in targets {
            guard let start = currentFrame(id) else { continue }
            from[id] = start
            to[id] = StageSupport.localFrame(rect, in: frame)
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (id, target) in to {
            let start = from[id]!
            let layers = tileLayers[id]!
            layers.tile.removeAllAnimations()
            layers.icon.removeAllAnimations()
            layers.tile.frame = target
            layers.icon.position = CGPoint(x: target.width / 2, y: target.height / 2)
            layers.tile.add(spring.animation("position", from: CGPoint(x: start.midX, y: start.midY), to: layers.tile.position), forKey: "position")
            layers.tile.add(spring.animation("bounds", from: CGRect(origin: .zero, size: start.size), to: layers.tile.bounds), forKey: "bounds")
            layers.icon.add(spring.animation("position", from: CGPoint(x: start.width / 2, y: start.height / 2), to: layers.icon.position), forKey: "position")
            if let strip = layers.strip {
                // The strip rides on the picture's top edge and takes its width
                let from = Self.stripFrame(width: start.width, above: start.height)
                strip.removeAllAnimations()
                strip.frame = Self.stripFrame(width: target.width, above: target.height)
                strip.add(spring.animation("position", from: CGPoint(x: from.midX, y: from.midY), to: strip.position), forKey: "position")
                strip.add(spring.animation("bounds", from: CGRect(origin: .zero, size: from.size), to: strip.bounds), forKey: "bounds")
            }
        }
        CATransaction.commit()
        let start = now()
        for (id, target) in to {
            motions[id] = Motion(start: start, spring: spring, from: from[id]!, to: target)
        }
    }

    /// Reduce Motion path: places tiles directly at their targets and plays a brief opacity cross-fade instead of springing
    func crossFade(to targets: [UInt32: Rect], duration: TimeInterval) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (id, rect) in targets {
            guard let layers = tileLayers[id] else { continue }
            let target = StageSupport.localFrame(rect, in: frame)
            layers.tile.removeAllAnimations()
            layers.icon.removeAllAnimations()
            layers.tile.frame = target
            layers.icon.position = CGPoint(x: target.width / 2, y: target.height / 2)
            if let strip = layers.strip {
                strip.removeAllAnimations()
                strip.frame = Self.stripFrame(width: target.width, above: target.height)
            }
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0.65
            fade.toValue = 1.0
            fade.duration = duration
            layers.tile.opacity = 1
            layers.tile.add(fade, forKey: "opacity")
            motions[id] = nil
        }
        CATransaction.commit()
    }

    /// Puts a tile at `rect` at once, on top of every other tile and the preview: the dragged window's thumbnail
    func place(_ windowId: UInt32, at rect: Rect) {
        guard let layers = tileLayers[windowId] else { return }
        let local = StageSupport.localFrame(rect, in: frame)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layers.tile.removeAllAnimations()
        layers.icon.removeAllAnimations()
        layers.tile.frame = local
        layers.icon.position = CGPoint(x: local.width / 2, y: local.height / 2)
        layers.strip?.isHidden = true // A thumbnail is too small for the strip
        root.addSublayer(layers.tile)
        CATransaction.commit()
        motions[windowId] = nil
        order.removeAll { $0 == windowId }
        order.append(windowId)
    }

    /// Nil hides it. Shown below the dragged tile when `below` is given
    func setPreview(_ rect: Rect?, below windowId: UInt32? = nil) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let rect else {
            preview.removeFromSuperlayer()
            return
        }
        preview.borderColor = NSColor.controlAccentColor.cgColor
        preview.frame = StageSupport.localFrame(rect, in: frame)
        if let windowId, let tile = tileLayers[windowId]?.tile, tile.superlayer === root {
            root.insertSublayer(preview, below: tile)
        } else {
            root.addSublayer(preview)
        }
    }

    // MARK: Tab strips (plan v0.5)

    static func stripFrame(width: CGFloat, above height: CGFloat) -> CGRect {
        CGRect(x: 0, y: height, width: width, height: TabGeometry.stripHeight)
    }

    /// The rest-time strip's look (`TabStripPanel`) as layers: a title-bar band in the system appearance, icon + title
    /// per tab, the active tab filled
    private func stripLayer(_ tabs: StageTabStrip, width: CGFloat, above height: CGFloat, scale: CGFloat, icon: (String?) -> NSImage?) -> CALayer {
        let strip = CALayer()
        strip.frame = Self.stripFrame(width: width, above: height)
        let dark = isDark()
        let ink = dark ? NSColor.white : NSColor.black
        strip.backgroundColor = NSColor(white: dark ? 0.16 : 0.95, alpha: 0.94).cgColor
        strip.contentsScale = scale
        let layout = TabStripLayout(width: width, height: TabGeometry.stripHeight, count: tabs.titles.count)
        for (index, rect) in layout.tabs.enumerated() {
            let tab = CALayer()
            tab.frame = rect
            tab.cornerRadius = 6
            if index == tabs.activeIndex { tab.backgroundColor = ink.withAlphaComponent(0.14).cgColor }
            let iconLayer = CALayer()
            iconLayer.frame = CGRect(x: 8, y: rect.height / 2 - 8, width: 16, height: 16)
            iconLayer.contents = icon(tabs.bundleIds.indices.contains(index) ? tabs.bundleIds[index] : nil)
            iconLayer.contentsGravity = .resizeAspect
            iconLayer.contentsScale = scale
            tab.addSublayer(iconLayer)
            let title = CATextLayer()
            title.frame = CGRect(x: 30, y: rect.height / 2 - 8, width: max(rect.width - 38, 0), height: 16)
            title.string = tabs.titles[index]
            title.font = NSFont.systemFont(ofSize: 12)
            title.fontSize = 12
            title.truncationMode = .end
            title.contentsScale = scale
            title.foregroundColor = ink.withAlphaComponent(index == tabs.activeIndex ? 0.9 : 0.65).cgColor
            tab.addSublayer(title)
            strip.addSublayer(tab)
        }
        let controls: [(String, CGRect, NSColor)] = [
            ("circle.fill", layout.toggleDock, .systemGreen),
            ("minus", layout.minimizeAll, ink.withAlphaComponent(0.6)),
            ("xmark", layout.closeAll, ink.withAlphaComponent(0.6)),
        ]
        for (symbolName, rect, color) in controls {
            let palette = NSImage.SymbolConfiguration(paletteColors: [color])
            guard let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?.withSymbolConfiguration(palette) else { continue }
            let side: CGFloat = 11
            let controlLayer = CALayer()
            controlLayer.frame = CGRect(x: rect.midX - side / 2, y: rect.midY - side / 2, width: side, height: side)
            controlLayer.contents = image
            controlLayer.contentsGravity = .resizeAspect
            controlLayer.contentsScale = scale
            strip.addSublayer(controlLayer)
        }
        return strip
    }

    /// From the live tree: a parked tab has no picture, the active tab carries its group's strip
    static func liveTabRole(_ windowId: UInt32) -> StageTabRole {
        guard let window = Window.get(byId: windowId), let group = window.parentsWithSelf.lazy.compactMap(\.tabGroup).first else { return .none }
        if group.parkedTabWindowsRecursive.contains(window) { return .parked }
        let windows = group.tabWindows
        guard let active = group.mostRecentChild?.mostRecentWindowRecursive, active === window else { return .none }
        return .active(StageTabStrip(
            bundleIds: windows.map(\.app.rawAppBundleId),
            titles: windows.map { TabStripController.shared.titles[$0.windowId] ?? $0.app.name ?? "" },
            activeIndex: windows.firstIndex { $0 === active } ?? 0,
        ))
    }
}
