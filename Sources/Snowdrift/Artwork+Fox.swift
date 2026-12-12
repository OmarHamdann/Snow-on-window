import AppKit

// The fox that comes out in the snow. Drawn here, in code; it faces right in every picture,
// and stands with its feet on the bottom of the picture.
extension Artwork {
    enum FoxPose: Int, CaseIterable {
        /// The two halves of its trot.
        case trotA, trotB
        /// Standing still with its ears up and one paw lifted.
        case listening
        case sitting
        /// Asleep, with its tail over its nose.
        case curled
        /// In the air, stretched out.
        case leaping
        /// Head-first in the snow: its back legs and its tail are all that show.
        case diving
    }

    static func foxSize(_ pose: FoxPose) -> CGSize {
        switch pose {
        case .trotA, .trotB: return CGSize(width: 50, height: 33)
        case .listening: return CGSize(width: 50, height: 36)
        case .sitting: return CGSize(width: 36, height: 37)
        case .curled: return CGSize(width: 40, height: 20)
        case .leaping: return CGSize(width: 52, height: 27)
        case .diving: return CGSize(width: 30, height: 36)
        }
    }

    /// How big a picture of the fox is shown: a little larger than it is drawn, which keeps
    /// it in proportion to the birds.
    static func foxShownSize(_ pose: FoxPose) -> CGSize {
        let drawn = foxSize(pose)
        return CGSize(width: drawn.width * 1.25, height: drawn.height * 1.25)
    }

    private static let foxCoat = color(0.87, 0.47, 0.19)
    private static let foxWhite = color(0.97, 0.95, 0.91)
    private static let foxSock = color(0.25, 0.18, 0.15)
    private static let foxDark = color(0.10, 0.08, 0.08)
    private static var foxPictures: [FoxPose: CGImage] = [:]

    /// One picture of the fox. Each is drawn once and kept.
    static func fox(_ pose: FoxPose) -> CGImage? {
        if let made = foxPictures[pose] { return made }
        let made: CGImage?
        switch pose {
        case .trotA: made = foxOnItsFeet(.trotA)
        case .trotB: made = foxOnItsFeet(.trotB)
        case .listening: made = foxOnItsFeet(.listening)
        case .sitting: made = foxSitting()
        case .curled: made = foxCurled()
        case .leaping: made = foxLeaping()
        case .diving: made = foxDiving()
        }
        foxPictures[pose] = made
        return made
    }

    /// An ellipse turned about its own middle.
    private static func tilted(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ angle: CGFloat) -> CGPath {
        var transform = CGAffineTransform(translationX: x, y: y).rotated(by: angle)
        return CGPath(ellipseIn: CGRect(x: -width / 2, y: -height / 2, width: width, height: height), transform: &transform)
    }

    /// Its head, with the middle of it at (x, y): the shapes to outline, and what is drawn on them afterwards.
    private static func foxHead(_ x: CGFloat, _ y: CGFloat, earsBack: Bool = false) -> (shapes: [Shape], finish: (CGContext) -> Void) {
        let head = ellipse(x, y, 11, 9.5)
        let snout = polygon([(x + 3, y + 2.2), (x + 10.2, y - 1.4), (x + 3.5, y - 3.4)])
        let ears: [CGPath]
        let tips: [CGPath]
        if earsBack {
            ears = [
                polygon([(x - 5, y + 2.7), (x - 6.9, y + 7.7), (x - 1.5, y + 4.5)]),
                polygon([(x - 1.5, y + 4.1), (x - 1.9, y + 8.9), (x + 2.1, y + 4.1)]),
            ]
            tips = [
                polygon([(x - 6.1, y + 5.6), (x - 6.9, y + 7.7), (x - 4.6, y + 6.3)]),
                polygon([(x - 1.8, y + 6.8), (x - 1.9, y + 8.9), (x - 0.2, y + 6.8)]),
            ]
        } else {
            ears = [
                polygon([(x - 4.3, y + 2.8), (x - 3.7, y + 8.6), (x - 0.3, y + 4.0)]),
                polygon([(x - 0.5, y + 4.0), (x + 1.9, y + 8.8), (x + 3.5, y + 3.0)]),
            ]
            tips = [
                polygon([(x - 4.0, y + 6.0), (x - 3.7, y + 8.6), (x - 2.2, y + 6.5)]),
                polygon([(x + 0.8, y + 6.7), (x + 1.9, y + 8.8), (x + 2.7, y + 6.0)]),
            ]
        }
        let shapes = [Shape(path: head, fill: foxCoat), Shape(path: snout, fill: foxCoat)]
            + ears.map { Shape(path: $0, fill: foxCoat) }
        return (shapes, { context in
            // White along its jaw, dark tips to its ears, a nose and an eye.
            context.saveGState()
            context.addPath(head)
            context.addPath(snout)
            context.clip()
            context.setFillColor(foxWhite)
            context.addPath(tilted(x + 4, y - 3.2, 10.5, 4.4, -0.3))
            context.fillPath()
            context.restoreGState()
            context.setFillColor(foxSock)
            for tip in tips { context.addPath(tip) }
            context.fillPath()
            context.setFillColor(foxDark)
            context.addPath(circle(x + 9.6, y - 1.2, 1.0))
            context.addPath(circle(x + 2.1, y + 1.0, 0.85))
            context.fillPath()
        })
    }

    private static func foxOnItsFeet(_ pose: FoxPose) -> CGImage? {
        let size = foxSize(pose)
        return drawPoints(width: size.width, height: size.height) { context in
            let legs: [CGPath]
            let tail: CGPath
            let tip: CGPath
            let headAt: CGPoint
            switch pose {
            case .trotA:
                legs = [
                    stroke([(16, 13), (12.6, 6.4), (10.6, 1.3)], width: 2.6), stroke([(18, 13), (20.6, 6.6), (22.6, 1.3)], width: 2.6),
                    stroke([(28.5, 13), (26.4, 6.6), (24.2, 1.3)], width: 2.6), stroke([(30.5, 13), (33.6, 7), (36.4, 1.3)], width: 2.6),
                ]
                tail = tilted(9.5, 17, 19, 7.5, 0.22)
                tip = tilted(3.6, 15.7, 7.5, 5.6, 0.22)
                headAt = CGPoint(x: 38.5, y: 23)
            case .trotB:
                legs = [
                    stroke([(16, 13), (17, 6.4), (18.6, 1.3)], width: 2.6), stroke([(18, 13), (16.4, 6.4), (14.2, 1.3)], width: 2.6),
                    stroke([(28.5, 13), (30.6, 6.6), (32.2, 1.3)], width: 2.6), stroke([(30.5, 13), (29.6, 6.6), (27.8, 1.3)], width: 2.6),
                ]
                tail = tilted(9.5, 18, 19, 7.5, 0.34)
                tip = tilted(3.8, 16.0, 7.5, 5.6, 0.34)
                headAt = CGPoint(x: 38.5, y: 22.4)
            default:
                legs = [
                    stroke([(16, 13), (15.6, 1.3)], width: 2.6), stroke([(18.6, 13), (19.2, 1.3)], width: 2.6),
                    stroke([(28.6, 13), (28.6, 1.3)], width: 2.6), stroke([(31, 13), (34, 9.4), (32.6, 5.8)], width: 2.6),
                ]
                tail = tilted(8.8, 13.6, 18, 7.2, 0.6)
                tip = tilted(3.9, 10.2, 7.2, 5.6, 0.6)
                headAt = CGPoint(x: 38, y: 25.6)
            }
            let body = ellipse(23, 16, 25, 11)
            let neck = tilted(33.6, 19.4 + (headAt.y - 23) * 0.4, 10, 8.6, 0.6)
            let head = foxHead(headAt.x, headAt.y)
            paint(
                legs.map { Shape(path: $0, fill: foxSock) }
                    + [Shape(path: tail, fill: foxCoat), Shape(path: body, fill: foxCoat), Shape(path: neck, fill: foxCoat)]
                    + head.shapes,
                in: context, outline: 2
            )
            // The white tip of its brush, and its white chest.
            context.saveGState()
            context.addPath(tail)
            context.clip()
            context.setFillColor(foxWhite)
            context.addPath(tip)
            context.fillPath()
            context.restoreGState()
            context.saveGState()
            context.addPath(body)
            context.addPath(neck)
            context.clip()
            context.setFillColor(foxWhite)
            context.addPath(ellipse(32.4, 14.2, 9, 9.4))
            context.fillPath()
            context.restoreGState()
            head.finish(context)
        }
    }

    private static func foxSitting() -> CGImage? {
        let size = foxSize(.sitting)
        return drawPoints(width: size.width, height: size.height) { context in
            let tail = tilted(11, 4.4, 20, 6.8, 0.05)
            let body = tilted(17.4, 13.2, 15, 22, -0.18)
            let legs = [stroke([(19.6, 12), (20, 1.3)], width: 2.6), stroke([(22.4, 13), (23.2, 1.3)], width: 2.6)]
            let head = foxHead(23.5, 27)
            paint(
                [Shape(path: tail, fill: foxCoat), Shape(path: body, fill: foxCoat)]
                    + legs.map { Shape(path: $0, fill: foxSock) } + head.shapes,
                in: context, outline: 2
            )
            context.saveGState()
            context.addPath(tail)
            context.clip()
            context.setFillColor(foxWhite)
            context.addPath(tilted(3.4, 4.2, 7, 5.4, 0.05))
            context.fillPath()
            context.restoreGState()
            context.saveGState()
            context.addPath(body)
            context.clip()
            context.setFillColor(foxWhite)
            context.addPath(ellipse(21.6, 15.6, 8, 12))
            context.fillPath()
            context.restoreGState()
            context.setFillColor(foxSock)
            for leg in legs { context.addPath(leg) }
            context.fillPath()
            head.finish(context)
        }
    }

    private static func foxCurled() -> CGImage? {
        let size = foxSize(.curled)
        return drawPoints(width: size.width, height: size.height) { context in
            let body = ellipse(18.6, 8.2, 31, 14.6)
            let head = ellipse(28.6, 9.2, 11, 8.6)
            let ears = [
                polygon([(24.6, 12.0), (25.2, 17.6), (28.8, 13.2)]),
                polygon([(28.6, 13.0), (31.2, 17.6), (32.6, 12.2)]),
            ]
            let tail = tilted(23.5, 4.6, 27, 6.8, 0.05)
            paint(
                [Shape(path: body, fill: foxCoat), Shape(path: head, fill: foxCoat)]
                    + ears.map { Shape(path: $0, fill: foxCoat) } + [Shape(path: tail, fill: foxCoat)],
                in: context, outline: 2
            )
            // Its tail lies round in front of it, with the white tip over its nose.
            context.saveGState()
            context.addPath(tail)
            context.clip()
            context.setFillColor(foxWhite)
            context.addPath(tilted(34.4, 5.2, 8.6, 6, 0.05))
            context.fillPath()
            context.restoreGState()
            context.setFillColor(foxSock)
            context.addPath(polygon([(24.8, 15.0), (25.2, 17.6), (26.8, 15.6)]))
            context.addPath(polygon([(30.2, 15.6), (31.2, 17.6), (31.9, 14.9)]))
            context.fillPath()
            // An eye shut, and the line of its haunch.
            context.setStrokeColor(foxDark)
            context.setLineWidth(0.8)
            context.setLineCap(.round)
            context.move(to: CGPoint(x: 28.6, y: 10.4))
            context.addQuadCurve(to: CGPoint(x: 31.2, y: 10.2), control: CGPoint(x: 30, y: 9.4))
            context.strokePath()
            context.setStrokeColor(color(0.70, 0.35, 0.13))
            context.move(to: CGPoint(x: 8.6, y: 6.2))
            context.addQuadCurve(to: CGPoint(x: 14.4, y: 13.6), control: CGPoint(x: 8.4, y: 12.2))
            context.strokePath()
            // And of the top of its tail, where it lies along its side.
            context.move(to: CGPoint(x: 11.6, y: 6.6))
            context.addQuadCurve(to: CGPoint(x: 31.6, y: 8.0), control: CGPoint(x: 22, y: 9.0))
            context.strokePath()
        }
    }

    private static func foxLeaping() -> CGImage? {
        let size = foxSize(.leaping)
        return drawPoints(width: size.width, height: size.height) { context in
            let tail = tilted(8.6, 13.4, 18, 6.6, 0)
            let legs = [
                stroke([(15, 11.4), (9.2, 6.8), (4.6, 5.2)], width: 2.6), stroke([(17, 11.4), (12.2, 5.2), (8.2, 3.2)], width: 2.6),
                stroke([(30, 11.4), (35, 4.8), (39, 2.8)], width: 2.6), stroke([(32, 11.4), (38, 6.2), (42.4, 4.2)], width: 2.6),
            ]
            let body = ellipse(24, 13.6, 26, 9.6)
            let head = foxHead(39.5, 16.6, earsBack: true)
            paint(
                legs.map { Shape(path: $0, fill: foxSock) }
                    + [Shape(path: tail, fill: foxCoat), Shape(path: body, fill: foxCoat)] + head.shapes,
                in: context, outline: 2
            )
            context.saveGState()
            context.addPath(tail)
            context.clip()
            context.setFillColor(foxWhite)
            context.addPath(ellipse(2.8, 13.4, 6.8, 5.4))
            context.fillPath()
            context.restoreGState()
            context.saveGState()
            context.addPath(body)
            context.clip()
            context.setFillColor(foxWhite)
            context.addPath(ellipse(32, 11.4, 10, 6))
            context.fillPath()
            context.restoreGState()
            head.finish(context)
        }
    }

    private static func foxDiving() -> CGImage? {
        let size = foxSize(.diving)
        return drawPoints(width: size.width, height: size.height) { context in
            let body = ellipse(14, 7.6, 13.6, 19)
            let legs = [
                stroke([(10.4, 13), (6.6, 19.4), (4.6, 24.4)], width: 2.6),
                stroke([(17.6, 13), (22.4, 18.6), (25.4, 22.6)], width: 2.6),
            ]
            let tail = tilted(14.8, 25, 8.4, 19, -0.12)
            paint(
                [Shape(path: tail, fill: foxCoat)] + legs.map { Shape(path: $0, fill: foxSock) }
                    + [Shape(path: body, fill: foxCoat)],
                in: context, outline: 2
            )
            context.saveGState()
            context.addPath(tail)
            context.clip()
            context.setFillColor(foxWhite)
            context.addPath(tilted(15.8, 32.0, 7.6, 6.6, -0.12))
            context.fillPath()
            context.restoreGState()
            // The snow it has gone into, thrown up round it.
            context.setFillColor(color(0.80, 0.87, 0.96))
            context.addPath(ellipse(14, 1.6, 27, 6.4))
            context.fillPath()
            context.setFillColor(color(1, 1, 1))
            context.addPath(ellipse(14, 2.2, 25, 5.2))
            context.addPath(circle(5.4, 4.4, 2.3))
            context.addPath(circle(22.8, 4.2, 2.6))
            context.addPath(circle(14.2, 5.0, 2.0))
            context.fillPath()
        }
    }

    /// The pictures here, with names, for looking them over during development.
    static func foxCatalogue() -> [(name: String, image: CGImage?)] {
        [
            ("fox-trot-a", fox(.trotA)), ("fox-trot-b", fox(.trotB)), ("fox-listening", fox(.listening)),
            ("fox-sitting", fox(.sitting)), ("fox-curled", fox(.curled)), ("fox-leaping", fox(.leaping)),
            ("fox-diving", fox(.diving)),
        ]
    }
}
