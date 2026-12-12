import QuartzCore
import SnowCore

/// The air of a sandstorm: gone the colour of sand, with long veils of blown sand sweeping
/// through it the way the wind goes.
///
/// It is a handful of pictures that the system moves by itself. Nothing here wakes the app.
@MainActor
final class SandHaze {
    let layer = CALayer()

    private let tint = CALayer()
    private let veilLayer = CALayer()
    private let images = (0..<3).map { Artwork.sandVeil(seed: UInt64($0) * 5 + 3) }
    private var size: CGSize
    /// The wind the veils were last set going in, as a sandstorm has it: -1 to 1.
    private var wind = 0.0
    private var density: Float = 0.6
    private var isClearing = false

    private static let veilCount = 8
    private static let driftKey = "drift"
    private static let fadeKey = "fade"
    private static let rate = CAFrameRateRange(minimum: 20, maximum: 60, preferred: 30)

    init(size: CGSize) {
        self.size = size
        for sublayer in [layer, tint, veilLayer] {
            sublayer.actions = CALayer.noImplicitAnimations
            sublayer.frame = CGRect(origin: .zero, size: size)
        }
        tint.backgroundColor = CGColor(srgbRed: 0.86, green: 0.68, blue: 0.42, alpha: 0.09)
        layer.addSublayer(tint)
        layer.addSublayer(veilLayer)
        layer.opacity = density
    }

    func resize(to newSize: CGSize) {
        guard newSize != size else { return }
        size = newSize
        CALayer.withoutAnimation {
            for sublayer in [layer, tint, veilLayer] { sublayer.frame = CGRect(origin: .zero, size: newSize) }
        }
        build()
    }

    /// Sets the veils going with the wind. They are only started again when the wind has
    /// turned round or changed a good deal: a small change is not worth a jump.
    func setWind(_ newWind: Double) {
        let turned = (newWind < 0) != (wind < 0)
        guard veilLayer.sublayers?.isEmpty != false || turned || abs(newWind - wind) > 0.12 else { return }
        wind = newWind
        build()
    }

    /// How thick it hangs, from 0 to 1.
    func setDensity(_ newDensity: Double) {
        density = Float(min(max(newDensity, 0), 1))
        guard !isClearing else { return }
        CALayer.withoutAnimation { layer.opacity = density }
    }

    /// The storm is over, and the air clears over `seconds`.
    func clear(over seconds: Double) {
        guard !isClearing else { return }
        isClearing = true
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = layer.presentation()?.opacity ?? density
        fade.toValue = 0
        fade.duration = seconds
        fade.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil)
        fade.preferredFrameRateRange = Self.rate
        CALayer.withoutAnimation { layer.opacity = 0 }
        layer.add(fade, forKey: Self.fadeKey)
    }

    /// The storm is back.
    func revive() {
        guard isClearing else { return }
        isClearing = false
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = layer.presentation()?.opacity ?? 0
        fade.toValue = density
        fade.duration = 3
        fade.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil)
        fade.preferredFrameRateRange = Self.rate
        CALayer.withoutAnimation { layer.opacity = density }
        layer.add(fade, forKey: Self.fadeKey)
    }

    var debugSummary: String {
        "haze=\(String(format: "%.2f", layer.opacity)) veils=\(veilLayer.sublayers?.count ?? 0)\(isClearing ? " clearing" : "")"
    }

    /// For trial pictures: the veils where they are now.
    func debugDraw(in context: CGContext) {
        let shown = CGFloat((layer.presentation() ?? layer).opacity)
        guard shown > 0.01 else { return }
        if let colour = tint.backgroundColor {
            context.setFillColor(colour.copy(alpha: colour.alpha * shown) ?? colour)
            context.fill(CGRect(origin: .zero, size: size))
        }
        for veil in veilLayer.sublayers ?? [] {
            guard let image = veil.contents, CFGetTypeID(image as CFTypeRef) == CGImage.typeID else { continue }
            let now = veil.presentation() ?? veil
            let bounds = now.bounds.size
            context.setAlpha(CGFloat(now.opacity) * shown)
            context.draw(image as! CGImage, in: CGRect(
                x: now.position.x - bounds.width / 2, y: now.position.y - bounds.height / 2,
                width: bounds.width, height: bounds.height
            ))
        }
        context.setAlpha(1)
    }

    private func build() {
        veilLayer.sublayers?.forEach { $0.removeFromSuperlayer() }
        guard size.width > 0, size.height > 0 else { return }
        let rightward = wind >= 0
        let pace = 230 + 260 * CGFloat(abs(wind))
        let now = layer.convertTime(CACurrentMediaTime(), from: nil)
        for index in 0..<Self.veilCount {
            let veil = CALayer()
            veil.actions = CALayer.noImplicitAnimations
            veil.contents = images[index % images.count]
            let width = size.width * .random(in: 0.7...1.3)
            veil.bounds = CGRect(x: 0, y: 0, width: width, height: .random(in: 70...210))
            // More of it low down, where the sand is thickest.
            let level = pow(CGFloat.random(in: 0...1), 1.5)
            let from = rightward ? -width / 2 : size.width + width / 2
            let to = rightward ? size.width + width / 2 : -width / 2
            veil.position = CGPoint(x: from, y: size.height * (0.06 + 0.86 * level))
            veil.opacity = .random(in: 0.45...0.95)
            veilLayer.addSublayer(veil)

            // Off one side and on from the other: it is out of sight when it starts again.
            let seconds = Double((size.width + width) / (pace * .random(in: 0.75...1.3)))
            let drift = CABasicAnimation(keyPath: "position.x")
            drift.fromValue = from
            drift.toValue = to
            drift.duration = seconds
            drift.repeatCount = .infinity
            drift.beginTime = now - seconds * (Double(index) + .random(in: 0..<1)) / Double(Self.veilCount)
            drift.preferredFrameRateRange = Self.rate
            veil.add(drift, forKey: Self.driftKey)
        }
    }
}
