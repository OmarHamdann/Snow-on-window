import AppKit
import SnowCore

// Pictures for the penguins' igloo.

extension Artwork {
    /// The picture of the igloo is a little bigger than the igloo, for the rim round its door,
    /// the snow at its foot and the softness of its edge.
    static let iglooSize = CGSize(width: Igloo.width + 20, height: Igloo.height + 12)
    /// Where the middle of its foot is within the picture.
    static let iglooFoot = CGPoint(x: iglooSize.width / 2, y: 5)

    /// The outline of the way in, within the igloo: an arch standing on its foot.
    static func iglooDoor(width: CGFloat = Igloo.doorWidth, height: CGFloat = Igloo.doorHeight) -> CGPath {
        let middle = Igloo.width / 2
        let path = CGMutablePath()
        let half = width / 2
        path.move(to: CGPoint(x: middle - half, y: 0))
        path.addLine(to: CGPoint(x: middle - half, y: height - half))
        path.addArc(center: CGPoint(x: middle, y: height - half), radius: half, startAngle: .pi, endAngle: 0, clockwise: true)
        path.addLine(to: CGPoint(x: middle + half, y: 0))
        path.closeSubpath()
        return path
    }

    /// The igloo: a dome of snow blocks with an arched way in at the front.
    static func igloo() -> CGImage? {
        let ice = color(0.58, 0.72, 0.90)
        return drawPoints(width: iglooSize.width, height: iglooSize.height) { context in
            context.translateBy(x: iglooFoot.x - Igloo.width / 2, y: iglooFoot.y)

            // The snow it stands in, banked up a little against the wall on either side.
            context.setFillColor(color(0.95, 0.97, 1.0, 0.96))
            for (x, width) in [(-7.0, 30.0), (Double(Igloo.width) - 23, 30.0)] as [(Double, Double)] {
                context.fillEllipse(in: CGRect(x: x, y: -4.5, width: width, height: 10))
            }

            // The dome.
            let dome = CGMutablePath()
            dome.addEllipse(in: CGRect(x: 0, y: -Igloo.height, width: Igloo.width, height: Igloo.height * 2))
            context.saveGState()
            context.clip(to: CGRect(x: -2, y: 0, width: Igloo.width + 4, height: Igloo.height + 4))
            context.addPath(dome)
            context.clip()
            if let snow = CGGradient(
                colorsSpace: colorSpace,
                colors: [color(0.80, 0.88, 0.97), color(0.93, 0.96, 1.0), color(1, 1, 1)] as CFArray,
                locations: [0, 0.45, 1]
            ) {
                context.drawLinearGradient(
                    snow, start: .zero, end: CGPoint(x: 0, y: Igloo.height), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            }
            // Light from the upper left, shade to the lower right, as on everything else here.
            context.saveGState()
            context.translateBy(x: Igloo.width * 0.3, y: Igloo.height * 0.72)
            radialGlow(context, radius: Igloo.width * 0.5, colors: [color(1, 1, 1, 0.75), color(1, 1, 1, 0)], locations: [0, 1])
            context.restoreGState()
            context.saveGState()
            context.translateBy(x: Igloo.width * 0.98, y: Igloo.height * 0.1)
            radialGlow(
                context, radius: Igloo.width * 0.5, colors: [color(0.52, 0.66, 0.88, 0.42), color(0.52, 0.66, 0.88, 0)], locations: [0, 1]
            )
            context.restoreGState()

            // The blocks: a faint line where each meets the next, and a brighter one under it
            // where the block below catches the light.
            for block in Igloo.blocks() {
                let frame = block.frame
                context.setStrokeColor(color(1, 1, 1, 0.8))
                context.setLineWidth(0.9)
                context.move(to: CGPoint(x: frame.minX + 1.2, y: frame.maxY - 1.1))
                context.addLine(to: CGPoint(x: frame.maxX - 1.2, y: frame.maxY - 1.1))
                context.strokePath()
                context.setStrokeColor(ice.copy(alpha: 0.62) ?? ice)
                context.setLineWidth(0.9)
                context.move(to: CGPoint(x: frame.minX, y: frame.maxY))
                context.addLine(to: CGPoint(x: frame.maxX, y: frame.maxY))
                context.move(to: CGPoint(x: frame.maxX, y: frame.minY))
                context.addLine(to: CGPoint(x: frame.maxX, y: frame.maxY))
                context.strokePath()
            }
            context.restoreGState()

            // Its outline.
            context.saveGState()
            context.clip(to: CGRect(x: -2, y: 0, width: Igloo.width + 4, height: Igloo.height + 4))
            context.addPath(dome)
            context.setStrokeColor(ice.copy(alpha: 0.9) ?? ice)
            context.setLineWidth(1.3)
            context.strokePath()
            context.restoreGState()

            // The way in: a rim of blocks standing a little proud of the wall, and the dark inside.
            let rim = iglooDoor(width: Igloo.doorWidth + 13, height: Igloo.doorHeight + 6.5)
            context.addPath(rim)
            context.setFillColor(color(0.97, 0.98, 1.0))
            context.fillPath()
            context.saveGState()
            context.addPath(rim)
            context.clip()
            context.translateBy(x: Igloo.width / 2 + 16, y: 4)
            radialGlow(context, radius: 26, colors: [color(0.56, 0.69, 0.89, 0.5), color(0.56, 0.69, 0.89, 0)], locations: [0, 1])
            context.restoreGState()
            // The joints between the blocks of the rim, fanned round the arch.
            let middle = CGPoint(x: Igloo.width / 2, y: Igloo.doorHeight - Igloo.doorWidth / 2)
            context.setStrokeColor(ice.copy(alpha: 0.6) ?? ice)
            context.setLineWidth(0.8)
            for step in 0...6 {
                let angle = CGFloat.pi * CGFloat(step) / 6
                let inner = Igloo.doorWidth / 2
                let outer = inner + 6.5
                context.move(to: CGPoint(x: middle.x + cos(angle) * inner, y: middle.y + sin(angle) * inner))
                context.addLine(to: CGPoint(x: middle.x + cos(angle) * outer, y: middle.y + sin(angle) * outer))
            }
            for y in [middle.y * 0.36, middle.y * 0.72] as [CGFloat] {
                for side in [-1, 1] as [CGFloat] {
                    context.move(to: CGPoint(x: middle.x + side * Igloo.doorWidth / 2, y: y))
                    context.addLine(to: CGPoint(x: middle.x + side * (Igloo.doorWidth / 2 + 6.5), y: y))
                }
            }
            context.strokePath()
            context.addPath(rim)
            context.setStrokeColor(ice.copy(alpha: 0.9) ?? ice)
            context.setLineWidth(1.1)
            context.strokePath()

            let door = iglooDoor()
            context.saveGState()
            context.addPath(door)
            context.clip()
            if let dark = CGGradient(
                colorsSpace: colorSpace,
                colors: [color(0.16, 0.21, 0.34), color(0.07, 0.09, 0.17)] as CFArray, locations: [0, 1]
            ) {
                context.drawLinearGradient(dark, start: .zero, end: CGPoint(x: 0, y: Igloo.doorHeight), options: [])
            }
            // The floor of the tunnel, where a little light gets in.
            context.setFillColor(color(0.62, 0.72, 0.88, 0.55))
            context.fillEllipse(in: CGRect(x: Igloo.width / 2 - Igloo.doorWidth / 2 - 2, y: -5, width: Igloo.doorWidth + 4, height: 9))
            context.restoreGState()
            context.addPath(door)
            context.setStrokeColor(color(0.36, 0.48, 0.70, 0.9))
            context.setLineWidth(1)
            context.strokePath()
        }
    }

    /// Lamplight in the way in, for when somebody is at home after dark. The same size as the
    /// picture of the igloo, to lie over it.
    static func iglooGlow() -> CGImage? {
        drawPoints(width: iglooSize.width, height: iglooSize.height) { context in
            context.translateBy(x: iglooFoot.x - Igloo.width / 2, y: iglooFoot.y)
            // It spills a little way out on to the snow in front.
            context.saveGState()
            context.translateBy(x: Igloo.width / 2, y: 1)
            context.scaleBy(x: 1, y: 0.28)
            radialGlow(context, radius: 30, colors: [color(1, 0.84, 0.5, 0.5), color(1, 0.84, 0.5, 0)], locations: [0, 1])
            context.restoreGState()
            context.addPath(iglooDoor(width: Igloo.doorWidth - 1, height: Igloo.doorHeight - 0.5))
            context.clip()
            context.translateBy(x: Igloo.width / 2, y: Igloo.doorHeight * 0.3)
            radialGlow(
                context, radius: Igloo.doorHeight * 0.95,
                colors: [color(1, 0.93, 0.66, 0.98), color(1, 0.78, 0.38, 0.85), color(0.86, 0.5, 0.2, 0.3)],
                locations: [0, 0.5, 1]
            )
        }
    }

    static func iglooCatalogue() -> [(String, CGImage?)] {
        [("igloo", igloo()), ("igloo-glow", iglooGlow())]
    }
}
