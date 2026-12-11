import AppKit
import SnowCore

/// The layers of the penguins' igloo, and what it is seen to do: go up block by block, light up
/// when somebody is at home after dark, shake when it is knocked on, melt and grow back.
@MainActor
final class IglooFigure {
    /// Stands where the middle of its foot is.
    let carrier = CALayer()
    /// Everything that melts and shakes together.
    private let whole = CALayer()
    private let picture = CALayer()
    private let glow = CALayer()
    /// The snowballs on their way to becoming blocks.
    private var flying: [(layer: CALayer, until: CFTimeInterval)] = []
    /// When the last block is in place. Until then only what has been built so far shows.
    private var builtAt: CFTimeInterval = 0
    private(set) var isLit = false
    private(set) var isMelted = false

    init() {
        let size = Artwork.iglooSize
        let foot = Artwork.iglooFoot
        carrier.actions = CALayer.noImplicitAnimations
        carrier.bounds = CGRect(origin: .zero, size: size)
        carrier.anchorPoint = CGPoint(x: foot.x / size.width, y: foot.y / size.height)
        whole.actions = CALayer.noImplicitAnimations
        whole.bounds = carrier.bounds
        // It melts down on to its foot, and shakes about it.
        whole.anchorPoint = carrier.anchorPoint
        whole.position = foot
        carrier.addSublayer(whole)
        for (layer, image) in [(picture, Artwork.igloo()), (glow, Artwork.iglooGlow())] {
            layer.actions = CALayer.noImplicitAnimations
            layer.frame = whole.bounds
            layer.contents = image
            whole.addSublayer(layer)
        }
        glow.opacity = 0
    }

    /// Whether it is still going up.
    func isBuilding(at now: CFTimeInterval) -> Bool { now < builtAt }

    /// It goes up from nothing: snowballs hop in from either side and become its blocks, a course
    /// at a time from the bottom.
    func build(at now: CFTimeInterval) {
        let time = carrier.convertTime(now, from: nil)
        builtAt = now + CFTimeInterval(Igloo.buildTime)
        let left = Artwork.iglooFoot.x - Igloo.width / 2
        let foot = Artwork.iglooFoot.y
        let mask = CALayer()
        mask.actions = CALayer.noImplicitAnimations
        mask.frame = picture.bounds
        let ball = Artwork.snowball()
        CALayer.withoutAnimation {
            for (index, block) in Igloo.blocks().enumerated() {
                let laid = CFTimeInterval(block.laidAt)
                // What of the picture this block is: itself and a little over, so that the
                // outline and the rim of the door come with it.
                let piece = CALayer()
                piece.actions = CALayer.noImplicitAnimations
                piece.backgroundColor = CGColor(gray: 0, alpha: 1)
                piece.frame = block.frame.insetBy(dx: -1.5, dy: -1.5).offsetBy(dx: left, dy: foot)
                if block.course == 0 { piece.frame = piece.frame.insetBy(dx: -6, dy: 0).offsetBy(dx: 0, dy: -4).insetBy(dx: 0, dy: -4) }
                if block.frame.maxY >= Igloo.height - 0.5 { piece.frame.size.height += 8 }
                let appear = CABasicAnimation(keyPath: "opacity")
                appear.fromValue = 0
                appear.toValue = 1
                appear.duration = 0.12
                appear.beginTime = time + laid
                appear.fillMode = .backwards
                piece.add(appear, forKey: "laid")
                mask.addSublayer(piece)

                // The snowball it is made from: up from the snow on whichever side is nearer.
                let goal = CGPoint(x: left + block.frame.midX, y: foot + block.frame.midY)
                let side: CGFloat = block.frame.midX < Igloo.width / 2 ? -1 : 1
                let start = CGPoint(
                    x: Artwork.iglooFoot.x + side * (Igloo.width / 2 + 16 + CGFloat(index % 3) * 9), y: foot + 4
                )
                let layer = CALayer()
                layer.actions = CALayer.noImplicitAnimations
                layer.contents = ball
                layer.bounds = CGRect(x: 0, y: 0, width: 11, height: 11)
                layer.position = goal
                layer.opacity = 0
                let path = CGMutablePath()
                path.move(to: start)
                path.addQuadCurve(
                    to: goal, control: CGPoint(x: (start.x + goal.x) / 2, y: max(start.y, goal.y) + 26 + CGFloat(block.course) * 3)
                )
                let hop = CAKeyframeAnimation(keyPath: "position")
                hop.path = path
                hop.timingFunction = CAMediaTimingFunction(name: .easeOut)
                let show = CAKeyframeAnimation(keyPath: "opacity")
                show.values = [0, 1, 1, 0]
                show.keyTimes = [0, 0.12, 0.92, 1]
                let flight = CAAnimationGroup()
                flight.animations = [hop, show]
                flight.duration = 0.42
                flight.beginTime = time + laid - 0.4
                layer.add(flight, forKey: "flight")
                whole.addSublayer(layer)
                flying.append((layer, now + laid + 0.1))
            }
            picture.mask = mask
            glow.opacity = 0
        }
        isLit = false
    }

    /// Clears away what the building left behind once it is done with. Asked now and then.
    func tidy(at now: CFTimeInterval) {
        guard !flying.isEmpty || picture.mask != nil else { return }
        CALayer.withoutAnimation {
            for item in flying where now >= item.until { item.layer.removeFromSuperlayer() }
            flying.removeAll { now >= $0.until }
            if now >= builtAt, picture.mask != nil {
                picture.mask = nil
                // Patted into shape: it settles a little as the last block goes in.
                let pat = CAKeyframeAnimation(keyPath: "transform.scale.y")
                pat.values = [1, 0.96, 1.015, 1]
                pat.keyTimes = [0, 0.35, 0.75, 1]
                pat.duration = 0.4
                whole.add(pat, forKey: "pat")
            }
        }
    }

    /// Lamplight in the way in, or none.
    func setLit(_ lit: Bool) {
        guard lit != isLit else { return }
        isLit = lit
        animate(glow, "opacity", to: lit ? 1 : 0, duration: lit ? 1.2 : 0.6)
        guard lit else {
            glow.removeAnimation(forKey: "flicker")
            return
        }
        // A lamp, not a bulb: it wavers a little.
        let flicker = CAKeyframeAnimation(keyPath: "transform.scale")
        flicker.values = [1, 1.012, 0.994, 1.008, 1]
        flicker.duration = 2.6
        flicker.repeatCount = .infinity
        flicker.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 20)
        glow.add(flicker, forKey: "flicker")
    }

    /// Somebody knocked: it shakes.
    func knock() {
        let shake = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        shake.values = [0, 0.03, -0.026, 0.016, -0.008, 0]
        shake.duration = 0.45
        whole.add(shake, forKey: "knock")
    }

    /// It melts down into the ground when it is no longer cold, and grows back when it is.
    func setMelted(_ melted: Bool, animated: Bool) {
        guard melted != isMelted else { return }
        isMelted = melted
        if animated {
            animate(whole, "transform.scale.y", to: melted ? 0.04 : 1, duration: melted ? 5 : 2.4)
            animate(whole, "opacity", to: melted ? 0 : 1, duration: melted ? 5 : 1.2)
        } else {
            CALayer.withoutAnimation {
                whole.setValue(melted ? 0.04 : 1, forKeyPath: "transform.scale.y")
                whole.opacity = melted ? 0 : 1
            }
        }
    }

    /// It is taken down: gone in a moment, and its layers with it.
    func takeDown() {
        let layer = carrier
        animate(whole, "transform.scale", to: 0.2, duration: 0.3)
        animate(whole, "opacity", to: 0, duration: 0.3)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { layer.removeFromSuperlayer() }
    }

    private func animate(_ layer: CALayer, _ keyPath: String, to value: CGFloat, duration: CFTimeInterval) {
        let from = (layer.presentation() ?? layer).value(forKeyPath: keyPath)
        CALayer.withoutAnimation { layer.setValue(value, forKeyPath: keyPath) }
        let animation = CABasicAnimation(keyPath: keyPath)
        animation.fromValue = from
        animation.toValue = value
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(animation, forKey: keyPath)
    }
}
