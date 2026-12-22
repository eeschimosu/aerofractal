import AppKit

final class SelectionOutlinePanel: NSPanelHud {
    @MainActor static let shared = SelectionOutlinePanel()

    override private init() {
        super.init()
        hasShadow = false
        ignoresMouseEvents = true
        contentView?.wantsLayer = true
        contentView?.layer?.borderWidth = 4
        contentView?.layer?.cornerRadius = 8
        contentView?.layer?.borderColor = NSColor.systemOrange.cgColor
    }

    @MainActor
    func refresh() {
        guard TrayMenuModel.shared.isEnabled,
              let window = focus.windowOrNil,
              let rect = focus.workspace.effectiveSelection(focusedWindow: window)?.lastAppliedLayoutPhysicalRect
        else {
            orderOut(nil)
            return
        }
        // AeroSpace rects have a top-left origin; AppKit frames have a bottom-left origin on the main monitor
        setFrame(NSRect(x: rect.topLeftX, y: mainMonitor.height - rect.topLeftY - rect.height, width: rect.width, height: rect.height), display: true)
        orderFrontRegardless()
    }
}
