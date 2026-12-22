@testable import AppBundle
import Common
import XCTest

@MainActor
final class FrozenTreeNodeTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }

    func testDesktopRoundTrip() {
        let workspace = Workspace.get(byName: name)
        let root = workspace.rootTilingContainer
        TestWindow.new(id: 1, parent: root, adaptiveWeight: 2)
        let desktop = workspace.desktop // WEIGHT_AUTO: the mean of its siblings, 2
        let float = TestWindow.new(id: 2, parent: desktop)
        let placement = FloatPlacement(x: 0.25, y: 0.5, width: 0.5, height: 0.25)
        float.floatPlacement = placement
        float.floatReadBackSize = CGSize(width: 900, height: 400)

        let frozen = FrozenTreeNode(root)
        let expected = FrozenTreeNode.container(FrozenContainer(
            children: [
                .window(FrozenWindow(id: 1, weight: 2)),
                .desktop(FrozenDesktop(weight: 2, floats: [FrozenWindow(id: 2, weight: 1, placement: placement, readBackSize: CGSize(width: 900, height: 400))])),
            ],
            layout: .tiles,
            orientation: .h,
            weight: 1,
            mostRecentChildIndex: 1,
        ))
        assertEquals(frozen, expected) // keys don't take part in equality
        guard case .container(let container) = frozen, case .desktop(let frozenDesktop) = container.children[1] else {
            return XCTFail("\(frozen)")
        }
        assertEquals(container.key, ObjectIdentifier(root))
        assertEquals(frozenDesktop.key, ObjectIdentifier(desktop))

        // The snapshot lays out exactly like the live tree it was taken from
        assertEquals(workspace.geometry(of: frozen).windows, workspace.layoutGeometry.windows)
        assertEquals(workspace.geometry(of: expected).windowFrames, workspace.layoutGeometry.windowFrames)
    }
}
