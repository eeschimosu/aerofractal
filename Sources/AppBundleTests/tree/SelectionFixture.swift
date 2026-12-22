@testable import AppBundle
import AppKit
import Common

/// The v0.1 fixture from the design brief: Ghostty | (Chrome / (Obsidian | Missive)), Chrome focused
struct SelectionFixture {
    let workspace: Workspace
    let root: TilingContainer
    let vTiles: TilingContainer
    let innerHTiles: TilingContainer
    let chrome: TestWindow
    let missive: TestWindow

    @MainActor
    init(workspaceName: String = "1") {
        workspace = Workspace.get(byName: workspaceName)
        root = workspace.rootTilingContainer
        _ = TestWindow.new(id: 11, parent: root)
        vTiles = TilingContainer.newVTiles(parent: root, adaptiveWeight: 1)
        chrome = TestWindow.new(id: 12, parent: vTiles)
        innerHTiles = TilingContainer.newHTiles(parent: vTiles, adaptiveWeight: 1)
        _ = TestWindow.new(id: 13, parent: innerHTiles)
        missive = TestWindow.new(id: 14, parent: innerHTiles)
        check(chrome.focusWindow())
    }
}
