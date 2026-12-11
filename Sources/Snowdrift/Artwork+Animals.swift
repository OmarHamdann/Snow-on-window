import AppKit

// The animals that come out in each kind of weather: a frog in the rain, a hedgehog among the
// leaves, butterflies in the blossom, an owl on starry nights. All drawn here, in code; every
// one faces right, and stands with its feet on the bottom of its picture.
extension Artwork {
    // MARK: - Frog

    static let frogSize = CGSize(width: 36, height: 27)
    static let frogLeapSize = CGSize(width: 50, height: 26)

    private static let frogGreen = color(0.38, 0.70, 0.30)
    private static let frogDark = color(0.24, 0.52, 0.24)
    private static let frogBelly = color(0.86, 0.94, 0.64)

    /// The eye that sits up on top of its head, with its middle at (x, y).
    private static func frogEye(_ x: CGFloat, _ y: CGFloat, in context: CGContext) {
        context.setFillColor(color(0.99, 0.99, 0.94))
        context.addPath(circle(x + 0.3, y + 0.2, 2.6))
        context.fillPath()
        context.setFillColor(color(0.08, 0.10, 0.10))
        context.addPath(circle(x + 1.0, y + 0.2, 1.5))
        context.fillPath()
        context.setFillColor(color(1, 1, 1))
        context.addPath(circle(x + 1.5, y + 0.9, 0.55))
        context.fillPath()
    }

    /// A frog sitting, as it does between one hop and the next.
    static func frog() -> CGImage? {
        drawPoints(width: frogSize.width, height: frogSize.height) { context in
            paint([
                // The folded hind leg and its long foot.
                Shape(path: ellipse(15.5, 3.2, 14, 3.6), fill: frogDark),
                Shape(path: ellipse(10.5, 8.2, 15, 11), fill: frogDark),
                // Body, head, and the bump its eye sits in.
                Shape(path: ellipse(16, 11, 23, 15), fill: frogGreen),
                Shape(path: ellipse(25.5, 14.5, 15, 11.5), fill: frogGreen),
                Shape(path: circle(25.5, 20.8, 3.7), fill: frogGreen),
                // The front leg, planted.
                Shape(path: stroke([(23.5, 9), (25, 3.4), (29, 2.8)], width: 2.7), fill: frogDark),
            ], in: context, outline: 2)

            // A pale belly and throat.
            context.saveGState()
            context.addPath(ellipse(16, 11, 23, 15))
            context.addPath(ellipse(25.5, 14.5, 15, 11.5))
            context.clip()
            context.setFillColor(frogBelly)
            context.addPath(ellipse(23, 7.2, 19, 8.5))
            context.fillPath()
            context.restoreGState()
            // The leg again over the belly, and the thigh over the body.
            context.setFillColor(frogDark)
            context.addPath(stroke([(23.5, 9), (25, 3.4), (29, 2.8)], width: 2.7))
            context.fillPath()
            context.addPath(ellipse(10.5, 8.2, 13.5, 9.5))
            context.fillPath()
            // Two spots on its back.
            context.setFillColor(color(0.24, 0.52, 0.24, 0.75))
            context.addPath(ellipse(13, 16, 3.4, 2.2))
            context.addPath(ellipse(18.5, 17, 2.6, 1.8))
            context.fillPath()

            frogEye(25.5, 20.8, in: context)
            // A wide mouth, and a nostril.
            context.setStrokeColor(color(0.13, 0.30, 0.14))
            context.setLineWidth(0.9)
            context.setLineCap(.round)
            context.move(to: CGPoint(x: 24.5, y: 12.6))
            context.addQuadCurve(to: CGPoint(x: 32.4, y: 14.2), control: CGPoint(x: 29, y: 11.6))
            context.strokePath()
            context.setFillColor(color(0.13, 0.30, 0.14))
            context.addPath(circle(31.6, 16.6, 0.55))
            context.fillPath()
        }
    }

    /// A frog in the air: stretched out, legs trailing.
    static func frogLeaping() -> CGImage? {
        drawPoints(width: frogLeapSize.width, height: frogLeapSize.height) { context in
            let hind = stroke([(19, 10.5), (10, 8.5), (3.5, 11.5)], width: 3.6)
            let foot = stroke([(3.5, 11.5), (1.8, 7.5)], width: 2.4)
            let fore = stroke([(33, 9.5), (39, 5.5)], width: 2.6)
            paint([
                Shape(path: hind, fill: frogDark),
                Shape(path: foot, fill: frogDark),
                Shape(path: ellipse(26, 12.5, 26, 11.5), fill: frogGreen),
                Shape(path: ellipse(38, 15, 15, 11), fill: frogGreen),
                Shape(path: circle(38, 21, 3.7), fill: frogGreen),
                Shape(path: fore, fill: frogDark),
            ], in: context, outline: 2)

            context.saveGState()
            context.addPath(ellipse(26, 12.5, 26, 11.5))
            context.addPath(ellipse(38, 15, 15, 11))
            context.clip()
            context.setFillColor(frogBelly)
            context.addPath(ellipse(31, 8.2, 26, 7))
            context.fillPath()
            context.restoreGState()
            context.setFillColor(frogDark)
            context.addPath(fore)
            context.fillPath()
            context.setFillColor(color(0.24, 0.52, 0.24, 0.75))
            context.addPath(ellipse(22, 16, 3.6, 2.1))
            context.addPath(ellipse(28, 16.8, 2.6, 1.7))
            context.fillPath()

            frogEye(38, 21, in: context)
            context.setStrokeColor(color(0.13, 0.30, 0.14))
            context.setLineWidth(0.9)
            context.setLineCap(.round)
            context.move(to: CGPoint(x: 37, y: 13))
            context.addQuadCurve(to: CGPoint(x: 44.8, y: 14.8), control: CGPoint(x: 41.5, y: 12))
            context.strokePath()
        }
    }

    // MARK: - Hedgehog

    static let hedgehogSize = CGSize(width: 40, height: 25)
    static let hedgehogBallSize = CGSize(width: 28, height: 27)

    private static let quill = color(0.44, 0.32, 0.23)
    private static let quillTip = color(0.80, 0.68, 0.52)
    private static let hedgehogSkin = color(0.94, 0.82, 0.64)

    /// A ring of spikes about (x, y): the outline of a coat of quills.
    private static func spikes(
        _ x: CGFloat, _ y: CGFloat, inner: CGFloat, outer: CGFloat, from start: CGFloat, to end: CGFloat,
        count: Int, squash: CGFloat = 1
    ) -> CGPath {
        let path = CGMutablePath()
        for step in 0...(count * 2) {
            let angle = start + (end - start) * CGFloat(step) / CGFloat(count * 2)
            let radius = step % 2 == 0 ? inner : outer
            let point = CGPoint(x: x + cos(angle) * radius, y: y + sin(angle) * radius * squash)
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }

    /// A hedgehog on its feet, nosing along.
    static func hedgehog() -> CGImage? {
        drawPoints(width: hedgehogSize.width, height: hedgehogSize.height) { context in
            // The coat: a dome of spikes from its tail over its back to behind its ear.
            let coat = spikes(17, 6, inner: 13, outer: 16.6, from: .pi * 1.02, to: .pi * 0.08, count: 9, squash: 0.98)
            let face = CGMutablePath()
            face.move(to: CGPoint(x: 23, y: 16.5))
            face.addCurve(to: CGPoint(x: 37.6, y: 8), control1: CGPoint(x: 29, y: 16), control2: CGPoint(x: 34, y: 11.5))
            face.addCurve(to: CGPoint(x: 26, y: 3.6), control1: CGPoint(x: 36, y: 5), control2: CGPoint(x: 31, y: 3.4))
            face.addLine(to: CGPoint(x: 20, y: 5))
            face.closeSubpath()
            let feet = [9.0, 15.5, 23.5, 29.0].map { Shape(path: ellipse($0, 2.7, 5.4, 3.2), fill: color(0.80, 0.64, 0.48)) }
            paint(feet + [
                Shape(path: ellipse(18, 6.6, 27, 8.5), fill: hedgehogSkin),
                Shape(path: face, fill: hedgehogSkin),
                Shape(path: coat, fill: quill),
            ], in: context, outline: 2)

            // Pale tips on the quills.
            context.saveGState()
            context.addPath(coat)
            context.clip()
            context.setStrokeColor(quillTip)
            context.setLineWidth(0.8)
            context.setLineCap(.round)
            for row in 0..<3 {
                let radius = 6.0 + CGFloat(row) * 3.3
                for step in 0..<(5 + row * 2) {
                    let angle = .pi * 0.95 - (.pi * 0.82) * (CGFloat(step) + 0.5) / CGFloat(5 + row * 2)
                    let from = CGPoint(x: 17 + cos(angle) * radius, y: 6 + sin(angle) * radius)
                    context.move(to: from)
                    context.addLine(to: CGPoint(x: from.x + cos(angle + 0.5) * 2.2, y: from.y + sin(angle + 0.5) * 2.2))
                }
            }
            context.strokePath()
            context.restoreGState()

            // Ear, eye, and a shiny black nose.
            context.setFillColor(color(0.84, 0.66, 0.50))
            context.addPath(ellipse(24.6, 14.6, 4.4, 4.8))
            context.fillPath()
            context.setFillColor(color(0.10, 0.09, 0.09))
            context.addPath(circle(30.3, 10.8, 1.25))
            context.addPath(circle(37.4, 8.2, 1.7))
            context.fillPath()
            context.setFillColor(color(1, 1, 1))
            context.addPath(circle(30.7, 11.3, 0.45))
            context.addPath(circle(37.9, 8.8, 0.5))
            context.fillPath()
            context.setFillColor(color(1, 0.62, 0.58, 0.55))
            context.addPath(ellipse(29.2, 7.2, 3.2, 2))
            context.fillPath()
        }
    }

    /// A hedgehog rolled up: all spikes, with its nose just showing.
    static func hedgehogBall() -> CGImage? {
        drawPoints(width: hedgehogBallSize.width, height: hedgehogBallSize.height) { context in
            let coat = spikes(14, 12.6, inner: 9.6, outer: 12.4, from: 0, to: .pi * 2, count: 13)
            paint([Shape(path: coat, fill: quill)], in: context, outline: 2)

            context.saveGState()
            context.addPath(coat)
            context.clip()
            context.setStrokeColor(quillTip)
            context.setLineWidth(0.8)
            context.setLineCap(.round)
            for row in 0..<3 {
                let radius = 2.6 + CGFloat(row) * 3
                let count = 4 + row * 4
                for step in 0..<count {
                    let angle = .pi * 2 * (CGFloat(step) + 0.5 * CGFloat(row)) / CGFloat(count)
                    let from = CGPoint(x: 14 + cos(angle) * radius, y: 12.6 + sin(angle) * radius)
                    context.move(to: from)
                    context.addLine(to: CGPoint(x: from.x + cos(angle + 0.4) * 2, y: from.y + sin(angle + 0.4) * 2))
                }
            }
            context.strokePath()
            context.restoreGState()

            // Just its face peeping out, low on one side.
            context.setFillColor(hedgehogSkin)
            context.addPath(ellipse(19.6, 8.4, 7, 5.4))
            context.fillPath()
            context.setFillColor(color(0.10, 0.09, 0.09))
            context.addPath(circle(22.6, 7.6, 1.25))
            context.addPath(circle(19.2, 9.4, 0.85))
            context.fillPath()
        }
    }

    // MARK: - Butterflies

    /// One side of a butterfly: its two wings, hinged along the left edge of the picture.
    static let butterflyWingSize = CGSize(width: 12, height: 17)
    static let butterflyBodySize = CGSize(width: 9, height: 15)
    static let butterflyColours = 5

    private static let wingPalette: [(wing: CGColor, edge: CGColor, spot: CGColor)] = [
        (color(0.99, 0.66, 0.78), color(0.86, 0.36, 0.56), color(1, 0.93, 0.96)),
        (color(0.99, 0.97, 0.88), color(0.80, 0.74, 0.58), color(0.98, 0.78, 0.36)),
        (color(0.99, 0.84, 0.34), color(0.90, 0.56, 0.16), color(1, 0.96, 0.74)),
        (color(0.58, 0.78, 0.99), color(0.26, 0.46, 0.84), color(0.92, 0.97, 1)),
        (color(0.99, 0.62, 0.28), color(0.42, 0.24, 0.14), color(1, 0.90, 0.70)),
    ]

    /// The wings of one side, seen from above with the butterfly heading up the picture.
    static func butterflyWing(colour: Int) -> CGImage? {
        drawPoints(width: butterflyWingSize.width, height: butterflyWingSize.height) { context in
            let look = wingPalette[abs(colour) % wingPalette.count]
            let upper = CGMutablePath()
            upper.move(to: CGPoint(x: 0, y: 9.6))
            upper.addCurve(to: CGPoint(x: 10.4, y: 16), control1: CGPoint(x: 2.5, y: 14.5), control2: CGPoint(x: 7, y: 17.4))
            upper.addCurve(to: CGPoint(x: 9.4, y: 8.4), control1: CGPoint(x: 12.6, y: 14.4), control2: CGPoint(x: 11.8, y: 10.2))
            upper.addCurve(to: CGPoint(x: 0, y: 8), control1: CGPoint(x: 6, y: 7.4), control2: CGPoint(x: 2.5, y: 7.6))
            upper.closeSubpath()
            let lower = CGMutablePath()
            lower.move(to: CGPoint(x: 0, y: 8.4))
            lower.addCurve(to: CGPoint(x: 8.8, y: 6.6), control1: CGPoint(x: 3, y: 8.6), control2: CGPoint(x: 7, y: 8.4))
            lower.addCurve(to: CGPoint(x: 5.2, y: 0.8), control1: CGPoint(x: 10, y: 4.4), control2: CGPoint(x: 8, y: 1))
            lower.addCurve(to: CGPoint(x: 0, y: 6.4), control1: CGPoint(x: 2.6, y: 0.8), control2: CGPoint(x: 0.8, y: 3.6))
            lower.closeSubpath()

            for wing in [lower, upper] {
                context.addPath(wing)
                context.setFillColor(look.edge)
                context.fillPath()
                // The colour itself, a little way in from the edge.
                context.saveGState()
                context.addPath(wing)
                context.clip()
                context.translateBy(x: -0.9, y: 0)
                context.scaleBy(x: 0.9, y: 0.9)
                context.translateBy(x: 0.6, y: 0.9)
                context.addPath(wing)
                context.setFillColor(look.wing)
                context.fillPath()
                context.restoreGState()
            }
            context.setFillColor(look.spot)
            context.addPath(circle(7.2, 12.6, 1.5))
            context.addPath(circle(5.4, 4.6, 1.1))
            context.fillPath()
        }
    }

    /// Its body and feelers, heading up the picture.
    static func butterflyBody() -> CGImage? {
        drawPoints(width: butterflyBodySize.width, height: butterflyBodySize.height) { context in
            let dark = color(0.20, 0.16, 0.18)
            context.setFillColor(dark)
            context.addPath(roundedRect(3.6, 1, 1.8, 9.4, 0.9))
            context.addPath(circle(4.5, 10.8, 1.3))
            context.fillPath()
            context.setStrokeColor(dark)
            context.setLineWidth(0.5)
            context.setLineCap(.round)
            context.move(to: CGPoint(x: 4.2, y: 11.6))
            context.addQuadCurve(to: CGPoint(x: 1.2, y: 14.2), control: CGPoint(x: 3.4, y: 13.8))
            context.move(to: CGPoint(x: 4.8, y: 11.6))
            context.addQuadCurve(to: CGPoint(x: 7.8, y: 14.2), control: CGPoint(x: 5.6, y: 13.8))
            context.strokePath()
        }
    }

    // MARK: - Owl

    static let owlSize = CGSize(width: 36, height: 44)
    static let owlFlyingSize = CGSize(width: 72, height: 40)
    /// Where its eyes are in the picture of it perched.
    static let owlEyes = [CGPoint(x: 12.2, y: 29), CGPoint(x: 23.8, y: 29)]

    private static let owlBrown = color(0.56, 0.41, 0.28)
    private static let owlDark = color(0.40, 0.28, 0.19)
    private static let owlPale = color(0.94, 0.87, 0.73)

    /// An owl on its perch, looking straight out. Its pupils are a picture of their own, so
    /// that they can follow what it is watching.
    static func owl() -> CGImage? {
        drawPoints(width: owlSize.width, height: owlSize.height) { context in
            let body = CGMutablePath()
            body.move(to: CGPoint(x: 18, y: 3.5))
            body.addCurve(to: CGPoint(x: 4.5, y: 18), control1: CGPoint(x: 9, y: 3.5), control2: CGPoint(x: 4.5, y: 9.5))
            body.addCurve(to: CGPoint(x: 18, y: 38.5), control1: CGPoint(x: 4.5, y: 30), control2: CGPoint(x: 8, y: 38.5))
            body.addCurve(to: CGPoint(x: 31.5, y: 18), control1: CGPoint(x: 28, y: 38.5), control2: CGPoint(x: 31.5, y: 30))
            body.addCurve(to: CGPoint(x: 18, y: 3.5), control1: CGPoint(x: 31.5, y: 9.5), control2: CGPoint(x: 27, y: 3.5))
            body.closeSubpath()
            paint([
                Shape(path: ellipse(13.5, 3, 6, 3.4), fill: color(0.95, 0.66, 0.22)),
                Shape(path: ellipse(22.5, 3, 6, 3.4), fill: color(0.95, 0.66, 0.22)),
                // Ear tufts.
                Shape(path: polygon([(7.5, 33), (6.5, 42.5), (14, 36.5)]), fill: owlDark),
                Shape(path: polygon([(28.5, 33), (29.5, 42.5), (22, 36.5)]), fill: owlDark),
                Shape(path: body, fill: owlBrown),
            ], in: context, outline: 2)

            context.saveGState()
            context.addPath(body)
            context.clip()
            // Folded wings down each side, and a pale speckled front.
            context.setFillColor(owlDark)
            context.addPath(ellipse(5.5, 17, 9, 22))
            context.addPath(ellipse(30.5, 17, 9, 22))
            context.fillPath()
            context.setFillColor(color(0.88, 0.76, 0.58))
            context.addPath(ellipse(18, 13.5, 16, 19))
            context.fillPath()
            context.setStrokeColor(color(0.56, 0.41, 0.28, 0.85))
            context.setLineWidth(0.9)
            context.setLineCap(.round)
            for (x, y) in [(14.0, 17.0), (18.0, 17.0), (22.0, 17.0), (16.0, 13.0), (20.0, 13.0), (14.0, 9.0), (18.0, 9.0), (22.0, 9.0)] {
                context.move(to: CGPoint(x: x - 1.2, y: y + 0.8))
                context.addLine(to: CGPoint(x: x, y: y - 0.6))
                context.addLine(to: CGPoint(x: x + 1.2, y: y + 0.8))
            }
            context.strokePath()
            context.restoreGState()

            // The discs of its face, its great eyes, and a small hooked beak.
            context.setFillColor(owlPale)
            for eye in owlEyes { context.addPath(circle(eye.x, eye.y, 7)) }
            context.fillPath()
            context.setFillColor(color(0.99, 0.80, 0.20))
            for eye in owlEyes { context.addPath(circle(eye.x, eye.y, 4.7)) }
            context.fillPath()
            context.setFillColor(color(0.96, 0.62, 0.16))
            context.addPath(polygon([(16.2, 27.4), (19.8, 27.4), (18, 23)]))
            context.fillPath()
        }
    }

    /// The pupils of both eyes, in a picture the size of the owl's.
    static func owlPupils() -> CGImage? {
        drawPoints(width: owlSize.width, height: owlSize.height) { context in
            context.setFillColor(color(0.08, 0.07, 0.07))
            for eye in owlEyes { context.addPath(circle(eye.x, eye.y, 2.5)) }
            context.fillPath()
            context.setFillColor(color(1, 1, 1))
            for eye in owlEyes { context.addPath(circle(eye.x + 0.9, eye.y + 1, 0.8)) }
            context.fillPath()
        }
    }

    /// Its eyes shut, for a blink: laid over the open ones.
    static func owlEyelids() -> CGImage? {
        drawPoints(width: owlSize.width, height: owlSize.height) { context in
            context.setFillColor(color(0.86, 0.76, 0.60))
            for eye in owlEyes { context.addPath(circle(eye.x, eye.y, 5)) }
            context.fillPath()
            context.setStrokeColor(owlDark)
            context.setLineWidth(1.1)
            context.setLineCap(.round)
            for eye in owlEyes {
                context.move(to: CGPoint(x: eye.x - 3.6, y: eye.y + 0.2))
                context.addQuadCurve(to: CGPoint(x: eye.x + 3.6, y: eye.y + 0.2), control: CGPoint(x: eye.x, y: eye.y - 2.6))
            }
            context.strokePath()
        }
    }

    /// An owl in flight, seen from the front, with its wings up or down.
    static func owlFlying(wingsUp: Bool) -> CGImage? {
        drawPoints(width: owlFlyingSize.width, height: owlFlyingSize.height) { context in
            let middle: CGFloat = 36
            // One wing, drawn on the right and mirrored for the left.
            func wing(_ side: CGFloat) -> CGPath {
                let tip: CGFloat = wingsUp ? 35 : 9
                let bend: CGFloat = wingsUp ? 30 : 20
                let path = CGMutablePath()
                path.move(to: CGPoint(x: middle + side * 5, y: 23))
                path.addCurve(
                    to: CGPoint(x: middle + side * 33, y: tip),
                    control1: CGPoint(x: middle + side * 14, y: bend + 3), control2: CGPoint(x: middle + side * 26, y: tip + (wingsUp ? 1 : 9))
                )
                // Feathers along the trailing edge, each with a rounded end: a bird's wing, where
                // points would make it a bat's.
                let steps = 5
                var last = CGPoint(x: middle + side * 33, y: tip)
                for step in 1...steps {
                    let share = CGFloat(step) / CGFloat(steps)
                    let next = CGPoint(
                        x: middle + side * (33 - 27 * share),
                        y: tip + (15 - tip) * share + (wingsUp ? -5.5 : -2.5) * sin(share * .pi)
                    )
                    path.addQuadCurve(
                        to: next, control: CGPoint(x: (last.x + next.x) / 2 + side * 1.4, y: (last.y + next.y) / 2 - 4.4)
                    )
                    last = next
                }
                path.closeSubpath()
                return path
            }
            // The paler feathers that cover the front of the wing.
            func coverts(_ side: CGFloat) -> CGPath {
                let tip: CGFloat = wingsUp ? 32.6 : 11.4
                let bend: CGFloat = wingsUp ? 29 : 20.4
                let path = CGMutablePath()
                path.move(to: CGPoint(x: middle + side * 5.4, y: 22.6))
                path.addCurve(
                    to: CGPoint(x: middle + side * 29.5, y: tip),
                    control1: CGPoint(x: middle + side * 14, y: bend + 2.2),
                    control2: CGPoint(x: middle + side * 24, y: tip + (wingsUp ? 0.6 : 7.6))
                )
                path.addQuadCurve(
                    to: CGPoint(x: middle + side * 6, y: 18.2),
                    control: CGPoint(x: middle + side * 18, y: (tip + 18.2) / 2 + (wingsUp ? -0.6 : 2.2))
                )
                path.closeSubpath()
                return path
            }
            paint([
                Shape(path: wing(1), fill: owlDark),
                Shape(path: wing(-1), fill: owlDark),
                // Tail, body, tufts.
                Shape(path: polygon([(middle - 4.5, 9), (middle + 4.5, 9), (middle + 3, 3), (middle, 4.4), (middle - 3, 3)]), fill: owlDark),
                Shape(path: polygon([(middle - 6.5, 27), (middle - 7.5, 33.5), (middle - 2, 30)]), fill: owlDark),
                Shape(path: polygon([(middle + 6.5, 27), (middle + 7.5, 33.5), (middle + 2, 30)]), fill: owlDark),
                Shape(path: coverts(1), fill: owlBrown),
                Shape(path: coverts(-1), fill: owlBrown),
                Shape(path: ellipse(middle, 18.5, 15.5, 23), fill: owlBrown),
            ], in: context, outline: 2)

            context.setFillColor(color(0.88, 0.76, 0.58))
            context.addPath(ellipse(middle, 13.5, 9.5, 11))
            context.fillPath()
            context.setFillColor(owlPale)
            context.addPath(circle(middle - 3.6, 23.6, 4.2))
            context.addPath(circle(middle + 3.6, 23.6, 4.2))
            context.fillPath()
            context.setFillColor(color(0.99, 0.80, 0.20))
            context.addPath(circle(middle - 3.6, 23.6, 2.8))
            context.addPath(circle(middle + 3.6, 23.6, 2.8))
            context.fillPath()
            context.setFillColor(color(0.08, 0.07, 0.07))
            context.addPath(circle(middle - 3.6, 23.6, 1.5))
            context.addPath(circle(middle + 3.6, 23.6, 1.5))
            context.fillPath()
            context.setFillColor(color(0.96, 0.62, 0.16))
            context.addPath(polygon([(middle - 1.2, 22.4), (middle + 1.2, 22.4), (middle, 19.6)]))
            context.fillPath()
        }
    }

    /// The pictures here, with names, for looking them over during development.
    static func animalCatalogue() -> [(name: String, image: CGImage?)] {
        var all: [(String, CGImage?)] = [
            ("frog", frog()), ("frog-leaping", frogLeaping()),
            ("hedgehog", hedgehog()), ("hedgehog-ball", hedgehogBall()),
            ("butterfly-body", butterflyBody()),
            ("owl", owl()), ("owl-pupils", owlPupils()), ("owl-eyelids", owlEyelids()),
            ("owl-flying-up", owlFlying(wingsUp: true)), ("owl-flying-down", owlFlying(wingsUp: false)),
        ]
        for colour in 0..<butterflyColours { all.append(("butterfly-wing-\(colour)", butterflyWing(colour: colour))) }
        return all
    }
}
