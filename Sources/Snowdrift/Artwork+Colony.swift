import AppKit

// The pictures the penguin colony needs: a chick, closed eyes, the sign of sleep, and footprints.
extension Artwork {
    /// The size of one footprint, in points.
    static let footprintSize = CGSize(width: 6, height: 3)

    /// The dent a penguin's foot leaves in the snow: a small cool shadow.
    static func footprint() -> CGImage? {
        drawPoints(width: footprintSize.width, height: footprintSize.height) { context in
            context.setFillColor(color(0.42, 0.52, 0.70, 0.62))
            context.addPath(ellipse(3, 1.5, 5, 2.3))
            context.fillPath()
            context.setFillColor(color(0.30, 0.40, 0.60, 0.5))
            context.addPath(ellipse(3, 1.25, 3.2, 1.2))
            context.fillPath()
        }
    }

    /// Where a chick's eyes are in its picture, and a grown penguin's.
    private static let chickEyes = [CGPoint(x: 22.6, y: 44.6), CGPoint(x: 30.4, y: 44.4)]
    private static let penguinEyes = [CGPoint(x: 24.3, y: 45.4), CGPoint(x: 31.3, y: 45.2)]
    /// Where snow would settle on a chick's head. It is too small and too busy for any to lie there.
    static let penguinChickHeadTop: (x: CGFloat, y: CGFloat, width: CGFloat) = (24, 55.4, 13)

    /// A penguin chick, in a picture the size of a grown penguin's and standing on the same
    /// spot, so that everything a penguin does a chick can do at a smaller scale: grey down,
    /// a dark cap, a white face.
    static func penguinChick() -> CGImage? {
        drawPoints(width: penguinSize.width, height: penguinSize.height) { context in
            let down = color(0.78, 0.80, 0.85)
            let dark = color(0.17, 0.19, 0.26)
            let feet = color(0.36, 0.38, 0.45)

            // Rounder than its parents, with a head that is big for its body.
            let outline = CGMutablePath()
            outline.move(to: CGPoint(x: 23, y: 5))
            outline.addCurve(to: CGPoint(x: 7, y: 21), control1: CGPoint(x: 12, y: 5), control2: CGPoint(x: 6.5, y: 11.5))
            outline.addCurve(to: CGPoint(x: 13, y: 39), control1: CGPoint(x: 7.5, y: 29), control2: CGPoint(x: 11, y: 34))
            outline.addCurve(to: CGPoint(x: 24.5, y: 56), control1: CGPoint(x: 10.5, y: 48.5), control2: CGPoint(x: 17, y: 56))
            outline.addCurve(to: CGPoint(x: 36, y: 39), control1: CGPoint(x: 32, y: 56), control2: CGPoint(x: 38.5, y: 48.5))
            outline.addCurve(to: CGPoint(x: 40, y: 21), control1: CGPoint(x: 38, y: 34), control2: CGPoint(x: 40, y: 29))
            outline.addCurve(to: CGPoint(x: 23, y: 5), control1: CGPoint(x: 40.5, y: 11.5), control2: CGPoint(x: 34, y: 5))
            outline.closeSubpath()

            paint([
                Shape(path: ellipse(16.5, 4.8, 11, 5.2), fill: feet),
                Shape(path: ellipse(30, 4.8, 11, 5.2), fill: feet),
                Shape(path: outline, fill: down),
            ], in: context, outline: 2)

            context.saveGState()
            context.addPath(outline)
            context.clip()
            // The dark cap comes down over the top of its head and round under its chin.
            context.setFillColor(dark)
            context.fill(CGRect(x: 0, y: 37.5, width: 46, height: 30))
            // The white face inside it.
            context.setFillColor(color(0.99, 0.99, 0.975))
            context.addPath(ellipse(26.2, 44.6, 19.5, 13.2))
            context.fillPath()
            // A paler front, and a cool shade low down so that it reads as round.
            context.setFillColor(color(0.90, 0.92, 0.95))
            context.addPath(ellipse(25, 20.5, 21, 27))
            context.fillPath()
            if let shade = CGGradient(
                colorsSpace: colorSpace,
                colors: [color(0.56, 0.62, 0.74, 0.55), color(0.56, 0.62, 0.74, 0)] as CFArray,
                locations: [0, 1]
            ) {
                context.drawLinearGradient(shade, start: CGPoint(x: 0, y: 5), end: CGPoint(x: 0, y: 19), options: [])
            }
            context.restoreGState()

            // Eyes with a glint, rosy cheeks, and a small dark beak.
            context.setFillColor(color(0.10, 0.11, 0.15))
            for eye in chickEyes { context.addPath(circle(eye.x, eye.y, 1.9)) }
            context.fillPath()
            context.setFillColor(color(1, 1, 1))
            for eye in chickEyes { context.addPath(circle(eye.x + 0.6, eye.y + 0.65, 0.65)) }
            context.fillPath()
            context.setFillColor(color(1, 0.58, 0.60, 0.5))
            context.addPath(circle(19.8, 41.2, 1.9))
            context.addPath(circle(33.4, 41.0, 1.7))
            context.fillPath()
            context.setFillColor(color(0.24, 0.26, 0.33))
            context.addPath(polygon([(25.2, 42.6), (32.6, 41.3), (25.5, 39.9)]))
            context.fillPath()
        }
    }

    /// A chick's flipper: the grown penguin's, in grey down.
    static func penguinChickFlipper() -> CGImage? {
        drawPoints(width: penguinFlipperSize.width, height: penguinFlipperSize.height) { context in
            let flipper = CGMutablePath()
            flipper.move(to: CGPoint(x: 5.5, y: 20.5))
            flipper.addCurve(to: CGPoint(x: 5.5, y: 3.5), control1: CGPoint(x: 11, y: 16), control2: CGPoint(x: 9.5, y: 5))
            flipper.addCurve(to: CGPoint(x: 5.5, y: 20.5), control1: CGPoint(x: 1.5, y: 5), control2: CGPoint(x: 0, y: 16))
            flipper.closeSubpath()
            paint([Shape(path: flipper, fill: color(0.62, 0.65, 0.72))], in: context, outline: 1.8)
        }
    }

    /// Closed eyes, to lay over a penguin's open ones while it sleeps: in a picture the size of
    /// the penguin's and in the same place.
    static func penguinEyelids(chick: Bool) -> CGImage? {
        drawPoints(width: penguinSize.width, height: penguinSize.height) { context in
            let eyes = chick ? chickEyes : penguinEyes
            // The white of its face over each eye, then the line of the closed lid.
            context.setFillColor(color(0.99, 0.99, 0.975))
            for eye in eyes { context.addPath(circle(eye.x + 0.2, eye.y + 0.2, 2.75)) }
            context.fillPath()
            context.setStrokeColor(color(0.10, 0.11, 0.15))
            context.setLineWidth(1.05)
            context.setLineCap(.round)
            for eye in eyes {
                context.move(to: CGPoint(x: eye.x - 1.9, y: eye.y + 0.3))
                context.addQuadCurve(to: CGPoint(x: eye.x + 1.9, y: eye.y + 0.3), control: CGPoint(x: eye.x, y: eye.y - 1.7))
            }
            context.strokePath()
        }
    }

    static let snoreSize = CGSize(width: 12, height: 12)

    /// The letter that rises from a sleeper.
    static func snoreMark() -> CGImage? {
        drawPoints(width: snoreSize.width, height: snoreSize.height) { context in
            paint([
                Shape(path: stroke([(3, 9), (9, 9), (3, 3), (9, 3)], width: 1.7), fill: color(0.36, 0.47, 0.74)),
            ], in: context, outline: 1.8)
        }
    }

    /// The pictures here, with names, for looking them over during development.
    static func colonyCatalogue() -> [(name: String, image: CGImage?)] {
        [
            ("penguin-chick", penguinChick()), ("penguin-chick-flipper", penguinChickFlipper()),
            ("penguin-eyelids", penguinEyelids(chick: false)), ("penguin-chick-eyelids", penguinEyelids(chick: true)),
            ("snore", snoreMark()), ("footprint", footprint()),
        ]
    }
}
