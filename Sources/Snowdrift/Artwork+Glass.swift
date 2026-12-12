import AppKit
import SnowCore

extension Artwork {
    /// A drop of water sitting on the glass. Like a little lens it turns what is behind it
    /// upside down, so it is light along the bottom and dark along the top, with one bright
    /// point where the light catches it.
    static func glassBead() -> CGImage? {
        draw(width: 48, height: 56) { context in
            let body = CGPath(ellipseIn: CGRect(x: -19, y: -23, width: 38, height: 46), transform: nil)
            // The water itself is barely there.
            context.addPath(body)
            context.setFillColor(color(0.82, 0.9, 1, 0.16))
            context.fillPath()

            context.saveGState()
            context.addPath(body)
            context.clip()
            if let gradient = CGGradient(
                colorsSpace: colorSpace,
                colors: [
                    color(1, 1, 1, 0.66), color(1, 1, 1, 0.08), color(0.12, 0.17, 0.27, 0), color(0.12, 0.17, 0.27, 0.42),
                ] as CFArray,
                locations: [0, 0.38, 0.6, 1]
            ) {
                context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: -23), end: CGPoint(x: 0, y: 23), options: [])
            }
            context.restoreGState()

            // A thin edge all round, and where the light catches it.
            context.addPath(body)
            context.setStrokeColor(color(0.9, 0.95, 1, 0.5))
            context.setLineWidth(1.6)
            context.strokePath()
            context.setFillColor(color(1, 1, 1, 0.9))
            context.fillEllipse(in: CGRect(x: -10, y: 7, width: 9, height: 6))
        }
    }

    /// Everything drawn for the glass, by name.
    static func glassCatalogue() -> [(String, CGImage?)] {
        [("glass-bead", glassBead())]
    }
}
