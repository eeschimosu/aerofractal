#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

// Renders aerofractal's canonical macOS App Icon (1024x1024)
// using native CoreGraphics so assets are deterministic, crisp at every DPI, and dependency-free.

func savePNG(_ image: CGImage, to path: String) throws {
    let url = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let rep = NSBitmapImageRep(cgImage: image)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "BrandRender", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed PNG encode"])
    }
    try data.write(to: url)
    print("Wrote \(path) (\(image.width)x\(image.height))")
}

func makeContext(width: Int, height: Int) -> CGContext {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue,
    )!
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high
    // Flip to top-left origin to match SVG coordinates
    ctx.translateBy(x: 0, y: CGFloat(height))
    ctx.scaleBy(x: 1, y: -1)
    return ctx
}

func srgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [r, g, b, a])!
}

func roundedRectPath(_ rect: CGRect, radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func fillGradient(_ ctx: CGContext, path: CGPath, colors: [CGColor], start: CGPoint, end: CGPoint) {
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    let grad = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors as CFArray, locations: nil)!
    ctx.drawLinearGradient(grad, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()
}

func fillRadial(_ ctx: CGContext, clipPath: CGPath, center: CGPoint, radius: CGFloat, inner: CGColor, outer: CGColor) {
    ctx.saveGState()
    ctx.addPath(clipPath)
    ctx.clip()
    let grad = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [inner, outer] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(grad, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
    ctx.restoreGState()
}

func drawMark(in ctx: CGContext, origin: CGPoint, size: CGFloat) {
    let s = size / 512.0
    ctx.saveGState()
    ctx.translateBy(x: origin.x, y: origin.y)
    ctx.scaleBy(x: s, y: s)

    let outer = CGRect(x: 20, y: 20, width: 472, height: 472)
    let squircle = roundedRectPath(outer, radius: 108)

    // Chassis gradient
    fillGradient(
        ctx,
        path: squircle,
        colors: [srgb(0.09, 0.137, 0.224), srgb(0.051, 0.082, 0.149), srgb(0.027, 0.047, 0.09)],
        start: CGPoint(x: 64, y: 32),
        end: CGPoint(x: 448, y: 480),
    )

    // Optical light pools
    fillRadial(ctx, clipPath: squircle, center: CGPoint(x: 150, y: 120), radius: 340, inner: srgb(0.23, 0.51, 0.96, 0.26), outer: srgb(0.23, 0.51, 0.96, 0))
    fillRadial(ctx, clipPath: squircle, center: CGPoint(x: 380, y: 370), radius: 245, inner: srgb(0.96, 0.62, 0.04, 0.30), outer: srgb(0.96, 0.62, 0.04, 0))

    // Specular inner rim
    ctx.addPath(roundedRectPath(CGRect(x: 22, y: 22, width: 468, height: 468), radius: 106))
    ctx.setStrokeColor(srgb(1, 1, 1, 0.15))
    ctx.setLineWidth(2.5)
    ctx.strokePath()

    // Left docked pane
    let leftPane = roundedRectPath(CGRect(x: 68, y: 84, width: 114, height: 344), radius: 22)
    fillGradient(
        ctx,
        path: leftPane,
        colors: [srgb(0.886, 0.925, 1, 0.20), srgb(0.576, 0.773, 0.992, 0.08)],
        start: CGPoint(x: 68, y: 84),
        end: CGPoint(x: 182, y: 428),
    )
    ctx.addPath(leftPane)
    ctx.setStrokeColor(srgb(0.80, 0.86, 0.96, 0.36))
    ctx.setLineWidth(2.5)
    ctx.strokePath()

    // Seam pill
    ctx.addPath(roundedRectPath(CGRect(x: 193, y: 218, width: 6, height: 76), radius: 3))
    ctx.setFillColor(srgb(1, 1, 1, 0.48))
    ctx.fillPath()

    // Center Desktop tile (dashed)
    let desktopRect = roundedRectPath(CGRect(x: 210, y: 84, width: 102, height: 344), radius: 22)
    ctx.addPath(desktopRect)
    ctx.setFillColor(srgb(1, 1, 1, 0.035))
    ctx.fillPath()
    ctx.saveGState()
    ctx.addPath(desktopRect)
    ctx.setStrokeColor(srgb(0.58, 0.64, 0.72, 0.42))
    ctx.setLineWidth(2.2)
    ctx.setLineDash(phase: 0, lengths: [7, 7])
    ctx.strokePath()
    ctx.restoreGState()

    // Floating windows inside Desktop
    let float1 = roundedRectPath(CGRect(x: 226, y: 128, width: 58, height: 48), radius: 10)
    ctx.addPath(float1)
    ctx.setFillColor(srgb(0.89, 0.91, 0.94, 0.24))
    ctx.fillPath()
    ctx.addPath(float1)
    ctx.setStrokeColor(srgb(0.89, 0.91, 0.94, 0.56))
    ctx.setLineWidth(2)
    ctx.strokePath()

    let float2 = roundedRectPath(CGRect(x: 244, y: 256, width: 54, height: 68), radius: 10)
    ctx.addPath(float2)
    ctx.setFillColor(srgb(0.23, 0.51, 0.96, 0.30))
    ctx.fillPath()
    ctx.addPath(float2)
    ctx.setStrokeColor(srgb(0.58, 0.77, 0.99, 0.65))
    ctx.setLineWidth(2)
    ctx.strokePath()

    // Right top docked pane
    let rightTop = roundedRectPath(CGRect(x: 330, y: 84, width: 114, height: 154), radius: 22)
    fillGradient(
        ctx,
        path: rightTop,
        colors: [srgb(0.886, 0.925, 1, 0.18), srgb(0.576, 0.773, 0.992, 0.06)],
        start: CGPoint(x: 330, y: 84),
        end: CGPoint(x: 444, y: 238),
    )
    ctx.addPath(rightTop)
    ctx.setStrokeColor(srgb(0.80, 0.86, 0.96, 0.36))
    ctx.setLineWidth(2.5)
    ctx.strokePath()

    // Right bottom framed fractal space
    let rightBottom = roundedRectPath(CGRect(x: 330, y: 254, width: 114, height: 174), radius: 22)
    fillGradient(
        ctx,
        path: rightBottom,
        colors: [srgb(0.96, 0.62, 0.04, 0.25), srgb(0.85, 0.467, 0.024, 0.08)],
        start: CGPoint(x: 330, y: 254),
        end: CGPoint(x: 444, y: 428),
    )

    // Nested fractal children inside framed space
    let subTop = roundedRectPath(CGRect(x: 344, y: 268, width: 86, height: 70), radius: 12)
    ctx.addPath(subTop)
    ctx.setFillColor(srgb(1, 1, 1, 0.12))
    ctx.fillPath()
    ctx.addPath(subTop)
    ctx.setStrokeColor(srgb(0.99, 0.90, 0.54, 0.48))
    ctx.setLineWidth(1.8)
    ctx.strokePath()

    let subBL = roundedRectPath(CGRect(x: 344, y: 348, width: 39, height: 66), radius: 10)
    ctx.addPath(subBL)
    ctx.setFillColor(srgb(1, 1, 1, 0.09))
    ctx.fillPath()
    ctx.addPath(subBL)
    ctx.setStrokeColor(srgb(0.99, 0.90, 0.54, 0.40))
    ctx.setLineWidth(1.8)
    ctx.strokePath()

    let subBR = roundedRectPath(CGRect(x: 391, y: 348, width: 39, height: 66), radius: 10)
    ctx.addPath(subBR)
    ctx.setFillColor(srgb(0.96, 0.62, 0.04, 0.28))
    ctx.fillPath()
    ctx.addPath(subBR)
    ctx.setStrokeColor(srgb(0.988, 0.827, 0.30, 0.78))
    ctx.setLineWidth(1.8)
    ctx.strokePath()

    // Glowing amber camera focus ring
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 18, color: srgb(0.96, 0.62, 0.04, 0.55))
    let focusRing = roundedRectPath(CGRect(x: 323, y: 247, width: 128, height: 188), radius: 27)
    ctx.addPath(focusRing)
    ctx.setStrokeColor(srgb(0.98, 0.72, 0.16, 1))
    ctx.setLineWidth(5.5)
    ctx.strokePath()
    ctx.restoreGState()

    ctx.restoreGState()
}

let iconCtx = makeContext(width: 1024, height: 1024)
drawMark(in: iconCtx, origin: .zero, size: 1024)
let iconImage = iconCtx.makeImage()!

let root = FileManager.default.currentDirectoryPath
try savePNG(iconImage, to: "\(root)/resources/Assets.xcassets/AppIcon.appiconset/icon.png")
try savePNG(iconImage, to: "\(root)/docs/assets/icon.png")
