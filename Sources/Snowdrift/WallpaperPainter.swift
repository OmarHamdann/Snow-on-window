import AppKit
import ImageIO
import SnowCore

/// Paints the app's wallpapers: one landscape for each kind of weather.
///
/// Every picture is painted from scratch in code, at whatever size the screen needs. The same
/// weather always gives the same picture, because each one starts from its own fixed seed.
/// A painting is built the way a landscape painter would: sky first, then each range of hills from
/// the farthest to the nearest, trees on top, and finally a pass of faint brush marks over everything.
enum WallpaperPainter {
    /// Paints the wallpaper for one kind of weather.
    static func paint(_ effect: EffectKind, pixelSize: CGSize) -> CGImage? {
        let width = Int(pixelSize.width)
        let height = Int(pixelSize.height)
        guard width > 0, height > 0, let context = CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }

        var canvas = Canvas(context: context, width: CGFloat(width), height: CGFloat(height), seed: seed(for: effect))
        switch effect {
        case .snow: canvas.paintWinter()
        case .rain: canvas.paintRain()
        case .hail: canvas.paintHail()
        case .leaves: canvas.paintAutumn()
        case .sakura: canvas.paintSpring()
        case .fireflies: canvas.paintNight()
        case .meteors: canvas.paintStarlight()
        }
        canvas.finish()
        return context.makeImage()
    }

    /// Saves a painting as a JPEG. Returns whether it was written.
    @discardableResult
    static func write(_ image: CGImage, to url: URL) -> Bool {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        return CGImageDestinationFinalize(destination)
    }

    private static func seed(for effect: EffectKind) -> UInt64 {
        switch effect {
        case .snow: return 0x5107
        case .rain: return 0x7A12
        case .hail: return 0x4A11
        case .leaves: return 0xA07
        case .sakura: return 0x5A6
        case .fireflies: return 0xF1F
        case .meteors: return 0x57A2
        }
    }
}

/// A colour on the painter's palette.
private struct Tint {
    var red: CGFloat
    var green: CGFloat
    var blue: CGFloat

    init(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    func color(_ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    /// This colour with some of `other` mixed in.
    func mixed(with other: Tint, _ amount: CGFloat) -> Tint {
        Tint(red + (other.red - red) * amount, green + (other.green - green) * amount, blue + (other.blue - blue) * amount)
    }

    func brightened(_ factor: CGFloat) -> Tint {
        Tint(min(red * factor, 1), min(green * factor, 1), min(blue * factor, 1))
    }

    static let white = Tint(1, 1, 1)
    static let black = Tint(0, 0, 0)
}

/// The line where a range of hills meets the sky.
private struct Ridge {
    /// Heights in pixels at evenly spaced points across the picture.
    var heights: [CGFloat]
    var width: CGFloat

    /// The height of the ridge at a point across the picture, in pixels.
    func height(at x: CGFloat) -> CGFloat {
        let position = min(max(x / width, 0), 1) * CGFloat(heights.count - 1)
        let index = min(Int(position), heights.count - 2)
        let fraction = position - CGFloat(index)
        return heights[index] + (heights[index + 1] - heights[index]) * fraction
    }

    var top: CGFloat { heights.max() ?? 0 }
}

/// One painting in progress.
///
/// Positions are given as fractions of the picture (0 to 1 across, 0 at the bottom to 1 at the top),
/// and sizes in thousandths of its height, so a painting looks the same at any resolution.
private struct Canvas {
    let context: CGContext
    let width: CGFloat
    let height: CGFloat
    var rng: SeededGenerator

    init(context: CGContext, width: CGFloat, height: CGFloat, seed: UInt64) {
        self.context = context
        self.width = width
        self.height = height
        rng = SeededGenerator(seed: seed)
    }

    /// One thousandth of the picture's height.
    private var unit: CGFloat { height / 1000 }
    private var colorSpace: CGColorSpace { CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB() }

    private mutating func random(_ lower: CGFloat, _ upper: CGFloat) -> CGFloat {
        .random(in: lower...upper, using: &rng)
    }

    // MARK: - Sky

    /// Fills the whole picture with a sky that changes colour from the horizon up.
    /// Each stop is a height (0 bottom, 1 top) and the colour there.
    private func sky(_ stops: [(CGFloat, Tint)]) {
        guard let gradient = CGGradient(
            colorsSpace: colorSpace,
            colors: stops.map { $0.1.color() } as CFArray,
            locations: stops.map(\.0)
        ) else { return }
        context.drawLinearGradient(
            gradient, start: .zero, end: CGPoint(x: 0, y: height),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }

    /// A soft patch of light that fades out to nothing.
    private func glow(_ x: CGFloat, _ y: CGFloat, radius: CGFloat, _ tint: Tint, _ alpha: CGFloat, squash: CGFloat = 1) {
        guard let gradient = CGGradient(
            colorsSpace: colorSpace,
            colors: [tint.color(alpha), tint.color(alpha * 0.45), tint.color(0)] as CFArray,
            locations: [0, 0.45, 1]
        ) else { return }
        context.saveGState()
        context.translateBy(x: x * width, y: y * height)
        context.scaleBy(x: 1, y: squash)
        context.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: radius * height, options: [])
        context.restoreGState()
    }

    /// The sun or the moon: a soft halo with a disc at its centre.
    private func disc(_ x: CGFloat, _ y: CGFloat, radius: CGFloat, _ tint: Tint, halo: Tint, haloAlpha: CGFloat) {
        glow(x, y, radius: radius * 9, halo, haloAlpha * 0.5)
        glow(x, y, radius: radius * 3.2, halo, haloAlpha)
        context.setFillColor(tint.color())
        let r = radius * height
        context.fillEllipse(in: CGRect(x: x * width - r, y: y * height - r, width: r * 2, height: r * 2))
    }

    /// A cloud: a long soft body with puffs along it, close enough together to merge into one shape.
    private mutating func cloud(_ x: CGFloat, _ y: CGFloat, span: CGFloat, _ tint: Tint, _ alpha: CGFloat) {
        glow(x, y, radius: span * 0.62, tint, alpha * 0.75, squash: 0.2)
        let puffs = 9
        for index in 0..<puffs {
            let along = CGFloat(index) / CGFloat(puffs - 1) - 0.5
            // Bigger in the middle, smaller toward the ends.
            let size = span * (0.2 - 0.24 * along * along) * random(0.85, 1.25)
            glow(x + along * span * (height / width) * 1.15, y + size * random(0.05, 0.3),
                 radius: size, tint, alpha * 0.7, squash: 0.6)
        }
    }

    private mutating func stars(count: Int, above floor: CGFloat) {
        for _ in 0..<count {
            let x = random(0, 1) * width
            let y = random(floor, 1) * height
            let size = pow(random(0, 1), 3) * 2.2 + 0.6
            let tint = Tint(random(0.85, 1), random(0.88, 1), 1)
            context.setFillColor(tint.color(random(0.25, 0.95)))
            context.fillEllipse(in: CGRect(x: x, y: y, width: size * unit, height: size * unit))
        }
    }

    // MARK: - Land

    /// Paints a range of hills from its ridge line down to the bottom of the picture.
    ///
    /// - Parameters:
    ///   - base: Typical height of the ridge, as a fraction of the picture.
    ///   - rise: How far the ridge wanders above and below that.
    ///   - jagged: Peaks like mountains rather than rounded hills.
    ///   - marks: How many long brush marks to lay along the slopes.
    @discardableResult
    private mutating func hills(base: CGFloat, rise: CGFloat, jagged: Bool = false, top: Tint, bottom: Tint, marks: Int = 26) -> Ridge {
        let samples = 220
        let waves = jagged ? 6 : 5
        let phases = (0..<waves).map { _ in random(0, 2 * .pi) }
        let pace = random(0.9, 1.7)

        var heights: [CGFloat] = []
        for index in 0...samples {
            let x = CGFloat(index) / CGFloat(samples)
            var value: CGFloat = 0
            var total: CGFloat = 0
            for wave in 0..<waves {
                let weight = 1 / pow(1.85, CGFloat(wave))
                let swing = sin(2 * .pi * pace * pow(1.9, CGFloat(wave)) * x + phases[wave])
                value += weight * (jagged ? 1 - 2 * abs(swing) : swing)
                total += weight
            }
            heights.append((base + rise * value / total) * height)
        }
        let ridge = Ridge(heights: heights, width: width)

        let outline = CGMutablePath()
        outline.move(to: .zero)
        for (index, y) in heights.enumerated() {
            outline.addLine(to: CGPoint(x: width * CGFloat(index) / CGFloat(samples), y: y))
        }
        outline.addLine(to: CGPoint(x: width, y: 0))
        outline.closeSubpath()

        context.saveGState()
        context.addPath(outline)
        context.clip()
        if let gradient = CGGradient(colorsSpace: colorSpace, colors: [bottom.color(), top.color()] as CFArray, locations: [0, 1]) {
            context.drawLinearGradient(
                gradient,
                start: CGPoint(x: 0, y: max(ridge.top - (rise * 2 + 0.2) * height, 0)),
                end: CGPoint(x: 0, y: ridge.top),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }

        // Long, loose strokes that follow the lie of the land, some lighter and some darker.
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for mark in 0..<marks {
            let start = random(-0.1, 0.9)
            let length = random(0.12, 0.45)
            let drop = random(0.006, rise + 0.1) * height
            let tint = mark % 2 == 0 ? top.brightened(1.12) : bottom.brightened(0.86)
            context.setStrokeColor(tint.color(random(0.08, 0.2)))
            context.setLineWidth(random(5, 20) * unit)
            let first = max(Int(start * CGFloat(samples)), 0)
            let last = min(Int((start + length) * CGFloat(samples)), samples)
            guard last > first else { continue }
            for index in first...last {
                let point = CGPoint(x: width * CGFloat(index) / CGFloat(samples), y: heights[index] - drop)
                if index == first { context.move(to: point) } else { context.addLine(to: point) }
            }
            context.strokePath()
        }
        context.restoreGState()
        return ridge
    }

    /// A band of mist lying in a valley.
    private func mist(at y: CGFloat, depth: CGFloat, _ tint: Tint, _ alpha: CGFloat) {
        guard let gradient = CGGradient(
            colorsSpace: colorSpace,
            colors: [tint.color(0), tint.color(alpha), tint.color(0)] as CFArray,
            locations: [0, 0.5, 1]
        ) else { return }
        context.saveGState()
        context.clip(to: CGRect(x: 0, y: (y - depth) * height, width: width, height: depth * 2 * height))
        context.drawLinearGradient(
            gradient, start: CGPoint(x: 0, y: (y - depth) * height), end: CGPoint(x: 0, y: (y + depth) * height), options: []
        )
        context.restoreGState()
    }

    // MARK: - Trees

    /// A conifer: a short trunk and tiers of branches, optionally with snow lying on them.
    private mutating func pine(x: CGFloat, ground: CGFloat, size: CGFloat, _ tint: Tint, snow: Tint? = nil) {
        context.setFillColor(tint.brightened(0.6).color())
        context.fill(CGRect(x: x - size * 0.03, y: ground - size * 0.02, width: size * 0.06, height: size * 0.2))

        let lean = size * random(-0.02, 0.02)
        let tiers = 4
        for tier in 0..<tiers {
            let t = CGFloat(tier)
            let bottom = ground + size * (0.1 + 0.2 * t)
            let span = size * (0.44 - 0.085 * t)
            let rise = size * 0.36
            let apex = CGPoint(x: x + lean, y: bottom + rise)

            context.setFillColor(tint.brightened(0.9 + 0.06 * t).color())
            context.move(to: CGPoint(x: x - span / 2, y: bottom))
            context.addLine(to: CGPoint(x: x + span / 2, y: bottom))
            context.addLine(to: apex)
            context.closePath()
            context.fillPath()

            if let snow {
                // Snow lies on the side facing the light.
                context.setFillColor(snow.color(0.92))
                context.move(to: apex)
                context.addLine(to: CGPoint(x: x - span * 0.4, y: bottom + rise * 0.14))
                context.addLine(to: CGPoint(x: x - span * 0.05, y: bottom + rise * 0.3))
                context.addLine(to: CGPoint(x: x + span * 0.16, y: bottom + rise * 0.5))
                context.closePath()
                context.fillPath()
            }
        }
    }

    /// A broadleaf tree: a trunk and a crown dabbed on in three tones, darkest underneath.
    private mutating func broadleaf(x: CGFloat, ground: CGFloat, size: CGFloat, trunk: Tint, tones: [Tint]) {
        context.setFillColor(trunk.color())
        context.move(to: CGPoint(x: x - size * 0.035, y: ground - size * 0.02))
        context.addLine(to: CGPoint(x: x + size * 0.035, y: ground - size * 0.02))
        context.addLine(to: CGPoint(x: x + size * 0.014, y: ground + size * 0.56))
        context.addLine(to: CGPoint(x: x - size * 0.014, y: ground + size * 0.56))
        context.closePath()
        context.fillPath()

        context.setStrokeColor(trunk.color())
        context.setLineCap(.round)
        context.setLineWidth(size * 0.02)
        for side: CGFloat in [-1, 1] {
            context.move(to: CGPoint(x: x, y: ground + size * 0.36))
            context.addLine(to: CGPoint(x: x + side * size * 0.16, y: ground + size * 0.56))
        }
        context.strokePath()

        let center = CGPoint(x: x, y: ground + size * 0.68)
        let reach = size * 0.34
        // Dabs from the bottom of the crown upward, so lighter ones overlap darker ones.
        let dabs = (0..<22).map { _ in CGPoint(x: random(-1, 1), y: random(-0.75, 0.9)) }.sorted { $0.y < $1.y }
        for dab in dabs {
            let squeeze = (1 - dab.y * dab.y * 0.55).squareRoot()
            let position = CGPoint(x: center.x + dab.x * reach * squeeze, y: center.y + dab.y * reach * 0.8)
            let radius = reach * random(0.34, 0.56)
            // Lower dabs are in shade, upper-left ones catch the light.
            let lit = (dab.y + 0.75) / 1.65 - dab.x * 0.12
            let tone = tones[min(max(Int(lit * CGFloat(tones.count)), 0), tones.count - 1)]
            context.setFillColor(tone.color(0.94))
            context.fillEllipse(in: CGRect(x: position.x - radius, y: position.y - radius, width: radius * 2, height: radius * 2))
        }
    }

    /// Small flecks scattered over the ground: fallen leaves, petals, flowers.
    private mutating func flecks(count: Int, below ridge: Ridge, tints: [Tint], size: ClosedRange<CGFloat>, alpha: CGFloat) {
        for _ in 0..<count {
            let x = random(0, 1) * width
            let top = ridge.height(at: x)
            let y = top * pow(random(0, 1), 0.7)
            let fleck = random(size.lowerBound, size.upperBound) * unit * (1.3 - y / max(top, 1) * 0.6)
            context.setFillColor(tints[Int(random(0, CGFloat(tints.count) - 0.001))].color(alpha * random(0.6, 1)))
            context.fillEllipse(in: CGRect(x: x, y: y, width: fleck * random(1, 1.8), height: fleck))
        }
    }

    // MARK: - Finishing

    /// The last pass over any painting: faint brush marks and speckle, like paint on canvas, and
    /// slightly darker corners to hold the eye in the picture.
    mutating func finish() {
        let marks = Int(width * height / (300 * unit * unit))
        context.setLineCap(.round)
        for _ in 0..<marks {
            let x = random(0, 1) * width
            let y = random(0, 1) * height
            let length = random(30, 110) * unit
            let angle = random(-0.22, 0.22)
            context.setStrokeColor((random(0, 1) < 0.5 ? Tint.white : Tint.black).color(random(0.006, 0.022)))
            context.setLineWidth(random(3, 9) * unit)
            context.move(to: CGPoint(x: x, y: y))
            context.addLine(to: CGPoint(x: x + cos(angle) * length, y: y + sin(angle) * length))
            context.strokePath()
        }
        for _ in 0..<(marks * 3) {
            let speck = random(0.8, 1.8) * unit
            context.setFillColor((random(0, 1) < 0.5 ? Tint.white : Tint.black).color(random(0.01, 0.03)))
            context.fill(CGRect(x: random(0, 1) * width, y: random(0, 1) * height, width: speck, height: speck))
        }

        if let vignette = CGGradient(
            colorsSpace: colorSpace,
            colors: [Tint.black.color(0), Tint.black.color(0), Tint.black.color(0.2)] as CFArray,
            locations: [0, 0.6, 1]
        ) {
            let center = CGPoint(x: width / 2, y: height / 2)
            context.drawRadialGradient(
                vignette, startCenter: center, startRadius: 0,
                endCenter: center, endRadius: hypot(width, height) / 2,
                options: [.drawsAfterEndLocation]
            )
        }
    }

    // MARK: - The five paintings

    /// Winter: a low pale sun over blue mountains, snowfields and snow-laden pines.
    mutating func paintWinter() {
        sky([(0, Tint(0.90, 0.92, 0.96)), (0.38, Tint(0.86, 0.90, 0.96)), (0.66, Tint(0.60, 0.73, 0.90)), (1, Tint(0.32, 0.47, 0.72))])
        disc(0.70, 0.60, radius: 0.028, Tint(1, 0.98, 0.93), halo: Tint(1, 0.94, 0.84), haloAlpha: 0.55)
        cloud(0.22, 0.80, span: 0.26, .white, 0.34)
        cloud(0.52, 0.88, span: 0.2, .white, 0.26)
        cloud(0.88, 0.76, span: 0.22, .white, 0.3)

        hills(base: 0.46, rise: 0.17, jagged: true, top: Tint(0.80, 0.86, 0.96), bottom: Tint(0.54, 0.66, 0.87))
        mist(at: 0.36, depth: 0.06, .white, 0.34)
        let forest = hills(base: 0.33, rise: 0.06, top: Tint(0.92, 0.95, 0.99), bottom: Tint(0.72, 0.81, 0.94))
        for _ in 0..<46 {
            let x = random(0, 1) * width
            pine(x: x, ground: forest.height(at: x) - 4 * unit, size: random(34, 62) * unit,
                 Tint(0.20, 0.34, 0.42), snow: Tint(0.95, 0.97, 1))
        }

        let slope = hills(base: 0.21, rise: 0.05, top: Tint(0.98, 0.99, 1), bottom: Tint(0.80, 0.87, 0.97))
        for x in [0.06, 0.13, 0.19, 0.83, 0.90, 0.955] as [CGFloat] {
            let place = (x + random(-0.012, 0.012)) * width
            pine(x: place, ground: slope.height(at: place) - 6 * unit, size: random(150, 240) * unit,
                 Tint(0.13, 0.27, 0.33), snow: Tint(0.97, 0.98, 1))
        }
        hills(base: 0.09, rise: 0.028, top: Tint(1, 1, 1), bottom: Tint(0.84, 0.90, 0.98), marks: 18)
    }

    /// Rain: heavy cloud over misty green hills and a grey lake.
    mutating func paintRain() {
        sky([(0, Tint(0.60, 0.66, 0.70)), (0.42, Tint(0.64, 0.69, 0.72)), (0.7, Tint(0.42, 0.48, 0.56)), (1, Tint(0.26, 0.31, 0.40))])
        // A paler patch where the cloud is thinner.
        glow(0.36, 0.52, radius: 0.34, Tint(0.92, 0.92, 0.84), 0.4, squash: 0.5)
        for row in 0..<3 {
            let y = 0.94 - CGFloat(row) * 0.11
            for _ in 0..<5 {
                cloud(random(-0.05, 1.05), y + random(-0.03, 0.03), span: random(0.34, 0.5),
                      Tint(0.24, 0.29, 0.37).mixed(with: Tint(0.55, 0.60, 0.66), CGFloat(row) * 0.3), 0.5)
            }
        }

        hills(base: 0.44, rise: 0.10, top: Tint(0.52, 0.60, 0.66), bottom: Tint(0.60, 0.67, 0.71))
        mist(at: 0.37, depth: 0.08, Tint(0.82, 0.86, 0.88), 0.6)
        let woods = hills(base: 0.34, rise: 0.06, top: Tint(0.30, 0.43, 0.42), bottom: Tint(0.42, 0.53, 0.50))
        for index in 0..<34 {
            let x = random(0, 1) * width
            if index % 3 == 0 {
                pine(x: x, ground: woods.height(at: x) - 4 * unit, size: random(46, 84) * unit, Tint(0.16, 0.27, 0.27))
            } else {
                broadleaf(x: x, ground: woods.height(at: x) - 4 * unit, size: random(40, 76) * unit,
                          trunk: Tint(0.16, 0.18, 0.18),
                          tones: [Tint(0.17, 0.30, 0.27), Tint(0.24, 0.39, 0.33), Tint(0.34, 0.48, 0.40)])
            }
        }
        mist(at: 0.27, depth: 0.05, Tint(0.80, 0.85, 0.87), 0.45)

        // The lake: grey water, a darker band where the far bank is reflected, and bright ripples.
        let shore = hills(base: 0.235, rise: 0.012, top: Tint(0.22, 0.32, 0.30), bottom: Tint(0.30, 0.40, 0.40), marks: 6)
        let waterline = (shore.heights.min() ?? 0) / height - 0.02
        context.saveGState()
        context.clip(to: CGRect(x: 0, y: 0, width: width, height: waterline * height))
        if let water = CGGradient(
            colorsSpace: colorSpace,
            colors: [Tint(0.36, 0.44, 0.50).color(), Tint(0.50, 0.58, 0.63).color(), Tint(0.30, 0.39, 0.42).color()] as CFArray,
            locations: [0, 0.7, 1]
        ) {
            context.drawLinearGradient(water, start: .zero, end: CGPoint(x: 0, y: waterline * height), options: [])
        }
        context.setLineCap(.round)
        for _ in 0..<150 {
            let y = pow(random(0, 1), 1.3) * waterline * height
            let x = random(-0.05, 1) * width
            context.setStrokeColor(Tint(0.86, 0.90, 0.93).color(random(0.08, 0.3)))
            context.setLineWidth(random(1.2, 3.4) * unit)
            context.move(to: CGPoint(x: x, y: y))
            context.addLine(to: CGPoint(x: x + random(30, 170) * unit, y: y))
            context.strokePath()
        }
        context.restoreGState()

        // Reeds on the near bank.
        let bank = hills(base: 0.05, rise: 0.022, top: Tint(0.16, 0.25, 0.22), bottom: Tint(0.10, 0.17, 0.16), marks: 10)
        context.setLineCap(.round)
        for _ in 0..<170 {
            let x = random(0, 1) * width
            let foot = bank.height(at: x) - 6 * unit
            context.setStrokeColor(Tint(0.14, 0.24, 0.20).mixed(with: Tint(0.36, 0.44, 0.30), random(0, 1)).color(0.9))
            context.setLineWidth(random(1.6, 3.2) * unit)
            context.move(to: CGPoint(x: x, y: foot))
            context.addQuadCurve(
                to: CGPoint(x: x + random(-16, 16) * unit, y: foot + random(26, 70) * unit),
                control: CGPoint(x: x + random(-5, 5) * unit, y: foot + 30 * unit)
            )
            context.strokePath()
        }
    }

    /// Hail: a slate storm sky with a pale break low down, dark fells, and a moor whitened with hailstones.
    mutating func paintHail() {
        sky([(0, Tint(0.80, 0.80, 0.74)), (0.34, Tint(0.66, 0.70, 0.72)), (0.62, Tint(0.33, 0.39, 0.49)), (1, Tint(0.14, 0.17, 0.26))])
        // Where the storm has not reached yet, the light still gets in under the cloud.
        glow(0.68, 0.43, radius: 0.36, Tint(1, 0.94, 0.78), 0.55, squash: 0.36)
        for row in 0..<4 {
            let y = 0.96 - CGFloat(row) * 0.1
            for _ in 0..<5 {
                cloud(random(-0.05, 1.05), y + random(-0.03, 0.03), span: random(0.34, 0.52),
                      Tint(0.13, 0.16, 0.24).mixed(with: Tint(0.50, 0.55, 0.62), CGFloat(row) * 0.26), 0.55)
            }
        }

        hills(base: 0.45, rise: 0.15, jagged: true, top: Tint(0.30, 0.36, 0.45), bottom: Tint(0.44, 0.50, 0.57))
        mist(at: 0.38, depth: 0.07, Tint(0.82, 0.85, 0.86), 0.5)
        let fell = hills(base: 0.33, rise: 0.07, top: Tint(0.25, 0.31, 0.33), bottom: Tint(0.36, 0.42, 0.43))
        for _ in 0..<20 {
            let x = random(0, 1) * width
            pine(x: x, ground: fell.height(at: x) - 4 * unit, size: random(40, 78) * unit, Tint(0.12, 0.20, 0.22))
        }
        mist(at: 0.27, depth: 0.05, Tint(0.78, 0.82, 0.85), 0.4)

        // The moor: each nearer rise is paler, where more hail lies.
        let moor = hills(base: 0.21, rise: 0.05, top: Tint(0.50, 0.56, 0.58), bottom: Tint(0.36, 0.42, 0.44), marks: 16)
        flecks(count: 500, below: moor, tints: [Tint(0.90, 0.94, 0.98), Tint(0.78, 0.85, 0.93), .white], size: 1.6...4, alpha: 0.8)
        for x in [0.08, 0.16, 0.86, 0.93] as [CGFloat] {
            let place = (x + random(-0.012, 0.012)) * width
            pine(x: place, ground: moor.height(at: place) - 6 * unit, size: random(150, 230) * unit, Tint(0.10, 0.18, 0.20))
        }
        let near = hills(base: 0.09, rise: 0.03, top: Tint(0.74, 0.80, 0.85), bottom: Tint(0.52, 0.59, 0.66), marks: 18)
        flecks(count: 380, below: near, tints: [.white, Tint(0.90, 0.95, 1), Tint(0.80, 0.88, 0.96)], size: 3...7, alpha: 0.9)
    }

    /// Autumn: a low golden sun, hazy purple hills, and woods in orange, red and gold.
    mutating func paintAutumn() {
        sky([(0, Tint(0.99, 0.88, 0.64)), (0.36, Tint(0.99, 0.84, 0.60)), (0.62, Tint(0.94, 0.68, 0.52)), (1, Tint(0.50, 0.56, 0.78))])
        disc(0.30, 0.50, radius: 0.034, Tint(1, 0.96, 0.80), halo: Tint(1, 0.82, 0.48), haloAlpha: 0.7)
        cloud(0.62, 0.80, span: 0.3, Tint(1, 0.86, 0.74), 0.5)
        cloud(0.14, 0.88, span: 0.22, Tint(1, 0.84, 0.76), 0.4)
        cloud(0.90, 0.70, span: 0.2, Tint(1, 0.88, 0.72), 0.42)

        hills(base: 0.44, rise: 0.11, top: Tint(0.70, 0.56, 0.62), bottom: Tint(0.86, 0.68, 0.56))
        mist(at: 0.37, depth: 0.07, Tint(1, 0.88, 0.70), 0.45)
        let woods = hills(base: 0.33, rise: 0.06, top: Tint(0.80, 0.52, 0.24), bottom: Tint(0.88, 0.64, 0.30))
        let crowns: [[Tint]] = [
            [Tint(0.62, 0.24, 0.10), Tint(0.86, 0.40, 0.12), Tint(0.97, 0.62, 0.18)],
            [Tint(0.56, 0.14, 0.12), Tint(0.78, 0.22, 0.14), Tint(0.92, 0.42, 0.20)],
            [Tint(0.66, 0.46, 0.10), Tint(0.88, 0.66, 0.16), Tint(0.98, 0.84, 0.32)],
        ]
        for index in 0..<44 {
            let x = random(0, 1) * width
            broadleaf(x: x, ground: woods.height(at: x) - 4 * unit, size: random(44, 80) * unit,
                      trunk: Tint(0.30, 0.19, 0.13), tones: crowns[index % crowns.count])
        }

        let meadow = hills(base: 0.20, rise: 0.05, top: Tint(0.70, 0.52, 0.20), bottom: Tint(0.52, 0.38, 0.16))
        for (index, x) in ([0.07, 0.17, 0.86, 0.95] as [CGFloat]).enumerated() {
            let place = (x + random(-0.012, 0.012)) * width
            broadleaf(x: place, ground: meadow.height(at: place) - 8 * unit, size: random(210, 290) * unit,
                      trunk: Tint(0.24, 0.15, 0.10), tones: crowns[index % crowns.count])
        }
        let ground = hills(base: 0.09, rise: 0.028, top: Tint(0.60, 0.44, 0.18), bottom: Tint(0.40, 0.28, 0.13), marks: 18)
        flecks(count: 520, below: ground,
               tints: [Tint(0.90, 0.46, 0.14), Tint(0.80, 0.24, 0.14), Tint(0.96, 0.74, 0.22)], size: 2.4...5.5, alpha: 0.85)
    }

    /// Spring: a soft morning sky, green hills, and cherry trees in blossom.
    mutating func paintSpring() {
        sky([(0, Tint(0.99, 0.92, 0.93)), (0.36, Tint(0.97, 0.92, 0.95)), (0.64, Tint(0.76, 0.88, 0.98)), (1, Tint(0.48, 0.70, 0.94))])
        glow(0.74, 0.62, radius: 0.3, Tint(1, 0.97, 0.88), 0.55)
        cloud(0.24, 0.80, span: 0.3, .white, 0.62)
        cloud(0.60, 0.90, span: 0.24, .white, 0.5)
        cloud(0.86, 0.74, span: 0.28, .white, 0.58)

        hills(base: 0.45, rise: 0.13, jagged: true, top: Tint(0.66, 0.78, 0.93), bottom: Tint(0.80, 0.88, 0.96))
        mist(at: 0.37, depth: 0.07, Tint(1, 0.96, 0.97), 0.5)
        let orchard = hills(base: 0.33, rise: 0.06, top: Tint(0.56, 0.78, 0.54), bottom: Tint(0.70, 0.86, 0.60))
        let blossom: [[Tint]] = [
            [Tint(0.90, 0.56, 0.70), Tint(0.98, 0.74, 0.84), Tint(1, 0.90, 0.94)],
            [Tint(0.92, 0.64, 0.76), Tint(0.99, 0.80, 0.88), Tint(1, 0.94, 0.96)],
        ]
        for index in 0..<40 {
            let x = random(0, 1) * width
            if index % 5 == 0 {
                broadleaf(x: x, ground: orchard.height(at: x) - 4 * unit, size: random(40, 70) * unit,
                          trunk: Tint(0.28, 0.22, 0.18),
                          tones: [Tint(0.30, 0.56, 0.34), Tint(0.44, 0.70, 0.42), Tint(0.62, 0.82, 0.52)])
            } else {
                broadleaf(x: x, ground: orchard.height(at: x) - 4 * unit, size: random(44, 80) * unit,
                          trunk: Tint(0.30, 0.20, 0.20), tones: blossom[index % blossom.count])
            }
        }

        let meadow = hills(base: 0.20, rise: 0.05, top: Tint(0.52, 0.78, 0.46), bottom: Tint(0.38, 0.64, 0.40))
        for (index, x) in ([0.06, 0.16, 0.85, 0.94] as [CGFloat]).enumerated() {
            let place = (x + random(-0.012, 0.012)) * width
            broadleaf(x: place, ground: meadow.height(at: place) - 8 * unit, size: random(220, 300) * unit,
                      trunk: Tint(0.26, 0.17, 0.17), tones: blossom[index % blossom.count])
        }
        let lawn = hills(base: 0.09, rise: 0.028, top: Tint(0.50, 0.78, 0.46), bottom: Tint(0.32, 0.58, 0.36), marks: 18)
        flecks(count: 620, below: lawn,
               tints: [Tint(1, 0.84, 0.90), Tint(0.99, 0.72, 0.82), Tint(1, 0.97, 0.80), .white], size: 2...4.6, alpha: 0.9)
    }

    /// Starlight: a moonless sky thick with stars over snowy peaks, with the last light low on the horizon.
    mutating func paintStarlight() {
        sky([(0, Tint(0.20, 0.30, 0.46)), (0.22, Tint(0.10, 0.17, 0.34)), (0.6, Tint(0.04, 0.07, 0.20)), (1, Tint(0.02, 0.03, 0.10))])
        // The band of the galaxy, tilted across the sky.
        glow(0.58, 0.78, radius: 0.7, Tint(0.42, 0.44, 0.78), 0.20, squash: 0.26)
        glow(0.30, 0.66, radius: 0.5, Tint(0.52, 0.40, 0.70), 0.12, squash: 0.3)
        stars(count: 1100, above: 0.30)
        // The last of the dusk behind the mountains.
        glow(0.24, 0.30, radius: 0.55, Tint(0.36, 0.62, 0.78), 0.26, squash: 0.3)

        hills(base: 0.44, rise: 0.20, jagged: true, top: Tint(0.34, 0.42, 0.62), bottom: Tint(0.10, 0.15, 0.30))
        mist(at: 0.33, depth: 0.07, Tint(0.40, 0.52, 0.74), 0.22)
        hills(base: 0.33, rise: 0.12, jagged: true, top: Tint(0.16, 0.22, 0.40), bottom: Tint(0.06, 0.10, 0.22))
        let treeline = hills(base: 0.22, rise: 0.05, top: Tint(0.05, 0.09, 0.18), bottom: Tint(0.03, 0.06, 0.13))
        for _ in 0..<60 {
            let x = random(0, 1) * width
            pine(x: x, ground: treeline.height(at: x) - 4 * unit, size: random(44, 100) * unit, Tint(0.02, 0.05, 0.11))
        }
        let slope = hills(base: 0.11, rise: 0.04, top: Tint(0.20, 0.27, 0.46), bottom: Tint(0.08, 0.12, 0.26), marks: 18)
        for x in [0.05, 0.11, 0.89, 0.95] as [CGFloat] {
            let place = (x + random(-0.012, 0.012)) * width
            pine(x: place, ground: slope.height(at: place) - 6 * unit, size: random(150, 230) * unit, Tint(0.02, 0.04, 0.09))
        }
    }

    /// Night: a moon and stars over dark woods and a meadow, with a little warm light low down.
    mutating func paintNight() {
        sky([(0, Tint(0.10, 0.19, 0.31)), (0.34, Tint(0.08, 0.15, 0.28)), (0.66, Tint(0.04, 0.08, 0.19)), (1, Tint(0.02, 0.04, 0.11))])
        // A faint band of light across the sky.
        glow(0.4, 0.72, radius: 0.6, Tint(0.36, 0.44, 0.70), 0.16, squash: 0.32)
        stars(count: 520, above: 0.34)
        disc(0.77, 0.80, radius: 0.03, Tint(0.98, 0.97, 0.90), halo: Tint(0.74, 0.82, 1), haloAlpha: 0.34)
        cloud(0.30, 0.62, span: 0.3, Tint(0.30, 0.38, 0.56), 0.22)
        cloud(0.66, 0.56, span: 0.24, Tint(0.28, 0.36, 0.54), 0.18)

        hills(base: 0.43, rise: 0.11, top: Tint(0.10, 0.17, 0.29), bottom: Tint(0.07, 0.13, 0.23))
        mist(at: 0.35, depth: 0.06, Tint(0.34, 0.46, 0.60), 0.24)
        let treeline = hills(base: 0.32, rise: 0.05, top: Tint(0.05, 0.11, 0.16), bottom: Tint(0.04, 0.09, 0.13))
        for index in 0..<54 {
            let x = random(0, 1) * width
            if index % 2 == 0 {
                pine(x: x, ground: treeline.height(at: x) - 4 * unit, size: random(50, 110) * unit, Tint(0.03, 0.08, 0.11))
            } else {
                broadleaf(x: x, ground: treeline.height(at: x) - 4 * unit, size: random(46, 96) * unit,
                          trunk: Tint(0.02, 0.05, 0.07),
                          tones: [Tint(0.03, 0.07, 0.10), Tint(0.04, 0.09, 0.12), Tint(0.06, 0.12, 0.15)])
            }
        }

        let meadow = hills(base: 0.20, rise: 0.045, top: Tint(0.07, 0.17, 0.15), bottom: Tint(0.04, 0.11, 0.11))
        // Pools of warm light near the ground, where fireflies gather.
        for _ in 0..<12 {
            let x = random(0.04, 0.96)
            glow(x, random(0.05, meadow.height(at: x * width) / height + 0.05), radius: random(0.03, 0.07), Tint(0.86, 0.94, 0.42), random(0.07, 0.16))
        }
        let grass = hills(base: 0.07, rise: 0.022, top: Tint(0.05, 0.14, 0.12), bottom: Tint(0.02, 0.07, 0.07), marks: 14)
        context.setLineCap(.round)
        for _ in 0..<260 {
            let x = random(0, 1) * width
            let foot = grass.height(at: x) - 5 * unit
            context.setStrokeColor(Tint(0.04, 0.12, 0.10).mixed(with: Tint(0.12, 0.26, 0.18), random(0, 1)).color(0.9))
            context.setLineWidth(random(1.4, 2.8) * unit)
            context.move(to: CGPoint(x: x, y: foot))
            context.addQuadCurve(
                to: CGPoint(x: x + random(-14, 14) * unit, y: foot + random(18, 48) * unit),
                control: CGPoint(x: x + random(-4, 4) * unit, y: foot + 22 * unit)
            )
            context.strokePath()
        }
    }
}
