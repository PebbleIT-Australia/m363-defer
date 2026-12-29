// Draws M363-Defer's app icon: a big white M with "363" turned up 90 degrees
// running up beside it and DEFER below, filling a Microsoft-blue macOS tile.
// Usage: swift scripts/make-icon.swift <output.png> [corner radius]   (1024 x 1024)
//        add "defer-centred" to set DEFER midway between the M and the tile's bottom edge.
// The app's icon has radius 185 (Apple's grid); the web page's has 140, with DEFER centred.
import AppKit
import CoreText

let size: CGFloat = 1024
let radius = CommandLine.arguments.count > 2 ? CGFloat(Double(CommandLine.arguments[2])!) : 185
let blueTop = NSColor(srgbRed: 0.10, green: 0.55, blue: 0.91, alpha: 1)   // lighter at the top
let blue = NSColor(srgbRed: 0.0, green: 0.471, blue: 0.831, alpha: 1)       // #0078D4
let blueBottom = NSColor(srgbRed: 0.0, green: 0.39, blue: 0.70, alpha: 1)

/// The glyph outlines of a string.
func outline(_ text: String, weight: NSFont.Weight) -> CGPath {
    let font = NSFont.systemFont(ofSize: 400, weight: weight) as CTFont
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
    let path = CGMutablePath()
    for run in CTLineGetGlyphRuns(line) as! [CTRun] {
        let count = CTRunGetGlyphCount(run)
        var glyphs = [CGGlyph](repeating: 0, count: count)
        var positions = [CGPoint](repeating: .zero, count: count)
        CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
        CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
        for i in 0..<count {
            if let glyph = CTFontCreatePathForGlyph(font, glyphs[i], nil) {
                path.addPath(glyph, transform: CGAffineTransform(translationX: positions[i].x, y: positions[i].y))
            }
        }
    }
    return path
}

/// Scales and moves a path so its bounds fill `rect` exactly (the aspect is kept by the callers).
func place(_ path: CGPath, in rect: CGRect) -> CGPath {
    let b = path.boundingBoxOfPath
    var t = CGAffineTransform(translationX: rect.minX, y: rect.minY)
        .scaledBy(x: rect.width / b.width, y: rect.height / b.height)
        .translatedBy(x: -b.minX, y: -b.minY)
    return path.copy(using: &t)!
}

// The pieces, unscaled.
let m = outline("M", weight: .black)
var turn = CGAffineTransform(rotationAngle: .pi / 2)   // 363 reads upward
let n363 = outline("363", weight: .black).copy(using: &turn)!
let deferWord = outline("DEFER", weight: .black)
let mB = m.boundingBoxOfPath, nB = n363.boundingBoxOfPath, dB = deferWord.boundingBoxOfPath

// Layout inside the tile: the M and 363 share one height; DEFER spans their width below.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)   // Apple's macOS icon grid
let content = tile.insetBy(dx: 74, dy: 74)
let gapX: CGFloat = 0.045, gapY: CGFloat = 0.075             // as fractions of the top block's height
// With top height h: width = h*(mAspect + gapX + nAspect); DEFER height = width / dAspect.
let mAspect = mB.width / mB.height, nAspect = nB.width / nB.height, dAspect = dB.width / dB.height
let widthPerH = mAspect + gapX + nAspect
let heightPerH = 1 + gapY + widthPerH / dAspect
let h = min(content.width / widthPerH, content.height / heightPerH)
let blockW = h * widthPerH, blockH = h * heightPerH
let origin = CGPoint(x: content.midX - blockW / 2, y: content.midY - blockH / 2)
let deferH = blockW / dAspect
let topY = origin.y + deferH + h * gapY
let deferCentred = CommandLine.arguments.dropFirst(3).contains("defer-centred")
let deferY = deferCentred ? tile.minY + (topY - tile.minY - deferH) / 2 : origin.y
let deferRect = CGRect(x: origin.x, y: deferY, width: blockW, height: deferH)
let mRect = CGRect(x: origin.x, y: topY, width: h * mAspect, height: h)
let nRect = CGRect(x: mRect.maxX + h * gapX, y: topY, width: h * nAspect, height: h)

let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
    let ctx = NSGraphicsContext.current!.cgContext
    let shape = CGPath(roundedRect: tile, cornerWidth: radius, cornerHeight: radius, transform: nil)
    // The tile's shadow, as macOS icons have.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    ctx.addPath(shape); ctx.setFillColor(blue.cgColor); ctx.fillPath()
    ctx.restoreGState()
    // A gentle top-to-bottom fall in the blue.
    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                              colors: [blueTop.cgColor, blue.cgColor, blueBottom.cgColor] as CFArray,
                              locations: [0, 0.5, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])
    // White lettering, with a faint shadow for depth.
    ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 10, color: NSColor.black.withAlphaComponent(0.22).cgColor)
    ctx.setFillColor(NSColor.white.cgColor)
    for (path, rect) in [(m, mRect), (n363, nRect), (deferWord, deferRect)] {
        ctx.addPath(place(path, in: rect))
    }
    ctx.fillPath()
    ctx.restoreGState()
    return true
}

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: size, height: size)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
