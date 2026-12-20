// Regenerate the icon catalog from the repository root with:
// swift Scripts/generate_icon.swift
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let catalog = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("InputPause/Assets.xcassets")
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: Int, alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [
        CGFloat(hex >> 16) / 255, CGFloat(hex >> 8 & 255) / 255, CGFloat(hex & 255) / 255, alpha
    ])!
}

func render(pixels: Int, menu: Bool) -> CGImage {
    let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                            bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(pixels) / 100
    context.translateBy(x: 0, y: CGFloat(pixels))
    context.scaleBy(x: scale, y: -scale)

    func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
        CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    func gradient(_ shape: CGPath, _ stops: [Int], glow: Bool = false) {
        let bounds = shape.boundingBoxOfPath
        let paint = CGGradient(colorsSpace: space, colors: stops.map { color($0) } as CFArray, locations: nil)!
        context.saveGState()
        context.addPath(shape)
        context.clip()
        if glow {
            let center = CGPoint(x: bounds.midX, y: bounds.minY + bounds.height * 0.34)
            context.drawRadialGradient(paint, startCenter: center, startRadius: 0,
                                       endCenter: center, endRadius: bounds.width * 0.74,
                                       options: .drawsAfterEndLocation)
        } else {
            context.drawLinearGradient(paint, start: bounds.origin,
                                       end: CGPoint(x: bounds.minX, y: bounds.maxY), options: [])
        }
        context.restoreGState()
    }

    func fill(_ shape: CGPath, _ paint: CGColor) {
        context.setFillColor(paint)
        context.addPath(shape)
        context.fillPath()
    }

    // Give the menu glyph and the smallest Finder sizes extra optical weight.
    let small = pixels <= 40
    let inset: CGFloat = menu ? 2 : (small ? 6 : 9.5)
    let side = 100 - 2 * inset
    let bounds = CGRect(x: inset, y: inset - (menu ? 0 : 1), width: side, height: side)
    let tile = rounded(bounds, side * 0.225)
    if !menu {
        context.saveGState()
        context.setShadow(offset: .init(width: 0, height: -1.5 * scale), blur: 3 * scale,
                          color: color(0x11182f, alpha: 0.38))
        fill(tile, color(0x10143b))
        context.restoreGState()
    }
    gradient(tile, [0x9c6bfd, 0x5733b0, 0x2b2469, 0x10143b], glow: true)
    context.setLineWidth(menu ? 2 : 0.75)
    context.setStrokeColor(color(0xf0e4ff, alpha: 0.42))
    context.addPath(tile)
    context.strokePath()

    context.translateBy(x: bounds.minX, y: bounds.minY)
    context.scaleBy(x: side / 100, y: side / 100)

    let shackle = CGMutablePath()
    shackle.move(to: CGPoint(x: 32, y: 49))
    shackle.addLine(to: CGPoint(x: 32, y: 32))
    shackle.addArc(center: CGPoint(x: 50, y: 32), radius: 18, startAngle: .pi, endAngle: 2 * .pi, clockwise: false)
    shackle.addLine(to: CGPoint(x: 68, y: 49))
    let outline = shackle.copy(strokingWithWidth: small ? 10 : 8, lineCap: .round, lineJoin: .round, miterLimit: 1)
    gradient(outline, [0xffffff, 0xc9b0ff])
    let body = CGRect(x: 18, y: 43, width: 64, height: 44)
    context.saveGState()
    context.setShadow(offset: .init(width: 0, height: -2 * scale), blur: 3 * scale,
                      color: color(0x0a1234, alpha: 0.36))
    fill(rounded(body.offsetBy(dx: 0, dy: 2), 12), color(0x9980e8))
    context.restoreGState()
    gradient(rounded(body, 12), [0xffffff, 0xdbceff])

    let width: CGFloat = small ? 10 : 8
    for x: CGFloat in [43, 57] {
        let bar = CGRect(x: x - width / 2, y: 54, width: width, height: 22)
        fill(rounded(bar, width / 2), color(0x3d2182))
    }
    return context.makeImage()!
}

func writeCatalog(at directory: URL, images: [[String: String]] = []) throws {
    var contents: [String: Any] = ["info": ["version": 1, "author": "xcode"]]
    if !images.isEmpty { contents["images"] = images }
    let data = try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    try data.write(to: directory.appendingPathComponent("Contents.json"), options: .atomic)
}

try FileManager.default.createDirectory(at: catalog, withIntermediateDirectories: true)
try writeCatalog(at: catalog)
for menu in [false, true] {
    let directory = catalog.appendingPathComponent(menu ? "PauseMark.imageset" : "AppIcon.appiconset")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    var images: [[String: String]] = []
    for points in menu ? [20] : [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let filename = "Pause-\(points)@\(scale)x.png"
            let url = directory.appendingPathComponent(filename)
            let output = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(output, render(pixels: points * scale, menu: menu), nil)
            guard CGImageDestinationFinalize(output) else { throw CocoaError(.fileWriteUnknown) }
            var item = ["filename": filename, "idiom": "mac", "scale": "\(scale)x"]
            if !menu { item["size"] = "\(points)x\(points)" }
            images.append(item)
        }
    }
    try writeCatalog(at: directory, images: images)
}
