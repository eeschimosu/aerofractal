import AppKit
import Common

/// The rect camera (v0.5): framing, pinch and pan aim the camera at a rect of the root layout, in fractions of the
/// layout rect (0...1 on both axes, top-left origin). The root is laid out in the rect that maps the camera rect onto
/// the layout rect, so the framed part is re-laid out at screen size and everything else lands around it
enum RectCamera {
    static let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
    /// Smallest and largest camera width or height, in fractions of the root. Past 1 the whole layout shrinks to a
    /// picture inside the screen, which only a pinch shows; the settle picks a node again
    static let minSide: CGFloat = 0.02
    static let maxSide: CGFloat = 4

    /// The rect the root is laid out in so that `camera` fills `layout`
    static func canvas(for camera: CGRect, layout: Rect) -> Rect {
        let width = layout.width / camera.width
        let height = layout.height / camera.height
        return Rect(topLeftX: layout.topLeftX - camera.minX * width, topLeftY: layout.topLeftY - camera.minY * height, width: width, height: height)
    }

    /// `rect` (global points) as fractions of `layout`
    static func fraction(of rect: Rect, in layout: Rect) -> CGRect {
        guard layout.width > 0, layout.height > 0 else { return unit }
        return CGRect(
            x: (rect.topLeftX - layout.topLeftX) / layout.width,
            y: (rect.topLeftY - layout.topLeftY) / layout.height,
            width: rect.width / layout.width,
            height: rect.height / layout.height,
        )
    }

    /// Intersection over union. Axis scaling multiplies both areas alike, so fractions and points give the same value
    static func intersectionOverUnion(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let intersection = a.intersection(b)
        if intersection.isNull || intersection.isEmpty { return 0 }
        let overlap = intersection.width * intersection.height
        let union = a.width * a.height + b.width * b.height - overlap
        return union > 0 ? overlap / union : 0
    }

    /// Zooms around `anchor`, the pointer in fractions of the screen, which keeps pointing at the same spot of the
    /// layout. `magnification` > 0 zooms in (`NSEvent.magnification`)
    static func scaled(_ camera: CGRect, by magnification: CGFloat, around anchor: CGPoint) -> CGRect {
        let factor = 1 + max(magnification, -0.9)
        let width = (camera.width / factor).coerced(minSide, maxSide)
        let height = width * camera.height / camera.width
        guard height >= minSide, height <= maxSide else { return camera }
        let spot = CGPoint(x: camera.minX + anchor.x * camera.width, y: camera.minY + anchor.y * camera.height)
        return CGRect(x: spot.x - anchor.x * width, y: spot.y - anchor.y * height, width: width, height: height)
    }

    /// The layout follows the fingers: `delta` is the content's motion in screen points (`scrollingDeltaX/Y`)
    static func panned(_ camera: CGRect, by delta: CGPoint, screen: CGSize) -> CGRect {
        guard screen.width > 0, screen.height > 0 else { return camera }
        return camera.offsetBy(dx: -delta.x / screen.width * camera.width, dy: -delta.y / screen.height * camera.height)
    }

    /// The point (global points) as fractions of the screen rect
    static func anchor(_ point: CGPoint, in layout: Rect) -> CGPoint {
        guard layout.width > 0, layout.height > 0 else { return CGPoint(x: 0.5, y: 0.5) }
        return CGPoint(x: (point.x - layout.topLeftX) / layout.width, y: (point.y - layout.topLeftY) / layout.height)
    }

    static func isUnit(_ camera: CGRect) -> Bool {
        abs(camera.minX) < 0.001 && abs(camera.minY) < 0.001 && abs(camera.width - 1) < 0.001 && abs(camera.height - 1) < 0.001
    }
}

extension CGFloat {
    fileprivate func coerced(_ low: CGFloat, _ high: CGFloat) -> CGFloat { Swift.min(Swift.max(self, low), high) }
}

/// A space a pinch can settle on
struct CameraCandidate {
    let node: TreeNode
    /// In fractions of the root layout, camera-independent
    let fraction: CGRect
}

extension Workspace {
    /// The camera as fractions of the root layout: the rect camera, the camera node's rect, or the whole layout
    @MainActor var cameraFraction: CGRect {
        if let cameraRect { return cameraRect }
        guard let cameraRoot else { return RectCamera.unit }
        return fraction(of: cameraRoot, in: canvasGeometry) ?? RectCamera.unit
    }

    @MainActor func fraction(of node: TreeNode, in canvas: TreeGeometry) -> CGRect? {
        canvas.frame(of: node).map { RectCamera.fraction(of: $0.physical, in: layoutRect) }
    }

    /// Every window's target with the root laid out under `camera`: what a pinch or pan draws mid-gesture
    @MainActor func rectCameraTargets(_ camera: CGRect) -> [UInt32: Rect] {
        let rect = layoutRect
        let canvas = RectCamera.canvas(for: camera, layout: rect)
        return TreeGeometry(
            rootTilingContainer,
            canvas.topLeftCorner,
            width: canvas.width,
            height: canvas.height,
            virtual: TreeGeometry.transform(workspaceMonitor.visibleRectPaddedByOuterGaps, from: rect, to: canvas),
            visible: TreeGeometry.transform(workspaceMonitor.visibleRect, from: rect, to: canvas),
            innerGaps: ResolvedGaps(gaps: config.gaps, monitor: workspaceMonitor).inner,
        ).windowFrames
    }

    /// Nodes a pinch can settle on: the root, every container, docked window and the shown Desktop that holds a window
    /// to focus (a camera on an empty space would widen back to the focused window). Floats live inside the Desktop
    @MainActor var settleCandidates: [CameraCandidate] {
        let canvas = canvasGeometry
        var result: [CameraCandidate] = []
        func visit(_ node: TreeNode) {
            switch node.tilingTreeNodeCasesOrDie() {
                case .tilingContainer(let container):
                    if container.allLeafWindowsRecursive.isEmpty { return }
                    if let fraction = fraction(of: container, in: canvas) { result.append(CameraCandidate(node: container, fraction: fraction)) }
                    container.children.forEach(visit)
                case .desktop(let desktop):
                    if desktop.floats.isEmpty { return }
                    if let fraction = fraction(of: desktop, in: canvas) { result.append(CameraCandidate(node: desktop, fraction: fraction)) }
                case .window(let window):
                    if let fraction = fraction(of: window, in: canvas) { result.append(CameraCandidate(node: window, fraction: fraction)) }
            }
        }
        visit(rootTilingContainer)
        return result
    }

    /// The node whose rect fits `camera` best (largest intersection over union). Nil: nothing to settle on
    @MainActor func bestFit(for camera: CGRect) -> TreeNode? {
        settleCandidates.max { RectCamera.intersectionOverUnion($0.fraction, camera) < RectCamera.intersectionOverUnion($1.fraction, camera) }?.node
    }

    /// Sets the rect camera. The whole layout is no camera at all
    /// Clamped into the root layout; a non-finite or empty rect is no camera at all
    @MainActor func setCamera(rect: CGRect) {
        let finite = [rect.minX, rect.minY, rect.width, rect.height].allSatisfy(\.isFinite)
        let clamped = finite ? rect.standardized.intersection(RectCamera.unit) : .null
        if clamped.isNull || clamped.width <= 0 || clamped.height <= 0 || RectCamera.isUnit(clamped) {
            setCamera(nil)
            return
        }
        cameraRoot = nil
        cameraRect = clamped
    }

    /// Focus must be inside the camera, or the next layout widens the camera back to it (`validateCamera`)
    @MainActor func focusInsideCamera() {
        let parked = windowsToPark.toSet()
        if let window = focus.windowOrNil, window.nodeWorkspace === self, !parked.contains(window) { return }
        let candidates = cameraNode.mostRecentWindowRecursive.map { [$0] } ?? []
        let visible = (candidates + rootTilingContainer.allLeafWindowsRecursive).first { !parked.contains($0) }
        _ = visible?.focusWindow()
    }
}
