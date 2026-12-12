import AppKit

// The duck and ducklings that paddle on the puddles. Drawn here, in code, afloat: each faces
// right, and the water comes up to `waterline` points above the bottom of its picture.
extension Artwork {
    static let duckSize = CGSize(width: 29, height: 22)
    static let duckWaterline: CGFloat = 3
    static let ducklingSize = CGSize(width: 15, height: 12.5)
    static let ducklingWaterline: CGFloat = 2.4

    /// The ring the water makes round something floating in it.
    private static func ripple(from left: CGFloat, to right: CGFloat, at y: CGFloat, in context: CGContext) {
        context.setStrokeColor(color(1, 1, 1, 0.78))
        context.setLineWidth(0.9)
        context.setLineCap(.round)
        context.move(to: CGPoint(x: left, y: y))
        context.addQuadCurve(to: CGPoint(x: right, y: y), control: CGPoint(x: (left + right) / 2, y: y - 1.1))
        context.strokePath()
    }

    /// The duck: brown and speckled, with a blue flash on her wing.
    static func duck() -> CGImage? {
        drawPoints(width: duckSize.width, height: duckSize.height) { context in
            let feather = color(0.62, 0.47, 0.32)
            let dark = color(0.46, 0.33, 0.22)
            let pale = color(0.80, 0.68, 0.50)
            context.saveGState()
            // What is under the water is not seen.
            context.clip(to: CGRect(x: 0, y: duckWaterline - 0.5, width: duckSize.width, height: duckSize.height))
            let body = ellipse(12.5, 7.6, 21.5, 10.5)
            let tail = polygon([(1.2, 9.4), (4.6, 13.0), (6.4, 8.2)])
            let neck = stroke([(19.4, 9.4), (20.8, 15.6)], width: 4.6)
            let head = circle(21.6, 17.0, 3.9)
            let bill = polygon([(24.8, 17.9), (28.0, 16.7), (24.8, 15.6)])
            paint([
                Shape(path: tail, fill: dark),
                Shape(path: body, fill: feather),
                Shape(path: neck, fill: pale),
                Shape(path: head, fill: feather),
                Shape(path: bill, fill: color(0.95, 0.62, 0.18)),
            ], in: context, outline: 1.8)
            // Her folded wing, the flash of blue on it, and a paler breast.
            context.saveGState()
            context.addPath(body)
            context.clip()
            context.setFillColor(pale)
            context.addPath(ellipse(19.6, 6.4, 8, 7))
            context.fillPath()
            context.setFillColor(dark)
            context.addPath(ellipse(10.6, 8.8, 13, 5.8))
            context.fillPath()
            context.setFillColor(color(0.28, 0.46, 0.80))
            context.addPath(roundedRect(12.4, 7.4, 3.6, 1.7, 0.6))
            context.fillPath()
            context.restoreGState()
            // The dark line through her eye.
            context.setStrokeColor(dark)
            context.setLineWidth(0.9)
            context.setLineCap(.round)
            context.move(to: CGPoint(x: 18.6, y: 17.8))
            context.addLine(to: CGPoint(x: 24.6, y: 17.0))
            context.strokePath()
            context.setFillColor(color(0.08, 0.08, 0.10))
            context.addPath(circle(22.5, 17.5, 0.8))
            context.fillPath()
            context.restoreGState()
            ripple(from: 0.8, to: 25.4, at: duckWaterline, in: context)
        }
    }

    /// A duckling: yellow down, with a brown cap.
    static func duckling() -> CGImage? {
        drawPoints(width: ducklingSize.width, height: ducklingSize.height) { context in
            let down = color(0.98, 0.86, 0.38)
            context.saveGState()
            context.clip(to: CGRect(x: 0, y: ducklingWaterline - 0.4, width: ducklingSize.width, height: ducklingSize.height))
            let body = ellipse(6.4, 4.8, 9.8, 6.2)
            let head = circle(10.1, 8.6, 2.9)
            let bill = polygon([(12.4, 9.1), (14.2, 8.3), (12.4, 7.7)])
            paint([
                Shape(path: body, fill: down),
                Shape(path: head, fill: down),
                Shape(path: bill, fill: color(0.95, 0.60, 0.20)),
            ], in: context, outline: 1.5)
            context.saveGState()
            context.addPath(head)
            context.clip()
            context.setFillColor(color(0.62, 0.45, 0.22))
            context.addPath(ellipse(9.2, 11.0, 6.4, 3.6))
            context.fillPath()
            context.restoreGState()
            context.setFillColor(color(0.78, 0.62, 0.22))
            context.addPath(ellipse(5.2, 5.4, 5.0, 2.6))
            context.fillPath()
            context.setFillColor(color(0.08, 0.08, 0.10))
            context.addPath(circle(10.9, 8.9, 0.55))
            context.fillPath()
            context.restoreGState()
            ripple(from: 0.8, to: 12.8, at: ducklingWaterline, in: context)
        }
    }

    /// The pictures here, with names, for looking them over during development.
    static func duckCatalogue() -> [(name: String, image: CGImage?)] {
        [("duck", duck()), ("duckling", duckling())]
    }
}
