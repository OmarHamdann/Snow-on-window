import AppKit
import SnowCore

// What comes up in the garden after rain: tufts of grass, small flowers and mushrooms, each as
// a shoot, half grown and full grown. Drawn here, in code; every picture stands on the bottom
// edge of its canvas, in the middle.
extension Artwork {
    /// How big a plant is drawn when full grown, in points.
    private static func fullSize(_ kind: Garden.Kind) -> CGSize {
        switch kind {
        case .grass: return CGSize(width: 16, height: 13.5)
        case .flower: return CGSize(width: 13, height: 21)
        case .mushroom: return CGSize(width: 15, height: 13)
        }
    }

    /// How much of its full size a half-grown plant is.
    private static let halfGrown: CGFloat = 0.62

    /// The size of the picture of a plant at a stage of its growth: 1 a shoot, 2 half grown, 3 full grown.
    static func plantSize(_ kind: Garden.Kind, stage: Int) -> CGSize {
        if stage <= 1 { return kind == .mushroom ? CGSize(width: 7, height: 5.5) : CGSize(width: 9, height: 7) }
        let full = fullSize(kind)
        guard stage == 2 else { return full }
        return CGSize(width: (full.width * halfGrown).rounded(.up) + 1, height: (full.height * halfGrown).rounded(.up) + 1)
    }

    private static let leafGreen = color(0.38, 0.66, 0.30)
    private static let deepGreen = color(0.27, 0.54, 0.26)
    private static let stalkCream = color(0.96, 0.93, 0.85)

    private static func petalColors(_ variety: Int) -> (petal: CGColor, heart: CGColor) {
        switch variety % Garden.varieties {
        case 0: return (color(0.98, 0.98, 0.96), color(0.98, 0.80, 0.20))
        case 1: return (color(0.99, 0.84, 0.22), color(0.93, 0.55, 0.12))
        case 2: return (color(0.96, 0.58, 0.74), color(0.99, 0.86, 0.34))
        default: return (color(0.52, 0.68, 0.97), color(0.99, 0.88, 0.40))
        }
    }

    private static func capColor(_ variety: Int) -> CGColor {
        switch variety % Garden.varieties {
        case 0: return color(0.86, 0.22, 0.20)
        case 1: return color(0.66, 0.46, 0.28)
        case 2: return color(0.96, 0.70, 0.24)
        default: return color(0.80, 0.74, 0.86)
        }
    }

    /// A leaf with one end at `base`, pointing along `angle`.
    private static func leaf(from base: CGPoint, angle: CGFloat, length: CGFloat, width: CGFloat) -> CGPath {
        var transform = CGAffineTransform(translationX: base.x, y: base.y).rotated(by: angle)
        return CGPath(ellipseIn: CGRect(x: 0, y: -width / 2, width: length, height: width), transform: &transform)
    }

    /// The cap of a mushroom: a dome over a brim that sags a little in the middle.
    private static func dome(from left: CGFloat, to right: CGFloat, brim: CGFloat, top: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: left, y: brim))
        let reach = top + (top - brim) * 0.33
        path.addCurve(
            to: CGPoint(x: right, y: brim),
            control1: CGPoint(x: left + (right - left) * 0.04, y: reach),
            control2: CGPoint(x: right - (right - left) * 0.04, y: reach)
        )
        path.addQuadCurve(to: CGPoint(x: left, y: brim), control: CGPoint(x: (left + right) / 2, y: brim - 1.2))
        path.closeSubpath()
        return path
    }

    /// One blade of grass, from the ground at `foot` to its tip.
    private static func blade(foot: CGFloat, tip: CGFloat, height: CGFloat) -> CGPath {
        // It leaves the ground upright and bends over towards its tip.
        let bend = foot + (tip - foot) * 0.3
        return polygon([
            (foot - 0.85, 0), (bend - 0.7, height * 0.55), (tip, height),
            (bend + 0.7, height * 0.55), (foot + 0.85, 0),
        ])
    }

    private static func grassShapes(_ variety: Int) -> [Shape] {
        let blades: [(CGFloat, CGFloat, CGFloat)]
        switch variety % Garden.varieties {
        case 0: blades = [(-3.2, -6.2, 7.5), (-1.2, -2.2, 10.5), (0.6, 1.4, 12.2), (2.2, 4.8, 9), (3.4, 6.6, 6.5)]
        case 1: blades = [(-2.8, -6.6, 8.5), (-0.8, -1.2, 11.8), (1.4, 3.8, 10), (3.0, 6.4, 7)]
        case 2: blades = [(-3.4, -6.8, 6.5), (-1.6, -3.6, 9.5), (0, 0.4, 11), (1.6, 3.2, 12.4), (3.2, 6.6, 8)]
        default: blades = [(-2.2, -5.4, 9.5), (0, -0.8, 12.6), (2.0, 5.4, 10.5)]
        }
        return blades.enumerated().map { index, blade in
            Shape(
                path: Artwork.blade(foot: 8 + blade.0, tip: 8 + blade.1, height: blade.2),
                fill: index % 2 == 0 ? leafGreen : deepGreen
            )
        }
    }

    /// A flower: a stem with two leaves and, on top of it, a bud or five petals round a heart.
    private static func flowerParts(_ variety: Int, open: Bool) -> (shapes: [Shape], finish: (CGContext) -> Void) {
        let lean: CGFloat = [-1.0, 0.7, -0.4, 1.0][variety % Garden.varieties]
        let colors = petalColors(variety)
        let head = CGPoint(x: 6.5 + lean, y: 15.2)
        var shapes = [
            Shape(path: stroke([(6.5, 0), (6.5 + lean * 0.45, 7), (head.x, head.y - 1.5)], width: 1.25), fill: deepGreen),
            Shape(path: leaf(from: CGPoint(x: 6.5, y: 3.2), angle: 0.62, length: 4.2, width: 2.0), fill: leafGreen),
            Shape(path: leaf(from: CGPoint(x: 6.5 + lean * 0.3, y: 5.2), angle: .pi - 0.66, length: 3.8, width: 1.9), fill: leafGreen),
        ]
        if open {
            for petal in 0..<5 {
                let angle = .pi / 2 + CGFloat(petal) * 2 * .pi / 5
                shapes.append(Shape(path: circle(head.x + cos(angle) * 2.5, head.y + sin(angle) * 2.5, 2.1), fill: colors.petal))
            }
            return (shapes, { context in
                context.setFillColor(colors.heart)
                context.addPath(circle(head.x, head.y, 1.55))
                context.fillPath()
            })
        }
        shapes.append(Shape(path: ellipse(head.x, head.y, 3.6, 5.0), fill: colors.petal))
        return (shapes, { context in
            // The green it is still wrapped in.
            context.setFillColor(leafGreen)
            context.addPath(polygon([
                (head.x - 1.9, head.y - 1.0), (head.x - 0.2, head.y + 0.6), (head.x, head.y - 0.4),
                (head.x + 0.2, head.y + 0.6), (head.x + 1.9, head.y - 1.0), (head.x, head.y - 3.0),
            ]))
            context.fillPath()
        })
    }

    private static func mushroomParts(_ variety: Int) -> (shapes: [Shape], finish: (CGContext) -> Void) {
        let cap = capColor(variety)
        switch variety % Garden.varieties {
        case 0:
            // A red one with white spots.
            let hat = dome(from: 1.8, to: 13.2, brim: 5.8, top: 11.6)
            return ([
                Shape(path: roundedRect(6.0, 0, 3.0, 6.6, 1.2), fill: stalkCream),
                Shape(path: hat, fill: cap),
            ], { context in
                context.saveGState()
                context.addPath(hat)
                context.clip()
                context.setFillColor(color(1, 1, 1, 0.95))
                for spot in [(5.0, 8.8, 1.0), (8.5, 10.2, 0.9), (10.8, 7.8, 0.8), (7.4, 7.3, 0.6), (3.3, 7.0, 0.6)] {
                    context.addPath(circle(spot.0, spot.1, spot.2))
                }
                context.fillPath()
                context.restoreGState()
            })
        case 1:
            // A brown one on a stout stalk.
            return ([
                Shape(path: roundedRect(5.5, 0, 4.0, 6.8, 1.7), fill: stalkCream),
                Shape(path: dome(from: 2.6, to: 12.4, brim: 6.0, top: 11.2), fill: cap),
            ], { context in
                context.setFillColor(color(1, 1, 1, 0.28))
                context.addPath(ellipse(5.9, 9.4, 3.4, 1.4))
                context.fillPath()
            })
        case 2:
            // A yellow funnel.
            return ([
                Shape(path: polygon([(6.4, 0), (8.6, 0), (11.6, 8.2), (3.4, 8.2)]), fill: cap),
                Shape(path: ellipse(7.5, 8.4, 10.6, 3.2), fill: color(0.99, 0.82, 0.40)),
            ], { context in
                // The folds that run down under it.
                context.setStrokeColor(color(0.84, 0.56, 0.16, 0.8))
                context.setLineWidth(0.5)
                for fold in [(5.6, 6.4, 6.9, 1.6), (7.5, 6.6, 7.5, 1.4), (9.4, 6.4, 8.1, 1.6)] {
                    context.move(to: CGPoint(x: fold.0, y: fold.1))
                    context.addLine(to: CGPoint(x: fold.2, y: fold.3))
                }
                context.strokePath()
            })
        default:
            // A pair of small pale ones.
            return ([
                Shape(path: roundedRect(4.3, 0, 1.5, 5.6, 0.6), fill: stalkCream),
                Shape(path: roundedRect(9.4, 0, 1.4, 3.8, 0.6), fill: stalkCream),
                Shape(path: dome(from: 2.0, to: 8.0, brim: 5.2, top: 8.8), fill: cap),
                Shape(path: dome(from: 7.6, to: 12.6, brim: 3.5, top: 6.4), fill: cap),
            ], { _ in })
        }
    }

    /// One plant at one stage of its growth: 1 a shoot, 2 half grown, 3 full grown.
    static func plant(_ kind: Garden.Kind, variety: Int, stage: Int) -> CGImage? {
        let size = plantSize(kind, stage: stage)
        if stage <= 1 {
            return drawPoints(width: size.width, height: size.height) { context in
                if kind == .mushroom {
                    // A button, just showing.
                    paint([
                        Shape(path: roundedRect(2.7, 0, 1.6, 2.6, 0.6), fill: stalkCream),
                        Shape(path: ellipse(3.5, 3.0, 4.8, 3.2), fill: capColor(variety)),
                    ], in: context, outline: 1.2)
                } else {
                    // Two seed leaves on a thread of stem.
                    paint([
                        Shape(path: stroke([(4.5, 0), (4.5, 3.2)], width: 1.0), fill: deepGreen),
                        Shape(path: leaf(from: CGPoint(x: 4.5, y: 3.0), angle: 0.6, length: 3.6, width: 1.9), fill: leafGreen),
                        Shape(path: leaf(from: CGPoint(x: 4.5, y: 3.0), angle: .pi - 0.6, length: 3.6, width: 1.9), fill: leafGreen),
                    ], in: context, outline: 1.2)
                }
            }
        }
        let full = fullSize(kind)
        let scale: CGFloat = stage == 2 ? halfGrown : 1
        return drawPoints(width: size.width, height: size.height) { context in
            // Stood on the bottom of the canvas, in the middle of it, however small it is drawn.
            context.translateBy(x: size.width / 2, y: 0)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -full.width / 2, y: 0)
            let outline = 1.5 / scale
            switch kind {
            case .grass:
                paint(grassShapes(variety), in: context, outline: outline * 0.8)
            case .flower:
                let parts = flowerParts(variety, open: stage >= Garden.fullStage)
                paint(parts.shapes, in: context, outline: outline)
                parts.finish(context)
            case .mushroom:
                let parts = mushroomParts(variety)
                paint(parts.shapes, in: context, outline: outline)
                parts.finish(context)
            }
        }
    }

    /// The pictures here, with names, for looking them over during development.
    static func gardenCatalogue() -> [(name: String, image: CGImage?)] {
        var all: [(String, CGImage?)] = []
        for kind in Garden.Kind.allCases {
            let name = ["grass", "flower", "mushroom"][kind.rawValue]
            for variety in 0..<Garden.varieties {
                for stage in 1...Garden.fullStage {
                    all.append(("garden-\(name)\(variety)-\(stage)", plant(kind, variety: variety, stage: stage)))
                }
            }
        }
        return all
    }
}
