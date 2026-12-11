import AppKit
import SnowCore

/// The snow that settles on top of whatever stands out in it, as a layer: a snowman's hat, a
/// penguin's head. It gathers slowly, which the system draws, and comes off in a lump.
@MainActor
enum SnowCapLayer {
    /// A cap that is `width` points wide when it is full. Its position is the middle of its flat
    /// underside, which is what sits on the hat or the head. It starts as nothing.
    static func make(width: CGFloat) -> CALayer {
        let picture = Artwork.snowCapSize
        // The mound itself is a little narrower than its picture, which has a margin round it.
        let scale = width / (picture.width - 3)
        let cap = CALayer()
        cap.actions = CALayer.noImplicitAnimations
        cap.contents = Artwork.snowCap()
        cap.bounds = CGRect(x: 0, y: 0, width: picture.width * scale, height: picture.height * scale)
        cap.anchorPoint = CGPoint(x: 0.5, y: 1.5 / picture.height)
        cap.opacity = 0
        return cap
    }

    /// Draws a cap as full as it is, and leaves the system to draw it gathering or melting from here.
    static func show(_ cap: CALayer, _ ramp: Ramp, at now: CFTimeInterval) {
        cap.track(ramp, at: now, "transform.scale.y") { SnowCap.height($0) }
        cap.track(ramp, at: now, "transform.scale.x") { SnowCap.width($0) }
        cap.track(ramp, at: now, "opacity") { SnowCap.opacity($0) }
    }

    /// The snow comes off: a lump the size the cap had got to slides off one side and falls away.
    /// - Parameters:
    ///   - share: How much of a full cap there was.
    ///   - parent: The layer the lump falls in, and where in it the cap was sitting.
    ///   - drop: How far it falls before it is gone, in the parent's points.
    static func shed(_ share: CGFloat, of cap: CALayer, into parent: CALayer, at position: CGPoint, drop: CGFloat) {
        let lump = CALayer()
        lump.actions = CALayer.noImplicitAnimations
        lump.contents = cap.contents
        lump.bounds = cap.bounds
        lump.anchorPoint = cap.anchorPoint
        lump.position = position
        lump.setAffineTransform(CGAffineTransform(scaleX: SnowCap.width(share), y: SnowCap.height(share)))
        // Out of sight once it has fallen, until it is taken away.
        lump.opacity = 0
        parent.addSublayer(lump)

        let side: CGFloat = Bool.random() ? 1 : -1
        let reach = cap.bounds.width * 0.42
        let slide = CAKeyframeAnimation(keyPath: "position")
        slide.values = [
            position,
            CGPoint(x: position.x + side * reach, y: position.y - 2),
            CGPoint(x: position.x + side * reach * 1.6, y: position.y - drop),
        ].map { NSValue(point: $0) }
        slide.keyTimes = [0, 0.4, 1]
        slide.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeIn)]
        // It turns over as it goes.
        let turn = CABasicAnimation(keyPath: "transform.rotation.z")
        turn.fromValue = 0
        turn.toValue = -side * 1.1
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [1, 1, 0]
        fade.keyTimes = [0, 0.6, 1]
        let falling = CAAnimationGroup()
        falling.animations = [slide, turn, fade]
        falling.duration = 0.5
        lump.add(falling, forKey: "fall")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { lump.removeFromSuperlayer() }
    }
}
