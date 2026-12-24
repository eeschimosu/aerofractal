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
    private enum StripControl: Equatable {
        case toggleDock
        case minimizeAll
        case closeAll

        var tooltip: String {
            switch self {
                case .toggleDock: "Float or dock group"
                case .minimizeAll: "Minimise all"
                case .closeAll: "Close all tabs"
            }
        }
    }

    var model: TabStripModel? {
        didSet {
            rebuildAccessibility()
            needsDisplay = true
        }
    }
    weak var group: TilingContainer?
    private var icons: [String: NSImage] = [:]
    private var hoveredControl: StripControl? {
        didSet {
            if hoveredControl != oldValue {
                toolTip = hoveredControl?.tooltip
                needsDisplay = true
            }
        }
    }
    private var pressedControl: StripControl? {
        didSet {
            if pressedControl != oldValue { needsDisplay = true }
        }
    }
    private var axElements: [NSAccessibilityElement] = []

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func layout() {
        super.layout()
        rebuildAccessibility()
    }

    private var stripLayout: TabStripLayout { TabStripLayout(width: bounds.width, height: bounds.height, count: model?.tabs.count ?? 0) }

    private func control(at point: CGPoint) -> StripControl? {
        let layout = stripLayout
        if layout.closeAll.contains(point) { return .closeAll }
        if layout.minimizeAll.contains(point) { return .minimizeAll }
        if layout.toggleDock.contains(point) { return .toggleDock }
        return nil
    }

    private func rect(for control: StripControl, in layout: TabStripLayout) -> CGRect {
        switch control {
            case .toggleDock: layout.toggleDock
            case .minimizeAll: layout.minimizeAll
            case .closeAll: layout.closeAll
        }
    }

    private func window(at point: CGPoint) -> Window? {
        guard let model, let index = stripLayout.tabIndex(at: point) else { return nil }
        return Window.get(byId: model.tabs[index].windowId)
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        hoveredControl = control(at: point)
    }

    override func mouseExited(with _: NSEvent) {
        hoveredControl = nil
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let group, let panel = unsafe window as? TabStripPanel else { return }
        if let hit = control(at: point) {
            pressedControl = hit
            return
        }
        pressedControl = nil
        TabStripController.shared.press(self.window(at: point), group: group, panel: panel, at: mouseLocation)
    }

    override func mouseDragged(with event: NSEvent) {
        if pressedControl != nil {
            let point = convert(event.locationInWindow, from: nil)
            hoveredControl = control(at: point)
            return
        }
        TabStripController.shared.dragged(to: mouseLocation)
    }

    override func mouseUp(with event: NSEvent) {
        if let pressed = pressedControl {
            pressedControl = nil
            let point = convert(event.locationInWindow, from: nil)
            if control(at: point) == pressed, let group {
                fire(pressed, on: group)
            }
            return
        }
        TabStripController.shared.released(at: mouseLocation)
    }

    private func fire(_ control: StripControl, on group: TilingContainer) {
        switch control {
            case .closeAll: TabActions.closeAll(group)
            case .minimizeAll: TabActions.minimizeAll(group)
            case .toggleDock: TabActions.toggleDock(group)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let target = self.window(at: point) else { return }
        let menu = NSMenu()
        menu.addItem(TabMenuAction.item("Close") { target.closeAxWindow() })
        menu.addItem(TabMenuAction.item("Move to New Window") { TabActions.moveToNewWindow(target) })
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    override func accessibilityChildren() -> [Any]? {
        axElements
    }

    private func rebuildAccessibility() {
        guard let model, let group else {
            axElements = []
            return
        }
        let layout = stripLayout
        var elements: [NSAccessibilityElement] = []
        for (tab, rect) in zip(model.tabs, layout.tabs) {
            let elem = TabStripAccessibilityElement(role: .radioButton, label: tab.title, frameInParent: rect, parent: self) {
                guard let window = Window.get(byId: tab.windowId), let token: RunSessionGuard = .isServerEnabled else { return false }
                Task.startUnstructured {
                    _ = try? await runLightSession(.globalObserver("tabStrip"), token) { TabActions.select(window) }
                }
                return true
            }
            elem.setAccessibilityValue(tab.isActive)
            elements.append(elem)
        }
        for ctrl in [StripControl.toggleDock, .minimizeAll, .closeAll] {
            let elem = TabStripAccessibilityElement(role: .button, label: ctrl.tooltip, frameInParent: rect(for: ctrl, in: layout), parent: self) { [weak self, weak group] in
                guard let self, let group else { return false }
                fire(ctrl, on: group)
                return true
            }
            elements.append(elem)
        }
        axElements = elements
    }

    override func draw(_: NSRect) {
        guard let model else { return }
        let layout = stripLayout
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
        drawControl(.toggleDock, symbol: "circle.fill", in: layout.toggleDock, color: .systemGreen)
        drawControl(.minimizeAll, symbol: "minus", in: layout.minimizeAll, color: .secondaryLabelColor)
        drawControl(.closeAll, symbol: "xmark", in: layout.closeAll, color: .secondaryLabelColor)
    }

    private func drawControl(_ control: StripControl, symbol: String, in rect: CGRect, color: NSColor) {
        if hoveredControl == control || pressedControl == control {
            let alpha: CGFloat = pressedControl == control ? 0.2 : 0.12
            NSColor.labelColor.withAlphaComponent(alpha).setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: 3, dy: 4), xRadius: 5, yRadius: 5).fill()
        }
        // A template image drawn directly ignores the fill colour and comes out black, so the symbol carries its own
        let palette = NSImage.SymbolConfiguration(paletteColors: [color])
        guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: control.tooltip)?.withSymbolConfiguration(palette) else { return }
        let side: CGFloat = 11
        image.draw(in: CGRect(x: rect.midX - side / 2, y: rect.midY - side / 2, width: side, height: side))
    }
}

private final class TabStripAccessibilityElement: NSAccessibilityElement {
    private let onPress: @Sendable @MainActor () -> Bool

    @MainActor
    init(role: NSAccessibility.Role, label: String, frameInParent: CGRect, parent: NSView, onPress: @escaping @Sendable @MainActor () -> Bool) {
        self.onPress = onPress
        super.init()
        setAccessibilityRole(role)
        setAccessibilityLabel(label)
        setAccessibilityParent(parent)
        setAccessibilityFrameInParentSpace(frameInParent)
    }

    override func accessibilityPerformPress() -> Bool {
        let action = onPress
        return MainActor.assumeIsolated { action() }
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
