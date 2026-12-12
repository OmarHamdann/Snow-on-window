import AppKit
import SnowCore

/// Every picture the effects use, drawn in code. The app ships no image files.
///
/// Each function draws one small picture once; the effects then reuse it for every particle.
enum Artwork {
    static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    /// Draws into a square transparent canvas whose origin is at its centre.
    static func draw(pixels: Int, _ body: (CGContext) -> Void) -> CGImage? {
        draw(width: pixels, height: pixels, body)
    }

    static func draw(width: Int, height: Int, _ body: (CGContext) -> Void) -> CGImage? {
        guard let context = CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.translateBy(x: CGFloat(width) / 2, y: CGFloat(height) / 2)
        body(context)
        return context.makeImage()
    }

    static func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    static func radialGlow(_ context: CGContext, radius: CGFloat, colors: [CGColor], locations: [CGFloat]) {
        guard let gradient = CGGradient(colorsSpace: colorSpace, colors: colors as CFArray, locations: locations) else { return }
        context.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: radius, options: [])
    }

    // MARK: - Snow

    /// A soft white dot with a faint cool halo, which keeps it visible over white windows.
    static func snowDot() -> CGImage? {
        draw(pixels: 64) { context in
            radialGlow(context, radius: 32,
                       colors: [color(0.58, 0.69, 0.86, 0.5), color(0.58, 0.69, 0.86, 0)],
                       locations: [0.45, 0.95])
            radialGlow(context, radius: 32,
                       colors: [color(1, 1, 1), color(1, 1, 1), color(1, 1, 1, 0)],
                       locations: [0, 0.34, 0.7])
        }
    }

    // MARK: - Sand

    /// A grain of sand on the wind: a short streak, soft at both ends, lying along its way.
    static func sandStreak() -> CGImage? {
        draw(width: 64, height: 16) { context in
            context.scaleBy(x: 1, y: 0.25)
            radialGlow(context, radius: 32,
                       colors: [color(0.93, 0.78, 0.50, 0.95), color(0.90, 0.72, 0.44, 0.6), color(0.86, 0.66, 0.38, 0)],
                       locations: [0, 0.45, 1])
        }
    }

    /// A grain of sand falling: a small dot, darker at the rim so that it shows against a
    /// pale window as well as a dark one.
    static func sandGrain() -> CGImage? {
        draw(pixels: 32) { context in
            radialGlow(context, radius: 16,
                       colors: [color(0.95, 0.82, 0.56), color(0.88, 0.70, 0.42), color(0.66, 0.48, 0.26, 0.85), color(0.66, 0.48, 0.26, 0)],
                       locations: [0, 0.5, 0.72, 1])
        }
    }

    /// A puff of dust, where sand lands hard or a dune gives way.
    static func dust() -> CGImage? {
        draw(pixels: 64) { context in
            radialGlow(context, radius: 30,
                       colors: [color(0.90, 0.76, 0.52, 0.7), color(0.88, 0.72, 0.46, 0.38), color(0.86, 0.68, 0.42, 0)],
                       locations: [0, 0.45, 1])
        }
    }

    /// A speck of dust going round in a whirlwind.
    static func whirlDust() -> CGImage? {
        draw(pixels: 48) { context in
            radialGlow(context, radius: 22,
                       colors: [color(0.80, 0.75, 0.66, 0.9), color(0.78, 0.73, 0.64, 0.5), color(0.76, 0.71, 0.62, 0)],
                       locations: [0, 0.5, 1])
        }
    }

    /// The body of a whirlwind: a faint column, narrow at the foot and wide at the top, thickest
    /// down its middle. The rings and specks that make it look as if it were turning go on top.
    static func whirlBody(red: CGFloat, green: CGFloat, blue: CGFloat) -> CGImage? {
        let width = Whirlwind.topWidth + 14
        let height = Whirlwind.height + 8
        return drawPoints(width: width, height: height) { context in
            // Thin slices one on another, each a soft-edged band as wide as the funnel is there.
            let slices = 28
            for slice in 0..<slices {
                let share = (CGFloat(slice) + 0.5) / CGFloat(slices)
                let across = Whirlwind.width(atHeight: Whirlwind.height * share) + 6
                let y = 2 + Whirlwind.height * share
                let lean = -9 * pow(share, 1.6)
                context.saveGState()
                context.translateBy(x: width / 2 + 4 + lean, y: y)
                context.scaleBy(x: across / 2 / 10, y: 0.42)
                radialGlow(context, radius: 10,
                           colors: [color(red, green, blue, 0.085), color(red, green, blue, 0.05), color(red, green, blue, 0)],
                           locations: [0, 0.55, 1])
                context.restoreGState()
            }
        }
    }

    /// A veil of blown sand: a long soft smear, thicker in places, that tails off at both ends.
    static func sandVeil(seed: UInt64) -> CGImage? {
        var generator = SeededGenerator(seed: seed)
        let width: CGFloat = 640
        let height: CGFloat = 128
        return draw(width: Int(width), height: Int(height)) { context in
            for index in 0..<26 {
                let along = CGFloat(index) / 25 - 0.5
                let radius = width * CGFloat.random(in: 0.07...0.14, using: &generator) * (1 - 1.5 * along * along)
                let alpha = CGFloat.random(in: 0.09...0.17, using: &generator)
                context.saveGState()
                context.translateBy(x: along * width * 0.7, y: height * CGFloat.random(in: -0.16...0.16, using: &generator))
                context.scaleBy(x: 1, y: CGFloat.random(in: 0.2...0.36, using: &generator))
                radialGlow(context, radius: radius,
                           colors: [color(0.90, 0.75, 0.50, alpha), color(0.88, 0.71, 0.45, alpha * 0.5), color(0.86, 0.68, 0.42, 0)],
                           locations: [0, 0.5, 1])
                context.restoreGState()
            }
        }
    }

    // MARK: - Leaves

    /// Autumn leaves: two outlines in four colours, each with a midrib, side veins and a stem.
    static func leaves() -> [CGImage] {
        let colors: [(CGFloat, CGFloat, CGFloat)] = [
            (0.93, 0.62, 0.15), // amber
            (0.82, 0.38, 0.12), // rust
            (0.72, 0.17, 0.15), // crimson
            (0.74, 0.61, 0.20), // olive gold
        ]
        var images: [CGImage] = []
        for halfWidth: CGFloat in [20, 29] {
            for tint in colors {
                if let image = leaf(halfWidth: halfWidth, tint: tint) { images.append(image) }
            }
        }
        return images
    }

    private static func leaf(halfWidth: CGFloat, tint: (CGFloat, CGFloat, CGFloat)) -> CGImage? {
        draw(pixels: 96) { context in
            let tip = CGPoint(x: 0, y: 42)
            let base = CGPoint(x: 0, y: -30)

            let outline = CGMutablePath()
            outline.move(to: tip)
            outline.addCurve(to: base, control1: CGPoint(x: halfWidth * 1.25, y: 22), control2: CGPoint(x: halfWidth * 1.1, y: -22))
            outline.addCurve(to: tip, control1: CGPoint(x: -halfWidth * 1.1, y: -22), control2: CGPoint(x: -halfWidth * 1.25, y: 22))
            outline.closeSubpath()

            // Lighter toward the tip, as if catching the light.
            context.saveGState()
            context.addPath(outline)
            context.clip()
            let (red, green, blue) = tint
            if let gradient = CGGradient(
                colorsSpace: colorSpace,
                colors: [color(red * 0.78, green * 0.74, blue * 0.74), color(red, green, blue),
                         color(min(red + 0.06, 1), min(green + 0.1, 1), blue + 0.04)] as CFArray,
                locations: [0, 0.55, 1]
            ) {
                context.drawLinearGradient(gradient, start: base, end: tip, options: [])
            }
            context.restoreGState()

            // Veins and stem in a darker shade of the same colour.
            context.setStrokeColor(color(red * 0.5, green * 0.45, blue * 0.45, 0.75))
            context.setLineCap(.round)
            context.setLineWidth(2)
            context.move(to: CGPoint(x: 0.5, y: -44))
            context.addLine(to: CGPoint(x: 0, y: 34))
            context.strokePath()

            context.setLineWidth(1.2)
            for (y, reach) in [(-12.0, 0.62), (4.0, 0.58), (18.0, 0.42)] as [(CGFloat, CGFloat)] {
                for side: CGFloat in [-1, 1] {
                    context.move(to: CGPoint(x: 0, y: y))
                    context.addLine(to: CGPoint(x: side * halfWidth * reach, y: y + 9))
                }
            }
            context.strokePath()
        }
    }

    // MARK: - Sakura

    /// Cherry blossom petals: a narrow base widening to a notched tip, in three shades of pink.
    static func petals() -> [CGImage] {
        let tints: [(CGFloat, CGFloat, CGFloat)] = [
            (1.0, 0.80, 0.87),
            (0.99, 0.71, 0.82),
            (1.0, 0.90, 0.94),
        ]
        return tints.compactMap { tint in
            draw(pixels: 64) { context in
                let base = CGPoint(x: 0, y: -27)
                let notch = CGPoint(x: 0, y: 19)

                let outline = CGMutablePath()
                outline.move(to: base)
                outline.addCurve(to: CGPoint(x: 11, y: 26), control1: CGPoint(x: 24, y: -10), control2: CGPoint(x: 25, y: 16))
                outline.addCurve(to: notch, control1: CGPoint(x: 6, y: 29), control2: CGPoint(x: 2, y: 24))
                outline.addCurve(to: CGPoint(x: -11, y: 26), control1: CGPoint(x: -2, y: 24), control2: CGPoint(x: -6, y: 29))
                outline.addCurve(to: base, control1: CGPoint(x: -25, y: 16), control2: CGPoint(x: -24, y: -10))
                outline.closeSubpath()

                context.saveGState()
                context.addPath(outline)
                context.clip()
                let (red, green, blue) = tint
                if let gradient = CGGradient(
                    colorsSpace: colorSpace,
                    colors: [color(red * 0.93, green * 0.72, blue * 0.80), color(red, green, blue), color(1, 0.97, 0.98)] as CFArray,
                    locations: [0, 0.5, 1]
                ) {
                    context.drawLinearGradient(gradient, start: base, end: CGPoint(x: 0, y: 28), options: [])
                }
                context.restoreGState()

                // A faint outline keeps pale petals readable over white windows.
                context.addPath(outline)
                context.setStrokeColor(color(0.86, 0.52, 0.64, 0.55))
                context.setLineWidth(1.2)
                context.strokePath()
            }
        }
    }

    // MARK: - Rain

    /// A raindrop streak: bright at the leading end, fading out behind it.
    static func rainStreak() -> CGImage? {
        draw(width: 8, height: 64) { context in
            let body = CGPath(roundedRect: CGRect(x: -2, y: -32, width: 4, height: 64), cornerWidth: 2, cornerHeight: 2, transform: nil)
            context.addPath(body)
            context.clip()
            if let gradient = CGGradient(
                colorsSpace: colorSpace,
                colors: [color(0.86, 0.92, 1, 0.95), color(0.72, 0.82, 0.96, 0.55), color(0.72, 0.82, 0.96, 0)] as CFArray,
                locations: [0, 0.35, 1]
            ) {
                context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: -32), end: CGPoint(x: 0, y: 32), options: [])
            }
        }
    }

    /// The ring a drop leaves where it lands.
    static func ripple() -> CGImage? {
        draw(width: 56, height: 24) { context in
            context.setStrokeColor(color(0.84, 0.91, 1, 0.9))
            context.setLineWidth(2.2)
            context.strokeEllipse(in: CGRect(x: -25, y: -9, width: 50, height: 18))
        }
    }

    // MARK: - Water and ice

    static let dropletSize = CGSize(width: 4, height: 6)

    /// A drop of water falling from an edge: round below, drawn out to a point above.
    static func droplet() -> CGImage? {
        draw(width: 24, height: 36) { context in
            let shape = CGMutablePath()
            shape.move(to: CGPoint(x: 0, y: 16))
            shape.addQuadCurve(to: CGPoint(x: 8, y: -7), control: CGPoint(x: 2, y: 5))
            shape.addArc(center: CGPoint(x: 0, y: -7), radius: 8, startAngle: 0, endAngle: .pi, clockwise: true)
            shape.addQuadCurve(to: CGPoint(x: 0, y: 16), control: CGPoint(x: -2, y: 5))
            shape.closeSubpath()

            // A darker edge first, so that the drop shows against a white window.
            context.addPath(shape)
            context.setStrokeColor(color(0.42, 0.58, 0.82, 0.55))
            context.setLineWidth(2.5)
            context.strokePath()

            context.saveGState()
            context.addPath(shape)
            context.clip()
            if let gradient = CGGradient(
                colorsSpace: colorSpace,
                colors: [color(0.74, 0.86, 1, 0.75), color(0.93, 0.97, 1, 0.98)] as CFArray,
                locations: [0, 1]
            ) {
                context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 16), end: CGPoint(x: 0, y: -15), options: [])
            }
            context.restoreGState()
            context.setFillColor(color(1, 1, 1, 0.95))
            context.fillEllipse(in: CGRect(x: -5, y: -9, width: 4.5, height: 6))
        }
    }

    static let puddleSize = CGSize(width: 120, height: 14)

    /// Water lying on the ground, seen from a little above: a flat oval with the light on its far side.
    /// - Parameter frozen: Ice instead: paler, and solid.
    static func puddle(frozen: Bool = false) -> CGImage? {
        drawPoints(width: puddleSize.width, height: puddleSize.height) { context in
            let oval = CGRect(x: 1, y: 1, width: puddleSize.width - 2, height: puddleSize.height - 2)
            context.saveGState()
            context.addEllipse(in: oval)
            context.clip()
            let colors = frozen
                ? [color(0.84, 0.91, 0.99, 0.86), color(0.95, 0.98, 1, 0.94)]
                : [color(0.47, 0.63, 0.86, 0.52), color(0.70, 0.83, 0.98, 0.72)]
            if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors as CFArray, locations: [0, 1]) {
                context.drawLinearGradient(
                    gradient, start: CGPoint(x: 0, y: oval.maxY), end: CGPoint(x: 0, y: oval.minY), options: []
                )
            }
            // The sky, lying in it.
            context.setFillColor(color(1, 1, 1, frozen ? 0.5 : 0.3))
            context.fillEllipse(in: CGRect(x: 24, y: 7.6, width: 58, height: 2.6))
            if frozen {
                // Ice has cracks in it.
                context.setStrokeColor(color(0.66, 0.78, 0.93, 0.8))
                context.setLineWidth(0.5)
                context.addLines(between: [CGPoint(x: 38, y: 3), CGPoint(x: 47, y: 6), CGPoint(x: 44, y: 9.5)])
                context.strokePath()
                context.addLines(between: [CGPoint(x: 47, y: 6), CGPoint(x: 60, y: 5)])
                context.strokePath()
                context.addLines(between: [CGPoint(x: 80, y: 4), CGPoint(x: 86, y: 8)])
                context.strokePath()
            }
            context.restoreGState()
            context.setStrokeColor(frozen ? color(0.74, 0.84, 0.96, 0.95) : color(0.85, 0.92, 1, 0.8))
            context.setLineWidth(0.8)
            context.strokeEllipse(in: oval.insetBy(dx: 0.4, dy: 0.4))
        }
    }

    /// A puff of powder snow: soft all the way to its edge.
    static func powder() -> CGImage? {
        draw(pixels: 64) { context in
            radialGlow(context, radius: 32,
                       colors: [color(0.70, 0.80, 0.94, 0.28), color(0.70, 0.80, 0.94, 0)],
                       locations: [0.3, 1])
            radialGlow(context, radius: 30,
                       colors: [color(1, 1, 1, 0.9), color(1, 1, 1, 0.5), color(1, 1, 1, 0)],
                       locations: [0, 0.4, 1])
        }
    }

    static let snowCapSize = CGSize(width: 30, height: 12)

    /// The snow that settles on top of something standing out in it: a little mound, flat underneath.
    static func snowCap() -> CGImage? {
        drawPoints(width: snowCapSize.width, height: snowCapSize.height) { context in
            let mound = CGMutablePath()
            mound.move(to: CGPoint(x: 1.5, y: 1.5))
            mound.addCurve(
                to: CGPoint(x: 28.5, y: 1.5),
                control1: CGPoint(x: 2.5, y: 14.5), control2: CGPoint(x: 27.5, y: 14.5)
            )
            mound.closeSubpath()
            context.addPath(mound)
            context.setStrokeColor(color(0.70, 0.79, 0.92, 0.95))
            context.setLineWidth(1.6)
            context.setLineJoin(.round)
            context.strokePath()
            context.addPath(mound)
            context.setFillColor(color(0.985, 0.99, 1))
            context.fillPath()
            // Shade along the bottom, so it reads as rounded.
            context.saveGState()
            context.addPath(mound)
            context.clip()
            context.setFillColor(color(0.80, 0.87, 0.96, 0.75))
            context.fillEllipse(in: CGRect(x: -2, y: -3.5, width: 26, height: 7))
            context.restoreGState()
        }
    }

    // MARK: - Hail

    /// A hailstone: a small ball of ice, lit from one side, with a cool rim that keeps it visible
    /// over white windows.
    static func hailstone() -> CGImage? {
        draw(pixels: 48) { context in
            context.setFillColor(color(0.40, 0.53, 0.72, 0.6))
            context.fillEllipse(in: CGRect(x: -23, y: -23, width: 46, height: 46))
            context.saveGState()
            context.addEllipse(in: CGRect(x: -20.5, y: -20.5, width: 41, height: 41))
            context.clip()
            if let gradient = CGGradient(
                colorsSpace: colorSpace,
                colors: [color(1, 1, 1), color(0.94, 0.97, 1), color(0.70, 0.80, 0.93)] as CFArray,
                locations: [0, 0.5, 1]
            ) {
                context.drawRadialGradient(
                    gradient, startCenter: CGPoint(x: -6, y: 7), startRadius: 0,
                    endCenter: .zero, endRadius: 22, options: [.drawsAfterEndLocation]
                )
            }
            context.restoreGState()
        }
    }

    /// A hailstone on its way down, too fast to see as more than a short white streak. The
    /// leading end is the bright one.
    static func hailStreak() -> CGImage? {
        draw(width: 12, height: 48) { context in
            let body = CGPath(roundedRect: CGRect(x: -5, y: -24, width: 10, height: 48), cornerWidth: 5, cornerHeight: 5, transform: nil)
            context.addPath(body)
            context.clip()
            if let gradient = CGGradient(
                colorsSpace: colorSpace,
                colors: [color(1, 1, 1, 1), color(0.90, 0.95, 1, 0.75), color(0.84, 0.92, 1, 0)] as CFArray,
                locations: [0, 0.3, 1]
            ) {
                context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: -24), end: CGPoint(x: 0, y: 24), options: [])
            }
        }
    }

    // MARK: - Fireflies

    /// A warm yellow-green glow.
    static func fireflyGlow() -> CGImage? {
        draw(pixels: 64) { context in
            radialGlow(context, radius: 32,
                       colors: [color(0.80, 0.96, 0.36, 0.55), color(0.72, 0.92, 0.30, 0.16), color(0.72, 0.92, 0.30, 0)],
                       locations: [0, 0.5, 1])
            radialGlow(context, radius: 32,
                       colors: [color(1, 1, 0.82), color(1, 0.98, 0.62, 0.9), color(1, 0.98, 0.62, 0)],
                       locations: [0, 0.14, 0.34])
        }
    }

    // MARK: - Shooting stars

    /// The size of the shooting-star picture, in points. It flies to the right; its head is `meteorHead` from the left.
    static let meteorSize = CGSize(width: 200, height: 14)
    static let meteorHead: CGFloat = 193

    /// A shooting star: a bright head with a long tail thinning away behind it.
    static func meteor() -> CGImage? {
        drawPoints(width: meteorSize.width, height: meteorSize.height) { context in
            let middle = meteorSize.height / 2
            // The tail: a long thin wedge, bright at the head and fading to nothing.
            let tail = CGMutablePath()
            tail.move(to: CGPoint(x: 0, y: middle))
            tail.addQuadCurve(to: CGPoint(x: meteorHead, y: middle + 2.6), control: CGPoint(x: meteorHead * 0.6, y: middle + 1.6))
            tail.addLine(to: CGPoint(x: meteorHead, y: middle - 2.6))
            tail.addQuadCurve(to: CGPoint(x: 0, y: middle), control: CGPoint(x: meteorHead * 0.6, y: middle - 1.6))
            context.saveGState()
            context.addPath(tail)
            context.clip()
            if let gradient = CGGradient(
                colorsSpace: colorSpace,
                colors: [color(0.62, 0.78, 1, 0), color(0.72, 0.86, 1, 0.35), color(1, 0.98, 0.9, 0.95)] as CFArray,
                locations: [0, 0.55, 1]
            ) {
                context.drawLinearGradient(
                    gradient, start: CGPoint(x: 0, y: middle), end: CGPoint(x: meteorHead, y: middle), options: []
                )
            }
            context.restoreGState()

            // The head: a white point in a soft halo.
            context.translateBy(x: meteorHead, y: middle)
            radialGlow(context, radius: 7,
                       colors: [color(0.80, 0.90, 1, 0.75), color(0.70, 0.84, 1, 0.25), color(0.70, 0.84, 1, 0)],
                       locations: [0, 0.5, 1])
            radialGlow(context, radius: 7,
                       colors: [color(1, 1, 1), color(1, 1, 0.94), color(1, 1, 0.94, 0)],
                       locations: [0, 0.3, 0.62])
        }
    }

    /// A spark thrown off where a shooting star lands: white-hot at the centre, gold at the edge.
    static func spark() -> CGImage? {
        draw(pixels: 48) { context in
            radialGlow(context, radius: 24,
                       colors: [color(1, 0.86, 0.50, 0.6), color(1, 0.78, 0.36, 0.2), color(1, 0.78, 0.36, 0)],
                       locations: [0, 0.5, 1])
            radialGlow(context, radius: 24,
                       colors: [color(1, 1, 1), color(1, 0.98, 0.86, 0.95), color(1, 0.98, 0.86, 0)],
                       locations: [0, 0.2, 0.46])
        }
    }

    /// A far-off star: a point of light with four fine rays.
    static func twinkle() -> CGImage? {
        draw(pixels: 64) { context in
            radialGlow(context, radius: 30,
                       colors: [color(0.78, 0.88, 1, 0.5), color(0.78, 0.88, 1, 0.12), color(0.78, 0.88, 1, 0)],
                       locations: [0, 0.4, 1])
            context.setFillColor(color(1, 1, 1, 0.95))
            for turn in 0..<2 {
                context.saveGState()
                context.rotate(by: CGFloat(turn) * .pi / 2)
                let ray = CGMutablePath()
                ray.move(to: CGPoint(x: -28, y: 0))
                ray.addQuadCurve(to: CGPoint(x: 28, y: 0), control: CGPoint(x: 0, y: 5))
                ray.addQuadCurve(to: CGPoint(x: -28, y: 0), control: CGPoint(x: 0, y: -5))
                context.addPath(ray)
                context.fillPath()
                context.restoreGState()
            }
            radialGlow(context, radius: 9, colors: [color(1, 1, 1), color(1, 1, 1, 0)], locations: [0.3, 1])
        }
    }

    // MARK: - Rainbow

    /// A soft rainbow arc, twice as wide as it is tall, rising from the bottom edge.
    static func rainbow() -> CGImage? {
        let width = 1200, height = 600
        return draw(width: width, height: height) { context in
            // Work from the bottom-centre of the canvas; the arc's circle is centred a little below it.
            context.translateBy(x: 0, y: -CGFloat(height) / 2)
            let center = CGPoint(x: 0, y: -80)
            // Red on the outside through to violet on the inside.
            let hues: [(CGFloat, CGFloat, CGFloat)] = [
                (0.93, 0.26, 0.30), (0.98, 0.58, 0.22), (0.99, 0.87, 0.30), (0.42, 0.80, 0.42),
                (0.30, 0.66, 0.92), (0.36, 0.42, 0.86), (0.58, 0.36, 0.80),
            ]
            let outer: CGFloat = 560 // Small enough that the whole arc fits inside the canvas.
            let thickness: CGFloat = 96
            let steps = 80

            // Many thin, overlapping strokes, each a blend of its two nearest hues, and fainter
            // toward both edges. Together they read as one smooth band with soft sides.
            context.setLineWidth(thickness / CGFloat(steps) * 1.8)
            for step in 0..<steps {
                let across = (CGFloat(step) + 0.5) / CGFloat(steps)
                let place = across * CGFloat(hues.count - 1)
                let lower = min(Int(place), hues.count - 2)
                let blend = place - CGFloat(lower)
                let a = hues[lower], b = hues[lower + 1]
                let edgeFade = pow(sin(.pi * across), 0.7)
                context.setStrokeColor(color(
                    a.0 + (b.0 - a.0) * blend, a.1 + (b.1 - a.1) * blend, a.2 + (b.2 - a.2) * blend,
                    0.42 * edgeFade
                ))
                context.addArc(center: center, radius: outer - across * thickness, startAngle: 0, endAngle: .pi, clockwise: false)
                context.strokePath()
            }

            // Fade the feet of the arc out, so it rises out of the bottom of the screen.
            context.setBlendMode(.destinationOut)
            if let fade = CGGradient(
                colorsSpace: colorSpace,
                colors: [color(0, 0, 0, 1), color(0, 0, 0, 0)] as CFArray,
                locations: [0, 1]
            ) {
                context.drawLinearGradient(fade, start: .zero, end: CGPoint(x: 0, y: 280), options: [])
            }
        }
    }

    // MARK: - Winter extras

    /// Draws in a canvas measured in points with the origin at its bottom-left, at three pixels per point.
    static func drawPoints(width: CGFloat, height: CGFloat, _ body: (CGContext) -> Void) -> CGImage? {
        let scale: CGFloat = 3
        guard let context = CGContext(
            data: nil, width: Int(width * scale), height: Int(height * scale),
            bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.scaleBy(x: scale, y: scale)
        body(context)
        return context.makeImage()
    }

    /// One filled shape of a picture.
    struct Shape {
        var path: CGPath
        var fill: CGColor
    }

    static func circle(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2), transform: nil)
    }

    static func ellipse(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height), transform: nil)
    }

    static func roundedRect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ radius: CGFloat) -> CGPath {
        CGPath(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    static func polygon(_ points: [(CGFloat, CGFloat)]) -> CGPath {
        let path = CGMutablePath()
        for (index, point) in points.enumerated() {
            if index == 0 { path.move(to: CGPoint(x: point.0, y: point.1)) } else { path.addLine(to: CGPoint(x: point.0, y: point.1)) }
        }
        path.closeSubpath()
        return path
    }

    /// A line with rounded ends, as a shape that can be filled.
    static func stroke(_ points: [(CGFloat, CGFloat)], width: CGFloat) -> CGPath {
        let line = CGMutablePath()
        for (index, point) in points.enumerated() {
            if index == 0 { line.move(to: CGPoint(x: point.0, y: point.1)) } else { line.addLine(to: CGPoint(x: point.0, y: point.1)) }
        }
        return line.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 2)
    }

    /// Fills the shapes in order, over a pale outline of all of them together, so the picture
    /// stays readable on any desktop, light or dark.
    static func paint(_ shapes: [Shape], in context: CGContext, outline: CGFloat = 2.4) {
        context.setStrokeColor(color(1, 1, 1, 0.92))
        context.setLineWidth(outline)
        context.setLineJoin(.round)
        for shape in shapes {
            context.addPath(shape.path)
            context.strokePath()
        }
        for shape in shapes {
            context.addPath(shape.path)
            context.setFillColor(shape.fill)
            context.fillPath()
        }
    }

    /// A thrown snowball: a white ball lit from the upper left.
    static func snowball() -> CGImage? {
        draw(pixels: 48) { context in
            context.addPath(circle(0, 0, 22))
            context.clip()
            if let gradient = CGGradient(
                colorsSpace: colorSpace,
                colors: [color(1, 1, 1), color(0.93, 0.96, 1), color(0.70, 0.79, 0.93)] as CFArray,
                locations: [0, 0.55, 1]
            ) {
                context.drawRadialGradient(
                    gradient,
                    startCenter: CGPoint(x: -6, y: 7), startRadius: 0,
                    endCenter: .zero, endRadius: 24,
                    options: [.drawsAfterEndLocation]
                )
            }
        }
    }

    /// Flecks and creases on a rolling snowball, drawn on their own so they can turn while the
    /// light on the ball stays put. Fits over `snowball()`.
    static func snowballMarks() -> CGImage? {
        draw(pixels: 48) { context in
            context.addPath(circle(0, 0, 21))
            context.clip()
            context.setStrokeColor(color(0.62, 0.73, 0.90, 0.75))
            context.setLineCap(.round)
            for (start, sweep, radius, width) in [
                (0.3, 1.1, 14.0, 1.8), (2.4, 0.8, 17.0, 1.5), (4.3, 1.3, 9.0, 1.6), (5.6, 0.5, 18.0, 1.3),
            ] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
                context.setLineWidth(width)
                context.addArc(center: .zero, radius: radius, startAngle: start, endAngle: start + sweep, clockwise: false)
                context.strokePath()
            }
            context.setFillColor(color(0.58, 0.70, 0.88, 0.7))
            for (x, y, radius) in [(-9.0, 5.0, 1.6), (8.0, -3.0, 1.9), (2.0, 12.0, 1.3), (-4.0, -12.0, 1.5), (13.0, 9.0, 1.2)]
                as [(CGFloat, CGFloat, CGFloat)] {
                context.addPath(circle(x, y, radius))
            }
            context.fillPath()
        }
    }

    /// The mark a snowball leaves where it bursts.
    static func splat() -> CGImage? {
        draw(pixels: 96) { context in
            context.setFillColor(color(0.97, 0.985, 1, 0.92))
            context.addPath(circle(0, 0, 17))
            // Lobes thrown outward, each a little different.
            let lobes: [(CGFloat, CGFloat, CGFloat)] = [
                (20, 6, 8), (11, 20, 7), (-9, 21, 9), (-22, 5, 7), (-17, -14, 8), (2, -22, 7), (18, -13, 9),
                (33, 14, 3.5), (-30, 20, 3), (-34, -8, 3.5), (9, -36, 3), (30, -24, 3),
            ]
            for lobe in lobes { context.addPath(circle(lobe.0, lobe.1, lobe.2)) }
            context.fillPath()
        }
    }

    /// The size of the snowplough picture, in points. It faces right; its blade is at the right-hand edge.
    static let snowploughSize = CGSize(width: 58, height: 34)

    /// A small snowplough: an orange truck with a curved steel blade.
    static func snowplough() -> CGImage? {
        drawPoints(width: snowploughSize.width, height: snowploughSize.height) { context in
            let orange = color(0.96, 0.60, 0.13)
            let darkOrange = color(0.84, 0.44, 0.10)
            let steel = color(0.74, 0.80, 0.88)
            let tyre = color(0.17, 0.19, 0.24)

            let blade = CGMutablePath()
            blade.move(to: CGPoint(x: 46, y: 2))
            blade.addQuadCurve(to: CGPoint(x: 55, y: 22), control: CGPoint(x: 59, y: 6))
            blade.addLine(to: CGPoint(x: 51, y: 23))
            blade.addQuadCurve(to: CGPoint(x: 45, y: 6), control: CGPoint(x: 54, y: 9))
            blade.closeSubpath()

            paint([
                Shape(path: stroke([(40, 9), (48, 9)], width: 3), fill: tyre),         // arm holding the blade
                Shape(path: roundedRect(4, 7, 40, 12, 3), fill: orange),               // chassis
                Shape(path: roundedRect(5, 17, 17, 8, 2), fill: darkOrange),           // load of grit
                Shape(path: roundedRect(24, 17, 16, 13, 3), fill: orange),             // cab
                Shape(path: roundedRect(27, 21, 10, 6.5, 1.5), fill: color(0.78, 0.90, 1)), // window
                Shape(path: roundedRect(30, 30, 4, 2.6, 1), fill: color(1, 0.84, 0.2)), // beacon
                Shape(path: blade, fill: steel),
                Shape(path: circle(13, 6, 5.2), fill: tyre),
                Shape(path: circle(35, 6, 5.2), fill: tyre),
                Shape(path: circle(13, 6, 2), fill: steel),
                Shape(path: circle(35, 6, 2), fill: steel),
            ], in: context)
        }
    }

    /// The size of a snowman picture, in points.
    static let snowmanSize = CGSize(width: 88, height: 118)
    static let snowmanVariants = 3

    /// A snowman: three snowballs, coal eyes, a carrot nose, stick arms, a scarf and a hat.
    /// Each variant has its own hat and scarf.
    /// Where the raised arm joins the body, in the picture's own points. The arm waves about this spot.
    static let snowmanShoulder = CGPoint(x: 60, y: 62)

    /// The raised arm alone, on a canvas the size of the whole snowman, so it lines up when laid behind
    /// `snowman(variant:raisedArm: false)`.
    static func snowmanArm() -> CGImage? {
        drawPoints(width: snowmanSize.width, height: snowmanSize.height) { context in
            let twig = color(0.45, 0.30, 0.18)
            paint([
                Shape(path: stroke([(61, 62), (78, 76)], width: 2.4), fill: twig),
                Shape(path: stroke([(73, 72), (80, 68)], width: 1.8), fill: twig),
            ], in: context, outline: 2)
        }
    }

    /// - Parameter raisedArm: Leave the raised arm out, when it is drawn separately so it can wave.
    static let snowmanScarves = [color(0.83, 0.18, 0.20), color(0.10, 0.58, 0.60), color(0.52, 0.32, 0.74)]

    /// Where the underside of each hat is in the snowman's picture, in points.
    static let snowmanHatBase: [CGFloat] = [97.5, 93.5, 95.5]
    /// Where snow settles on top of each hat, in the snowman's picture: the middle of the top, and how wide it is.
    static let snowmanHatTops: [(x: CGFloat, y: CGFloat, width: CGFloat)] = [(44, 113.4, 22), (44, 112.2, 13), (44, 111.5, 18)]

    /// The shapes of a snowman's hat, where it sits on a standing snowman.
    static func hatShapes(variant: Int) -> [Shape] {
        let snow = color(0.985, 0.99, 1)
        let coal = color(0.14, 0.15, 0.19)
        let scarf = snowmanScarves[abs(variant) % snowmanScarves.count]
        switch abs(variant) % snowmanVariants {
        case 0: // top hat
            return [
                Shape(path: roundedRect(28.5, 97.5, 31, 3.6, 1.6), fill: coal),
                Shape(path: roundedRect(34, 99, 20, 15, 2), fill: coal),
                Shape(path: roundedRect(34, 101, 20, 3, 0), fill: scarf),
            ]
        case 1: // woolly hat with a bobble
            let cap = CGMutablePath()
            cap.move(to: CGPoint(x: 31, y: 95))
            cap.addQuadCurve(to: CGPoint(x: 57, y: 95), control: CGPoint(x: 44, y: 120))
            cap.closeSubpath()
            return [
                Shape(path: cap, fill: scarf),
                Shape(path: roundedRect(30, 93.5, 28, 5, 2.5), fill: snow),
                Shape(path: circle(44, 109.5, 4), fill: snow),
            ]
        default: // upturned bucket
            return [
                Shape(path: polygon([(33, 96.5), (55, 96.5), (52, 112), (36, 112)]), fill: color(0.50, 0.58, 0.68)),
                Shape(path: roundedRect(31.5, 95.5, 25, 3, 1.2), fill: color(0.38, 0.45, 0.55)),
            ]
        }
    }

    /// A snowman's hat by itself, in a picture the size of the snowman's and in the same place,
    /// so that the two can be laid one over the other.
    static func snowmanHat(variant: Int) -> CGImage? {
        drawPoints(width: snowmanSize.width, height: snowmanSize.height) { context in
            paint(hatShapes(variant: variant), in: context, outline: 2)
        }
    }

    /// What is left of a snowman that has melted: a low heap of slush in a puddle, with its
    /// carrot and a few lumps of coal lying in it. Drawn where its feet were.
    static func snowmanSlush(variant: Int) -> CGImage? {
        snowmanSlush(scarf: variant, nose: true)
    }

    /// - Parameters:
    ///   - scarf: Which scarf trails out of the heap: nil if it had none on.
    ///   - nose: Whether its carrot lies there.
    static func snowmanSlush(scarf look: Int?, nose: Bool) -> CGImage? {
        drawPoints(width: snowmanSize.width, height: snowmanSize.height) { context in
            // The puddle it stands in.
            context.setFillColor(color(0.55, 0.70, 0.92, 0.5))
            context.addPath(ellipse(44, 6.5, 74, 9))
            context.fillPath()
            context.setStrokeColor(color(0.86, 0.93, 1, 0.8))
            context.setLineWidth(0.8)
            context.addPath(ellipse(44, 6.5, 73, 8.2))
            context.strokePath()

            let heap = CGMutablePath()
            heap.move(to: CGPoint(x: 18, y: 6))
            heap.addCurve(to: CGPoint(x: 70, y: 6), control1: CGPoint(x: 24, y: 22), control2: CGPoint(x: 62, y: 19))
            heap.closeSubpath()
            var shapes = [Shape(path: heap, fill: color(0.95, 0.97, 1))]
            if let look {
                // The scarf, trailing out of it.
                shapes.append(Shape(
                    path: roundedRect(52, 5.5, 22, 4.6, 2.2), fill: snowmanScarves[abs(look) % snowmanScarves.count]
                ))
            }
            if nose {
                shapes.append(Shape(path: polygon([(27, 9.5), (39, 11.5), (27.5, 13.2)]), fill: color(0.95, 0.50, 0.13)))
            }
            // The coal.
            shapes.append(Shape(path: circle(46, 12.5, 1.9), fill: color(0.14, 0.15, 0.19)))
            shapes.append(Shape(path: circle(52.5, 10.5, 1.7), fill: color(0.14, 0.15, 0.19)))
            paint(shapes, in: context, outline: 1.6)
        }
    }

    // MARK: - What a snowman wears, each thing by itself

    private static let twig = color(0.45, 0.30, 0.18)
    private static let carrot = color(0.96, 0.52, 0.14)

    private static func scarfShapes(look: Int) -> [Shape] {
        let scarf = snowmanScarves[abs(look) % snowmanScarves.count]
        // A band round the neck and a tail hanging down one side.
        return [
            Shape(path: roundedRect(30.5, 73, 27, 6.5, 3), fill: scarf),
            Shape(path: roundedRect(49, 58, 6.5, 18, 2.5), fill: scarf),
        ]
    }

    private static let leftArmShapes = [
        Shape(path: stroke([(27, 62), (11, 74)], width: 2.4), fill: twig),
        Shape(path: stroke([(15, 71), (9, 66)], width: 1.8), fill: twig),
    ]

    private static let noseShape = Shape(path: polygon([(44, 88.3), (44, 85.3), (56.5, 85.6)]), fill: carrot)

    /// A snowman's scarf by itself, in a picture the size of the snowman's and in the same place,
    /// so that it lies where it is worn. The same goes for the carrot and the left arm below.
    static func snowmanScarf(look: Int) -> CGImage? {
        drawPoints(width: snowmanSize.width, height: snowmanSize.height) { context in
            paint(scarfShapes(look: look), in: context, outline: 1.2)
        }
    }

    static func snowmanNose() -> CGImage? {
        drawPoints(width: snowmanSize.width, height: snowmanSize.height) { context in
            context.setFillColor(noseShape.fill)
            context.addPath(noseShape.path)
            context.fillPath()
        }
    }

    static func snowmanLeftArm() -> CGImage? {
        drawPoints(width: snowmanSize.width, height: snowmanSize.height) { context in
            paint(leftArmShapes, in: context, outline: 2)
        }
    }

    /// How big the picture of a garment is when it is off the snowman, lying about or in the hand.
    static func looseGarmentSize(_ garment: SnowmanGarment) -> CGSize {
        switch garment {
        case .hat: return CGSize(width: 37, height: 27)
        case .scarf: return CGSize(width: 33, height: 27)
        case .nose: return CGSize(width: 27, height: 12)
        case .leftArm, .rightArm: return CGSize(width: 25, height: 19)
        }
    }

    /// A garment that is off the snowman: the same thing it is when worn, in a picture of its own.
    /// The carrot is drawn whole, where on a face only the end of it shows.
    static func looseGarment(_ garment: SnowmanGarment, look: Int) -> CGImage? {
        let size = looseGarmentSize(garment)
        return drawPoints(width: size.width, height: size.height) { context in
            switch garment {
            case .hat:
                // Each hat sits at its own height on a head; here they all stand on the ground.
                let base = snowmanHatBase[abs(look) % snowmanVariants]
                context.translateBy(x: -25.5, y: 2 - base)
                paint(hatShapes(variant: look), in: context, outline: 2)
            case .scarf:
                context.translateBy(x: -27.5, y: -55.5)
                paint(scarfShapes(look: look), in: context, outline: 2)
            case .nose:
                paint([
                    // A tuft of green at the thick end.
                    Shape(path: polygon([(4.5, 6), (2, 9.4), (5.4, 7.4)]), fill: color(0.36, 0.62, 0.26)),
                    Shape(path: polygon([(4.5, 6), (2, 2.6), (5.4, 4.6)]), fill: color(0.36, 0.62, 0.26)),
                    Shape(path: polygon([(5, 9), (5, 3), (24.5, 5.6)]), fill: carrot),
                ], in: context, outline: 1.8)
            case .leftArm:
                context.translateBy(x: -5.5, y: -59)
                paint(leftArmShapes, in: context, outline: 2)
            case .rightArm:
                // The same stick, lying the other way.
                context.translateBy(x: 30.5, y: -59)
                context.scaleBy(x: -1, y: 1)
                paint(leftArmShapes, in: context, outline: 2)
            }
        }
    }

    /// - Parameters:
    ///   - hat: False leaves the hat off, for when it is drawn as a layer of its own.
    ///   - dressed: False leaves off the scarf, the carrot and the left arm too, which the
    ///     snowmen on the desktop wear as layers of their own, so that each can come off.
    static func snowman(variant: Int, raisedArm: Bool = true, hat: Bool = true, dressed: Bool = true) -> CGImage? {
        drawPoints(width: snowmanSize.width, height: snowmanSize.height) { context in
            let snow = color(0.985, 0.99, 1)
            let shade = color(0.80, 0.87, 0.96)
            let coal = color(0.14, 0.15, 0.19)

            // A soft shadow to stand on.
            context.setFillColor(color(0.25, 0.32, 0.45, 0.2))
            context.addPath(ellipse(44, 7, 62, 9))
            context.fillPath()

            var shapes: [Shape] = dressed ? leftArmShapes : []
            if raisedArm {
                shapes.append(Shape(path: stroke([(61, 62), (78, 76)], width: 2.4), fill: twig))  // right arm, raised
                shapes.append(Shape(path: stroke([(73, 72), (80, 68)], width: 1.8), fill: twig))
            }
            shapes.append(Shape(path: circle(44, 31, 25), fill: snow))                  // base
            shapes.append(Shape(path: circle(44, 62, 18.5), fill: snow))                // middle
            shapes.append(Shape(path: circle(44, 87, 13.5), fill: snow))                // head
            // Everything from here on lies over the balls, and is drawn again after they are shaded.
            let underneath = shapes.count

            if dressed { shapes.append(contentsOf: scarfShapes(look: variant)) }
            if hat { shapes.append(contentsOf: hatShapes(variant: variant)) }
            paint(shapes, in: context, outline: 2)

            // Shading on the lower left of each ball, so they read as round.
            for (x, y, radius) in [(44.0, 31.0, 25.0), (44.0, 62.0, 18.5), (44.0, 87.0, 13.5)] as [(CGFloat, CGFloat, CGFloat)] {
                context.saveGState()
                context.addPath(circle(x, y, radius))
                context.clip()
                if let gradient = CGGradient(
                    colorsSpace: colorSpace,
                    colors: [color(0.80, 0.87, 0.96, 0), color(0.80, 0.87, 0.96, 0), shade] as CFArray,
                    locations: [0, 0.62, 1]
                ) {
                    context.drawRadialGradient(
                        gradient,
                        startCenter: CGPoint(x: x + radius * 0.3, y: y + radius * 0.3), startRadius: 0,
                        endCenter: CGPoint(x: x, y: y), endRadius: radius * 1.15,
                        options: []
                    )
                }
                context.restoreGState()
            }
            // The scarf and hat were shaded over where they overlap a ball; redraw them clean.
            for shape in shapes.dropFirst(underneath) {
                context.addPath(shape.path)
                context.setFillColor(shape.fill)
                context.fillPath()
            }

            // Face and buttons.
            context.setFillColor(coal)
            for (x, y, radius) in [
                (39.5, 90.0, 1.7), (48.5, 90.0, 1.7),                                   // eyes
                (38.5, 83.4, 1.0), (41.0, 81.8, 1.0), (44.0, 81.2, 1.0), (47.0, 81.8, 1.0), (49.5, 83.4, 1.0), // smile
                (44.0, 67.0, 1.9), (44.0, 60.0, 1.9), (44.0, 53.0, 1.9),                // buttons
            ] as [(CGFloat, CGFloat, CGFloat)] {
                context.addPath(circle(x, y, radius))
            }
            context.fillPath()
            guard dressed else { return }
            context.setFillColor(noseShape.fill)
            context.addPath(noseShape.path)
            context.fillPath()
        }
    }

    // MARK: - Penguin

    /// The size of a penguin picture, in points, and where its feet are in it.
    static let penguinSize = CGSize(width: 46, height: 64)
    static let penguinFeet = CGPoint(x: 23, y: 4)
    /// Where snow settles on each penguin's head, in its picture: the middle of the top of its
    /// head, or of whatever it wears there, and how wide the snow lies.
    static let penguinHeadTops: [(x: CGFloat, y: CGFloat, width: CGFloat)] = [
        (24, 54.4, 15), (24, 54.4, 15), (24, 60.6, 8), (24, 56.4, 14),
    ]
    /// Where each flipper joins the body, in the picture's own points. A flipper turns about this spot.
    static let penguinShoulders = [CGPoint(x: 10, y: 33), CGPoint(x: 36.5, y: 33)]
    static let penguinFlipperSize = CGSize(width: 11, height: 22)
    static let penguinVariants = 4
    static let penguinCoat = color(0.15, 0.19, 0.28)

    static let penguinShadowSize = CGSize(width: 36, height: 8)

    /// The soft shadow a penguin stands on. Drawn on its own, so it stays on the ground whatever
    /// the penguin does.
    static func penguinShadow() -> CGImage? {
        drawPoints(width: penguinShadowSize.width, height: penguinShadowSize.height) { context in
            context.setFillColor(color(0.25, 0.32, 0.45, 0.22))
            context.addPath(ellipse(18, 4, 34, 6))
            context.fillPath()
        }
    }

    /// A plump penguin, turned a little to the right, without its flippers: those are drawn on
    /// their own so they can flap. Each variant is dressed differently for the cold.
    static func penguin(variant: Int) -> CGImage? {
        drawPoints(width: penguinSize.width, height: penguinSize.height) { context in
            let front = color(0.99, 0.99, 0.975)
            let orange = color(0.98, 0.62, 0.15)
            let wool = [color(0.83, 0.18, 0.20), color(0.10, 0.58, 0.60), color(0.52, 0.32, 0.74)]

            // Head and body are one outline: a penguin has no neck to speak of.
            let outline = CGMutablePath()
            outline.move(to: CGPoint(x: 23, y: 5))
            outline.addCurve(to: CGPoint(x: 8, y: 24), control1: CGPoint(x: 12.5, y: 5), control2: CGPoint(x: 7.5, y: 13))
            outline.addCurve(to: CGPoint(x: 13, y: 43), control1: CGPoint(x: 8.5, y: 32), control2: CGPoint(x: 12, y: 37))
            outline.addCurve(to: CGPoint(x: 24, y: 55), control1: CGPoint(x: 13, y: 50.5), control2: CGPoint(x: 18, y: 55))
            outline.addCurve(to: CGPoint(x: 35, y: 43), control1: CGPoint(x: 30, y: 55), control2: CGPoint(x: 35, y: 50.5))
            outline.addCurve(to: CGPoint(x: 38.5, y: 24), control1: CGPoint(x: 36.5, y: 37), control2: CGPoint(x: 38.5, y: 31))
            outline.addCurve(to: CGPoint(x: 23, y: 5), control1: CGPoint(x: 39, y: 13), control2: CGPoint(x: 34, y: 5))
            outline.closeSubpath()

            var figure = [
                Shape(path: ellipse(16.5, 4.8, 11.5, 5.4), fill: orange),               // feet
                Shape(path: ellipse(30, 4.8, 11.5, 5.4), fill: orange),
                Shape(path: outline, fill: penguinCoat),
            ]
            if abs(variant) % penguinVariants == 3 {
                // The earmuff on the far side of its head, which only peeps out from behind it.
                figure.insert(Shape(path: circle(35.6, 45, 3.4), fill: wool[2]), at: 0)
            }
            paint(figure, in: context, outline: 2)

            // Inside the outline: a little light on the back, then the white front and face.
            let belly = ellipse(25.5, 21, 22, 31)
            context.saveGState()
            context.addPath(outline)
            context.clip()
            if let sheen = CGGradient(
                colorsSpace: colorSpace,
                colors: [color(0.38, 0.45, 0.58, 0.9), color(0.38, 0.45, 0.58, 0)] as CFArray,
                locations: [0, 1]
            ) {
                let middle = CGPoint(x: 13, y: 40)
                context.drawRadialGradient(sheen, startCenter: middle, startRadius: 0, endCenter: middle, endRadius: 15, options: [])
            }
            context.setFillColor(front)
            context.addPath(belly)
            context.addPath(ellipse(27, 43.2, 15.5, 13.5))
            context.fillPath()
            // And a cool shade low on the belly, so it reads as round.
            context.addPath(belly)
            context.clip()
            if let shade = CGGradient(
                colorsSpace: colorSpace,
                colors: [color(0.70, 0.79, 0.92, 0.6), color(0.70, 0.79, 0.92, 0)] as CFArray,
                locations: [0, 1]
            ) {
                context.drawLinearGradient(shade, start: CGPoint(x: 0, y: 5), end: CGPoint(x: 0, y: 18), options: [])
            }
            context.restoreGState()

            // Dressed for the cold.
            var clothes: [Shape] = []
            switch abs(variant) % penguinVariants {
            case 1: // a scarf, with one end hanging down
                clothes.append(Shape(path: roundedRect(11.5, 33.5, 25.5, 5.2, 2.6), fill: wool[0]))
                clothes.append(Shape(path: roundedRect(27.5, 22.5, 5.2, 13, 2.2), fill: wool[0]))
            case 2: // a woolly hat with a bobble
                let cap = CGMutablePath()
                cap.move(to: CGPoint(x: 14.5, y: 49.5))
                cap.addQuadCurve(to: CGPoint(x: 33.5, y: 49.5), control: CGPoint(x: 24, y: 66))
                cap.closeSubpath()
                clothes.append(Shape(path: cap, fill: wool[1]))
                clothes.append(Shape(path: roundedRect(13.5, 47.8, 21, 4.2, 2.1), fill: front))
                clothes.append(Shape(path: circle(24, 58.6, 2.9), fill: front))
            case 3: // earmuffs
                let band = CGMutablePath()
                band.move(to: CGPoint(x: 13.2, y: 45))
                band.addQuadCurve(to: CGPoint(x: 35, y: 45), control: CGPoint(x: 24, y: 68))
                clothes.append(Shape(
                    path: band.copy(strokingWithWidth: 1.8, lineCap: .round, lineJoin: .round, miterLimit: 2),
                    fill: color(0.30, 0.20, 0.44)
                ))
                clothes.append(Shape(path: circle(13.2, 45, 3.7), fill: wool[2]))
            default:
                break
            }
            if !clothes.isEmpty { paint(clothes, in: context, outline: 1.3) }

            // Face: eyes with a glint, rosy cheeks, and a beak.
            context.setFillColor(color(0.10, 0.11, 0.15))
            context.addPath(circle(24.3, 45.4, 1.75))
            context.addPath(circle(31.3, 45.2, 1.75))
            context.fillPath()
            context.setFillColor(color(1, 1, 1))
            context.addPath(circle(24.85, 46.0, 0.6))
            context.addPath(circle(31.85, 45.8, 0.6))
            context.fillPath()
            context.setFillColor(color(1, 0.58, 0.60, 0.5))
            context.addPath(circle(21.8, 41.6, 1.9))
            context.addPath(circle(33.2, 41.4, 1.7))
            context.fillPath()
            context.setFillColor(orange)
            context.addPath(polygon([(26.3, 43.4), (35.8, 41.4), (26.6, 39.6)]))
            context.fillPath()
            context.setFillColor(color(0.90, 0.47, 0.10))
            context.addPath(polygon([(26.6, 40.7), (33, 40.9), (27, 38.9)]))
            context.fillPath()
        }
    }

    /// One flipper, hanging straight down from the shoulder at the top of the picture.
    static func penguinFlipper() -> CGImage? {
        drawPoints(width: penguinFlipperSize.width, height: penguinFlipperSize.height) { context in
            let flipper = CGMutablePath()
            flipper.move(to: CGPoint(x: 5.5, y: 20.5))
            flipper.addCurve(to: CGPoint(x: 5.5, y: 1.5), control1: CGPoint(x: 11.5, y: 16), control2: CGPoint(x: 9.5, y: 3.5))
            flipper.addCurve(to: CGPoint(x: 5.5, y: 20.5), control1: CGPoint(x: 1.5, y: 3.5), control2: CGPoint(x: -0.5, y: 16))
            flipper.closeSubpath()
            paint([Shape(path: flipper, fill: penguinCoat)], in: context, outline: 1.8)
        }
    }

    /// The size of the sleigh picture, in points. It faces right.
    static let sleighSize = CGSize(width: 200, height: 70)

    /// A sleigh drawn by two reindeer, with a rider and a sack of parcels.
    static func sleigh() -> CGImage? {
        drawPoints(width: sleighSize.width, height: sleighSize.height) { context in
            let red = color(0.80, 0.15, 0.17)
            let gold = color(0.93, 0.72, 0.22)
            let hide = color(0.56, 0.37, 0.21)
            let darkHide = color(0.38, 0.24, 0.14)
            let fur = color(0.98, 0.98, 0.98)

            var shapes: [Shape] = []

            // Reins from the sleigh to the lead reindeer.
            shapes.append(Shape(path: stroke([(58, 36), (112, 38), (160, 40)], width: 1.2), fill: darkHide))

            // Two reindeer in a gallop.
            for offset: CGFloat in [0, 48] {
                let x = 100 + offset
                shapes.append(Shape(path: stroke([(x - 9, 30), (x - 16, 17)], width: 2.2), fill: darkHide))   // hind leg back
                shapes.append(Shape(path: stroke([(x - 7, 30), (x - 6, 16)], width: 2.2), fill: darkHide))    // hind leg
                shapes.append(Shape(path: stroke([(x + 9, 30), (x + 11, 16)], width: 2.2), fill: darkHide))   // fore leg
                shapes.append(Shape(path: stroke([(x + 11, 31), (x + 22, 20)], width: 2.2), fill: darkHide))  // fore leg forward
                shapes.append(Shape(path: ellipse(x, 34, 28, 12.5), fill: hide))                              // body
                shapes.append(Shape(path: stroke([(x + 10, 37), (x + 18, 48)], width: 6), fill: hide))        // neck
                shapes.append(Shape(path: ellipse(x + 22, 50, 11.5, 7.5), fill: hide))                        // head
                shapes.append(Shape(path: circle(x - 14, 37, 2.6), fill: fur))                                // tail
                shapes.append(Shape(path: stroke([(x + 19, 53), (x + 16, 62), (x + 12, 65)], width: 1.4), fill: darkHide)) // antlers
                shapes.append(Shape(path: stroke([(x + 16, 60), (x + 20, 65)], width: 1.4), fill: darkHide))
                shapes.append(Shape(path: stroke([(x + 21, 53), (x + 22, 61), (x + 26, 65)], width: 1.4), fill: darkHide))
                shapes.append(Shape(path: circle(x + 27.3, 49.4, 1.2), fill: darkHide))                       // nose
            }

            // The sleigh: a curved body on a golden runner.
            let body = CGMutablePath()
            body.move(to: CGPoint(x: 8, y: 30))
            body.addQuadCurve(to: CGPoint(x: 14, y: 20), control: CGPoint(x: 6, y: 21))
            body.addLine(to: CGPoint(x: 50, y: 20))
            body.addQuadCurve(to: CGPoint(x: 62, y: 38), control: CGPoint(x: 62, y: 21))
            body.addQuadCurve(to: CGPoint(x: 52, y: 30), control: CGPoint(x: 56, y: 31))
            body.addLine(to: CGPoint(x: 22, y: 30))
            body.addQuadCurve(to: CGPoint(x: 12, y: 44), control: CGPoint(x: 15, y: 32))
            body.addQuadCurve(to: CGPoint(x: 8, y: 30), control: CGPoint(x: 7, y: 38))
            body.closeSubpath()

            let runner = CGMutablePath()
            runner.move(to: CGPoint(x: 6, y: 12))
            runner.addLine(to: CGPoint(x: 54, y: 12))
            runner.addQuadCurve(to: CGPoint(x: 66, y: 22), control: CGPoint(x: 65, y: 12))
            let runnerShape = runner.copy(strokingWithWidth: 2.4, lineCap: .round, lineJoin: .round, miterLimit: 2)

            shapes.append(Shape(path: circle(22, 38, 9.5), fill: color(0.62, 0.44, 0.24)))                    // sack
            shapes.append(Shape(path: roundedRect(27, 40, 7, 7, 1), fill: color(0.20, 0.55, 0.42)))           // a parcel
            shapes.append(Shape(path: stroke([(18, 20), (18, 13)], width: 2), fill: gold))                    // runner struts
            shapes.append(Shape(path: stroke([(44, 20), (44, 13)], width: 2), fill: gold))
            shapes.append(Shape(path: runnerShape, fill: gold))
            shapes.append(Shape(path: ellipse(41, 38, 15, 17), fill: red))                                    // rider's coat
            shapes.append(Shape(path: body, fill: red))
            shapes.append(Shape(path: circle(43, 50, 5.4), fill: color(0.98, 0.84, 0.72)))                    // face
            shapes.append(Shape(path: ellipse(44.5, 46.5, 8, 5.5), fill: fur))                                // beard
            let hat = CGMutablePath()
            hat.move(to: CGPoint(x: 38, y: 53))
            hat.addQuadCurve(to: CGPoint(x: 31, y: 58), control: CGPoint(x: 39, y: 63))
            hat.addQuadCurve(to: CGPoint(x: 48.5, y: 53), control: CGPoint(x: 45, y: 62))
            hat.closeSubpath()
            shapes.append(Shape(path: hat, fill: red))
            shapes.append(Shape(path: roundedRect(37.5, 52, 11.5, 2.8, 1.4), fill: fur))                      // hat trim
            shapes.append(Shape(path: circle(31, 58, 2.3), fill: fur))                                        // bobble

            paint(shapes, in: context, outline: 2.2)
        }
    }

    /// Every picture with a name, for looking them over during development.
    static func catalogue() -> [(name: String, image: CGImage?)] {
        var all: [(String, CGImage?)] = [
            ("snow-dot", snowDot()), ("rain-streak", rainStreak()), ("ripple", ripple()),
            ("firefly", fireflyGlow()), ("rainbow", rainbow()), ("snowball", snowball()),
            ("splat", splat()), ("snowplough", snowplough()), ("sleigh", sleigh()),
            ("meteor", meteor()), ("spark", spark()), ("twinkle", twinkle()),
            ("snowball-marks", snowballMarks()), ("snowman-arm", snowmanArm()),
            ("snowman-no-arm", snowman(variant: 0, raisedArm: false)),
            ("hailstone", hailstone()), ("hail-streak", hailStreak()),
            ("droplet", droplet()), ("puddle", puddle()), ("puddle-frozen", puddle(frozen: true)),
            ("powder", powder()), ("snow-cap", snowCap()),
            ("swallow", swallow()), ("fog-bank", fogBank(seed: 11)), ("aurora-green", auroraCurtain(seed: 3, hue: .green)),
            ("aurora-violet", auroraCurtain(seed: 34, hue: .violet)),
        ]
        for variant in 0..<snowmanVariants {
            all.append(("snowman-hat-\(variant)", snowmanHat(variant: variant)))
            all.append(("snowman-bare-\(variant)", snowman(variant: variant, raisedArm: false, hat: false)))
            all.append(("snowman-scarf-\(variant)", snowmanScarf(look: variant)))
            all.append(("loose-hat-\(variant)", looseGarment(.hat, look: variant)))
            all.append(("loose-scarf-\(variant)", looseGarment(.scarf, look: variant)))
            all.append(("snowman-slush-\(variant)", snowmanSlush(variant: variant)))
        }
        for (index, image) in leaves().enumerated() { all.append(("leaf-\(index)", image)) }
        for (index, image) in petals().enumerated() { all.append(("petal-\(index)", image)) }
        for variant in 0..<snowmanVariants { all.append(("snowman-\(variant)", snowman(variant: variant))) }
        all.append(("snowman-undressed", snowman(variant: 0, raisedArm: false, hat: false, dressed: false)))
        all.append(("snowman-nose", snowmanNose()))
        all.append(("snowman-left-arm", snowmanLeftArm()))
        all.append(("snowman-slush-bare", snowmanSlush(scarf: nil, nose: false)))
        all.append(("loose-nose", looseGarment(.nose, look: 0)))
        all.append(("loose-left-arm", looseGarment(.leftArm, look: 0)))
        all.append(("loose-right-arm", looseGarment(.rightArm, look: 0)))
        for variant in 0..<penguinVariants { all.append(("penguin-\(variant)", penguin(variant: variant))) }
        all.append(("penguin-flipper", penguinFlipper()))
        all.append(("penguin-shadow", penguinShadow()))
        all.append(contentsOf: colonyCatalogue())
        all.append(contentsOf: animalCatalogue())
        all.append(contentsOf: occasionCatalogue() + iglooCatalogue() + gamesCatalogue() + flyByCatalogue())
        all.append(contentsOf: cloudCatalogue())
        all.append(contentsOf: glassCatalogue())
        all.append(contentsOf: birdCatalogue())
        all.append(contentsOf: foxCatalogue())
        all.append(contentsOf: duckCatalogue())
        all.append(contentsOf: gardenCatalogue())
        all.append(contentsOf: airToyCatalogue())
        return all
    }
}
