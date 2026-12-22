import AppKit
import Common
import os

/// A display as the stage sees it. `frame` is in global top-left points, like `Monitor.rect` and `SCDisplay.frame`
struct StageDisplay: Sendable, Equatable {
    let frame: CGRect
    /// 2 on Retina, 1 on DeskPad
    let backingScale: CGFloat
}

struct StagePictureRequest: Sendable, Equatable {
    let windowId: UInt32
    /// Bumped by the caller whenever the window may look different; a cached picture of the same generation is reused
    let generation: UInt64
    /// Current rect, global top-left points
    let rect: CGRect
    /// Floats may overlap other windows, so they get a per-window capture instead of a cut of the display shot
    let isFloating: Bool
}

enum StagePicture {
    case image(CGImage)
    /// No grant, or no usable capture and nothing cached: draw `stageFallbackPicture`
    case fallback

    var image: CGImage? {
        if case .image(let image) = self { return image }
        return nil
    }
    var isFallback: Bool { image == nil }
}

@MainActor
protocol StagePictureProvider: AnyObject {
    /// One picture per request. Never prompts
    func pictures(_ requests: [StagePictureRequest], on display: StageDisplay) async -> [UInt32: StagePicture]
    /// Newest picture of any generation, e.g. for a parked window
    func cachedPicture(for windowId: UInt32) -> CGImage?
    func forget(windowIds: [UInt32])
}

/// Pixel rect of each window inside a shot of `display` taken at `display.backingScale`. Docked windows never
/// overlap, so each cut shows only its own window. Clipped to the display; windows elsewhere are dropped
func stageTileCrops(_ windows: [(windowId: UInt32, rect: CGRect)], in display: StageDisplay) -> [UInt32: CGRect] {
    let s = display.backingScale
    var result: [UInt32: CGRect] = [:]
    for (windowId, rect) in windows {
        let visible = rect.intersection(display.frame)
        guard !visible.isNull, visible.width > 0, visible.height > 0 else { continue }
        let local = visible.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
        let minX = (local.minX * s).rounded(), minY = (local.minY * s).rounded()
        let maxX = (local.maxX * s).rounded(), maxY = (local.maxY * s).rounded()
        guard maxX > minX, maxY > minY else { continue }
        result[windowId] = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
    return result
}

@MainActor
final class StageCaptureProvider: StagePictureProvider {
    nonisolated static let captureTimeout: Duration = .milliseconds(500)

    private let backend: StageCaptureBackend
    private let store: StateStore
    private var cache: [UInt32: (generation: UInt64, image: CGImage)] = [:]

    init(backend: StageCaptureBackend = .screenCaptureKit, store: StateStore = .shared) {
        self.backend = backend
        self.store = store
    }

    func cachedPicture(for windowId: UInt32) -> CGImage? { cache[windowId]?.image }

    func forget(windowIds: [UInt32]) {
        for id in windowIds { cache.removeValue(forKey: id) }
    }

    /// Without the grant nothing touches SCK; the first capture asks for the grant once, ever, and draws icon tiles
    /// meanwhile. A failed or black capture keeps the cached picture
    func pictures(_ requests: [StagePictureRequest], on display: StageDisplay) async -> [UInt32: StagePicture] {
        let stale = requests.filter { cache[$0.windowId]?.generation != $0.generation }
        if !stale.isEmpty, !backend.preflight() {
            requestPermissionOnce()
        } else if !stale.isEmpty {
            let interval = signposter.beginInterval("stage.capture", "\(stale.count) windows")
            let fresh = await capture(docked: stale.filter { !$0.isFloating }, floats: stale.filter(\.isFloating), on: display)
            signposter.endInterval("stage.capture", interval)
            for r in stale {
                if let image = fresh[r.windowId] { cache[r.windowId] = (r.generation, image) }
            }
        }
        var result: [UInt32: StagePicture] = [:]
        for r in requests {
            result[r.windowId] = cache[r.windowId].map { .image($0.image) } ?? .fallback
        }
        return result
    }

    private func requestPermissionOnce() {
        guard !store.state.didRequestScreenCapture else { return }
        store.update { $0.didRequestScreenCapture = true }
        backend.request()
    }

    private func capture(docked: [StagePictureRequest], floats: [StagePictureRequest], on display: StageDisplay) async -> [UInt32: CGImage] {
        let backend = backend
        var images: [UInt32: CGImage] = [:]
        if !docked.isEmpty {
            let pixelSize = CGSize(width: (display.frame.width * display.backingScale).rounded(), height: (display.frame.height * display.backingScale).rounded())
            let shot = await withTimeout(Self.captureTimeout) { await backend.captureDisplay(display.frame, pixelSize).map(UncheckedSendable.init) }
            if let shot = shot?.value, display.frame.width > 0 {
                // SCK may return another size than asked: cut at the shot's real scale
                let shotDisplay = StageDisplay(frame: display.frame, backingScale: CGFloat(shot.width) / display.frame.width)
                for (windowId, crop) in stageTileCrops(docked.map { ($0.windowId, $0.rect) }, in: shotDisplay) {
                    if let tile = shot.cropping(to: crop), !tile.isMostlyBlack { images[windowId] = tile }
                }
            }
        }
        if !floats.isEmpty, let session = await withTimeout(Self.captureTimeout, { await backend.makeSession() }) {
            let captured = await withTaskGroup(of: (UInt32, UncheckedSendable<CGImage?>).self) { group in
                for r in floats {
                    let request = StageCaptureRequest(windowId: r.windowId, pointSize: r.rect.size, backingScale: display.backingScale)
                    group.addTask {
                        let image = await withTimeout(Self.captureTimeout) { await session(request).map(UncheckedSendable.init) }
                        return (r.windowId, UncheckedSendable(image?.value))
                    }
                }
                var result: [UInt32: UncheckedSendable<CGImage?>] = [:]
                for await (windowId, box) in group { result[windowId] = box }
                return result
            }
            for (windowId, box) in captured {
                if let image = box.value, !image.isMostlyBlack { images[windowId] = image }
            }
        }
        return images
    }
}

/// The tile shown without a usable capture: the app's colour, its icon and the window title, at the tile's pixel size
@MainActor
func stageFallbackPicture(info: StageTileInfo?, pointSize: CGSize, backingScale: CGFloat) -> CGImage? {
    let width = Int((pointSize.width * backingScale).rounded()), height = Int((pointSize.height * backingScale).rounded())
    guard width > 0, height > 0, let context = unsafe CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue,
    ) else { return nil }
    context.scaleBy(x: backingScale, y: backingScale)
    let bounds = CGRect(origin: .zero, size: pointSize)
    let icon = StageSupport.appIcon(bundleId: info?.bundleId)
    context.setFillColor(StageSupport.tileColor(for: info?.bundleId, icon: icon, fallbackKey: info?.appName, alpha: 1).cgColor)
    context.fill(bounds)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    defer { NSGraphicsContext.restoreGraphicsState() }
    let side = min(StageSupport.placeholderIconSize, pointSize.width / 2, pointSize.height / 2)
    let iconRect = CGRect(x: (pointSize.width - side) / 2, y: (pointSize.height - side) / 2, width: side, height: side)
    icon?.draw(in: iconRect)
    let title = info.map { $0.title.isEmpty ? $0.appName : $0.title } ?? ""
    if !title.isEmpty, iconRect.minY > 18 {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingTail
        NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.white, .paragraphStyle: style,
        ]).draw(in: CGRect(x: 4, y: iconRect.minY - 20, width: pointSize.width - 8, height: 16))
    }
    return context.makeImage()
}
