import AppKit
import SnowCore

// Pictures for the campfire and the warm lamp.
extension Artwork {
    /// How big the fire's bed is drawn, in points.
    static let campfireBaseSize = CGSize(width: 64, height: 26)
    /// How big one tongue of flame is drawn at its full size, in points.
    static let flameSize = CGSize(width: 30, height: 52)

    /// The fire's bed: logs laid across each other in a ring of stones, with embers glowing under them.
    static func campfireBase() -> CGImage? {
        drawPoints(width: campfireBaseSize.width, height: campfireBaseSize.height) { context in
            // The embers.
            context.saveGState()
            context.translateBy(x: 32, y: 9)
            context.scaleBy(x: 2.0, y: 0.62)
            radialGlow(context, radius: 12,
                       colors: [color(1, 0.66, 0.2, 0.95), color(1, 0.42, 0.1, 0.55), color(1, 0.3, 0.05, 0)],
                       locations: [0, 0.55, 1])
            context.restoreGState()

            func log(from: CGPoint, to: CGPoint, thickness: CGFloat, bark: CGColor, end: CGColor) {
                context.setLineCap(.round)
                context.setStrokeColor(color(0.15, 0.09, 0.06))
                context.setLineWidth(thickness + 2)
                context.move(to: from)
                context.addLine(to: to)
                context.strokePath()
                context.setStrokeColor(bark)
                context.setLineWidth(thickness)
                context.move(to: from)
                context.addLine(to: to)
                context.strokePath()
                // Where it has charred, towards the middle of the fire.
                context.setStrokeColor(color(0.12, 0.08, 0.06, 0.55))
                context.setLineWidth(thickness * 0.7)
                context.move(to: CGPoint(x: from.x + (to.x - from.x) * 0.35, y: from.y + (to.y - from.y) * 0.35))
                context.addLine(to: CGPoint(x: from.x + (to.x - from.x) * 0.62, y: from.y + (to.y - from.y) * 0.62))
                context.strokePath()
                // The sawn end.
                let across = thickness * 0.7
                context.setFillColor(end)
                context.fillEllipse(in: CGRect(x: to.x - across / 2, y: to.y - across / 2, width: across, height: across))
            }
            log(from: CGPoint(x: 15, y: 7), to: CGPoint(x: 47, y: 18), thickness: 6.5,
                bark: color(0.37, 0.23, 0.13), end: color(0.82, 0.64, 0.42))
            log(from: CGPoint(x: 49, y: 7), to: CGPoint(x: 17, y: 18), thickness: 6.5,
                bark: color(0.43, 0.27, 0.15), end: color(0.86, 0.68, 0.45))
            log(from: CGPoint(x: 19, y: 7.5), to: CGPoint(x: 46, y: 7.5), thickness: 6,
                bark: color(0.31, 0.19, 0.11), end: color(0.78, 0.6, 0.39))

            // The stones round it, lit from above by the fire.
            let stones: [(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat)] = [
                (6, 1.5, 10, 7), (16, 0.8, 9, 5.5), (25.5, 0.5, 8.5, 5), (34, 0.5, 9, 5), (43, 0.8, 9.5, 5.5), (52, 1.5, 10, 7),
            ]
            for (index, stone) in stones.enumerated() {
                let rect = CGRect(x: stone.x - 2, y: stone.y, width: stone.width, height: stone.height)
                context.setFillColor(color(0.19, 0.19, 0.22))
                context.fillEllipse(in: rect.insetBy(dx: -0.9, dy: -0.9))
                let shade: CGFloat = index % 2 == 0 ? 0.6 : 0.5
                context.setFillColor(color(shade, shade, shade + 0.04))
                context.fillEllipse(in: rect)
                context.setFillColor(color(1, 0.74, 0.46, 0.4))
                context.fillEllipse(in: CGRect(
                    x: rect.minX + rect.width * 0.2, y: rect.midY, width: rect.width * 0.6, height: rect.height * 0.36
                ))
            }
        }
    }

    /// One tongue of flame, standing on the middle of its bottom edge: deep orange, orange, or
    /// the pale heart of the fire.
    static func flame(tone: Int) -> CGImage? {
        drawPoints(width: flameSize.width, height: flameSize.height) { context in
            let outline = CGMutablePath()
            outline.move(to: CGPoint(x: 15, y: 1))
            outline.addCurve(to: CGPoint(x: 3, y: 16), control1: CGPoint(x: 6, y: 1), control2: CGPoint(x: 1, y: 8))
            outline.addCurve(to: CGPoint(x: 17, y: 51), control1: CGPoint(x: 5, y: 28), control2: CGPoint(x: 17, y: 33))
            outline.addCurve(to: CGPoint(x: 27, y: 16), control1: CGPoint(x: 19, y: 37), control2: CGPoint(x: 28, y: 27))
            outline.addCurve(to: CGPoint(x: 15, y: 1), control1: CGPoint(x: 27, y: 7), control2: CGPoint(x: 23, y: 1))
            outline.closeSubpath()
            let tones: [[CGColor]] = [
                [color(1, 0.74, 0.2), color(1, 0.46, 0.1), color(0.93, 0.22, 0.08, 0.8)],
                [color(1, 0.9, 0.42), color(1, 0.66, 0.16), color(1, 0.42, 0.1, 0.85)],
                [color(1, 0.99, 0.84), color(1, 0.9, 0.46), color(1, 0.72, 0.22, 0.85)],
            ]
            context.addPath(outline)
            context.clip()
            if let gradient = CGGradient(
                colorsSpace: colorSpace, colors: tones[min(max(tone, 0), 2)] as CFArray, locations: [0, 0.5, 1]
            ) {
                context.drawLinearGradient(
                    gradient, start: CGPoint(x: 15, y: 0), end: CGPoint(x: 15, y: flameSize.height), options: []
                )
            }
        }
    }

    /// The light a fire throws round itself.
    static func fireGlow() -> CGImage? {
        draw(pixels: 192) { context in
            radialGlow(context, radius: 94,
                       colors: [color(1, 0.66, 0.24, 0.42), color(1, 0.52, 0.16, 0.2), color(1, 0.44, 0.1, 0.07), color(1, 0.4, 0.1, 0)],
                       locations: [0, 0.3, 0.65, 1])
        }
    }

    /// A spark going up from the fire.
    static func ember() -> CGImage? {
        draw(pixels: 32) { context in
            radialGlow(context, radius: 15,
                       colors: [color(1, 0.97, 0.76), color(1, 0.72, 0.26, 0.85), color(1, 0.45, 0.1, 0)],
                       locations: [0, 0.35, 1])
        }
    }

    /// A puff of smoke.
    static func smokePuff() -> CGImage? {
        draw(pixels: 96) { context in
            radialGlow(context, radius: 46,
                       colors: [color(0.66, 0.66, 0.7, 0.34), color(0.62, 0.62, 0.66, 0.2), color(0.6, 0.6, 0.64, 0)],
                       locations: [0, 0.5, 1])
        }
    }

    /// The pool of warm light the lamp throws under the pointer.
    static func lampGlow() -> CGImage? {
        draw(pixels: 192) { context in
            radialGlow(context, radius: 94,
                       colors: [color(1, 0.84, 0.5, 0.3), color(1, 0.74, 0.36, 0.17), color(1, 0.66, 0.28, 0.06), color(1, 0.62, 0.25, 0)],
                       locations: [0, 0.35, 0.7, 1])
        }
    }
}
