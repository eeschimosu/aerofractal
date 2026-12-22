import AppKit
import Common
import os
import ScreenCaptureKit

/// The system calls behind `StageCaptureProvider`, injectable so the cache and cropping are testable without SCK
struct StageCaptureBackend: Sendable {
    /// Must not prompt
    var preflight: @Sendable () -> Bool
    /// Prompts (or opens System Settings) on first call per app identity
    var request: @Sendable () -> Void
    /// Called once per float capture batch, only with the grant. Returns a per-window capture closure, or nil if
    /// the shareable content can't be listed
    var makeSession: @Sendable () async -> (@Sendable (StageCaptureRequest) async -> CGImage?)?
    /// One shot of the display whose frame (global top-left points) is given, at the given pixel size, without our
    /// own panels. Only called with the grant
    var captureDisplay: @Sendable (_ frame: CGRect, _ pixelSize: CGSize) async -> CGImage?

    static let screenCaptureKit = StageCaptureBackend(
        preflight: { CGPreflightScreenCaptureAccess() },
        request: { _ = CGRequestScreenCaptureAccess() },
        makeSession: {
            guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) else { return nil }
            // SCWindow.windowID is the CGWindowID that Window.windowId stores (_AXUIElementGetWindow)
            let windows = UncheckedSendable(Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { a, _ in a }))
            return { request in
                guard let window = windows.value[request.windowId], request.pixelSize.width >= 1, request.pixelSize.height >= 1 else { return nil }
                let filter = SCContentFilter(desktopIndependentWindow: window)
                let config = SCStreamConfiguration()
                config.width = Int(request.pixelSize.width.rounded())
                config.height = Int(request.pixelSize.height.rounded())
                config.showsCursor = false
                config.ignoreShadowsSingleWindow = true
                config.preservesAspectRatio = true
                return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            }
        },
        captureDisplay: { frame, pixelSize in
            guard pixelSize.width >= 1, pixelSize.height >= 1,
                  let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
                  let display = content.displays.first(where: { $0.frame == frame }) ??
                  content.displays.first(where: { $0.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) })
            else { return nil }
            let ours = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
            let filter = SCContentFilter(display: display, excludingApplications: ours, exceptingWindows: [])
            let config = SCStreamConfiguration()
            config.width = Int(pixelSize.width.rounded())
            config.height = Int(pixelSize.height.rounded())
            config.showsCursor = false
            return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        },
    )
}

struct StageCaptureRequest: Sendable { let windowId: UInt32; let pixelSize: CGSize }

extension StageCaptureRequest {
    /// Retina-aware: a window of `pointSize` on a screen with `backingScale` (2 on Retina, 1 on DeskPad)
    init(windowId: UInt32, pointSize: CGSize, backingScale: CGFloat) {
        self.init(windowId: windowId, pixelSize: CGSize(width: (pointSize.width * backingScale).rounded(), height: (pointSize.height * backingScale).rounded()))
    }
}

/// What the fallback picture draws: the app's colour and icon (loaded from `bundleId`) and the title
struct StageTileInfo { let title: String; let appName: String; let bundleId: String? }

enum StageSupport {
    static let placeholderIconSize: CGFloat = 48
    static let fallbackAlpha: CGFloat = 0.35

    /// AeroSpace rects have a top-left origin, AppKit frames a bottom-left origin on the main monitor. Valid on
    /// every monitor
    static func appKitFrame(_ r: Rect, mainMonitorHeight: CGFloat) -> NSRect {
        NSRect(x: r.topLeftX, y: mainMonitorHeight - r.topLeftY - r.height, width: r.width, height: r.height)
    }

    /// AeroSpace's global top-left rect → a panel's local bottom-left frame, where `frame` is the panel's rect
    static func localFrame(_ r: Rect, in frame: Rect) -> CGRect {
        CGRect(x: r.topLeftX - frame.topLeftX, y: frame.maxY - r.maxY, width: r.width, height: r.height)
    }

    /// Stable across launches, unlike `hashValue`
    static func fallbackColor(for key: String) -> NSColor {
        var hash: UInt32 = 2_166_136_261
        for byte in key.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16_777_619
        }
        return NSColor(hue: CGFloat(hash % 360) / 360, saturation: 0.6, brightness: 0.8, alpha: fallbackAlpha)
    }

    @MainActor private static var dominantColorCache: [String: NSColor] = [:]

    /// Dominant tint extracted from an app's icon, shared by stage placeholders and collapsed tiles (v0.5 polish).
    /// Falls back to `fallbackColor(for:)` when the icon is unavailable or near-monochrome
    @MainActor
    static func tileColor(for bundleId: String?, icon: NSImage?, fallbackKey: String? = nil, alpha: CGFloat = fallbackAlpha) -> NSColor {
        if let bundleId, let cached = dominantColorCache[bundleId] {
            return cached.withAlphaComponent(alpha)
        }
        if let cgImage = unsafe icon?.cgImage(forProposedRect: nil, context: nil, hints: nil),
           let extracted = extractDominantColor(from: cgImage)
        {
            if let bundleId { dominantColorCache[bundleId] = extracted }
            return extracted.withAlphaComponent(alpha)
        }
        return fallbackColor(for: bundleId ?? fallbackKey ?? "").withAlphaComponent(alpha)
    }

    /// Downsamples `cgImage` to 8×8 and returns a perceptually balanced hue/saturation tint weighted by pixel chroma
    static func extractDominantColor(from cgImage: CGImage) -> NSColor? {
        let side = 8
        guard let context = unsafe CGContext(
            data: nil,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue,
        ) else { return nil }
        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = context.makeImage()?.dataProvider?.data else { return nil }
        let pixels = [UInt8](data as Data)
        guard pixels.count >= side * side * 4 else { return nil }

        var weightedR: Double = 0
        var weightedG: Double = 0
        var weightedB: Double = 0
        var totalWeight: Double = 0

        for i in stride(from: 0, to: side * side * 4, by: 4) {
            let a = Double(pixels[i + 3]) / 255
            if a < 0.25 { continue }
            let r = min(Double(pixels[i]) / 255 / a, 1)
            let g = min(Double(pixels[i + 1]) / 255 / a, 1)
            let b = min(Double(pixels[i + 2]) / 255 / a, 1)
            let maxC = max(r, g, b)
            let minC = min(r, g, b)
            let chroma = maxC - minC
            if chroma < 0.08 { continue }
            let weight = a * (0.2 + chroma * chroma)
            weightedR += r * weight
            weightedG += g * weight
            weightedB += b * weight
            totalWeight += weight
        }

        guard totalWeight > 0.05 else { return nil }
        let avg = NSColor(
            srgbRed: CGFloat(weightedR / totalWeight),
            green: CGFloat(weightedG / totalWeight),
            blue: CGFloat(weightedB / totalWeight),
            alpha: 1,
        )
        let clampedS = min(max(avg.saturationComponent, 0.28), 0.58)
        let clampedV = min(max(avg.brightnessComponent, 0.26), 0.44)
        return NSColor(hue: avg.hueComponent, saturation: clampedS, brightness: clampedV, alpha: 1)
    }

    @MainActor
    static func isDarkMode() -> Bool {
        NSApplication.shared.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    static func appIcon(bundleId: String?) -> NSImage? {
        if let bundleId, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSWorkspace.shared.icon(for: .application)
    }
}

struct UncheckedSendable<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}

/// Unlike a task group, returns at the deadline even when `operation` ignores cancellation (SCK may)
func withTimeout<T: Sendable>(_ timeout: Duration, _ operation: @escaping @Sendable () async -> T?) async -> T? {
    let resumed = OSAllocatedUnfairLock(initialState: false)
    let claim: @Sendable () -> Bool = { resumed.withLock { done in defer { done = true }; return !done } }
    return await withCheckedContinuation { (continuation: CheckedContinuation<T?, Never>) in
        let work = Task.startUnstructured {
            let result = await operation()
            if claim() { continuation.resume(returning: result) }
        }
        Task.startUnstructured {
            try? await Task.sleep(for: timeout)
            if claim() {
                work.cancel()
                continuation.resume(returning: nil)
            }
        }
    }
}

extension CGImage {
    /// DRM video and `sharingType = .none` windows capture as black frames: sample a 4x4 grid
    var isMostlyBlack: Bool {
        let side = 4
        guard let context = unsafe CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue,
        ) else { return false }
        context.interpolationQuality = .none
        context.draw(self, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = context.makeImage()?.dataProvider?.data else { return false }
        let pixels = [UInt8](data as Data)
        guard pixels.count >= side * side * 4 else { return false }
        for i in stride(from: 0, to: side * side * 4, by: 4) {
            let luminance = (0.2126 * Double(pixels[i]) + 0.7152 * Double(pixels[i + 1]) + 0.0722 * Double(pixels[i + 2])) / 255
            if luminance >= 0.02 { return false }
        }
        return true
    }
}
