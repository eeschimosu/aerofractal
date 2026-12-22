@testable import AppBundle
import AppKit
import Common

/// Stands in for ScreenCaptureKit: a 1x1 picture per request unless failing or without permission
@MainActor
final class FakeStagePictureProvider: StagePictureProvider {
    var hasPermission: Bool
    var failingWindowIds: Set<UInt32> = []
    private(set) var calls: [[StagePictureRequest]] = []
    private var cache: [UInt32: CGImage] = [:]

    init(hasPermission: Bool = true) { self.hasPermission = hasPermission }

    func pictures(_ requests: [StagePictureRequest], on display: StageDisplay) async -> [UInt32: StagePicture] {
        calls.append(requests)
        var result: [UInt32: StagePicture] = [:]
        for r in requests {
            if hasPermission, !failingWindowIds.contains(r.windowId) {
                let image = makeTestImage()
                cache[r.windowId] = image
                result[r.windowId] = .image(image)
            } else {
                result[r.windowId] = .fallback
            }
        }
        return result
    }

    func cachedPicture(for windowId: UInt32) -> CGImage? { cache[windowId] }
    func forget(windowIds: [UInt32]) { for id in windowIds { cache.removeValue(forKey: id) } }
}

func makeTestImage(width: Int = 1, height: Int = 1, white: CGFloat = 1) -> CGImage {
    let context = unsafe CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue,
    )!
    context.setFillColor(CGColor(gray: white, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()!
}
