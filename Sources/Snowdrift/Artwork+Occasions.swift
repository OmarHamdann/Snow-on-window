import AppKit
import SnowCore

// Pictures for the occasions: fireworks, a string of lanterns, and balloons.

extension Artwork {
    /// The colours a firework can burn.
    enum FireworkHue: CaseIterable {
        case gold, red, green, blue, violet, pink, white

        var tint: (CGFloat, CGFloat, CGFloat) {
            switch self {
            case .gold: return (1.0, 0.80, 0.38)
            case .red: return (1.0, 0.36, 0.32)
            case .green: return (0.46, 1.0, 0.56)
            case .blue: return (0.48, 0.74, 1.0)
            case .violet: return (0.80, 0.56, 1.0)
            case .pink: return (1.0, 0.56, 0.80)
            case .white: return (1.0, 0.96, 0.88)
            }
        }
    }

    /// How tall a spark is shown, in points. Its length varies with the kind of firework.
    static let fireworkSparkHeight: CGFloat = 6

    /// One spark of a firework: white-hot at its head, which is at the right-hand end, with a
    /// tail of its colour fading away behind it.
    static func fireworkSpark(_ hue: FireworkHue) -> CGImage? {
        let (red, green, blue) = hue.tint
        let width: CGFloat = 96
        let height: CGFloat = 20
        return draw(width: Int(width), height: Int(height)) { context in
            // The tail: a long thin wedge, see-through at its tip.
            let tail = CGMutablePath()
            tail.move(to: CGPoint(x: -width / 2, y: 0))
            tail.addLine(to: CGPoint(x: width / 2 - 12, y: 5.5))
            tail.addLine(to: CGPoint(x: width / 2 - 12, y: -5.5))
            tail.closeSubpath()
            context.saveGState()
            context.addPath(tail)
            context.clip()
            if let fade = CGGradient(
                colorsSpace: colorSpace,
                colors: [color(red, green, blue, 0), color(red, green, blue, 0.55), color(red, green, blue, 0.95)] as CFArray,
                locations: [0, 0.6, 1]
            ) {
                context.drawLinearGradient(
                    fade, start: CGPoint(x: -width / 2, y: 0), end: CGPoint(x: width / 2 - 10, y: 0), options: []
                )
            }
            context.restoreGState()
            // The head: a glow of the colour with a white core.
            context.translateBy(x: width / 2 - 10, y: 0)
            radialGlow(context, radius: 10,
                       colors: [color(red, green, blue, 0.9), color(red, green, blue, 0.35), color(red, green, blue, 0)],
                       locations: [0, 0.55, 1])
            radialGlow(context, radius: 5.5,
                       colors: [color(1, 1, 1, 1), color(1, 1, 1, 0.7), color(1, 1, 1, 0)],
                       locations: [0, 0.45, 1])
        }
    }

    /// The flash at the heart of a burst, in its colour.
    static func fireworkFlash(_ hue: FireworkHue) -> CGImage? {
        let (red, green, blue) = hue.tint
        return draw(pixels: 128) { context in
            radialGlow(context, radius: 64,
                       colors: [color(1, 1, 1, 0.85), color(red, green, blue, 0.5), color(red, green, blue, 0.14), color(red, green, blue, 0)],
                       locations: [0, 0.2, 0.6, 1])
        }
    }

    /// Developer aid: the pictures for the occasions, by name.
    static func occasionCatalogue() -> [(String, CGImage?)] {
        [
            ("firework-spark-gold", fireworkSpark(.gold)), ("firework-spark-blue", fireworkSpark(.blue)),
            ("firework-flash-red", fireworkFlash(.red)),
            ("lantern-ruby", lantern(.ruby, lit: false)), ("lantern-ruby-lit", lantern(.ruby, lit: true)),
            ("lantern-sapphire", lantern(.sapphire, lit: false)), ("lantern-sapphire-lit", lantern(.sapphire, lit: true)),
            ("lantern-emerald-lit", lantern(.emerald, lit: true)), ("lantern-amber-lit", lantern(.amber, lit: true)),
            ("lantern-glow", lanternGlow()),
            ("ornament-crescent", ornament(crescent: true)), ("ornament-star", ornament(crescent: false)),
            ("balloon-0", balloon(0)), ("balloon-2", balloon(2)), ("balloon-4", balloon(4)),
        ]
    }

    // MARK: - Lanterns

    /// The colours of glass a lantern can have.
    enum LanternGlass: CaseIterable {
        case ruby, sapphire, emerald, amber

        var tint: (CGFloat, CGFloat, CGFloat) {
            switch self {
            case .ruby: return (0.80, 0.16, 0.20)
            case .sapphire: return (0.16, 0.38, 0.80)
            case .emerald: return (0.10, 0.58, 0.42)
            case .amber: return (0.92, 0.58, 0.12)
            }
        }
    }

    static let lanternSize = CGSize(width: 22, height: 40)

    /// A lantern of brass and coloured glass, hanging by the ring at its top.
    /// - Parameter lit: Whether the candle inside is burning.
    static func lantern(_ glass: LanternGlass, lit: Bool) -> CGImage? {
        let (red, green, blue) = glass.tint
        let brass = color(0.80, 0.62, 0.26)
        let brassDark = color(0.50, 0.36, 0.12)
        return drawPoints(width: lanternSize.width, height: lanternSize.height) { context in
            // The ring it hangs by.
            context.setStrokeColor(brassDark)
            context.setLineWidth(1)
            context.strokeEllipse(in: CGRect(x: 9, y: 35.6, width: 4, height: 4))

            // The dome.
            let dome = CGMutablePath()
            dome.move(to: CGPoint(x: 4.5, y: 29.6))
            dome.addQuadCurve(to: CGPoint(x: 11, y: 36.2), control: CGPoint(x: 5.4, y: 35.4))
            dome.addQuadCurve(to: CGPoint(x: 17.5, y: 29.6), control: CGPoint(x: 16.6, y: 35.4))
            dome.closeSubpath()
            context.addPath(dome)
            context.setFillColor(brass)
            context.fillPath()
            context.addPath(dome)
            context.setLineWidth(0.6)
            context.strokePath()

            // The glass: widest a third of the way down, narrower at the foot.
            let body = CGMutablePath()
            body.move(to: CGPoint(x: 4.2, y: 28.6))
            body.addLine(to: CGPoint(x: 17.8, y: 28.6))
            body.addLine(to: CGPoint(x: 20, y: 20.5))
            body.addLine(to: CGPoint(x: 16, y: 8.2))
            body.addLine(to: CGPoint(x: 6, y: 8.2))
            body.addLine(to: CGPoint(x: 2, y: 20.5))
            body.closeSubpath()
            context.saveGState()
            context.addPath(body)
            context.clip()
            context.setFillColor(lit ? color(red, green, blue, 0.95) : color(red * 0.55, green * 0.55, blue * 0.6, 0.92))
            context.fill(CGRect(x: 0, y: 0, width: 22, height: 40))
            if lit {
                // The candle shows through the glass.
                context.translateBy(x: 11, y: 17.5)
                radialGlow(context, radius: 11,
                           colors: [color(1, 0.97, 0.78, 0.98), color(1, 0.86, 0.45, 0.75), color(1, 0.8, 0.4, 0)],
                           locations: [0, 0.4, 1])
            }
            context.restoreGState()

            // The frame: the outline, two ribs, and a band where it is widest.
            context.setStrokeColor(lit ? brass : brassDark)
            context.setLineWidth(0.9)
            context.setLineJoin(.round)
            context.addPath(body)
            context.strokePath()
            context.setLineWidth(0.7)
            for (top, middle, bottom) in [(8.4, 8.0, 9.2), (13.6, 14.0, 12.8)] as [(CGFloat, CGFloat, CGFloat)] {
                context.move(to: CGPoint(x: top, y: 28.6))
                context.addLine(to: CGPoint(x: middle, y: 20.5))
                context.addLine(to: CGPoint(x: bottom, y: 8.2))
            }
            context.move(to: CGPoint(x: 2, y: 20.5))
            context.addLine(to: CGPoint(x: 20, y: 20.5))
            context.strokePath()

            // A small diamond cut in the middle pane, above and below the band.
            context.setFillColor(lit ? color(1, 0.98, 0.82, 0.95) : color(red * 0.8, green * 0.8, blue * 0.85, 0.9))
            for y in [24.4, 14.6] as [CGFloat] {
                context.move(to: CGPoint(x: 11, y: y + 2))
                context.addLine(to: CGPoint(x: 12.3, y: y))
                context.addLine(to: CGPoint(x: 11, y: y - 2))
                context.addLine(to: CGPoint(x: 9.7, y: y))
                context.closePath()
            }
            context.fillPath()

            // The collar under the dome, the foot, and the drop below it.
            context.setFillColor(brassDark)
            context.fill(CGRect(x: 3.6, y: 28.2, width: 14.8, height: 1.7))
            context.fill(CGRect(x: 5.2, y: 6, width: 11.6, height: 2.4))
            context.setFillColor(brass)
            context.fill(CGRect(x: 7.4, y: 4.4, width: 7.2, height: 1.7))
            context.fillEllipse(in: CGRect(x: 9.6, y: 1.2, width: 2.8, height: 3.4))
        }
    }

    /// The light a lit lantern throws around itself.
    static func lanternGlow() -> CGImage? {
        draw(pixels: 128) { context in
            radialGlow(context, radius: 64,
                       colors: [color(1, 0.86, 0.5, 0.5), color(1, 0.8, 0.42, 0.18), color(1, 0.78, 0.4, 0)],
                       locations: [0, 0.45, 1])
        }
    }

    /// A five-pointed star about the origin.
    static func starPath(radius: CGFloat, at centre: CGPoint) -> CGPath {
        let path = CGMutablePath()
        for index in 0..<10 {
            let angle = CGFloat.pi / 2 + CGFloat(index) * .pi / 5
            let reach = index % 2 == 0 ? radius : radius * 0.42
            let point = CGPoint(x: centre.x + cos(angle) * reach, y: centre.y + sin(angle) * reach)
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }

    static let ornamentSize = CGSize(width: 16, height: 22)

    /// What hangs between the lanterns: a crescent moon with a star, or a star alone, each of
    /// gold on a short thread.
    static func ornament(crescent: Bool) -> CGImage? {
        let gold = color(0.96, 0.78, 0.30)
        let goldDark = color(0.62, 0.44, 0.12)
        return drawPoints(width: ornamentSize.width, height: ornamentSize.height) { context in
            context.setStrokeColor(goldDark)
            context.setLineWidth(0.6)
            context.move(to: CGPoint(x: 8, y: 22))
            context.addLine(to: CGPoint(x: 8, y: crescent ? 14.4 : 11.6))
            context.strokePath()

            let shape = CGMutablePath()
            if crescent {
                // A disc with a smaller disc taken out of one side of it: round the back of the
                // one, and back along the edge of the other between where the two cross.
                let outer = CGPoint(x: 7.8, y: 8.4)
                let outerRadius: CGFloat = 6.2
                let inner = CGPoint(x: 10.4, y: 9.4)
                let innerRadius: CGFloat = 5.0
                let apart = hypot(inner.x - outer.x, inner.y - outer.y)
                let towards = atan2(inner.y - outer.y, inner.x - outer.x)
                let along = (outerRadius * outerRadius - innerRadius * innerRadius + apart * apart) / (2 * apart)
                let open = acos(min(max(along / outerRadius, -1), 1))
                let closed = acos(min(max((apart - along) / innerRadius, -1), 1))
                shape.addArc(center: outer, radius: outerRadius, startAngle: towards + open, endAngle: towards - open + 2 * .pi, clockwise: false)
                shape.addArc(center: inner, radius: innerRadius, startAngle: towards + .pi + closed, endAngle: towards + .pi - closed, clockwise: true)
                shape.closeSubpath()
                context.addPath(shape)
                context.setFillColor(gold)
                context.fillPath()
                context.addPath(shape)
                context.setStrokeColor(goldDark)
                context.setLineWidth(0.4)
                context.setLineJoin(.round)
                context.strokePath()
                context.addPath(starPath(radius: 2.1, at: CGPoint(x: 11.3, y: 9.7)))
                context.setFillColor(gold)
                context.fillPath()
            } else {
                context.addPath(starPath(radius: 5.2, at: CGPoint(x: 8, y: 6.4)))
                context.setFillColor(gold)
                context.fillPath()
                context.addPath(starPath(radius: 5.2, at: CGPoint(x: 8, y: 6.4)))
                context.setStrokeColor(goldDark)
                context.setLineWidth(0.5)
                context.setLineJoin(.round)
                context.strokePath()
            }
        }
    }

    // MARK: - Balloons

    static let balloonColours: [(CGFloat, CGFloat, CGFloat)] = [
        (0.93, 0.26, 0.26), (0.98, 0.76, 0.18), (0.24, 0.56, 0.93), (0.30, 0.74, 0.42), (0.95, 0.47, 0.72), (0.62, 0.42, 0.90),
    ]

    static let balloonSize = CGSize(width: 30, height: 86)
    /// How far up the picture the middle of the balloon itself is, the string hanging below it.
    static let balloonHeart = CGPoint(x: 15, y: 66)

    /// A balloon on its string.
    static func balloon(_ index: Int) -> CGImage? {
        let (red, green, blue) = balloonColours[((index % balloonColours.count) + balloonColours.count) % balloonColours.count]
        return drawPoints(width: balloonSize.width, height: balloonSize.height) { context in
            // The string first, so that the knot sits over its end: dark under pale, to show on anything.
            let string = CGMutablePath()
            string.move(to: CGPoint(x: 15, y: 47.5))
            string.addCurve(to: CGPoint(x: 15, y: 33), control1: CGPoint(x: 18.5, y: 43), control2: CGPoint(x: 11.5, y: 38))
            string.addCurve(to: CGPoint(x: 15, y: 18), control1: CGPoint(x: 18.5, y: 28), control2: CGPoint(x: 11.5, y: 23))
            string.addCurve(to: CGPoint(x: 14.4, y: 3), control1: CGPoint(x: 18, y: 13), control2: CGPoint(x: 12, y: 8))
            context.setLineCap(.round)
            context.addPath(string)
            context.setStrokeColor(color(0.2, 0.22, 0.28, 0.45))
            context.setLineWidth(1.2)
            context.strokePath()
            context.addPath(string)
            context.setStrokeColor(color(1, 1, 1, 0.85))
            context.setLineWidth(0.6)
            context.strokePath()

            // The knot.
            context.move(to: CGPoint(x: 15, y: 50.2))
            context.addLine(to: CGPoint(x: 17.2, y: 46.6))
            context.addLine(to: CGPoint(x: 12.8, y: 46.6))
            context.closePath()
            context.setFillColor(color(red * 0.75, green * 0.75, blue * 0.75))
            context.fillPath()

            // The balloon: a little taller than wide, lit from the upper left.
            let body = CGRect(x: 2, y: 49, width: 26, height: 34)
            context.saveGState()
            context.addEllipse(in: body)
            context.clip()
            context.setFillColor(color(red * 0.82, green * 0.82, blue * 0.82))
            context.fill(body)
            context.translateBy(x: 11, y: 72)
            radialGlow(context, radius: 24,
                       colors: [color(min(red + 0.3, 1), min(green + 0.3, 1), min(blue + 0.3, 1), 1), color(red, green, blue, 1), color(red, green, blue, 0)],
                       locations: [0, 0.5, 1])
            context.restoreGState()
            // The shine on it.
            context.saveGState()
            context.translateBy(x: 9.4, y: 74.5)
            context.rotate(by: 0.5)
            context.setFillColor(color(1, 1, 1, 0.55))
            context.fillEllipse(in: CGRect(x: -1.6, y: -3.4, width: 3.2, height: 6.8))
            context.restoreGState()
        }
    }
}
