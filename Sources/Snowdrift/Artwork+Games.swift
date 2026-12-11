import AppKit
import CoreText
import SnowCore

// Pictures for the snowball games: tin cans, skittles of ice, and the board the score is kept on.

extension Artwork {
    /// The colours of the labels on the cans.
    static let tinCanLabels: [(CGFloat, CGFloat, CGFloat)] = [
        (0.84, 0.22, 0.20), (0.18, 0.46, 0.78), (0.22, 0.62, 0.36), (0.93, 0.68, 0.16),
    ]

    /// A tin can: bright metal with ribs, and a paper label round its middle.
    static func tinCan(_ look: Int) -> CGImage? {
        let size = KnockGame.pieceSize(of: .tinCans)
        let (red, green, blue) = tinCanLabels[abs(look) % tinCanLabels.count]
        return drawPoints(width: size.width, height: size.height) { context in
            let body = CGRect(x: 0.8, y: 0.6, width: size.width - 1.6, height: size.height - 1.2)
            let shape = CGPath(roundedRect: body, cornerWidth: 1.6, cornerHeight: 1.6, transform: nil)
            context.saveGState()
            context.addPath(shape)
            context.clip()
            // Round metal: dark at the sides, bright where the light falls, a little left of middle.
            if let metal = CGGradient(
                colorsSpace: colorSpace,
                colors: [color(0.50, 0.54, 0.60), color(0.93, 0.95, 0.97), color(0.72, 0.75, 0.80), color(0.44, 0.47, 0.53)] as CFArray,
                locations: [0, 0.32, 0.7, 1]
            ) {
                context.drawLinearGradient(metal, start: CGPoint(x: body.minX, y: 0), end: CGPoint(x: body.maxX, y: 0), options: [])
            }
            // The label, shaded round the can as the metal is.
            let label = CGRect(x: body.minX, y: body.minY + 4.2, width: body.width, height: body.height - 8.4)
            context.saveGState()
            context.clip(to: label)
            if let paper = CGGradient(
                colorsSpace: colorSpace,
                colors: [
                    color(red * 0.62, green * 0.62, blue * 0.62), color(min(red * 1.15, 1), min(green * 1.15, 1), min(blue * 1.15, 1)),
                    color(red * 0.86, green * 0.86, blue * 0.86), color(red * 0.55, green * 0.55, blue * 0.55),
                ] as CFArray,
                locations: [0, 0.32, 0.7, 1]
            ) {
                context.drawLinearGradient(paper, start: CGPoint(x: body.minX, y: 0), end: CGPoint(x: body.maxX, y: 0), options: [])
            }
            context.restoreGState()
            // A pale band across the label, as most labels have.
            context.setFillColor(color(1, 1, 1, 0.82))
            context.fill(CGRect(x: body.minX, y: label.midY - 1.5, width: body.width, height: 3))
            // The ribs above and below it.
            context.setStrokeColor(color(0.36, 0.40, 0.46, 0.7))
            context.setLineWidth(0.5)
            for y in [body.minY + 1.5, body.minY + 2.9, body.maxY - 1.5, body.maxY - 2.9] as [CGFloat] {
                context.move(to: CGPoint(x: body.minX, y: y))
                context.addLine(to: CGPoint(x: body.maxX, y: y))
            }
            context.strokePath()
            context.restoreGState()
            context.addPath(shape)
            context.setStrokeColor(color(0.30, 0.33, 0.40, 0.9))
            context.setLineWidth(0.7)
            context.strokePath()
        }
    }

    /// A skittle made of ice: clear, pale blue, with the light caught down one side.
    static func skittle() -> CGImage? {
        let size = KnockGame.pieceSize(of: .skittles)
        return drawPoints(width: size.width, height: size.height) { context in
            let middle = size.width / 2
            // Half its outline, from the foot up to the top of its head; the other half mirrors it.
            let shape = CGMutablePath()
            shape.move(to: CGPoint(x: middle - 3.4, y: 0.6))
            shape.addCurve(
                to: CGPoint(x: middle - 2.0, y: 16.4),
                control1: CGPoint(x: middle - 6.4, y: 5.0), control2: CGPoint(x: middle - 5.2, y: 12.4)
            )
            shape.addCurve(
                to: CGPoint(x: middle, y: 26.4),
                control1: CGPoint(x: middle - 0.6, y: 19.0), control2: CGPoint(x: middle - 5.4, y: 26.2)
            )
            shape.addCurve(
                to: CGPoint(x: middle + 2.0, y: 16.4),
                control1: CGPoint(x: middle + 5.4, y: 26.2), control2: CGPoint(x: middle + 0.6, y: 19.0)
            )
            shape.addCurve(
                to: CGPoint(x: middle + 3.4, y: 0.6),
                control1: CGPoint(x: middle + 5.2, y: 12.4), control2: CGPoint(x: middle + 6.4, y: 5.0)
            )
            shape.closeSubpath()
            context.saveGState()
            context.addPath(shape)
            context.clip()
            if let ice = CGGradient(
                colorsSpace: colorSpace,
                colors: [color(0.58, 0.78, 0.94, 0.94), color(0.90, 0.97, 1.0, 0.9), color(0.66, 0.84, 0.97, 0.92), color(0.44, 0.66, 0.88, 0.95)] as CFArray,
                locations: [0, 0.3, 0.62, 1]
            ) {
                context.drawLinearGradient(ice, start: .zero, end: CGPoint(x: size.width, y: 0), options: [])
            }
            // A band round its neck, of a deeper blue.
            context.setFillColor(color(0.24, 0.48, 0.80, 0.8))
            context.fill(CGRect(x: 0, y: 15.3, width: size.width, height: 2))
            // And a streak of light down its side.
            context.setStrokeColor(color(1, 1, 1, 0.85))
            context.setLineWidth(1)
            context.setLineCap(.round)
            context.move(to: CGPoint(x: middle - 2.2, y: 4.5))
            context.addLine(to: CGPoint(x: middle - 2.9, y: 11.5))
            context.move(to: CGPoint(x: middle - 1.4, y: 20.6))
            context.addLine(to: CGPoint(x: middle - 1.7, y: 23.0))
            context.strokePath()
            context.restoreGState()
            context.addPath(shape)
            context.setStrokeColor(color(0.30, 0.52, 0.80, 0.9))
            context.setLineWidth(0.7)
            context.strokePath()
        }
    }

    static let scoreSignSize = CGSize(width: 36, height: 44)

    /// The board the score is kept on: a slate on a post. Chalked on it, beside a snowball, is
    /// how many snowballs this round has taken so far, and beside a star the fewest the lot has
    /// ever been cleared with.
    /// - Parameters:
    ///   - spent: How many snowballs have been thrown at it this round.
    ///   - best: The fewest snowballs it has been cleared with, if it ever has been.
    static func scoreSign(spent: Int, best: Int?) -> CGImage? {
        let size = scoreSignSize
        return drawPoints(width: size.width, height: size.height) { context in
            // The post.
            context.setFillColor(color(0.52, 0.36, 0.20))
            context.fill(CGRect(x: size.width / 2 - 1.5, y: 0, width: 3, height: 15))
            // The board: a slate in a wooden frame.
            let board = CGRect(x: 1.5, y: 13, width: size.width - 3, height: size.height - 14.5)
            let frame = CGPath(roundedRect: board, cornerWidth: 2.5, cornerHeight: 2.5, transform: nil)
            context.addPath(frame)
            context.setFillColor(color(0.62, 0.44, 0.24))
            context.fillPath()
            let slate = board.insetBy(dx: 2, dy: 2)
            context.addPath(CGPath(roundedRect: slate, cornerWidth: 1.4, cornerHeight: 1.4, transform: nil))
            context.setFillColor(color(0.17, 0.21, 0.25))
            context.fillPath()
            context.addPath(frame)
            context.setStrokeColor(color(0.36, 0.24, 0.12))
            context.setLineWidth(0.7)
            context.strokePath()

            // Chalked on it.
            let chalk = color(0.96, 0.96, 0.92)
            let upper = best == nil ? slate.midY : slate.midY + 6.2
            // A number much over a hundred would not fit, and says nothing a hundred does not.
            let count = "\(min(spent, 199))"
            let wide = textWidth(count, size: 11)
            var left = slate.midX - (wide + 10.5) / 2
            context.setFillColor(chalk)
            context.fillEllipse(in: CGRect(x: left, y: upper - 3.6, width: 7.2, height: 7.2))
            context.setFillColor(color(0.70, 0.76, 0.84))
            context.fillEllipse(in: CGRect(x: left + 3.2, y: upper - 2.6, width: 3, height: 3))
            drawText(count, in: context, centredAt: CGPoint(x: left + 10.5 + wide / 2, y: upper), size: 11, color: chalk)
            if let best {
                let gold = color(1.0, 0.82, 0.32)
                let words = "\(min(best, 199))"
                let wide = textWidth(words, size: 9.5)
                left = slate.midX - (wide + 10) / 2
                context.addPath(starPath(radius: 3.7, at: CGPoint(x: left + 3.7, y: slate.midY - 6.4)))
                context.setFillColor(gold)
                context.fillPath()
                drawText(words, in: context, centredAt: CGPoint(x: left + 10 + wide / 2, y: slate.midY - 6.8), size: 9.5, color: gold)
            }
        }
    }

    private static func line(_ text: String, size: CGFloat, color: CGColor) -> CTLine {
        let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, size, nil) ?? CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ]
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    }

    static func textWidth(_ text: String, size: CGFloat) -> CGFloat {
        CGFloat(CTLineGetTypographicBounds(line(text, size: size, color: color(0, 0, 0)), nil, nil, nil))
    }

    /// Draws a few characters with their middle at a point.
    static func drawText(_ text: String, in context: CGContext, centredAt point: CGPoint, size: CGFloat, color: CGColor) {
        let line = line(text, size: size, color: color)
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: point.x - bounds.midX, y: point.y - bounds.midY)
        CTLineDraw(line, context)
    }

    static func gamesCatalogue() -> [(String, CGImage?)] {
        [
            ("tin-can-0", tinCan(0)), ("tin-can-1", tinCan(1)), ("tin-can-2", tinCan(2)), ("tin-can-3", tinCan(3)),
            ("skittle", skittle()),
            ("score-sign-new", scoreSign(spent: 0, best: nil)), ("score-sign-best", scoreSign(spent: 4, best: 2)),
            ("score-sign-wide", scoreSign(spent: 27, best: 12)),
        ]
    }
}
