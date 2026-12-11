import AppKit
import SnowCore

// Pictures for the things that fly past: wild geese, a kite that has got away, a hot-air
// balloon and a comet. The sleigh is with the winter pictures.

extension Artwork {
    static let gooseSize = CGSize(width: 42, height: 28)

    /// A wild goose flying to the right, with its wings up or down.
    static func goose(wingsUp: Bool) -> CGImage? {
        drawPoints(width: gooseSize.width, height: gooseSize.height) { context in
            let dark = color(0.16, 0.15, 0.15)
            let body = color(0.55, 0.47, 0.38)
            let pale = color(0.86, 0.82, 0.74)
            let wing = color(0.36, 0.30, 0.25)

            // A wing: broad where it joins the back, swept back to a point, its front edge bowed.
            func wingPath(tip: CGPoint, root: CGFloat, spread: CGFloat) -> CGPath {
                let path = CGMutablePath()
                let away: CGFloat = tip.y > 14 ? 1 : -1
                path.move(to: CGPoint(x: root - spread, y: 14))
                path.addQuadCurve(to: tip, control: CGPoint(x: root - spread - 1.5, y: 14 + (tip.y - 14) * 0.45))
                path.addQuadCurve(
                    to: CGPoint(x: root + spread, y: 14),
                    control: CGPoint(x: root + spread + 2.5, y: tip.y - away * 5)
                )
                path.closeSubpath()
                return path
            }
            // The far wing, a little behind the near one and darker.
            let nearTip = wingsUp ? CGPoint(x: 13, y: 27) : CGPoint(x: 14.5, y: 1.5)
            context.addPath(wingPath(tip: CGPoint(x: nearTip.x - 2.5, y: wingsUp ? 24.5 : 4), root: 20, spread: 4.4))
            context.setFillColor(color(0.24, 0.20, 0.17))
            context.fillPath()

            // Tail, dark with a white band across its root.
            context.move(to: CGPoint(x: 10, y: 15.5))
            context.addLine(to: CGPoint(x: 2, y: 15))
            context.addLine(to: CGPoint(x: 10, y: 12))
            context.closePath()
            context.setFillColor(dark)
            context.fillPath()
            // The body, paler underneath.
            let hull = CGRect(x: 8, y: 9.6, width: 20, height: 8.6)
            context.saveGState()
            context.addEllipse(in: hull)
            context.clip()
            context.setFillColor(body)
            context.fill(hull)
            context.setFillColor(pale)
            context.fillEllipse(in: CGRect(x: 7, y: 6.6, width: 19, height: 7))
            context.setFillColor(pale)
            context.fill(CGRect(x: 8, y: 9.6, width: 3.4, height: 8.6))
            context.restoreGState()

            // Neck stretched out ahead, and the head with its white chin.
            context.setStrokeColor(dark)
            context.setLineWidth(3)
            context.setLineCap(.round)
            context.move(to: CGPoint(x: 26.5, y: 14.4))
            context.addQuadCurve(to: CGPoint(x: 36.4, y: 16.2), control: CGPoint(x: 31, y: 14.6))
            context.strokePath()
            context.setFillColor(dark)
            context.fillEllipse(in: CGRect(x: 34.6, y: 14.3, width: 5.4, height: 3.9))
            context.move(to: CGPoint(x: 39.4, y: 16.9))
            context.addLine(to: CGPoint(x: 41.6, y: 15.9))
            context.addLine(to: CGPoint(x: 39.4, y: 15.2))
            context.closePath()
            context.fillPath()
            context.setFillColor(color(0.96, 0.96, 0.94))
            context.fillEllipse(in: CGRect(x: 35.1, y: 14.4, width: 2.3, height: 1.9))

            // The near wing over everything.
            context.addPath(wingPath(tip: nearTip, root: 18.5, spread: 5.5))
            context.setFillColor(wing)
            context.fillPath()
            context.addPath(wingPath(tip: nearTip, root: 18.5, spread: 5.5))
            context.setStrokeColor(color(0.20, 0.17, 0.14, 0.7))
            context.setLineWidth(0.5)
            context.strokePath()
        }
    }

    static let runawayKiteSize = CGSize(width: 60, height: 116)
    /// The middle of the kite itself, which it rocks about.
    static let runawayKiteHeart = CGPoint(x: 30, y: 80)

    /// Where the string is tied to it: where its two spars cross.
    static let kiteBridle = CGPoint(x: 30, y: 84)

    /// A diamond kite with a tail of bows and a length of broken string, flying to the right.
    static func runawayKite() -> CGImage? { kite(brokenString: true) }

    /// The same kite, whole, for the end of a string that is still held.
    static func heldKite() -> CGImage? { kite(brokenString: false) }

    private static func kite(brokenString: Bool) -> CGImage? {
        drawPoints(width: runawayKiteSize.width, height: runawayKiteSize.height) { context in
            let top = CGPoint(x: 30, y: 113)
            let right = CGPoint(x: 53, y: 84)
            let bottom = CGPoint(x: 30, y: 48)
            let left = CGPoint(x: 7, y: 84)
            let centre = CGPoint(x: 30, y: 84)

            // The tail first, so the kite covers where it is tied on.
            let tail = CGMutablePath()
            tail.move(to: bottom)
            tail.addCurve(to: CGPoint(x: 20, y: 4), control1: CGPoint(x: 44, y: 34), control2: CGPoint(x: 8, y: 22))
            context.addPath(tail)
            context.setStrokeColor(color(0.36, 0.30, 0.26))
            context.setLineWidth(0.9)
            context.strokePath()
            let bows: [(CGPoint, (CGFloat, CGFloat, CGFloat))] = [
                (CGPoint(x: 35, y: 37), (0.20, 0.52, 0.86)), (CGPoint(x: 25.5, y: 24), (0.95, 0.74, 0.20)),
                (CGPoint(x: 19, y: 11), (0.86, 0.26, 0.24)),
            ]
            for (spot, tint) in bows {
                context.setFillColor(color(tint.0, tint.1, tint.2))
                for side in [CGFloat(-1), 1] {
                    context.move(to: spot)
                    context.addLine(to: CGPoint(x: spot.x + side * 6, y: spot.y + 3.4))
                    context.addLine(to: CGPoint(x: spot.x + side * 6, y: spot.y - 3.4))
                    context.closePath()
                }
                context.fillPath()
            }
            if brokenString {
                // The string it broke from, trailing.
                context.move(to: centre)
                context.addCurve(to: CGPoint(x: 4, y: 40), control1: CGPoint(x: 22, y: 70), control2: CGPoint(x: 12, y: 60))
                context.setStrokeColor(color(0.92, 0.92, 0.88, 0.75))
                context.setLineWidth(0.6)
                context.strokePath()
            }

            // Four panels, two colours, set crosswise.
            let red = color(0.88, 0.25, 0.22)
            let yellow = color(0.98, 0.80, 0.24)
            for (corners, tint) in [
                ([top, right, centre], red), ([right, bottom, centre], yellow),
                ([bottom, left, centre], red), ([left, top, centre], yellow),
            ] as [([CGPoint], CGColor)] {
                context.move(to: corners[0])
                context.addLine(to: corners[1])
                context.addLine(to: corners[2])
                context.closePath()
                context.setFillColor(tint)
                context.fillPath()
            }
            // The light comes from the upper left: the right-hand side is in a little shade.
            context.move(to: top)
            context.addLine(to: right)
            context.addLine(to: bottom)
            context.closePath()
            context.setFillColor(color(0, 0, 0, 0.12))
            context.fillPath()
            // The spars, and the edge.
            context.setStrokeColor(color(0.42, 0.26, 0.14))
            context.setLineWidth(0.8)
            context.move(to: top)
            context.addLine(to: bottom)
            context.move(to: left)
            context.addLine(to: right)
            context.strokePath()
            context.move(to: top)
            context.addLine(to: right)
            context.addLine(to: bottom)
            context.addLine(to: left)
            context.closePath()
            context.setStrokeColor(color(0.50, 0.14, 0.12))
            context.setLineWidth(0.8)
            context.setLineJoin(.round)
            context.strokePath()
        }
    }

    static let hotAirBalloonSize = CGSize(width: 76, height: 108)

    private static func balloonEnvelope() -> CGPath {
        let path = CGMutablePath()
        // From the left of its mouth, up and round the crown, and down to the right of its mouth.
        path.move(to: CGPoint(x: 32, y: 34))
        path.addCurve(to: CGPoint(x: 4, y: 74), control1: CGPoint(x: 22, y: 44), control2: CGPoint(x: 4, y: 56))
        path.addCurve(to: CGPoint(x: 38, y: 106), control1: CGPoint(x: 4, y: 93), control2: CGPoint(x: 19, y: 106))
        path.addCurve(to: CGPoint(x: 72, y: 74), control1: CGPoint(x: 57, y: 106), control2: CGPoint(x: 72, y: 93))
        path.addCurve(to: CGPoint(x: 44, y: 34), control1: CGPoint(x: 72, y: 56), control2: CGPoint(x: 54, y: 44))
        path.closeSubpath()
        return path
    }

    /// A hot-air balloon: a striped envelope, and a wicker basket hanging under it.
    static func hotAirBalloon() -> CGImage? {
        drawPoints(width: hotAirBalloonSize.width, height: hotAirBalloonSize.height) { context in
            let envelope = balloonEnvelope()
            // The ropes down to the basket.
            context.setStrokeColor(color(0.36, 0.28, 0.22))
            context.setLineWidth(0.6)
            for (from, to) in [(CGPoint(x: 32.5, y: 34), CGPoint(x: 31.5, y: 16)), (CGPoint(x: 43.5, y: 34), CGPoint(x: 44.5, y: 16))] {
                context.move(to: from)
                context.addLine(to: to)
            }
            context.strokePath()

            context.saveGState()
            context.addPath(envelope)
            context.clip()
            // The gores: bands that run from crown to mouth, seen round the curve of the envelope.
            let tints = [color(0.84, 0.22, 0.20), color(0.96, 0.58, 0.18), color(0.99, 0.86, 0.36), color(0.99, 0.95, 0.80)]
            for (index, half) in [CGFloat(40), 27, 16.5, 6].enumerated() {
                context.setFillColor(tints[index])
                context.fillEllipse(in: CGRect(x: 38 - half, y: -30, width: half * 2, height: 140))
            }
            // A band round the widest part.
            context.setFillColor(color(0.20, 0.36, 0.62, 0.9))
            context.fill(CGRect(x: 0, y: 70, width: 76, height: 5.5))
            // Round, so lit on one side and in shade on the other.
            if let shade = CGGradient(
                colorsSpace: colorSpace,
                colors: [color(1, 1, 1, 0.26), color(1, 1, 1, 0), color(0, 0, 0, 0.26)] as CFArray,
                locations: [0, 0.42, 1]
            ) {
                context.drawLinearGradient(shade, start: CGPoint(x: 6, y: 96), end: CGPoint(x: 72, y: 58), options: [])
            }
            // The skirt at its mouth.
            context.setFillColor(color(0.30, 0.16, 0.14, 0.75))
            context.fill(CGRect(x: 0, y: 34, width: 76, height: 4))
            context.restoreGState()
            context.addPath(envelope)
            context.setStrokeColor(color(0.44, 0.14, 0.12, 0.9))
            context.setLineWidth(0.8)
            context.strokePath()

            // The basket.
            let basket = CGRect(x: 30.5, y: 4, width: 15, height: 12.5)
            let wicker = CGPath(roundedRect: basket, cornerWidth: 2, cornerHeight: 2, transform: nil)
            context.addPath(wicker)
            context.setFillColor(color(0.66, 0.46, 0.24))
            context.fillPath()
            context.saveGState()
            context.addPath(wicker)
            context.clip()
            context.setStrokeColor(color(0.44, 0.29, 0.14, 0.8))
            context.setLineWidth(0.5)
            for y in stride(from: basket.minY + 2.5, to: basket.maxY, by: 2.6) {
                context.move(to: CGPoint(x: basket.minX, y: y))
                context.addLine(to: CGPoint(x: basket.maxX, y: y))
            }
            context.strokePath()
            context.setFillColor(color(0.40, 0.25, 0.12))
            context.fill(CGRect(x: basket.minX, y: basket.maxY - 2.2, width: basket.width, height: 2.2))
            context.restoreGState()
            context.addPath(wicker)
            context.setStrokeColor(color(0.36, 0.22, 0.10))
            context.setLineWidth(0.6)
            context.strokePath()
        }
    }

    /// The burner alight: its flame under the mouth of the envelope, and the envelope lit from
    /// inside. The same size as the balloon, and laid over it.
    /// - Parameter atNight: After dark the whole envelope glows; by day only the flame shows.
    static func hotAirBalloonFlame(atNight: Bool) -> CGImage? {
        drawPoints(width: hotAirBalloonSize.width, height: hotAirBalloonSize.height) { context in
            if atNight {
                context.saveGState()
                context.addPath(balloonEnvelope())
                context.clip()
                context.translateBy(x: 38, y: 52)
                radialGlow(
                    context, radius: 56,
                    colors: [color(1.0, 0.86, 0.50, 0.74), color(1.0, 0.66, 0.26, 0.36), color(1.0, 0.5, 0.2, 0)],
                    locations: [0, 0.55, 1]
                )
                context.restoreGState()
            }
            context.saveGState()
            context.translateBy(x: 38, y: 27)
            radialGlow(
                context, radius: atNight ? 15 : 9,
                colors: [color(1.0, 0.92, 0.60, 0.95), color(1.0, 0.62, 0.20, 0.5), color(1.0, 0.5, 0.1, 0)],
                locations: [0, 0.45, 1]
            )
            context.restoreGState()
            // The flame itself: a tongue, blue at its root.
            let flame = CGMutablePath()
            flame.move(to: CGPoint(x: 35.6, y: 19.5))
            flame.addQuadCurve(to: CGPoint(x: 38, y: 34), control: CGPoint(x: 34, y: 27))
            flame.addQuadCurve(to: CGPoint(x: 40.4, y: 19.5), control: CGPoint(x: 42, y: 27))
            flame.closeSubpath()
            context.addPath(flame)
            context.setFillColor(color(1.0, 0.84, 0.36))
            context.fillPath()
            context.setFillColor(color(0.44, 0.66, 1.0, 0.9))
            context.fillEllipse(in: CGRect(x: 36.2, y: 18.6, width: 3.6, height: 3.4))
        }
    }

    static let cometSize = CGSize(width: 210, height: 50)
    /// Where its head is in its picture: the picture is carried by this point.
    static let cometHead = CGPoint(x: 188, y: 25)

    /// A comet, its head to the right and its tails streaming away to the left.
    static func comet() -> CGImage? {
        drawPoints(width: cometSize.width, height: cometSize.height) { context in
            let head = cometHead
            // The broad, pale tail of dust.
            // It wraps round the head, so that it has no end there to be seen.
            let dust = CGMutablePath()
            dust.move(to: CGPoint(x: head.x, y: head.y + 5))
            dust.addQuadCurve(to: CGPoint(x: 4, y: head.y + 9), control: CGPoint(x: 96, y: head.y + 13))
            dust.addQuadCurve(to: CGPoint(x: head.x, y: head.y - 5), control: CGPoint(x: 100, y: head.y - 4))
            dust.addArc(center: head, radius: 5, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: false)
            dust.closeSubpath()
            context.saveGState()
            context.addPath(dust)
            context.clip()
            if let fade = CGGradient(
                colorsSpace: colorSpace,
                colors: [color(0.90, 0.94, 1.0, 0), color(0.90, 0.94, 1.0, 0.16), color(0.97, 0.98, 1.0, 0.62)] as CFArray,
                locations: [0, 0.5, 1]
            ) {
                context.drawLinearGradient(fade, start: CGPoint(x: 4, y: 0), end: CGPoint(x: head.x, y: 0), options: [])
            }
            context.restoreGState()
            // The thin blue one, straighter, lying a little apart from it.
            let gas = CGMutablePath()
            gas.move(to: CGPoint(x: head.x - 2, y: head.y + 1.6))
            gas.addLine(to: CGPoint(x: 26, y: head.y - 12.5))
            gas.addLine(to: CGPoint(x: head.x - 2, y: head.y - 2.6))
            gas.closeSubpath()
            context.saveGState()
            context.addPath(gas)
            context.clip()
            if let fade = CGGradient(
                colorsSpace: colorSpace,
                colors: [color(0.50, 0.74, 1.0, 0), color(0.56, 0.78, 1.0, 0.7)] as CFArray,
                locations: [0, 1]
            ) {
                context.drawLinearGradient(fade, start: CGPoint(x: 26, y: 0), end: CGPoint(x: head.x, y: 0), options: [])
            }
            context.restoreGState()
            // The head: a glow, and the bright point at the heart of it.
            context.saveGState()
            context.translateBy(x: head.x, y: head.y)
            radialGlow(
                context, radius: 17,
                colors: [color(1, 1, 1, 0.95), color(0.80, 0.90, 1.0, 0.45), color(0.7, 0.85, 1.0, 0)],
                locations: [0, 0.34, 1]
            )
            context.restoreGState()
            context.setFillColor(color(1, 1, 1))
            context.fillEllipse(in: CGRect(x: head.x - 3.2, y: head.y - 3.2, width: 6.4, height: 6.4))
        }
    }

    static let paperBoatSize = CGSize(width: 24, height: 18)
    /// How far up its picture the water comes.
    static let paperBoatWaterline: CGFloat = 4

    /// A boat folded from a sheet of paper: a hull with a point at each end and a peak in the middle.
    static func paperBoat() -> CGImage? {
        drawPoints(width: paperBoatSize.width, height: paperBoatSize.height) { context in
            let paper = color(0.98, 0.98, 0.96)
            let shade = color(0.80, 0.84, 0.90)
            let edge = color(0.52, 0.58, 0.68)
            // The peak, behind the hull: lit on one side of its fold and shaded on the other.
            let top = CGPoint(x: 12, y: 17)
            for (corner, tint) in [(CGPoint(x: 6.5, y: 9), paper), (CGPoint(x: 17.5, y: 9), shade)] {
                context.move(to: top)
                context.addLine(to: corner)
                context.addLine(to: CGPoint(x: 12, y: 9))
                context.closePath()
                context.setFillColor(tint)
                context.fillPath()
            }
            context.move(to: CGPoint(x: 6.5, y: 9))
            context.addLine(to: top)
            context.addLine(to: CGPoint(x: 17.5, y: 9))
            context.move(to: top)
            context.addLine(to: CGPoint(x: 12, y: 9))
            context.setStrokeColor(edge)
            context.setLineWidth(0.5)
            context.setLineJoin(.round)
            context.strokePath()
            // The hull.
            let hull = CGMutablePath()
            hull.move(to: CGPoint(x: 1, y: 10))
            hull.addLine(to: CGPoint(x: 23, y: 10))
            hull.addLine(to: CGPoint(x: 17.5, y: 2))
            hull.addLine(to: CGPoint(x: 6.5, y: 2))
            hull.closeSubpath()
            context.addPath(hull)
            context.setFillColor(paper)
            context.fillPath()
            // The fold along it, and the far half in a little shade.
            context.move(to: CGPoint(x: 12, y: 10))
            context.addLine(to: CGPoint(x: 23, y: 10))
            context.addLine(to: CGPoint(x: 17.5, y: 2))
            context.addLine(to: CGPoint(x: 12, y: 2))
            context.closePath()
            context.setFillColor(color(0.80, 0.84, 0.90, 0.6))
            context.fillPath()
            context.addPath(hull)
            context.setStrokeColor(edge)
            context.setLineWidth(0.6)
            context.strokePath()
            // Where it sits in the water.
            context.setStrokeColor(color(1, 1, 1, 0.75))
            context.setLineWidth(0.8)
            context.setLineCap(.round)
            context.move(to: CGPoint(x: 4.5, y: paperBoatWaterline - 0.6))
            context.addLine(to: CGPoint(x: 19.5, y: paperBoatWaterline - 0.6))
            context.strokePath()
        }
    }

    static func flyByCatalogue() -> [(String, CGImage?)] {
        [
            ("goose-up", goose(wingsUp: true)), ("goose-down", goose(wingsUp: false)),
            ("runaway-kite", runawayKite()), ("hot-air-balloon", hotAirBalloon()),
            ("hot-air-balloon-flame-day", hotAirBalloonFlame(atNight: false)),
            ("hot-air-balloon-flame-night", hotAirBalloonFlame(atNight: true)),
            ("comet", comet()), ("held-kite", heldKite()), ("paper-boat", paperBoat()),
        ]
    }
}
