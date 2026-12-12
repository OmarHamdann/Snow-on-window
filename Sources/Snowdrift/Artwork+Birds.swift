import AppKit

// The small birds that come down onto window tops, and the crumbs that bring them. All drawn
// here, in code; every one faces right, and stands with its feet on the bottom of its picture.
extension Artwork {
    static let birdSize = CGSize(width: 28, height: 22)
    static let birdFlyingSize = CGSize(width: 32, height: 26)
    static let birdPlumages = 4
    static let crumbSize = CGSize(width: 3.2, height: 2.6)

    enum BirdPose: Int, CaseIterable {
        case standing
        /// Puffed up into a ball, against the cold or the wet.
        case fluffed
        case wingsUp, wingsDown
    }

    private struct Plumage {
        let back: CGColor
        let breast: CGColor
        let cap: CGColor
        let wing: CGColor
        let cheek: CGColor
    }

    private static let plumages: [Plumage] = [
        // Brown, with a red breast.
        Plumage(back: color(0.55, 0.42, 0.31), breast: color(0.91, 0.44, 0.24), cap: color(0.55, 0.42, 0.31),
                wing: color(0.42, 0.31, 0.23), cheek: color(0.91, 0.44, 0.24)),
        // Buff, with a chestnut cap.
        Plumage(back: color(0.66, 0.50, 0.34), breast: color(0.90, 0.85, 0.76), cap: color(0.52, 0.33, 0.21),
                wing: color(0.46, 0.33, 0.22), cheek: color(0.93, 0.90, 0.84)),
        // Green and yellow, with a blue cap.
        Plumage(back: color(0.50, 0.62, 0.42), breast: color(0.97, 0.86, 0.36), cap: color(0.32, 0.50, 0.78),
                wing: color(0.36, 0.48, 0.68), cheek: color(0.97, 0.97, 0.95)),
        // Grey, with a rose breast.
        Plumage(back: color(0.54, 0.52, 0.56), breast: color(0.92, 0.60, 0.60), cap: color(0.44, 0.50, 0.62),
                wing: color(0.30, 0.30, 0.36), cheek: color(0.92, 0.60, 0.60)),
    ]

    private static let birdLeg = color(0.32, 0.25, 0.20)
    private static let birdBeak = color(0.96, 0.72, 0.26)
    private static var birdPictures: [Int: CGImage] = [:]

    /// One of the small birds. Each is drawn once and kept.
    static func bird(plumage: Int, pose: BirdPose) -> CGImage? {
        let index = ((plumage % birdPlumages) + birdPlumages) % birdPlumages
        let key = index * 8 + pose.rawValue
        if let made = birdPictures[key] { return made }
        let made: CGImage?
        switch pose {
        case .standing: made = standingBird(plumages[index], fluffed: false)
        case .fluffed: made = standingBird(plumages[index], fluffed: true)
        case .wingsUp: made = flyingBird(plumages[index], wingsUp: true)
        case .wingsDown: made = flyingBird(plumages[index], wingsUp: false)
        }
        birdPictures[key] = made
        return made
    }

    private static func birdEye(_ x: CGFloat, _ y: CGFloat, in context: CGContext) {
        context.setFillColor(color(0.08, 0.08, 0.10))
        context.addPath(circle(x, y, 0.95))
        context.fillPath()
        context.setFillColor(color(1, 1, 1))
        context.addPath(circle(x + 0.3, y + 0.3, 0.33))
        context.fillPath()
    }

    private static func standingBird(_ plumage: Plumage, fluffed: Bool) -> CGImage? {
        drawPoints(width: birdSize.width, height: birdSize.height) { context in
            let body = fluffed ? ellipse(12.4, 9.4, 17.6, 15.4) : ellipse(12.5, 9.8, 15.5, 11.4)
            let head = fluffed ? circle(17.2, 14.6, 4.7) : circle(18.6, 15.3, 4.7)
            let tail = fluffed
                ? polygon([(3.6, 9.8), (2.0, 12.2), (7.6, 11.6), (8.6, 8.2)])
                : polygon([(2.4, 10.6), (0.9, 13.5), (8.6, 12.3), (9.6, 8.7)])
            let beak = fluffed
                ? polygon([(21.2, 15.5), (24.0, 14.5), (21.2, 13.5)])
                : polygon([(22.6, 16.3), (25.5, 15.1), (22.6, 14.0)])
            let top: CGFloat = fluffed ? 3.0 : 5.2
            let legs = [
                stroke([(11.2, top), (11.6, 0.9), (13.3, 0.9)], width: 1.0),
                stroke([(14.0, top), (14.4, 0.9), (16.1, 0.9)], width: 1.0),
            ]
            paint([
                Shape(path: legs[0], fill: birdLeg),
                Shape(path: legs[1], fill: birdLeg),
                Shape(path: tail, fill: plumage.wing),
                Shape(path: body, fill: plumage.back),
                Shape(path: head, fill: plumage.cap),
                Shape(path: beak, fill: birdBeak),
            ], in: context, outline: 1.8)

            // Its breast, and the patch on its cheek.
            context.saveGState()
            context.addPath(body)
            context.clip()
            context.setFillColor(plumage.breast)
            context.addPath(fluffed ? ellipse(16.2, 7.6, 13.5, 12.5) : ellipse(15.8, 8.0, 11.5, 9.4))
            context.fillPath()
            context.restoreGState()
            context.saveGState()
            context.addPath(head)
            context.clip()
            context.setFillColor(plumage.cheek)
            context.addPath(fluffed ? ellipse(18.6, 13.0, 5.2, 3.6) : ellipse(20.0, 13.7, 5.2, 3.6))
            context.fillPath()
            context.restoreGState()

            // The folded wing, with a paler bar across it.
            context.setFillColor(plumage.wing)
            context.addPath(fluffed ? ellipse(9.6, 10.2, 9.4, 6.6) : ellipse(10.2, 10.8, 9.6, 5.6))
            context.fillPath()
            context.setStrokeColor(color(1, 1, 1, 0.5))
            context.setLineWidth(0.8)
            context.setLineCap(.round)
            context.move(to: CGPoint(x: 7.4, y: fluffed ? 9.6 : 10.4))
            context.addLine(to: CGPoint(x: 12.6, y: fluffed ? 8.8 : 9.6))
            context.strokePath()

            if fluffed {
                birdEye(18.6, 15.6, in: context)
            } else {
                birdEye(20.0, 16.2, in: context)
            }
        }
    }

    private static func flyingBird(_ plumage: Plumage, wingsUp: Bool) -> CGImage? {
        drawPoints(width: birdFlyingSize.width, height: birdFlyingSize.height) { context in
            let body = ellipse(15, 12, 16, 8.4)
            let head = circle(23.2, 13.4, 4.2)
            let tail = polygon([(1.4, 13.4), (0.9, 10.4), (8.6, 10.6), (8.6, 13.4)])
            let beak = polygon([(26.8, 14.3), (30.0, 13.2), (26.8, 12.2)])
            let wing = wingsUp
                ? polygon([(11.2, 14.0), (8.4, 24.6), (14.8, 21.4), (19.2, 14.0)])
                : polygon([(11.2, 10.6), (9.4, 1.0), (15.4, 4.4), (19.2, 10.6)])
            var shapes = [
                Shape(path: tail, fill: plumage.wing),
                Shape(path: body, fill: plumage.back),
                Shape(path: head, fill: plumage.cap),
                Shape(path: beak, fill: birdBeak),
            ]
            // The wing is behind its body on the way up and in front of it on the way down.
            if wingsUp {
                shapes.insert(Shape(path: wing, fill: plumage.wing), at: 0)
            } else {
                shapes.append(Shape(path: wing, fill: plumage.wing))
            }
            paint(shapes, in: context, outline: 1.8)

            context.saveGState()
            context.addPath(body)
            context.clip()
            context.setFillColor(plumage.breast)
            context.addPath(ellipse(17.4, 9.6, 13, 5.6))
            context.fillPath()
            context.restoreGState()
            if !wingsUp {
                context.setFillColor(plumage.wing)
                context.addPath(wing)
                context.fillPath()
            }
            context.saveGState()
            context.addPath(head)
            context.clip()
            context.setFillColor(plumage.cheek)
            context.addPath(ellipse(24.4, 12.0, 4.8, 3.2))
            context.fillPath()
            context.restoreGState()
            birdEye(24.4, 14.2, in: context)
        }
    }

    /// One crumb of bread.
    static func crumb() -> CGImage? {
        drawPoints(width: crumbSize.width, height: crumbSize.height) { context in
            context.setFillColor(color(1, 1, 1, 0.7))
            context.addPath(ellipse(1.6, 1.3, 3.2, 2.6))
            context.fillPath()
            context.setFillColor(color(0.90, 0.74, 0.46))
            context.addPath(ellipse(1.6, 1.3, 2.6, 2.0))
            context.fillPath()
            context.setFillColor(color(0.72, 0.52, 0.28))
            context.addPath(circle(2.0, 1.0, 0.5))
            context.fillPath()
        }
    }

    /// The pictures here, with names, for looking them over during development.
    static func birdCatalogue() -> [(name: String, image: CGImage?)] {
        var all: [(String, CGImage?)] = [("crumb", crumb())]
        for plumage in 0..<birdPlumages {
            all.append(("bird-\(plumage)", bird(plumage: plumage, pose: .standing)))
            all.append(("bird-\(plumage)-fluffed", bird(plumage: plumage, pose: .fluffed)))
            all.append(("bird-\(plumage)-up", bird(plumage: plumage, pose: .wingsUp)))
            all.append(("bird-\(plumage)-down", bird(plumage: plumage, pose: .wingsDown)))
        }
        return all
    }
}
