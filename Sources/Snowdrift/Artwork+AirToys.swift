import AppKit
import SnowCore

// Pictures for the things thrown and blown: a paper plane, soap bubbles, dandelion seeds.
extension Artwork {
    /// The box a paper plane is drawn in, in points: nose to the right.
    static let paperPlaneSize = CGSize(width: 38, height: 17)
    /// The point of it that rests on whatever it lands on, as a share of that box.
    static let paperPlaneKeel = CGPoint(x: 0.42, y: 0.12)

    /// A paper dart seen from the side: the lit wing above, the fold of its keel below.
    static func paperPlane() -> CGImage? {
        drawPoints(width: paperPlaneSize.width, height: paperPlaneSize.height) { context in
            let nose = CGPoint(x: 37, y: 6.2)
            let edge = color(0.36, 0.43, 0.56, 0.9)
            context.setLineJoin(.round)
            context.setLineWidth(0.7)

            // The far wing, a sliver of it showing behind.
            context.beginPath()
            context.move(to: nose)
            context.addLine(to: CGPoint(x: 2.5, y: 12.2))
            context.addLine(to: CGPoint(x: 6, y: 8.2))
            context.closePath()
            context.setFillColor(color(0.78, 0.82, 0.90))
            context.setStrokeColor(edge)
            context.drawPath(using: .fillStroke)

            // The keel: the fold it is held by, in shade.
            context.beginPath()
            context.move(to: nose)
            context.addLine(to: CGPoint(x: 6.5, y: 7.6))
            context.addLine(to: CGPoint(x: 11, y: 1.2))
            context.closePath()
            context.setFillColor(color(0.84, 0.87, 0.93))
            context.drawPath(using: .fillStroke)

            // The near wing, lit.
            context.beginPath()
            context.move(to: nose)
            context.addLine(to: CGPoint(x: 1, y: 15.8))
            context.addLine(to: CGPoint(x: 6.5, y: 7.6))
            context.closePath()
            context.setFillColor(color(1, 1, 0.98))
            context.drawPath(using: .fillStroke)

            // The crease down the wing.
            context.setStrokeColor(color(0.55, 0.61, 0.72, 0.55))
            context.setLineWidth(0.45)
            context.move(to: nose)
            context.addLine(to: CGPoint(x: 3.4, y: 12.4))
            context.strokePath()
        }
    }

    /// The radius a soap bubble is drawn at, and the side of the square it is drawn in.
    static let bubbleDrawnRadius: CGFloat = 13
    static let bubbleSide: CGFloat = 30

    /// A soap bubble: next to nothing, with its colours running round the rim and the light
    /// caught on it twice.
    static func soapBubble() -> CGImage? {
        drawPoints(width: bubbleSide, height: bubbleSide) { context in
            let radius = bubbleDrawnRadius
            context.translateBy(x: bubbleSide / 2, y: bubbleSide / 2)
            // The film: all but clear in the middle, a little milky towards the rim.
            radialGlow(context, radius: radius,
                       colors: [color(0.86, 0.94, 1, 0.03), color(0.86, 0.94, 1, 0.07), color(0.80, 0.90, 1, 0.26)],
                       locations: [0, 0.7, 1])
            // The colours, each along its own part of the rim.
            context.setLineCap(.round)
            let bands: [(from: CGFloat, to: CGFloat, tint: CGColor)] = [
                (0.2, 1.9, color(1, 0.55, 0.82, 0.85)), (2.0, 3.9, color(0.45, 0.88, 1, 0.85)),
                (4.0, 5.2, color(0.75, 1, 0.62, 0.8)), (5.3, 6.4, color(1, 0.86, 0.5, 0.8)),
            ]
            for band in bands {
                context.setStrokeColor(band.tint)
                context.setLineWidth(1.15)
                context.addArc(center: .zero, radius: radius - 0.8, startAngle: band.from, endAngle: band.to, clockwise: false)
                context.strokePath()
            }
            // A dark hairline outside them, which is what shows over a white window.
            context.setStrokeColor(color(0.30, 0.40, 0.58, 0.5))
            context.setLineWidth(0.4)
            context.addArc(center: .zero, radius: radius - 0.2, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
            context.strokePath()
            // The window it reflects, top left, and its echo opposite.
            context.setStrokeColor(color(1, 1, 1, 0.95))
            context.setLineWidth(1.5)
            context.addArc(center: .zero, radius: radius - 3.6, startAngle: 1.95, endAngle: 2.75, clockwise: false)
            context.strokePath()
            context.setFillColor(color(1, 1, 1, 0.75))
            context.addPath(circle(radius * 0.42, -radius * 0.5, 0.9))
            context.fillPath()
        }
    }

    /// The same bubble frozen where it sat on the snow: white with frost, ferns of it
    /// spreading over the film.
    static func frozenBubble() -> CGImage? {
        drawPoints(width: bubbleSide, height: bubbleSide) { context in
            let radius = bubbleDrawnRadius
            context.translateBy(x: bubbleSide / 2, y: bubbleSide / 2)
            radialGlow(context, radius: radius,
                       colors: [color(0.93, 0.97, 1, 0.55), color(0.90, 0.95, 1, 0.7), color(0.82, 0.90, 1, 0.9)],
                       locations: [0, 0.7, 1])
            context.setStrokeColor(color(0.42, 0.55, 0.76, 0.8))
            context.setLineWidth(0.6)
            context.addArc(center: .zero, radius: radius - 0.3, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
            context.strokePath()
            // Frost ferns from the bottom, where it touched the snow, and one from the side.
            context.setLineCap(.round)
            let stems: [(from: CGPoint, angle: CGFloat, length: CGFloat)] = [
                (CGPoint(x: -2, y: -radius + 1.5), 1.75, 13), (CGPoint(x: 4, y: -radius + 2.2), 1.2, 10),
                (CGPoint(x: -7, y: -radius + 4), 2.2, 8), (CGPoint(x: radius - 2.5, y: -3), 2.7, 9),
            ]
            for stem in stems {
                context.setStrokeColor(color(1, 1, 1, 0.95))
                context.setLineWidth(0.75)
                let tip = CGPoint(x: stem.from.x + cos(stem.angle) * stem.length, y: stem.from.y + sin(stem.angle) * stem.length)
                context.move(to: stem.from)
                context.addLine(to: tip)
                context.strokePath()
                context.setLineWidth(0.5)
                for part in 1...4 {
                    let share = CGFloat(part) / 5
                    let root = CGPoint(x: stem.from.x + (tip.x - stem.from.x) * share, y: stem.from.y + (tip.y - stem.from.y) * share)
                    let reach = stem.length * 0.28 * (1.1 - share)
                    for side in [-1.0, 1.0] as [CGFloat] {
                        let angle = stem.angle + side * 0.9
                        context.move(to: root)
                        context.addLine(to: CGPoint(x: root.x + cos(angle) * reach, y: root.y + sin(angle) * reach))
                    }
                    context.strokePath()
                }
            }
            context.setStrokeColor(color(1, 1, 1, 0.9))
            context.setLineWidth(1.2)
            context.addArc(center: .zero, radius: radius - 3.6, startAngle: 1.95, endAngle: 2.6, clockwise: false)
            context.strokePath()
        }
    }

    /// What is left of a bubble for a moment when it goes: a ring of droplets.
    static func bubblePop() -> CGImage? {
        drawPoints(width: bubbleSide, height: bubbleSide) { context in
            context.translateBy(x: bubbleSide / 2, y: bubbleSide / 2)
            for index in 0..<9 {
                let angle = CGFloat(index) * 2 * .pi / 9 + 0.2
                let reach = bubbleDrawnRadius - (index % 2 == 0 ? 1.5 : 3.2)
                let spot = CGPoint(x: cos(angle) * reach, y: sin(angle) * reach)
                context.setFillColor(color(0.36, 0.50, 0.72, 0.5))
                context.addPath(circle(spot.x, spot.y, 1.15))
                context.fillPath()
                context.setFillColor(color(0.92, 0.97, 1, 0.95))
                context.addPath(circle(spot.x, spot.y, 0.75))
                context.fillPath()
            }
        }
    }

    /// The box a dandelion seed is drawn in, and where its seed, at the bottom of it, is.
    static let dandelionSeedSize = CGSize(width: 16, height: 21)
    static let dandelionSeedFoot = CGPoint(x: 0.5, y: 0.1)

    /// One seed of a dandelion clock: the seed itself, its stalk, and the parachute of down.
    static func dandelionSeed() -> CGImage? {
        drawPoints(width: dandelionSeedSize.width, height: dandelionSeedSize.height) { context in
            let top = CGPoint(x: 8, y: 11.5)
            context.setLineCap(.round)
            // The down: each hair twice, a grey one under a white, so that it shows on anything.
            let hairs = 11
            for pass in 0..<2 {
                context.setStrokeColor(pass == 0 ? color(0.42, 0.48, 0.60, 0.5) : color(1, 1, 1, 0.97))
                context.setLineWidth(pass == 0 ? 0.95 : 0.5)
                for index in 0..<hairs {
                    let angle = CGFloat.pi * (0.1 + 0.8 * CGFloat(index) / CGFloat(hairs - 1))
                    let reach: CGFloat = index % 2 == 0 ? 8.2 : 7
                    context.move(to: top)
                    context.addLine(to: CGPoint(x: top.x + cos(angle) * reach, y: top.y + sin(angle) * reach * 0.95))
                }
                context.strokePath()
            }
            // The stalk and the seed.
            context.setStrokeColor(color(0.60, 0.53, 0.42))
            context.setLineWidth(0.6)
            context.move(to: top)
            context.addLine(to: CGPoint(x: 8, y: 3.6))
            context.strokePath()
            context.setFillColor(color(0.44, 0.31, 0.18))
            context.addPath(ellipse(8, 2.4, 1.7, 3.6))
            context.fillPath()
        }
    }

    /// The pictures here, with names, for looking them over during development.
    static func airToyCatalogue() -> [(name: String, image: CGImage?)] {
        [
            ("toy-paper-plane", paperPlane()), ("toy-bubble", soapBubble()), ("toy-bubble-frozen", frozenBubble()),
            ("toy-bubble-pop", bubblePop()), ("toy-dandelion-seed", dandelionSeed()), ("toy-dandelion-clock", dandelionClock()),
        ]
    }

    /// The side of the square the head of a dandelion clock is drawn in.
    static let dandelionClockSide: CGFloat = 34

    /// The head of a dandelion clock, as it is for the moment before the breath takes it.
    static func dandelionClock() -> CGImage? {
        drawPoints(width: dandelionClockSide, height: dandelionClockSide) { context in
            context.translateBy(x: dandelionClockSide / 2, y: dandelionClockSide / 2)
            radialGlow(context, radius: 15,
                       colors: [color(1, 1, 1, 0.5), color(0.95, 0.97, 1, 0.3), color(0.9, 0.94, 1, 0)],
                       locations: [0, 0.75, 1])
            context.setLineCap(.round)
            for pass in 0..<2 {
                context.setStrokeColor(pass == 0 ? color(0.42, 0.48, 0.60, 0.38) : color(1, 1, 1, 0.9))
                context.setLineWidth(pass == 0 ? 0.8 : 0.42)
                for index in 0..<34 {
                    let angle = CGFloat(index) * 2 * .pi / 34
                    let reach: CGFloat = index % 3 == 0 ? 13.5 : (index % 3 == 1 ? 11.5 : 12.6)
                    context.move(to: CGPoint(x: cos(angle) * 2.2, y: sin(angle) * 2.2))
                    context.addLine(to: CGPoint(x: cos(angle) * reach, y: sin(angle) * reach))
                }
                context.strokePath()
            }
            context.setFillColor(color(0.50, 0.40, 0.26))
            context.addPath(circle(0, 0, 2.3))
            context.fillPath()
        }
    }
}
