// Stages GrabGist window captures as README product shots.
//
//   swift scripts/readme-compose.swift window <owner> <largest|toast>   print a window id to capture
//   swift scripts/readme-compose.swift compose <captures dir> <out dir>  write assets/*.png
//
// Called by scripts/readme-shots.sh. Everything is drawn here: a near-black studio
// backdrop with a soft key light from above, a green rim glow behind the subject,
// a vignette, contact shadows and a faint floor reflection. Colors come from the
// app's Theme.swift.

import AppKit
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - Palette (Theme.swift)

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

let background = rgb(0x0B0B0C)
let surface = rgb(0x121214)
let surface2 = rgb(0x17171A)
let line = rgb(0x1F1F23)
let lineStrong = rgb(0x2A2A30)
let text = rgb(0xEDEDEF)
let text2 = rgb(0xB4B4BC)
let muted = rgb(0x8A8A93)
let faint = rgb(0x55555D)
let accent = rgb(0x3DD68C)

// MARK: - Canvas (top-left coordinates)

final class Canvas {
    let width: CGFloat
    let height: CGFloat
    let ctx: CGContext

    init(_ width: CGFloat, _ height: CGFloat) {
        self.width = width
        self.height = height
        ctx = CGContext(data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.interpolationQuality = .high
        ctx.setShouldAntialias(true)
    }

    func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
        CGRect(x: x, y: height - y - h, width: w, height: h)
    }

    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: x, y: height - y)
    }

    func save(_ url: URL) {
        let image = ctx.makeImage()!
        let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
    }
}

// MARK: - Studio

/// Rounded card, dark base, key light from above, colored glow at `glow`, vignette.
func studio(_ c: Canvas, glow: CGPoint, glowRadius: CGFloat) {
    let ctx = c.ctx
    ctx.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: c.width, height: c.height),
                       cornerWidth: 36, cornerHeight: 36, transform: nil))
    ctx.clip()

    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let base = CGGradient(colorsSpace: space, colors: [rgb(0x141417), rgb(0x0A0A0B), rgb(0x060607)] as CFArray,
                          locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(base, start: c.point(0, 0), end: c.point(0, c.height), options: [])

    // Key light: a wide, soft cone from above.
    let key = CGGradient(colorsSpace: space, colors: [rgb(0xFFFFFF, 0.11), rgb(0xFFFFFF, 0.035), rgb(0xFFFFFF, 0)] as CFArray,
                         locations: [0, 0.45, 1])!
    ctx.drawRadialGradient(key, startCenter: c.point(c.width * 0.5, -c.height * 0.25), startRadius: 0,
                           endCenter: c.point(c.width * 0.5, -c.height * 0.25), endRadius: c.height * 1.25, options: [])

    // Rim glow in the accent color behind the subject.
    let rim = CGGradient(colorsSpace: space, colors: [rgb(0x3DD68C, 0.16), rgb(0x3DD68C, 0.05), rgb(0x3DD68C, 0)] as CFArray,
                         locations: [0, 0.5, 1])!
    ctx.drawRadialGradient(rim, startCenter: c.point(glow.x, glow.y), startRadius: 0,
                           endCenter: c.point(glow.x, glow.y), endRadius: glowRadius, options: [])

    // Floor: a faint horizon line where the light lands.
    let floorY = c.height * 0.86
    let floor = CGGradient(colorsSpace: space, colors: [rgb(0xFFFFFF, 0), rgb(0xFFFFFF, 0.05), rgb(0xFFFFFF, 0)] as CFArray,
                           locations: [0, 0.5, 1])!
    ctx.saveGState()
    ctx.clip(to: c.rect(0, floorY, c.width, 2))
    ctx.drawLinearGradient(floor, start: c.point(c.width * 0.1, 0), end: c.point(c.width * 0.9, 0), options: [])
    ctx.restoreGState()

    // Vignette.
    let vignette = CGGradient(colorsSpace: space, colors: [rgb(0x000000, 0), rgb(0x000000, 0.55)] as CFArray,
                              locations: [0, 1])!
    let center = c.point(c.width / 2, c.height * 0.45)
    ctx.drawRadialGradient(vignette, startCenter: center, startRadius: min(c.width, c.height) * 0.45,
                           endCenter: center, endRadius: hypot(c.width, c.height) * 0.62, options: [.drawsAfterEndLocation])
}

/// Hairline border around the whole card, so it reads as an object on light pages too.
func frame(_ c: Canvas) {
    c.ctx.resetClip()
    c.ctx.addPath(CGPath(roundedRect: CGRect(x: 1, y: 1, width: c.width - 2, height: c.height - 2),
                         cornerWidth: 35, cornerHeight: 35, transform: nil))
    c.ctx.setStrokeColor(rgb(0xFFFFFF, 0.07))
    c.ctx.setLineWidth(2)
    c.ctx.strokePath()
}

// MARK: - Images

func load(_ url: URL) -> CGImage {
    let source = CGImageSourceCreateWithURL(url as CFURL, nil)!
    return CGImageSourceCreateImageAtIndex(source, 0, nil)!
}

/// The opaque part of a capture (the window itself, without its macOS shadow), in image pixels, top-left.
func opaqueBounds(_ image: CGImage) -> CGRect {
    let w = image.width, h = image.height
    var pixels = [UInt8](repeating: 0, count: w * h * 4)
    let ctx = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    var minX = w, minY = h, maxX = 0, maxY = 0
    for y in 0..<h {
        for x in 0..<w where pixels[(y * w + x) * 4 + 3] > 250 {
            minX = min(minX, x); maxX = max(maxX, x)
            minY = min(minY, y); maxY = max(maxY, y)
        }
    }
    guard maxX > minX else { return CGRect(x: 0, y: 0, width: w, height: h) }
    // The bitmap's first row is the image's top row.
    return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
}

struct Placed {
    /// Where the whole capture went, top-left coordinates.
    let frame: CGRect
    /// Where the window body went (without the macOS shadow).
    let body: CGRect
}

/// Draws a capture scaled by `scale` with its body's top-left at (x, y), plus a soft contact shadow.
@discardableResult
func place(_ c: Canvas, _ image: CGImage, x: CGFloat, y: CGFloat, scale: CGFloat,
           shadow: CGFloat = 1, cornerRadius: CGFloat? = nil, reflection: Bool = false) -> Placed {
    let opaque = opaqueBounds(image)
    let w = CGFloat(image.width) * scale, h = CGFloat(image.height) * scale
    let originX = x - opaque.minX * scale, originY = y - opaque.minY * scale
    let full = CGRect(x: originX, y: originY, width: w, height: h)
    let body = CGRect(x: x, y: y, width: opaque.width * scale, height: opaque.height * scale)
    let ctx = c.ctx

    if reflection { reflect(c, image, full: full, body: body) }

    // Long, soft key shadow plus a tight contact shadow.
    let bodyRect = c.rect(body.minX, body.minY, body.width, body.height)
    let radius = cornerRadius ?? 20
    for (blur, offset, alpha) in [(CGFloat(140), CGFloat(-70), CGFloat(0.55)), (40, -14, 0.45)] {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: offset), blur: blur, color: rgb(0x000000, alpha * shadow))
        ctx.addPath(CGPath(roundedRect: bodyRect.insetBy(dx: 6, dy: 6), cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.setFillColor(rgb(0x000000, 0.9))
        ctx.fillPath()
        ctx.restoreGState()
    }

    ctx.saveGState()
    if let cornerRadius {
        ctx.addPath(CGPath(roundedRect: bodyRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil))
        ctx.clip()
    }
    ctx.draw(image, in: c.rect(full.minX, full.minY, full.width, full.height))
    ctx.restoreGState()

    if let cornerRadius {
        ctx.addPath(CGPath(roundedRect: bodyRect.insetBy(dx: 1, dy: 1), cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil))
        ctx.setStrokeColor(rgb(0xFFFFFF, 0.08))
        ctx.setLineWidth(2)
        ctx.strokePath()
    }
    return Placed(frame: full, body: body)
}

/// A faint mirror image of the window on the floor, fading out.
func reflect(_ c: Canvas, _ image: CGImage, full: CGRect, body: CGRect) {
    let depth = min(body.height * 0.22, c.height - body.maxY - 10)
    guard depth > 20 else { return }
    let ctx = c.ctx
    let maskWidth = Int(body.width), maskHeight = Int(depth)
    let gray = CGColorSpaceCreateDeviceGray()
    let maskCtx = CGContext(data: nil, width: maskWidth, height: maskHeight, bitsPerComponent: 8, bytesPerRow: 0,
                            space: gray, bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    let fade = CGGradient(colorsSpace: gray, colors: [CGColor(gray: 0.32, alpha: 1), CGColor(gray: 0, alpha: 1)] as CFArray,
                          locations: [0, 1])!
    maskCtx.drawLinearGradient(fade, start: CGPoint(x: 0, y: CGFloat(maskHeight)), end: .zero, options: [])
    let mask = maskCtx.makeImage()!

    ctx.saveGState()
    let area = c.rect(body.minX, body.maxY + 6, body.width, depth)
    ctx.clip(to: area, mask: mask)
    // Mirror around the window's bottom edge.
    let mirrorY = c.height - body.maxY - 6
    ctx.translateBy(x: 0, y: 2 * mirrorY)
    ctx.scaleBy(x: 1, y: -1)
    ctx.draw(image, in: c.rect(full.minX, full.minY, full.width, full.height))
    ctx.restoreGState()
}

// MARK: - Type

func font(_ size: CGFloat, _ weight: NSFont.Weight = .regular, mono: Bool = false) -> NSFont {
    mono ? NSFont.monospacedSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
}

func ctLine(_ string: String, _ font: NSFont, _ color: CGColor, kern: CGFloat = 0) -> CTLine {
    let attributes: [NSAttributedString.Key: Any] = [
        .font: font,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        .kern: kern,
    ]
    return CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes))
}

func width(of line: CTLine) -> CGFloat {
    CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
}

/// Draws text with its baseline at (x, baseline).
@discardableResult
func draw(_ c: Canvas, _ string: String, x: CGFloat, baseline: CGFloat, font f: NSFont, color: CGColor,
          kern: CGFloat = 0) -> CGFloat {
    let l = ctLine(string, f, color, kern: kern)
    c.ctx.textPosition = c.point(x, baseline)
    CTLineDraw(l, c.ctx)
    return width(of: l)
}

/// Big type lit from above: white at the top fading to gray, like light falling on a surface.
func litTitle(_ c: Canvas, _ string: String, x: CGFloat, baseline: CGFloat, size: CGFloat) {
    let ctx = c.ctx
    let f = font(size, .bold)
    let l = ctLine(string, f, text, kern: -size * 0.03)
    ctx.saveGState()
    ctx.setTextDrawingMode(.clip)
    ctx.textPosition = c.point(x, baseline)
    CTLineDraw(l, ctx)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let gradient = CGGradient(colorsSpace: space, colors: [rgb(0xFFFFFF), rgb(0xD6D6DB), rgb(0x7C7C85)] as CFArray,
                              locations: [0, 0.5, 1])!
    ctx.drawLinearGradient(gradient, start: c.point(0, baseline - size * 0.78), end: c.point(0, baseline + size * 0.1), options: [])
    ctx.restoreGState()
}

func roundedRect(_ c: Canvas, _ r: CGRect, radius: CGFloat, fill: CGColor?, stroke: CGColor? = nil, lineWidth: CGFloat = 2,
                 dash: [CGFloat]? = nil) {
    let ctx = c.ctx
    let path = CGPath(roundedRect: c.rect(r.minX, r.minY, r.width, r.height), cornerWidth: radius, cornerHeight: radius, transform: nil)
    if let fill {
        ctx.addPath(path)
        ctx.setFillColor(fill)
        ctx.fillPath()
    }
    if let stroke {
        ctx.saveGState()
        if let dash { ctx.setLineDash(phase: 0, lengths: dash) }
        ctx.addPath(path)
        ctx.setStrokeColor(stroke)
        ctx.setLineWidth(lineWidth)
        ctx.strokePath()
        ctx.restoreGState()
    }
}

/// A keycap chip followed by a label, like the app's shortcut rows. Returns the width used.
func keyChip(_ c: Canvas, keys: String, label: String, x: CGFloat, y: CGFloat) -> CGFloat {
    let keyFont = font(26, .medium)
    let keyLine = ctLine(keys, keyFont, text2)
    let keyWidth = width(of: keyLine) + 26
    roundedRect(c, CGRect(x: x, y: y, width: keyWidth, height: 44), radius: 9, fill: surface2, stroke: lineStrong)
    c.ctx.textPosition = c.point(x + 13, y + 31)
    CTLineDraw(keyLine, c.ctx)
    let labelWidth = draw(c, label, x: x + keyWidth + 14, baseline: y + 31, font: font(27), color: muted)
    return keyWidth + 14 + labelWidth
}

/// BookWorm-style detection box: dashed accent outline with a solid label tab.
func detectionBox(_ c: Canvas, around r: CGRect, label: String) {
    let box = r.insetBy(dx: -22, dy: -22)
    roundedRect(c, box, radius: 26, fill: nil, stroke: rgb(0x3DD68C, 0.85), lineWidth: 3, dash: [22, 12])
    let f = font(24, .semibold, mono: true)
    let l = ctLine(label, f, rgb(0x062814))
    let tab = CGRect(x: box.minX + 34, y: box.minY - 22, width: width(of: l) + 28, height: 44)
    roundedRect(c, tab, radius: 10, fill: accent)
    c.ctx.textPosition = c.point(tab.minX + 14, tab.minY + 30)
    CTLineDraw(l, c.ctx)
}

// MARK: - Shots

func hero(_ captures: URL, _ out: URL) {
    let c = Canvas(2400, 1080)
    studio(c, glow: CGPoint(x: 1680, y: 520), glowRadius: 900)

    litTitle(c, "GrabGist", x: 150, baseline: 430, size: 176)
    draw(c, "Any text on your screen,", x: 156, baseline: 540, font: font(54), color: text2, kern: -0.5)
    draw(c, "on your clipboard.", x: 156, baseline: 612, font: font(54), color: text2, kern: -0.5)

    var x: CGFloat = 156
    for (keys, label) in [("⌃⇧1", "Raw"), ("⌃⇧2", "Markdown"), ("⌃⇧3", "Gist"), ("⌃⇧4", "Translate")] {
        x += keyChip(c, keys: keys, label: label, x: x, y: 690) + 34
    }
    draw(c, "Apple Vision · on your Mac · 0.19 s", x: 158, baseline: 830, font: font(28, .medium, mono: true), color: accent)

    let result = load(captures.appending(path: "result.png"))
    let placed = place(c, result, x: 1215, y: 175, scale: 0.96, reflection: true)
    detectionBox(c, around: placed.body, label: "markdown · 191 ms")

    let toast = load(captures.appending(path: "toast.png"))
    let toastBody = opaqueBounds(toast)
    let toastScale: CGFloat = 1.15
    place(c, toast, x: placed.body.minX - 150, y: placed.body.maxY - toastBody.height * toastScale * 0.35,
          scale: toastScale, shadow: 1.2, cornerRadius: toastBody.height * toastScale / 2)

    frame(c)
    c.save(out.appending(path: "hero.png"))
}

func grabMoment(_ captures: URL, _ out: URL) {
    let c = Canvas(2400, 1400)
    studio(c, glow: CGPoint(x: 1200, y: 640), glowRadius: 950)

    // A document on screen, the thing being grabbed.
    let doc = CGRect(x: 420, y: 150, width: 1560, height: 940)
    let ctx = c.ctx
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -60), blur: 140, color: rgb(0x000000, 0.6))
    roundedRect(c, doc, radius: 28, fill: surface)
    ctx.restoreGState()
    roundedRect(c, doc, radius: 28, fill: nil, stroke: line)
    for (index, dot) in [rgb(0x2A2A30), rgb(0x2A2A30), rgb(0x2A2A30)].enumerated() {
        roundedRect(c, CGRect(x: doc.minX + 36 + CGFloat(index) * 34, y: doc.minY + 30, width: 20, height: 20), radius: 10, fill: dot)
    }
    draw(c, "q4-plan.md", x: doc.midX - 70, baseline: doc.minY + 48, font: font(24, .medium), color: faint)
    ctx.setFillColor(line)
    ctx.fill(c.rect(doc.minX, doc.minY + 80, doc.width, 2))

    let left = doc.minX + 110
    draw(c, "Q4 launch plan", x: left, baseline: doc.minY + 200, font: font(64, .bold), color: text, kern: -1)
    draw(c, "Updated Dec 16 · 4 min read", x: left, baseline: doc.minY + 252, font: font(27), color: muted)
    draw(c, "Revenue grew in every region this quarter. The plan below keeps", x: left, baseline: doc.minY + 330,
         font: font(31), color: text2)
    draw(c, "Apple Vision as the default engine and ships the app next week.", x: left, baseline: doc.minY + 376,
         font: font(31), color: text2)

    let tableTop = doc.minY + 440
    let columns: [CGFloat] = [left, left + 380, left + 760]
    let rows = [["Region", "Revenue", "Growth"], ["North", "$1.20M", "+12%"], ["South", "$0.98M", "+8%"], ["West", "$1.46M", "+17%"]]
    for (r, row) in rows.enumerated() {
        let baseline = tableTop + 46 + CGFloat(r) * 66
        for (i, cell) in row.enumerated() {
            draw(c, cell, x: columns[i], baseline: baseline, font: font(30, r == 0 ? .semibold : .regular, mono: r > 0 && i > 0),
                 color: r == 0 ? text : text2)
        }
        ctx.setFillColor(line)
        ctx.fill(c.rect(left, baseline + 22, 1120, 2))
    }
    let bulletTop = tableTop + 330
    for (i, bullet) in ["Ship the menu bar app on Dec 18", "Move the pricing review to January"].enumerated() {
        let baseline = bulletTop + 46 + CGFloat(i) * 54
        roundedRect(c, CGRect(x: left + 4, y: baseline - 18, width: 10, height: 10), radius: 5, fill: muted)
        draw(c, bullet, x: left + 36, baseline: baseline, font: font(30), color: text2)
    }

    // The selection being dragged, like macOS's own capture UI.
    let selection = CGRect(x: left - 40, y: tableTop - 20, width: 1240, height: 470)
    roundedRect(c, selection, radius: 4, fill: rgb(0xFFFFFF, 0.045), stroke: rgb(0xFFFFFF, 0.85), lineWidth: 2.5, dash: [12, 8])
    let corner = CGPoint(x: selection.maxX, y: selection.maxY)
    ctx.setStrokeColor(rgb(0xFFFFFF, 0.95))
    ctx.setLineWidth(3)
    for (dx, dy) in [(CGFloat(-26), CGFloat(0)), (26, 0), (0, -26), (0, 26)] {
        ctx.move(to: c.point(corner.x, corner.y))
        ctx.addLine(to: c.point(corner.x + dx, corner.y + dy))
    }
    ctx.strokePath()
    let size = ctLine("1240 × 470", font(22, .medium, mono: true), text)
    let pill = CGRect(x: corner.x + 24, y: corner.y + 20, width: width(of: size) + 24, height: 38)
    roundedRect(c, pill, radius: 8, fill: rgb(0x000000, 0.75), stroke: lineStrong)
    ctx.textPosition = c.point(pill.minX + 12, pill.minY + 26)
    CTLineDraw(size, ctx)

    // The toast, where it appears on screen.
    let toast = load(captures.appending(path: "toast.png"))
    let body = opaqueBounds(toast)
    let scale: CGFloat = 1.2
    place(c, toast, x: c.width / 2 - body.width * scale / 2, y: doc.maxY + 90, scale: scale, shadow: 1.2,
          cornerRadius: body.height * scale / 2)

    frame(c)
    c.save(out.appending(path: "shot-grab.png"))
}

func resultShot(_ captures: URL, _ out: URL) {
    let c = Canvas(2400, 1400)
    studio(c, glow: CGPoint(x: 1200, y: 600), glowRadius: 1000)
    let result = load(captures.appending(path: "result.png"))
    let body = opaqueBounds(result)
    let scale: CGFloat = 1.3
    place(c, result, x: (c.width - body.width * scale) / 2, y: 150, scale: scale, reflection: true)
    frame(c)
    c.save(out.appending(path: "shot-result.png"))
}

func appShot(_ captures: URL, _ out: URL) {
    let c = Canvas(2400, 1450)
    studio(c, glow: CGPoint(x: 1300, y: 620), glowRadius: 1050)
    let main = load(captures.appending(path: "main.png"))
    let placedMain = place(c, main, x: 190, y: 150, scale: 1.0, reflection: true)
    let menu = load(captures.appending(path: "menu.png"))
    let menuScale: CGFloat = 1.12
    place(c, menu, x: placedMain.body.maxX - 260, y: placedMain.body.minY + 210, scale: menuScale, shadow: 1.3,
          cornerRadius: 22)
    frame(c)
    c.save(out.appending(path: "shot-app.png"))
}

// MARK: - Window lookup

func windowID(owner: String, which: String) -> Int? {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    let windows = list.compactMap { info -> (id: Int, width: CGFloat, height: CGFloat)? in
        guard info[kCGWindowOwnerName as String] as? String == owner,
              let id = info[kCGWindowNumber as String] as? Int,
              let bounds = info[kCGWindowBounds as String] as? [String: CGFloat],
              let w = bounds["Width"], let h = bounds["Height"], w > 60, h > 30
        else { return nil }
        return (id, w, h)
    }
    if which == "toast" {
        return windows.first { $0.width == 420 }?.id
    }
    return windows.max { $0.width * $0.height < $1.width * $1.height }?.id
}

// MARK: - Main

let arguments = CommandLine.arguments
switch arguments.dropFirst().first {
case "window" where arguments.count == 4:
    if let id = windowID(owner: arguments[2], which: arguments[3]) { print(id) }
case "compose" where arguments.count == 4:
    let captures = URL(filePath: arguments[2])
    let out = URL(filePath: arguments[3])
    hero(captures, out)
    grabMoment(captures, out)
    resultShot(captures, out)
    appShot(captures, out)
    print("wrote hero.png, shot-grab.png, shot-result.png, shot-app.png")
default:
    FileHandle.standardError.write(Data("usage: readme-compose.swift window <owner> <largest|toast> | compose <captures> <out>\n".utf8))
    exit(64)
}
