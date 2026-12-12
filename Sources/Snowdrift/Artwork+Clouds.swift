import AppKit
import SnowCore

// Pictures for the clouds: heaps of cloud in a light tone and in a dark one, and the lid that
// closes an overcast sky.

extension Artwork {
    /// The two tones every cloud is painted in. The dark one is laid over the light one, more
    /// or less see-through, to make cloud of any darkness between the two.
    enum CloudTone {
        case light, shade

        /// The body of the cloud, and what its underside is shaded with.
        fileprivate var body: (CGFloat, CGFloat, CGFloat) {
            switch self {
            case .light: return (1, 1, 1)
            case .shade: return (0.30, 0.33, 0.41)
            }
        }

        fileprivate var underside: (CGFloat, CGFloat, CGFloat) {
            switch self {
            case .light: return (0.63, 0.69, 0.80)
            case .shade: return (0.15, 0.17, 0.24)
            }
        }

        /// How solid the middle of each heap is. Heaps lie over one another, and it is where
        /// several do that the cloud is solid.
        fileprivate var core: CGFloat {
            switch self {
            case .light: return 0.36
            case .shade: return 0.52
            }
        }
    }

    /// The size a cloud is painted at, in pixels. It is stretched to whatever size it is shown at.
    static let cloudPixels = CGSize(width: 640, height: 224)

    /// A cloud: rounded heaps standing on a flattish base, soft at every edge, shaded
    /// underneath. The same seed gives the same outline in either tone, so that the dark
    /// picture lies exactly over the light one.
    static func cloud(seed: UInt64, tone: CloudTone) -> CGImage? {
        var generator = SeededGenerator(seed: seed &* 0x9E37 &+ 77)
        let width = cloudPixels.width
        let height = cloudPixels.height
        // Where the base of the cloud lies, measured from the middle of the picture.
        let base = -height * 0.2

        // The heaps: big in the middle, small towards either end, each standing on the base.
        var heaps: [(x: CGFloat, y: CGFloat, radius: CGFloat)] = []
        let count = 17
        for index in 0..<count {
            let along = CGFloat(index) / CGFloat(count - 1) - 0.5
            let bulge = max(1 - 3.4 * along * along, 0.12)
            let radius = height * (0.16 + 0.22 * bulge) * CGFloat.random(in: 0.82...1.15, using: &generator)
            let x = along * width * 0.7 + CGFloat.random(in: -12...12, using: &generator)
            let y = base + radius * CGFloat.random(in: 0.3...0.7, using: &generator)
            heaps.append((x, y, radius))
        }
        // Smaller ones on top give it its cauliflower head.
        for _ in 0..<8 {
            let along = CGFloat.random(in: -0.26...0.26, using: &generator)
            let radius = height * CGFloat.random(in: 0.12...0.2, using: &generator)
            heaps.append((along * width * 0.7, base + height * CGFloat.random(in: 0.26...0.44, using: &generator), radius))
        }

        let body = tone.body
        let under = tone.underside
        let core = tone.core
        return draw(width: Int(width), height: Int(height)) { context in
            for heap in heaps {
                context.saveGState()
                context.translateBy(x: heap.x, y: heap.y)
                radialGlow(
                    context, radius: heap.radius,
                    colors: [
                        color(body.0, body.1, body.2, core), color(body.0, body.1, body.2, core * 0.62),
                        color(body.0, body.1, body.2, 0),
                    ],
                    locations: [0, 0.45, 1]
                )
                context.restoreGState()
            }

            // The underside is in its own shadow: darker at the base, clear by half way up.
            if let shading = CGGradient(
                colorsSpace: colorSpace,
                colors: [
                    color(under.0, under.1, under.2, 0.7), color(under.0, under.1, under.2, 0.25),
                    color(under.0, under.1, under.2, 0),
                ] as CFArray,
                locations: [0, 0.5, 1]
            ) {
                context.saveGState()
                context.setBlendMode(.sourceAtop)
                context.drawLinearGradient(
                    shading, start: CGPoint(x: 0, y: base - height * 0.1), end: CGPoint(x: 0, y: base + height * 0.42),
                    options: []
                )
                context.restoreGState()
            }

            // The base is cut off flat, though not sharply: what hangs below it is rubbed out.
            if let rubber = CGGradient(
                colorsSpace: colorSpace,
                colors: [color(0, 0, 0, 1), color(0, 0, 0, 0.85), color(0, 0, 0, 0)] as CFArray,
                locations: [0, 0.35, 1]
            ) {
                context.saveGState()
                context.setBlendMode(.destinationOut)
                context.drawLinearGradient(
                    rubber, start: CGPoint(x: 0, y: -height / 2), end: CGPoint(x: 0, y: base + height * 0.1),
                    options: [.drawsBeforeStartLocation]
                )
                context.restoreGState()
            }
        }
    }

    /// Developer aid: every cloud picture, by name.
    static func cloudCatalogue() -> [(String, CGImage?)] {
        var all: [(String, CGImage?)] = []
        for shape in 0..<Clouds.shapeCount {
            all.append(("cloud-light-\(shape)", cloud(seed: UInt64(shape) + 1, tone: .light)))
            all.append(("cloud-shade-\(shape)", cloud(seed: UInt64(shape) + 1, tone: .shade)))
        }
        all.append(("cloud-lid-light", cloudLid(tone: .light)))
        all.append(("cloud-lid-shade", cloudLid(tone: .shade)))
        return all
    }

    /// The lid of an overcast sky: solid cloud along the top of the screen, thinning to nothing
    /// lower down. It is a few pixels wide and is stretched across the screen.
    static func cloudLid(tone: CloudTone) -> CGImage? {
        let body = tone.body
        let under = tone.underside
        return draw(width: 4, height: 128) { context in
            guard let gradient = CGGradient(
                colorsSpace: colorSpace,
                colors: [
                    color(under.0, under.1, under.2, 0),
                    color((body.0 + under.0) / 2, (body.1 + under.1) / 2, (body.2 + under.2) / 2, 0.22),
                    color(body.0, body.1, body.2, 0.55),
                ] as CFArray,
                locations: [0, 0.5, 1]
            ) else { return }
            context.drawLinearGradient(
                gradient, start: CGPoint(x: 0, y: -64), end: CGPoint(x: 0, y: 64),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }
    }
}
