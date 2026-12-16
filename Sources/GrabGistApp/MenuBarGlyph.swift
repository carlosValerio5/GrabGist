import AppKit
import SwiftUI

/// GrabGist's mark as a one-color glyph: selection corners around a drop. The same
/// shapes as the app icon (scripts/icon/render-icon.swift, concept D). Drawn in code, so
/// it's sharp at every scale; as a template image macOS tints it for light and dark menu bars.
@MainActor
enum MenuBarGlyph {
    /// The 18-point menu bar image.
    static let image: NSImage = make(size: 18)

    static func make(size: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let scale = rect.width / 18
            ctx.scaleBy(x: scale, y: scale)
            draw(in: ctx)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "GrabGist"
        return image
    }

    /// Draws in an 18×18 box, top-left origin.
    private static func draw(in ctx: CGContext) {
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.setStrokeColor(NSColor.black.cgColor)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setLineWidth(1.7)

        let frame = CGRect(x: 1.6, y: 1.6, width: 14.8, height: 14.8)
        let length: CGFloat = 4.2
        let corners: [(CGPoint, CGFloat, CGFloat)] = [
            (CGPoint(x: frame.minX, y: frame.minY), 1, 1), (CGPoint(x: frame.maxX, y: frame.minY), -1, 1),
            (CGPoint(x: frame.minX, y: frame.maxY), 1, -1), (CGPoint(x: frame.maxX, y: frame.maxY), -1, -1),
        ]
        for (corner, sx, sy) in corners {
            ctx.move(to: CGPoint(x: corner.x, y: corner.y + sy * length))
            ctx.addLine(to: corner)
            ctx.addLine(to: CGPoint(x: corner.x + sx * length, y: corner.y))
        }
        ctx.strokePath()

        ctx.addPath(drop(center: CGPoint(x: 9, y: 10.6), radius: 3.6))
        ctx.fillPath()
    }

    /// A teardrop with its round part centered at `center`, tip pointing up.
    private static func drop(center: CGPoint, radius r: CGFloat) -> CGPath {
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
}

/// The mark in the app's own UI (sidebar, pop-over header), tinted with the accent.
struct BrandMark: View {
    var size: CGFloat = 15

    var body: some View {
        Image(nsImage: MenuBarGlyph.make(size: size))
            .renderingMode(.template)
            .foregroundStyle(Theme.accent)
    }
}
