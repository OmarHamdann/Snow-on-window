import AppKit
import SnowCore

// Pictures for the sky's own calendar.
extension Artwork {
    /// The side of the square the full moon is drawn in, light and all, in points.
    static let moonSide: CGFloat = 150
    /// How big the moon itself is in the middle of it.
    static let moonRadius: CGFloat = 20

    /// The full moon, with the light it throws round itself.
    static func fullMoon() -> CGImage? {
        drawPoints(width: moonSide, height: moonSide) { context in
            context.translateBy(x: moonSide / 2, y: moonSide / 2)
            // The light round it: a wide faint one, and a closer brighter one.
            radialGlow(context, radius: moonSide / 2,
                       colors: [color(0.74, 0.84, 1, 0.20), color(0.74, 0.84, 1, 0.07), color(0.74, 0.84, 1, 0)],
                       locations: [0.2, 0.55, 1])
            radialGlow(context, radius: moonRadius * 1.9,
                       colors: [color(0.90, 0.94, 1, 0.5), color(0.90, 0.94, 1, 0)],
                       locations: [0.5, 1])
            // The moon.
            let disc = CGRect(x: -moonRadius, y: -moonRadius, width: moonRadius * 2, height: moonRadius * 2)
            context.saveGState()
            context.addEllipse(in: disc)
            context.clip()
            if let shade = CGGradient(
                colorsSpace: colorSpace,
                colors: [color(1, 0.99, 0.94), color(0.95, 0.95, 0.93), color(0.84, 0.87, 0.92)] as CFArray,
                locations: [0, 0.6, 1]
            ) {
                context.drawRadialGradient(
                    shade, startCenter: CGPoint(x: -5, y: 6), startRadius: 0,
                    endCenter: .zero, endRadius: moonRadius * 1.15, options: [.drawsAfterEndLocation]
                )
            }
            // Its seas: grey patches, soft at the edges.
            let seas: [(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, dark: CGFloat)] = [
                (-8, 6, 13, 10, 0.16), (2, 9, 11, 8, 0.13), (6, -1, 9, 12, 0.12), (-5, -7, 12, 8, 0.10),
                (-12, -2, 6, 7, 0.09), (9, -10, 6, 5, 0.08),
            ]
            for sea in seas {
                context.saveGState()
                context.translateBy(x: sea.x, y: sea.y)
                context.scaleBy(x: sea.width / 10, y: sea.height / 10)
                radialGlow(context, radius: 6,
                           colors: [color(0.55, 0.6, 0.7, sea.dark), color(0.55, 0.6, 0.7, sea.dark * 0.8), color(0.55, 0.6, 0.7, 0)],
                           locations: [0, 0.55, 1])
                context.restoreGState()
            }
            context.restoreGState()
            context.setStrokeColor(color(1, 1, 1, 0.35))
            context.setLineWidth(0.8)
            context.strokeEllipse(in: disc.insetBy(dx: 0.4, dy: 0.4))
        }
    }

    /// A glint off snow in moonlight: a small four-pointed star, cold blue so that it shows
    /// on the white of the snow itself, with a white heart that shows against the dark above it.
    static func snowGlint() -> CGImage? {
        draw(pixels: 60) { context in
            radialGlow(context, radius: 24,
                       colors: [color(0.36, 0.60, 1, 0.5), color(0.36, 0.60, 1, 0.14), color(0.36, 0.60, 1, 0)],
                       locations: [0, 0.45, 1])
            for (reach, width, tint) in [(28.0, 5.2, color(0.30, 0.56, 1, 0.95)), (19.0, 2.4, color(1, 1, 1))] {
                context.setFillColor(tint)
                for turn in 0..<2 {
                    context.saveGState()
                    context.rotate(by: CGFloat(turn) * .pi / 2)
                    let ray = CGMutablePath()
                    ray.move(to: CGPoint(x: -reach, y: 0))
                    ray.addQuadCurve(to: CGPoint(x: reach, y: 0), control: CGPoint(x: 0, y: width))
                    ray.addQuadCurve(to: CGPoint(x: -reach, y: 0), control: CGPoint(x: 0, y: -width))
                    context.addPath(ray)
                    context.fillPath()
                    context.restoreGState()
                }
            }
            radialGlow(context, radius: 7, colors: [color(1, 1, 1), color(1, 1, 1, 0)], locations: [0.4, 1])
        }
    }
}
