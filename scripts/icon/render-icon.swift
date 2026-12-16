// Draws GrabGist's app icon concepts in code, at any size.
//
//   swift scripts/icon/render-icon.swift sheet <out.png> <concept,variant>...   comparison sheet
//   swift scripts/icon/render-icon.swift png <concept> <variant> <size> <out.png>
//   swift scripts/icon/render-icon.swift iconset <concept> <variant> <dir.iconset>
//   swift scripts/icon/render-icon.swift glyph <C|D> <pixels> <out.png>          menu bar template
//
// Everything is drawn in a 1024-point space (top-left origin) on Apple's macOS icon
// grid: an 824-point rounded square, 100 points in from each edge.

import AppKit
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - Palette

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

let accent = 0x3DD68C as UInt32
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

// MARK: - Drawing context in 1024 space

struct Pen {
    let ctx: CGContext
    let scale: CGFloat
    /// Pixel size being drawn; small sizes simplify details.
    var pixels: CGFloat { 1024 * scale }
    var tiny: Bool { pixels <= 40 }

    func gradient(_ colors: [CGColor], _ locations: [CGFloat]? = nil) -> CGGradient {
        CGGradient(colorsSpace: sRGB, colors: colors as CFArray, locations: locations)!
    }

    func linear(_ colors: [CGColor], from: CGPoint, to: CGPoint, locations: [CGFloat]? = nil) {
        ctx.drawLinearGradient(gradient(colors, locations), start: from, end: to,
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    func radial(_ colors: [CGColor], at center: CGPoint, radius: CGFloat, locations: [CGFloat]? = nil) {
        ctx.drawRadialGradient(gradient(colors, locations), startCenter: center, startRadius: 0,
                               endCenter: center, endRadius: radius, options: [])
    }

    /// Shadow in 1024 units; y positive means downward.
    func shadow(dx: CGFloat = 0, dy: CGFloat, blur: CGFloat, color: CGColor) {
        ctx.setShadow(offset: CGSize(width: dx * scale, height: -dy * scale), blur: blur * scale, color: color)
    }

    func fill(_ path: CGPath, _ color: CGColor) {
        ctx.addPath(path)
        ctx.setFillColor(color)
        ctx.fillPath()
    }

    func stroke(_ path: CGPath, _ color: CGColor, width: CGFloat, cap: CGLineCap = .round, join: CGLineJoin = .round) {
        ctx.addPath(path)
        ctx.setStrokeColor(color)
        ctx.setLineWidth(width)
        ctx.setLineCap(cap)
        ctx.setLineJoin(join)
        ctx.strokePath()
    }

    /// Fills `path` with a vertical gradient.
    func fill(_ path: CGPath, top: CGColor, bottom: CGColor) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        let box = path.boundingBox
        linear([top, bottom], from: CGPoint(x: 0, y: box.minY), to: CGPoint(x: 0, y: box.maxY))
        ctx.restoreGState()
    }

    func text(_ string: String, size: CGFloat, weight: NSFont.Weight, at point: CGPoint, color: CGColor) {
        let font = NSFont.systemFont(ofSize: size, weight: weight)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes))
        ctx.saveGState()
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        ctx.textPosition = point
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }
}

func roundedRect(_ r: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: r, cornerWidth: min(radius, r.width / 2, r.height / 2),
           cornerHeight: min(radius, r.width / 2, r.height / 2), transform: nil)
}

/// A rounded "text line" bar.
func bar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGPath {
    roundedRect(CGRect(x: x, y: y, width: w, height: h), h / 2)
}

// MARK: - The icon body (Apple's grid)

let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let bodyRadius: CGFloat = 186

/// Dark glass tile: drop shadow, vertical shading, key light. Content is drawn between
/// `base` and `finish`, clipped to the tile.
func base(_ p: Pen, tint: UInt32 = 0x16161A) {
    let tile = roundedRect(body, bodyRadius)
    let ctx = p.ctx
    ctx.saveGState()
    p.shadow(dy: 18, blur: 34, color: rgb(0x000000, 0.55))
    p.fill(tile, rgb(0x0B0B0C))
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(tile)
    ctx.clip()
    p.linear([rgb(0x232328), rgb(tint), rgb(0x0A0A0B)], from: CGPoint(x: 0, y: body.minY), to: CGPoint(x: 0, y: body.maxY),
             locations: [0, 0.45, 1])
    // Key light from the top.
    p.radial([rgb(0xFFFFFF, 0.10), rgb(0xFFFFFF, 0)], at: CGPoint(x: 512, y: 60), radius: 620)
}

/// Ends the tile clip and adds the inner rim: bright along the top, fading down.
func finish(_ p: Pen) {
    let ctx = p.ctx
    ctx.restoreGState()
    let tile = roundedRect(body.insetBy(dx: 2, dy: 2), bodyRadius - 2)
    ctx.saveGState()
    ctx.addPath(tile)
    ctx.setLineWidth(4)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    p.linear([rgb(0xFFFFFF, 0.28), rgb(0xFFFFFF, 0.06), rgb(0xFFFFFF, 0.02)],
             from: CGPoint(x: 0, y: body.minY), to: CGPoint(x: 0, y: body.maxY), locations: [0, 0.35, 1])
    ctx.restoreGState()
}

/// Green glow behind an element.
func glow(_ p: Pen, at point: CGPoint, radius: CGFloat, strength: CGFloat = 0.35) {
    p.radial([rgb(accent, strength), rgb(accent, strength * 0.3), rgb(accent, 0)], at: point, radius: radius,
             locations: [0, 0.45, 1])
}

/// Accent fill with a lit top, for the "gist" element.
func accentFill(_ p: Pen, _ path: CGPath, glowStrength: CGFloat = 0.6) {
    let ctx = p.ctx
    ctx.saveGState()
    p.shadow(dy: 0, blur: 46, color: rgb(accent, glowStrength))
    p.fill(path, rgb(accent))
    ctx.restoreGState()
    p.fill(path, top: rgb(0x7CF2B8), bottom: rgb(0x23B06C))
}

/// L-shaped selection corners around `r`.
func corners(_ p: Pen, _ r: CGRect, length: CGFloat, width: CGFloat, color: CGColor) {
    let path = CGMutablePath()
    let pts: [(CGPoint, CGFloat, CGFloat)] = [
        (CGPoint(x: r.minX, y: r.minY), 1, 1), (CGPoint(x: r.maxX, y: r.minY), -1, 1),
        (CGPoint(x: r.minX, y: r.maxY), 1, -1), (CGPoint(x: r.maxX, y: r.maxY), -1, -1),
    ]
    for (corner, sx, sy) in pts {
        path.move(to: CGPoint(x: corner.x, y: corner.y + sy * length))
        path.addLine(to: corner)
        path.addLine(to: CGPoint(x: corner.x + sx * length, y: corner.y))
    }
    p.stroke(path, color, width: width, cap: .round, join: .round)
}

// MARK: - Concepts

typealias Concept = (Pen, Int) -> Void

/// A: The Claw. An arcade claw lifting one glowing letter out of dim text.
func claw(_ p: Pen, _ v: Int) {
    base(p)
    let ctx = p.ctx
    for (i, w) in [560, 420, 500].enumerated() {
        p.fill(bar(232, 690 + CGFloat(i) * 62, CGFloat(w), 30), rgb(0xFFFFFF, 0.10))
    }
    p.fill(bar(232 + 210, 690, 110, 30), rgb(0x0B0B0C))
    glow(p, at: CGPoint(x: 512, y: 520), radius: 260)
    let metalTop = rgb(0xF2F2F5), metalBottom = rgb(0x8E8E96)
    p.fill(roundedRect(CGRect(x: 500, y: 100, width: 24, height: 210), 6), top: metalTop, bottom: metalBottom)
    let hub = roundedRect(CGRect(x: 430, y: 290, width: 164, height: 70), 26)
    p.fill(hub, top: metalTop, bottom: metalBottom)
    for side: CGFloat in [-1, 1] {
        let prong = CGMutablePath()
        prong.move(to: CGPoint(x: 512 + side * 56, y: 350))
        prong.addCurve(to: CGPoint(x: 512 + side * 150, y: 560), control1: CGPoint(x: 512 + side * 150, y: 380),
                       control2: CGPoint(x: 512 + side * 175, y: 480))
        prong.addLine(to: CGPoint(x: 512 + side * 92, y: 610))
        p.stroke(prong, rgb(0xC9C9CF), width: 30)
    }
    ctx.saveGState()
    p.shadow(dy: 0, blur: 40, color: rgb(accent, 0.8))
    p.text("a", size: 300, weight: .heavy, at: CGPoint(x: 432, y: 640), color: rgb(accent))
    ctx.restoreGState()
    _ = v
    finish(p)
}

/// B: Marquee Bloom. Selection corners; inside, dim lines and one bright green line.
func marquee(_ p: Pen, _ v: Int) {
    base(p)
    let frame = CGRect(x: 236, y: 252, width: 552, height: 520)
    let lines: [CGFloat] = [400, 470, 330]
    let lineHeight: CGFloat = p.tiny ? 70 : 52
    let gap: CGFloat = p.tiny ? 110 : 108
    let top = frame.midY - (gap * 2 + lineHeight) / 2 - 20
    glow(p, at: CGPoint(x: frame.midX, y: top + gap + lineHeight / 2), radius: 330, strength: 0.32)
    for (i, w) in lines.enumerated() {
        let y = top + CGFloat(i) * gap
        let x = frame.minX + 64
        if i == 1 {
            accentFill(p, bar(x, y, w, lineHeight + 10))
        } else if !p.tiny || i == 0 {
            p.fill(bar(x, y + 5, w, lineHeight), rgb(0xFFFFFF, 0.16))
        }
    }
    corners(p, frame, length: p.tiny ? 150 : 120, width: p.tiny ? 54 : 34, color: rgb(0xF4F4F6))
    _ = v
    finish(p)
}

/// C: Aperture G. A G with a text cursor (I-beam) for its crossbar.
/// 1: first sketch. 2: bolder, real I-beam. 3: 2 inside selection corners.
/// 4: the G as a dashed selection outline (marching ants), solid green cursor.
func apertureG(_ p: Pen, _ v: Int) {
    base(p)
    let ctx = p.ctx
    if v == 1 {
        let ring = CGMutablePath()
        ring.addArc(center: CGPoint(x: 512, y: 512), radius: 250, startAngle: -.pi * 0.22, endAngle: .pi * 0.02, clockwise: true)
        glow(p, at: CGPoint(x: 600, y: 540), radius: 300, strength: 0.25)
        p.stroke(ring, rgb(0xF4F4F6), width: 86, cap: .round)
        let cursor = CGMutablePath()
        cursor.move(to: CGPoint(x: 560, y: 512)); cursor.addLine(to: CGPoint(x: 760, y: 512))
        cursor.move(to: CGPoint(x: 760, y: 512)); cursor.addLine(to: CGPoint(x: 760, y: 700))
        ctx.saveGState()
        p.shadow(dy: 0, blur: 40, color: rgb(accent, 0.7))
        p.stroke(cursor, rgb(accent), width: 70, cap: .round)
        ctx.restoreGState()
        finish(p)
        return
    }
    if v >= 5 {
        cursorG(p)
        finish(p)
        return
    }
    let center = CGPoint(x: 500, y: 512)
    let radius: CGFloat = v == 3 ? 205 : 238
    let weight: CGFloat = p.tiny ? 120 : (v == 3 ? 84 : 98)
    if v == 3 {
        corners(p, CGRect(x: 214, y: 214, width: 596, height: 596), length: 92, width: p.tiny ? 44 : 26, color: rgb(0xFFFFFF, 0.55))
    }
    glow(p, at: CGPoint(x: center.x + radius * 0.55, y: center.y + 40), radius: 300, strength: 0.3)
    let ring = CGMutablePath()
    ring.addArc(center: center, radius: radius, startAngle: -.pi * 0.24, endAngle: .pi * 0.04, clockwise: true)
    ctx.saveGState()
    p.shadow(dy: 10, blur: 18, color: rgb(0x000000, 0.5))
    if v == 4 && !p.tiny {
        ctx.setLineDash(phase: 0, lengths: [118, 46])
    }
    p.stroke(ring, rgb(0xF4F4F6), width: weight, cap: v == 4 ? .butt : .round)
    ctx.restoreGState()

    // I-beam: a vertical bar with short serifs, joined to the G by its crossbar.
    let beamX = center.x + radius + (p.tiny ? 4 : 0)
    let half = weight / 2
    let top = center.y - 8, bottom = center.y + radius * 0.86
    let crossbar = bar(center.x + 30, center.y - half * 0.92, beamX - center.x - 30 + half * 0.9, weight * 0.92)
    let stem = roundedRect(CGRect(x: beamX - half * 0.9, y: top, width: weight * 0.9, height: bottom - top), weight * 0.3)
    let path = CGMutablePath()
    path.addPath(crossbar)
    path.addPath(stem)
    if !p.tiny {
        let serif: CGFloat = weight * 0.75
        path.addPath(roundedRect(CGRect(x: beamX - half * 0.9 - serif, y: bottom - weight * 0.5, width: weight * 0.9 + serif * 2,
                                        height: weight * 0.5), weight * 0.25))
    }
    accentFill(p, path, glowStrength: 0.55)
    finish(p)
}

/// D: Distill. Text goes in, one green drop (the gist) comes out.
/// 1: first sketch. 2: funnel made of selection corners. 3: lines tapering into a drop.
/// 4: a big drop with text lines cut into it, inside selection corners.
func distill(_ p: Pen, _ v: Int) {
    base(p)
    switch v {
    case 2:
        for (i, w) in [400, 470, 340].enumerated() {
            p.fill(bar(512 - CGFloat(w) / 2, 250 + CGFloat(i) * 66, CGFloat(w), p.tiny ? 50 : 36), rgb(0xFFFFFF, 0.2))
        }
        let funnel = CGMutablePath()
        funnel.move(to: CGPoint(x: 236, y: 470)); funnel.addLine(to: CGPoint(x: 236, y: 420))
        funnel.move(to: CGPoint(x: 236, y: 470)); funnel.addLine(to: CGPoint(x: 330, y: 470))
        funnel.move(to: CGPoint(x: 788, y: 470)); funnel.addLine(to: CGPoint(x: 788, y: 420))
        funnel.move(to: CGPoint(x: 788, y: 470)); funnel.addLine(to: CGPoint(x: 694, y: 470))
        funnel.move(to: CGPoint(x: 236, y: 470)); funnel.addLine(to: CGPoint(x: 440, y: 610))
        funnel.move(to: CGPoint(x: 788, y: 470)); funnel.addLine(to: CGPoint(x: 584, y: 610))
        p.stroke(funnel, rgb(0xF4F4F6), width: p.tiny ? 50 : 32)
        drop(p, center: CGPoint(x: 512, y: 760), radius: 84)
    case 3:
        let widths: [CGFloat] = [560, 420, 280]
        for (i, w) in widths.enumerated() {
            let alpha = 0.14 + CGFloat(i) * 0.07
            p.fill(bar(512 - w / 2, 230 + CGFloat(i) * 90, w, p.tiny ? 64 : 48), rgb(0xFFFFFF, alpha))
        }
        drop(p, center: CGPoint(x: 512, y: 690), radius: p.tiny ? 140 : 120)
    case 5...:
        gistDrop(p)
    case 4:
        corners(p, CGRect(x: 214, y: 214, width: 596, height: 596), length: 100, width: p.tiny ? 46 : 28, color: rgb(0xF4F4F6))
        let path = dropPath(center: CGPoint(x: 512, y: 580), radius: 190)
        glow(p, at: CGPoint(x: 512, y: 560), radius: 340, strength: 0.35)
        accentFill(p, path, glowStrength: 0.5)
        if !p.tiny {
            for (i, w) in [190, 240, 150].enumerated() {
                p.fill(bar(512 - CGFloat(w) / 2, 520 + CGFloat(i) * 62, CGFloat(w), 30), rgb(0x06331C, 0.85))
            }
        }
    default:
        for (i, w) in [440, 520, 380].enumerated() {
            p.fill(bar(512 - CGFloat(w) / 2, 230 + CGFloat(i) * 70, CGFloat(w), 38), rgb(0xFFFFFF, 0.18))
        }
        let funnel = CGMutablePath()
        funnel.move(to: CGPoint(x: 250, y: 470))
        funnel.addLine(to: CGPoint(x: 774, y: 470))
        funnel.addLine(to: CGPoint(x: 560, y: 620))
        funnel.addLine(to: CGPoint(x: 464, y: 620))
        funnel.closeSubpath()
        p.stroke(funnel, rgb(0xF4F4F6), width: 30)
        drop(p, center: CGPoint(x: 512, y: 780), radius: 76)
    }
    finish(p)
}

/// D5, the polished finalist: a drop of text inside selection corners.
func gistDrop(_ p: Pen) {
    let ctx = p.ctx
    let frame = CGRect(x: 222, y: 222, width: 580, height: 580)
    let cornerWidth: CGFloat = p.tiny ? 56 : 30
    let cornerLength: CGFloat = p.tiny ? 150 : 112
    // Corners lit from above: bright at the top, dimmer at the bottom.
    ctx.saveGState()
    p.shadow(dy: 8, blur: 12, color: rgb(0x000000, 0.45))
    corners(p, frame, length: cornerLength, width: cornerWidth, color: rgb(0xF4F4F6))
    ctx.restoreGState()
    ctx.saveGState()
    ctx.clip(to: CGRect(x: 0, y: 512, width: 1024, height: 512))
    corners(p, frame, length: cornerLength, width: cornerWidth, color: rgb(0xB9B9C0))
    ctx.restoreGState()

    let center = CGPoint(x: 512, y: p.tiny ? 596 : 590)
    let radius: CGFloat = p.tiny ? 200 : 178
    let drop = dropPath(center: center, radius: radius)
    glow(p, at: CGPoint(x: 512, y: center.y - 20), radius: 360, strength: 0.38)
    // Contact shadow under the drop.
    ctx.saveGState()
    p.shadow(dy: 26, blur: 40, color: rgb(0x000000, 0.55))
    p.fill(drop, rgb(0x1A8A55))
    ctx.restoreGState()
    accentFill(p, drop, glowStrength: 0.55)

    ctx.saveGState()
    ctx.addPath(drop)
    ctx.clip()
    // Inner shading: darker toward the bottom-right, like a lit bead.
    p.radial([rgb(0x000000, 0), rgb(0x000000, 0.28)], at: CGPoint(x: center.x - radius * 0.35, y: center.y - radius * 0.7),
             radius: radius * 2.1)
    if !p.tiny {
        // Text carved into the drop.
        for (i, w) in [176, 226, 140].enumerated() {
            let y = center.y - 52 + CGFloat(i) * 58
            let line = bar(512 - CGFloat(w) / 2, y, CGFloat(w), 30)
            ctx.saveGState()
            p.shadow(dy: -3, blur: 4, color: rgb(0x000000, 0.35))
            p.fill(line, rgb(0x0A4A2A, 0.9))
            ctx.restoreGState()
            ctx.saveGState()
            ctx.addPath(line)
            ctx.clip()
            p.fill(bar(512 - CGFloat(w) / 2, y + 22, CGFloat(w), 30), rgb(0xFFFFFF, 0.12))
            ctx.restoreGState()
        }
        // Specular glint, top-left.
        let glint = CGMutablePath()
        glint.addArc(center: center, radius: radius * 0.78, startAngle: .pi * 1.08, endAngle: .pi * 1.32, clockwise: false)
        p.stroke(glint, rgb(0xFFFFFF, 0.55), width: 18)
    }
    ctx.restoreGState()
}

/// C5, the polished finalist: a G whose crossbar is a text cursor.
func cursorG(_ p: Pen) {
    let ctx = p.ctx
    let center = CGPoint(x: 492, y: 512)
    let radius: CGFloat = 236
    let weight: CGFloat = p.tiny ? 116 : 92
    glow(p, at: CGPoint(x: 640, y: 560), radius: 320, strength: 0.32)
    let ring = CGMutablePath()
    ring.addArc(center: center, radius: radius, startAngle: -.pi * 0.25, endAngle: .pi * 0.06, clockwise: true)
    ctx.saveGState()
    p.shadow(dy: 12, blur: 20, color: rgb(0x000000, 0.5))
    p.stroke(ring, rgb(0xF4F4F6), width: weight, cap: .round)
    ctx.restoreGState()
    // Lit from above: white at the top of the G, soft gray at the bottom.
    ctx.saveGState()
    ctx.addPath(ring)
    ctx.setLineWidth(weight)
    ctx.setLineCap(.round)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    p.linear([rgb(0xFFFFFF), rgb(0xE6E6EA), rgb(0xA8A8B0)], from: CGPoint(x: 0, y: center.y - radius - weight / 2),
             to: CGPoint(x: 0, y: center.y + radius + weight / 2), locations: [0, 0.5, 1])
    ctx.restoreGState()

    // The cursor: crossbar into an I-beam with serifs at both ends.
    let beamX = center.x + radius + 18
    let stemWidth = weight * 0.62
    let top = center.y - radius * 0.34, bottom = center.y + radius * 0.92
    let serif = weight * 0.62
    let cursor = CGMutablePath()
    cursor.addPath(bar(center.x + 24, center.y - weight * 0.36, beamX - center.x - 24, weight * 0.72))
    cursor.addPath(roundedRect(CGRect(x: beamX - stemWidth / 2, y: top, width: stemWidth, height: bottom - top), stemWidth / 2))
    if !p.tiny {
        cursor.addPath(bar(beamX - stemWidth / 2 - serif, top, stemWidth + serif * 2, stemWidth * 0.8))
        cursor.addPath(bar(beamX - stemWidth / 2 - serif, bottom - stemWidth * 0.8, stemWidth + serif * 2, stemWidth * 0.8))
    }
    accentFill(p, cursor, glowStrength: 0.55)
}

/// Menu bar template glyphs: one color on transparent, drawn in an 18-point box.
func glyph(_ ctx: CGContext, concept: String) {
    ctx.setFillColor(CGColor(gray: 0, alpha: 1))
    ctx.setStrokeColor(CGColor(gray: 0, alpha: 1))
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    if concept == "D" {
        // Selection corners and a solid drop.
        let r = CGRect(x: 1.6, y: 1.6, width: 14.8, height: 14.8)
        let length: CGFloat = 4.2
        ctx.setLineWidth(1.7)
        for (corner, sx, sy) in [(CGPoint(x: r.minX, y: r.minY), CGFloat(1), CGFloat(1)), (CGPoint(x: r.maxX, y: r.minY), -1, 1),
                                 (CGPoint(x: r.minX, y: r.maxY), 1, -1), (CGPoint(x: r.maxX, y: r.maxY), -1, -1)] {
            ctx.move(to: CGPoint(x: corner.x, y: corner.y + sy * length))
            ctx.addLine(to: corner)
            ctx.addLine(to: CGPoint(x: corner.x + sx * length, y: corner.y))
        }
        ctx.strokePath()
        ctx.addPath(dropPath(center: CGPoint(x: 9, y: 10.6), radius: 3.6))
        ctx.fillPath()
    } else {
        // G with a cursor.
        let ring = CGMutablePath()
        ring.addArc(center: CGPoint(x: 8.6, y: 9), radius: 5.6, startAngle: -.pi * 0.25, endAngle: .pi * 0.06, clockwise: true)
        ctx.addPath(ring)
        ctx.setLineWidth(2.2)
        ctx.strokePath()
        ctx.fill(CGRect(x: 9, y: 8.2, width: 5.6, height: 1.7))
        ctx.fill(CGRect(x: 13.6, y: 7, width: 1.7, height: 7.4))
    }
}

func renderGlyph(_ concept: String, size: Int) -> CGImage {
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(size) / 18
    ctx.translateBy(x: 0, y: CGFloat(size))
    ctx.scaleBy(x: scale, y: -scale)
    glyph(ctx, concept: concept)
    return ctx.makeImage()!
}

/// A teardrop with its round part centered at `center`.
func dropPath(center: CGPoint, radius r: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let tip = CGPoint(x: center.x, y: center.y - r * 1.75)
    path.move(to: tip)
    path.addCurve(to: CGPoint(x: center.x + r, y: center.y), control1: CGPoint(x: center.x + r * 0.35, y: center.y - r * 1.1),
                  control2: CGPoint(x: center.x + r, y: center.y - r * 0.6))
    path.addArc(center: center, radius: r, startAngle: 0, endAngle: .pi, clockwise: false)
    path.addCurve(to: tip, control1: CGPoint(x: center.x - r, y: center.y - r * 0.6),
                  control2: CGPoint(x: center.x - r * 0.35, y: center.y - r * 1.1))
    path.closeSubpath()
    return path
}

func drop(_ p: Pen, center: CGPoint, radius: CGFloat) {
    glow(p, at: center, radius: radius * 2.8, strength: 0.4)
    accentFill(p, dropPath(center: center, radius: radius))
}

/// E: Lifted Line. A page of faint text; one line floats up off it.
func lifted(_ p: Pen, _ v: Int) {
    base(p)
    let ctx = p.ctx
    let page = roundedRect(CGRect(x: 236, y: 220, width: 552, height: 600), 44)
    p.fill(page, top: rgb(0x2A2A30), bottom: rgb(0x1C1C21))
    p.stroke(page, rgb(0xFFFFFF, 0.08), width: 4)
    let widths: [CGFloat] = [420, 470, 360, 450, 300]
    for (i, w) in widths.enumerated() {
        let y = 300 + CGFloat(i) * 86
        p.fill(bar(296, y, w, 40), i == 2 ? rgb(0x0B0B0C, 0.6) : rgb(0xFFFFFF, 0.14))
    }
    glow(p, at: CGPoint(x: 512, y: 430), radius: 330, strength: 0.3)
    ctx.saveGState()
    p.shadow(dy: 60, blur: 50, color: rgb(0x000000, 0.7))
    p.fill(bar(250, 400, 520, 72), rgb(accent))
    ctx.restoreGState()
    accentFill(p, bar(250, 400, 520, 72), glowStrength: 0.5)
    _ = v
    finish(p)
}

/// F: Glyph Lens. A lens in a selection frame: crisp letters inside, blur outside.
func lens(_ p: Pen, _ v: Int) {
    base(p)
    for (i, w) in [520, 600, 460, 560].enumerated() {
        p.fill(bar(512 - CGFloat(w) / 2, 270 + CGFloat(i) * 130, CGFloat(w), 46), rgb(0xFFFFFF, 0.07))
    }
    let circle = CGPath(ellipseIn: CGRect(x: 302, y: 302, width: 420, height: 420), transform: nil)
    glow(p, at: CGPoint(x: 512, y: 512), radius: 300, strength: 0.3)
    p.fill(circle, top: rgb(0x26262C), bottom: rgb(0x141417))
    p.text("Aa", size: 210, weight: .bold, at: CGPoint(x: 382, y: 585), color: rgb(0xF4F4F6))
    p.stroke(circle, rgb(accent), width: 30)
    _ = v
    finish(p)
}

let concepts: [String: (name: String, draw: Concept)] = [
    "A": ("The Claw", claw), "B": ("Marquee Bloom", marquee), "C": ("Aperture G", apertureG),
    "D": ("Distill", distill), "E": ("Lifted Line", lifted), "F": ("Glyph Lens", lens),
]

// MARK: - Rendering

func render(_ concept: String, _ variant: Int, size: Int) -> CGImage {
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    let scale = CGFloat(size) / 1024
    ctx.translateBy(x: 0, y: CGFloat(size))
    ctx.scaleBy(x: scale, y: -scale)
    concepts[concept]!.draw(Pen(ctx: ctx, scale: scale), variant)
    return ctx.makeImage()!
}

func grayscale(_ image: CGImage) -> CGImage {
    let w = image.width, h = image.height
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    ctx.setFillColor(gray: 1, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    return ctx.makeImage()!
}

func save(_ image: CGImage, _ path: String) {
    let url = URL(filePath: path)
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    CGImageDestinationFinalize(destination)
}

/// One row per concept: large, then 128/64/32/16 on dark and on light, then grayscale.
func sheet(_ entries: [(String, Int)], _ path: String) {
    let rowHeight: CGFloat = 300, width: CGFloat = 1900
    let height = rowHeight * CGFloat(entries.count) + 40
    let ctx = CGContext(data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(rgb(0x0B0B0C))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    ctx.setFillColor(rgb(0xF2F2F4))
    ctx.fill(CGRect(x: 1080, y: 0, width: 520, height: height))

    for (row, (concept, variant)) in entries.enumerated() {
        let top = height - 20 - rowHeight * CGFloat(row + 1)
        let label = "\(concept)\(variant)  \(concepts[concept]!.name)"
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 22, weight: .semibold),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): rgb(0xB4B4BC),
        ]
        ctx.textPosition = CGPoint(x: 24, y: top + rowHeight - 34)
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: label, attributes: attributes)), ctx)

        ctx.draw(render(concept, variant, size: 512), in: CGRect(x: 20, y: top + 10, width: 240, height: 240))
        for originX: CGFloat in [300, 1110] {
            var x = originX
            for size in [128, 64, 32, 16] {
                let s = CGFloat(size)
                ctx.draw(render(concept, variant, size: size * 2), in: CGRect(x: x, y: top + 70, width: s, height: s))
                x += s + 40
            }
        }
        ctx.draw(grayscale(render(concept, variant, size: 256)), in: CGRect(x: 1640, y: top + 70, width: 128, height: 128))
    }
    save(ctx.makeImage()!, path)
}

// MARK: - Main

let args = Array(CommandLine.arguments.dropFirst())
switch args.first {
case "sheet" where args.count >= 3:
    let entries = args.dropFirst(2).map { item -> (String, Int) in
        (String(item.prefix(1)), Int(item.dropFirst()) ?? 1)
    }
    sheet(entries, args[1])
case "png" where args.count == 5:
    save(render(args[1], Int(args[2])!, size: Int(args[3])!), args[4])
case "glyph" where args.count == 4:
    save(renderGlyph(args[1], size: Int(args[2])!), args[3])
case "iconset" where args.count == 4:
    let dir = args[3]
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    for (points, name) in [(16, "16x16"), (32, "32x32"), (128, "128x128"), (256, "256x256"), (512, "512x512")] {
        save(render(args[1], Int(args[2])!, size: points), "\(dir)/icon_\(name).png")
        save(render(args[1], Int(args[2])!, size: points * 2), "\(dir)/icon_\(name)@2x.png")
    }
default:
    FileHandle.standardError.write(Data("see the header of render-icon.swift for usage\n".utf8))
    exit(64)
}
