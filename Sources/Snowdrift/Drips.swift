import QuartzCore
import SnowCore

/// Drops of water falling one at a time: a drip off the end of a wet window top, meltwater off a
/// thawing one, a drop from the tip of an icicle, the splash thrown off a window that is jerked.
///
/// Each drop's whole flight is known when it sets off, so it is one small layer handed its path
/// once, with a ring where it lands; the system does the rest. Layers are used again once their
/// drop has landed.
@MainActor
final class Drips {
    let layer = CALayer()

    private struct Slot {
        let drop: CALayer
        let ring: CALayer
        /// The flight it is showing, for drawing a picture of it, and when it is over.
        var start = CGPoint.zero
        var velocity = CGVector.zero
        var gravity: CGFloat = 0
        var duration: CGFloat = 0
        var size: CGFloat = 1
        var lands = false
        var begin: CFTimeInterval = 0
        var busyUntil: CFTimeInterval = 0
    }

    private var slots: [Slot] = []
    private let dropImage = Artwork.droplet()
    private let ringImage = Artwork.ripple()
    /// The most drops in the air at once. One more than that is simply not shown.
    private static let limit = 90
    private static let ringDuration: CFTimeInterval = 0.3
    private static let samples = 7

    init() {
        layer.actions = CALayer.noImplicitAnimations
    }

    var contentsScale: CGFloat = 2

    /// How many drops are in the air at `now`, on the layer's clock.
    func count(at now: CFTimeInterval) -> Int {
        slots.filter { $0.busyUntil > now && $0.begin <= now }.count
    }

    /// Sets one drop falling.
    ///
    /// - Parameters:
    ///   - start: Where it leaves from, in the layer's coordinates (y up).
    ///   - velocity: How it sets off, in points per second.
    ///   - gravity: What it falls under, in points per second squared.
    ///   - duration: Seconds until it lands or is out of sight.
    ///   - size: 1 is an ordinary drip.
    ///   - lands: Whether it comes down on something, and leaves a ring there.
    ///   - begin: When it sets off, on the clock of the layer this one is in.
    func fall(
        from start: CGPoint, velocity: CGVector = .zero, gravity: CGFloat, duration: CGFloat,
        size: CGFloat = 1, lands: Bool, at begin: CFTimeInterval, frameRate: CAFrameRateRange
    ) {
        guard duration > 0.01, duration < 6 else { return }
        guard let index = freeSlot(at: begin) else { return }
        var slot = slots[index]
        slot.start = start
        slot.velocity = velocity
        slot.gravity = gravity
        slot.duration = duration
        slot.size = size
        slot.lands = lands
        slot.begin = begin
        slot.busyUntil = begin + Double(duration) + (lands ? Self.ringDuration : 0)
        slots[index] = slot

        func position(_ time: CGFloat) -> CGPoint {
            CGPoint(x: start.x + velocity.dx * time, y: start.y + velocity.dy * time - gravity * time * time / 2)
        }
        let end = position(duration)

        CALayer.withoutAnimation {
            let width = Artwork.dropletSize.width * size
            let height = Artwork.dropletSize.height * size
            slot.drop.bounds = CGRect(x: 0, y: 0, width: width, height: height)
            slot.drop.position = end
            slot.ring.position = CGPoint(x: end.x, y: end.y + 1.5)
        }

        // A fall is a curve in time, so it is given as a handful of places and when to be at each.
        let move = CAKeyframeAnimation(keyPath: "position")
        var values: [NSValue] = []
        var times: [NSNumber] = []
        for sample in 0...Self.samples {
            let part = CGFloat(sample) / CGFloat(Self.samples)
            values.append(NSValue(point: position(duration * part)))
            times.append(NSNumber(value: Double(part)))
        }
        move.values = values
        move.keyTimes = times
        move.calculationMode = .linear

        let visible = CAKeyframeAnimation(keyPath: "opacity")
        visible.values = [0.95, 0.95]
        visible.keyTimes = [0, 1]

        let falling = CAAnimationGroup()
        falling.animations = [move, visible]
        falling.duration = Double(duration)
        falling.beginTime = begin
        falling.preferredFrameRateRange = frameRate
        slot.drop.add(falling, forKey: "fall")

        slot.ring.removeAnimation(forKey: "ring")
        guard lands else { return }
        let flash = CAKeyframeAnimation(keyPath: "opacity")
        flash.values = [0.85, 0]
        flash.keyTimes = [0, 1]
        let spread = CABasicAnimation(keyPath: "transform.scale")
        spread.fromValue = 0.3
        spread.toValue = 1.2 + 0.2 * size
        let ring = CAAnimationGroup()
        ring.animations = [flash, spread]
        ring.duration = Self.ringDuration
        ring.beginTime = begin + Double(duration)
        ring.preferredFrameRateRange = frameRate
        slot.ring.add(ring, forKey: "ring")
    }

    /// Takes every drop out of the air at once.
    func reset() {
        CALayer.withoutAnimation {
            for slot in slots {
                slot.drop.removeAllAnimations()
                slot.ring.removeAllAnimations()
            }
        }
        for index in slots.indices { slots[index].busyUntil = 0 }
    }

    /// A layer that is not showing a drop at `time`, making one if there is room for more.
    private func freeSlot(at time: CFTimeInterval) -> Int? {
        if let index = slots.firstIndex(where: { $0.busyUntil <= time }) { return index }
        guard slots.count < Self.limit else { return nil }

        func make(_ image: CGImage?, _ size: CGSize) -> CALayer {
            let made = CALayer()
            made.actions = CALayer.noImplicitAnimations
            made.contents = image
            made.contentsScale = contentsScale
            made.bounds = CGRect(origin: .zero, size: size)
            made.opacity = 0 // Shown only by its animation.
            return made
        }
        var slot: Slot?
        CALayer.withoutAnimation {
            let ring = make(ringImage, CGSize(width: 14, height: 6))
            let drop = make(dropImage, Artwork.dropletSize)
            layer.addSublayer(ring)
            layer.addSublayer(drop)
            slot = Slot(drop: drop, ring: ring)
        }
        guard let slot else { return nil }
        slots.append(slot)
        return slots.count - 1
    }

    /// Debugging: draws every drop where it is at `now`, on the layer's clock.
    func debugDraw(in context: CGContext, at now: CFTimeInterval) {
        for slot in slots where slot.busyUntil > now && slot.begin <= now {
            let age = CGFloat(now - slot.begin)
            if age <= slot.duration {
                let x = slot.start.x + slot.velocity.dx * age
                let y = slot.start.y + slot.velocity.dy * age - slot.gravity * age * age / 2
                let width = Artwork.dropletSize.width * slot.size
                let height = Artwork.dropletSize.height * slot.size
                if let dropImage {
                    context.setAlpha(0.95)
                    context.draw(dropImage, in: CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height))
                }
            } else if slot.lands, let ringImage {
                let part = min(max((age - slot.duration) / CGFloat(Self.ringDuration), 0), 1)
                let scale = 0.3 + (0.9 + 0.2 * slot.size) * part
                let end = CGPoint(
                    x: slot.start.x + slot.velocity.dx * slot.duration,
                    y: slot.start.y + slot.velocity.dy * slot.duration - slot.gravity * slot.duration * slot.duration / 2
                )
                context.setAlpha(0.85 * (1 - part))
                context.draw(ringImage, in: CGRect(x: end.x - 7 * scale, y: end.y + 1.5 - 3 * scale, width: 14 * scale, height: 6 * scale))
            }
        }
        context.setAlpha(1)
    }
}
