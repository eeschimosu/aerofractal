import AppKit
import Common

/// Where the strip draws its tabs and controls, in the strip's own points (top-left origin). Pure
struct TabStripLayout: Equatable {
    static let controlWidth: CGFloat = 26
    static let maxTabWidth: CGFloat = 220
    static let inset: CGFloat = 4

    /// One per tab, left to right
    let tabs: [CGRect]
    let closeAll: CGRect
    let minimizeAll: CGRect
    /// The group's green button: float a docked group, dock a floating one
    let toggleDock: CGRect

    init(width: CGFloat, height: CGFloat, count: Int) {
        let controls = 3 * Self.controlWidth
        let available = max(width - controls - 2 * Self.inset, 0)
        let tabWidth = count > 0 ? min(available / CGFloat(count), Self.maxTabWidth) : 0
        tabs = (0 ..< count).map { CGRect(x: Self.inset + CGFloat($0) * tabWidth, y: Self.inset, width: tabWidth, height: height - 2 * Self.inset) }
        toggleDock = CGRect(x: width - controls, y: 0, width: Self.controlWidth, height: height)
        minimizeAll = CGRect(x: width - 2 * Self.controlWidth, y: 0, width: Self.controlWidth, height: height)
        closeAll = CGRect(x: width - Self.controlWidth, y: 0, width: Self.controlWidth, height: height)
    }

    func tabIndex(at point: CGPoint) -> Int? { tabs.firstIndex { $0.contains(point) } }
}

/// The strip of one tab group at rest (plan v0.5): a non-activating floating panel over the top of the group's rect,
/// with the title-bar material. Click a tab to switch, drag it out to tear it off, drag the background to move the
/// group, right-click a tab for Close and Move to New Window. The group's green button, minimise all and close all sit
/// at the right
final class TabStripPanel: NSPanelHud {
    /// Docked strips sit one level below normal so floating Desktop windows and dialogs remain above them
    static let dockedLevel = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 1)
    private let stripView = TabStripView()

    override init() {
        super.init()
        hasShadow = false
        ignoresMouseEvents = false
        becomesKeyOnlyIfNeeded = true
        let effect = NSVisualEffectView()
        effect.material = .titlebar
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.autoresizingMask = [.width, .height]
        stripView.autoresizingMask = [.width, .height]
        effect.addSubview(stripView)
        contentView = effect
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Global, top-left origin
    private(set) var stripRect = Rect(topLeftX: 0, topLeftY: 0, width: 0, height: 0)

    @MainActor
    func show(_ model: TabStripModel, group: TilingContainer) {
        level = group.isFloatingGroup ? .floating : Self.dockedLevel
        stripView.model = model
        stripView.group = group
        place(model.rect)
        alphaValue = 1
        orderFrontRegardless()
    }

    @MainActor
    func reload(titles: [UInt32: String]) {
        guard let group = stripView.group, let model = group.stripModel(titles: titles) else { return }
        stripView.model = TabStripModel(rect: stripRect, tabs: model.tabs)
    }

    @MainActor
    func place(_ rect: Rect) {
        stripRect = rect
        // AeroSpace rects have a top-left origin; AppKit frames have a bottom-left origin on the main monitor
        setFrame(NSRect(x: rect.topLeftX, y: mainMonitor.height - rect.topLeftY - rect.height, width: rect.width, height: rect.height), display: true)
        contentView?.subviews.first?.frame = contentView?.bounds ?? .zero
    }
}

private final class TabStripView: NSView {
    var model: TabStripModel? { didSet { needsDisplay = true } }
    weak var group: TilingContainer?
    private var icons: [String: NSImage] = [:]

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }

    private var layout: TabStripLayout { TabStripLayout(width: bounds.width, height: bounds.height, count: model?.tabs.count ?? 0) }

    private func window(at point: CGPoint) -> Window? {
        guard let model, let index = layout.tabIndex(at: point) else { return nil }
        return Window.get(byId: model.tabs[index].windowId)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let group, let panel = unsafe window as? TabStripPanel else { return }
        if layout.closeAll.contains(point) { return TabActions.closeAll(group) }
        if layout.minimizeAll.contains(point) { return TabActions.minimizeAll(group) }
        if layout.toggleDock.contains(point) {
            TabActions.toggleDock(group)
            return
        }
        TabStripController.shared.press(self.window(at: point), group: group, panel: panel, at: mouseLocation)
    }

    override func mouseDragged(with _: NSEvent) {
        TabStripController.shared.dragged(to: mouseLocation)
    }

    override func mouseUp(with _: NSEvent) {
        TabStripController.shared.released(at: mouseLocation)
    }

    override func rightMouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let target = self.window(at: point) else { return }
        let menu = NSMenu()
        menu.addItem(TabMenuAction.item("Close") { target.closeAxWindow() })
        menu.addItem(TabMenuAction.item("Move to New Window") { TabActions.moveToNewWindow(target) })
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    override func draw(_: NSRect) {
        guard let model else { return }
        let layout = layout
        let font = NSFont.systemFont(ofSize: 12)
        for (tab, rect) in zip(model.tabs, layout.tabs) {
            if tab.isActive {
                NSColor.labelColor.withAlphaComponent(0.14).setFill()
                NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).fill()
            }
            let iconSide: CGFloat = 16
            let icon = icons[tab.bundleId ?? ""] ?? StageSupport.appIcon(bundleId: tab.bundleId)
            icons[tab.bundleId ?? ""] = icon
            icon?.draw(in: CGRect(x: rect.minX + 8, y: rect.midY - iconSide / 2, width: iconSide, height: iconSide))
            let text = NSAttributedString(string: tab.title, attributes: [
                .font: font,
                .foregroundColor: tab.isActive ? NSColor.labelColor : NSColor.secondaryLabelColor,
            ])
            let textRect = CGRect(x: rect.minX + 30, y: rect.midY - 8, width: max(rect.width - 38, 0), height: 16)
            text.draw(with: textRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
        drawSymbol("circle.fill", in: layout.toggleDock, color: .systemGreen)
        drawSymbol("minus", in: layout.minimizeAll)
        drawSymbol("xmark", in: layout.closeAll)
    }

    private func drawSymbol(_ name: String, in rect: CGRect, color: NSColor = .secondaryLabelColor) {
        // A template image drawn directly ignores the fill colour and comes out black, so the symbol carries its own
        let palette = NSImage.SymbolConfiguration(paletteColors: [color])
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(palette) else { return }
        let side: CGFloat = 11
        image.draw(in: CGRect(x: rect.midX - side / 2, y: rect.midY - side / 2, width: side, height: side))
    }
}

/// A context-menu action. The item holds it as `representedObject`, since `target` is weak
@MainActor
private final class TabMenuAction: NSObject {
    private let run: @MainActor () -> Void

    init(_ run: @escaping @MainActor () -> Void) { self.run = run }

    @objc func fire() {
        run()
        scheduleCancellableCompleteRefreshSession(.globalObserver("tabStrip"))
    }

    static func item(_ title: String, _ run: @escaping @MainActor () -> Void) -> NSMenuItem {
        let action = TabMenuAction(run)
        let item = NSMenuItem(title: title, action: #selector(fire), keyEquivalent: "")
        item.target = action
        item.representedObject = action
        return item
    }
}
