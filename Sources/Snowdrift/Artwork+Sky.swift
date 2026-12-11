import AppKit
import SnowCore

// Pictures for the weather that hangs in the air rather than falling: fog, the northern lights,
// and what crosses a clear sky.

extension Artwork {
    /// A bank of fog: a long soft shape, thickest in the middle, with no edge anywhere.
    /// Different seeds give differently shaped banks.
    static func fogBank(seed: UInt64) -> CGImage? {
        var generator = SeededGenerator(seed: seed)
        let width: CGFloat = 640
        let height: CGFloat = 224
        return draw(width: Int(width), height: Int(height)) { context in
            for index in 0..<22 {
                let along = CGFloat(index) / 21 - 0.5
                // Smaller towards the ends, so the bank tails off.
                let radius = width * CGFloat.random(in: 0.09...0.16, using: &generator) * (1 - 1.4 * along * along)
                let x = along * width * 0.66
                let y = height * CGFloat.random(in: -0.12...0.12, using: &generator)
                let alpha = CGFloat.random(in: 0.07...0.13, using: &generator)
                context.saveGState()
                context.translateBy(x: x, y: y)
                context.scaleBy(x: 1, y: 0.55)
                radialGlow(context, radius: radius,
                           colors: [color(0.95, 0.96, 0.98, alpha), color(0.95, 0.96, 0.98, alpha * 0.5), color(0.95, 0.96, 0.98, 0)],
                           locations: [0, 0.5, 1])
                context.restoreGState()
            }
        }
    }

    /// A band that is one colour at the bottom and fades to nothing at the top. It is a few
    /// pixels wide and is stretched across whatever it is put on.
    private static func fadingBand(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, alphas: [CGFloat], at locations: [CGFloat]) -> CGImage? {
        draw(width: 4, height: 128) { context in
            guard let gradient = CGGradient(
                colorsSpace: colorSpace, colors: alphas.map { color(red, green, blue, $0) } as CFArray, locations: locations
            ) else { return }
            context.drawLinearGradient(
                gradient, start: CGPoint(x: 0, y: -64), end: CGPoint(x: 0, y: 64),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }
    }

    /// Mist lying along the ground: thick at the bottom, gone by the top.
    static func groundMist() -> CGImage? {
        fadingBand(0.95, 0.96, 0.98, alphas: [0.5, 0.2, 0], at: [0, 0.45, 1])
    }

    /// The darkening of the upper sky at night, which the northern lights show against: nothing
    /// at the bottom, deepest at the top.
    static func nightVeil() -> CGImage? {
        fadingBand(0.02, 0.05, 0.16, alphas: [0, 0.1, 0.26], at: [0, 0.5, 1])
    }

    /// The colours a curtain of the northern lights can be: what it is along its lower edge,
    /// where it is brightest, and what it fades to at the top.
    enum AuroraHue: CaseIterable {
        case green, teal, violet

        var low: (CGFloat, CGFloat, CGFloat) {
            switch self {
            case .green: return (0.35, 1.0, 0.62)
            case .teal: return (0.30, 0.95, 0.85)
            case .violet: return (0.55, 0.95, 0.70)
            }
        }

        var high: (CGFloat, CGFloat, CGFloat) {
            switch self {
            case .green: return (0.45, 0.55, 1.0)
            case .teal: return (0.35, 0.75, 1.0)
            case .violet: return (0.85, 0.45, 0.95)
            }
        }
    }

    /// A curtain of the northern lights: fine rays of light standing on a wavy line, bright along
    /// the bottom and fading upward, in folds that are brighter in some places than others.
    static func auroraCurtain(seed: UInt64, hue: AuroraHue) -> CGImage? {
        var generator = SeededGenerator(seed: seed)
        let width = 768
        let height = 288
        // A few slow waves give the curtain its folds, its bright stretches and its dim ones.
        let waves = (0..<6).map { _ in
            (pace: CGFloat.random(in: 0.8...2.6, using: &generator), phase: CGFloat.random(in: 0...(2 * .pi), using: &generator))
        }
        func wave(_ index: Int, _ t: CGFloat, times: CGFloat = 1) -> CGFloat {
            sin(2 * .pi * waves[index].pace * times * t + waves[index].phase)
        }
        let low = hue.low
        let high = hue.high
        return draw(width: width, height: height) { context in
            context.translateBy(x: -CGFloat(width) / 2, y: -CGFloat(height) / 2)
            let step = 3
            for column in stride(from: 0, to: width, by: step) {
                let t = CGFloat(column) / CGFloat(width)
                let foot = 48 + 26 * wave(0, t) + 14 * wave(1, t, times: 2.3)
                let beat = (wave(2, t, times: 2) + wave(3, t, times: 3.4) + wave(4, t, times: 5)) / 3
                let bright = pow(min(max(0.5 + 0.5 * beat, 0), 1), 1.4)
                let reach = (100 + 90 * (0.5 + 0.5 * wave(5, t))) * CGFloat.random(in: 0.75...1, using: &generator)
                // Each end of the curtain fades away rather than stopping.
                let ends = min(t / 0.14, (1 - t) / 0.14, 1)
                let alpha = (0.25 + 0.75 * bright) * ends * ends * (3 - 2 * ends) * CGFloat.random(in: 0.8...1, using: &generator)
                guard let gradient = CGGradient(
                    colorsSpace: colorSpace,
                    colors: [
                        color(low.0, low.1, low.2, 0),
                        color(low.0, low.1, low.2, alpha * 0.95),
                        color((low.0 + high.0) / 2, (low.1 + high.1) / 2, (low.2 + high.2) / 2, alpha * 0.5),
                        color(high.0, high.1, high.2, 0),
                    ] as CFArray,
                    locations: [0, 0.07, 0.42, 1]
                ) else { continue }
                context.saveGState()
                context.clip(to: CGRect(x: CGFloat(column), y: foot - 8, width: CGFloat(step), height: reach + 8))
                context.drawLinearGradient(
                    gradient, start: CGPoint(x: 0, y: foot - 8), end: CGPoint(x: 0, y: foot + reach), options: []
                )
                context.restoreGState()
            }
        }
    }

    /// The size a swallow is drawn at, in points.
    static let swallowSize = CGSize(width: 24, height: 12)

    /// A swallow as it is seen from below, wings spread and tail forked, flying up the page:
    /// it is turned a quarter to fly across the screen.
    static func swallow() -> CGImage? {
        drawPoints(width: swallowSize.width, height: swallowSize.height) { context in
            // The wings sweep back from the shoulders to their tips, which trail behind.
            let wings = CGMutablePath()
            wings.move(to: CGPoint(x: 12, y: 9))
            wings.addQuadCurve(to: CGPoint(x: 0.7, y: 4.4), control: CGPoint(x: 5.2, y: 10))
            wings.addQuadCurve(to: CGPoint(x: 12, y: 6.4), control: CGPoint(x: 6.4, y: 6.6))
            wings.addQuadCurve(to: CGPoint(x: 23.3, y: 4.4), control: CGPoint(x: 17.6, y: 6.6))
            wings.addQuadCurve(to: CGPoint(x: 12, y: 9), control: CGPoint(x: 18.8, y: 10))
            wings.closeSubpath()
            context.addPath(wings)
            context.setFillColor(color(0.15, 0.20, 0.33))
            context.fillPath()
            // A pale line round the wings keeps it in sight against a dark desktop.
            context.addPath(wings)
            context.setStrokeColor(color(0.86, 0.90, 0.98, 0.55))
            context.setLineWidth(0.35)
            context.strokePath()

            let tail = CGMutablePath()
            tail.move(to: CGPoint(x: 11.2, y: 5.4))
            tail.addLine(to: CGPoint(x: 9.9, y: 0.5))
            tail.addLine(to: CGPoint(x: 12, y: 3.2))
            tail.addLine(to: CGPoint(x: 14.1, y: 0.5))
            tail.addLine(to: CGPoint(x: 12.8, y: 5.4))
            tail.closeSubpath()
            context.addPath(tail)
            context.setFillColor(color(0.15, 0.20, 0.33))
            context.fillPath()

            context.setFillColor(color(0.17, 0.23, 0.37))
            context.fillEllipse(in: CGRect(x: 10.5, y: 4.6, width: 3, height: 6.6))
            context.setFillColor(color(0.96, 0.93, 0.86))
            context.fillEllipse(in: CGRect(x: 11.1, y: 5.4, width: 1.8, height: 3.2))
        }
    }
}
