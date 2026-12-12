import AppKit
import SnowCore

/// The campfire: logs in a ring of stones, on the Dock if there is room on it and otherwise at
/// the bottom of the screen.
///
/// What its warmth does to the snow, to snowmen and to the animals is `Heat`'s business and
/// theirs. This lays the fire and draws it. The flames, the sparks, the smoke and the light it
/// throws are each given their flickering once, when the fire is lit, and the system keeps
/// them going: a fire that is burning asks for no waking at all.
@MainActor
final class CampfireAct: SideAct {
    private unowned let show: Sideshow
    /// The edge it is laid on, and how far along that from its left end.
    private var place: (owner: Surface.Owner, offset: CGFloat)?
    private var fire: CALayer?
    /// The part that burns: made again when the wind turns or the fire burns lower.
    private var burning: CALayer?
    private var light: CALayer?
    private var isLow = false
    private var isDark = false
    /// The wind the flames were last made to lean with.
    private var leansWith: Double = 0
    private var isRetired = false
    /// Put out: what is left of it is gone at this time.
    private var goesAt: CFTimeInterval?

    private static let flicker = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)

    init(show: Sideshow) {
        self.show = show
    }

    /// Nothing while it burns. Once a second while it is waiting for somewhere to be laid.
    var updatesPerSecond: Int {
        if goesAt != nil { return 4 }
        return place == nil && !isRetired ? 1 : 0
    }

    var isFinished: Bool { isRetired && fire == nil }

    var debugSummary: String {
        guard let place else { return isRetired ? "" : "campfire=nowhere " }
        return "campfire=\(place.owner)@\(Int(place.offset))\(isLow ? ",low" : "") "
    }

    var debugSpot: CGPoint? {
        place.flatMap { show.point(on: $0.owner, at: $0.offset) }
    }

    /// The stretch of its edge it takes up, in scene coordinates.
    var span: (owner: Surface.Owner, across: ClosedRange<CGFloat>)? {
        guard let place, let foot = show.point(on: place.owner, at: place.offset) else { return nil }
        return (place.owner, (foot.x - Heat.campfireWidth / 2)...(foot.x + Heat.campfireWidth / 2))
    }

    /// - Parameters:
    ///   - low: It is wet out, and the fire burns low.
    ///   - isDark: It is night, when its light shows most.
    func set(low: Bool, isDark dark: Bool) {
        let turned = abs(show.wind - leansWith) > 0.12
        guard low != isLow || dark != isDark || turned else { return }
        isLow = low
        isDark = dark
        guard fire != nil, goesAt == nil else { return }
        kindle(grows: false)
        tellOfIt()
    }

    func advance(at now: CFTimeInterval) {
        if let goesAt {
            guard now >= goesAt else { return }
            takeAway()
            return
        }
        if place == nil, !isRetired { lay() }
    }

    /// Tries at once to lay it, without waiting to be woken.
    func layNow() {
        if place == nil, !isRetired, goesAt == nil { lay() }
    }

    func surfacesDidChange() {
        guard let place, goesAt == nil else { return }
        // Something has come in front of it: it is taken up, and laid again where there is room.
        if show.stretch(on: place.owner, at: place.offset, margin: 0) == nil {
            takeAway()
            lay()
        } else {
            tellOfIt()
        }
    }

    func forget(_ owner: Surface.Owner) {
        guard place?.owner == owner else { return }
        // The layer that rode with the edge has gone already, and the fire with it.
        fire = nil
        burning = nil
        light = nil
        place = nil
        goesAt = nil
        guard !isRetired else { return }
        show.fire = nil
        show.setHeat(.campfire, nil)
    }

    func clear() {
        takeAway()
    }

    /// Put out: the flames sink, the light dies, and the logs go.
    func retire() {
        isRetired = true
        show.fire = nil
        show.setHeat(.campfire, nil)
        guard let fire, let burning, goesAt == nil else {
            if goesAt == nil { takeAway() }
            return
        }
        let begin = fire.convertTime(CACurrentMediaTime(), from: nil)
        let sink = CABasicAnimation(keyPath: "transform.scale")
        sink.fromValue = isLow ? 0.62 : 1
        sink.toValue = 0.05
        sink.duration = 0.9
        sink.beginTime = begin
        sink.fillMode = .both
        sink.isRemovedOnCompletion = false
        sink.timingFunction = CAMediaTimingFunction(name: .easeIn)
        burning.add(sink, forKey: "sink")
        for layer in [light, fire].compactMap({ $0 }) {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = layer.opacity
            fade.toValue = 0
            fade.duration = layer === fire ? 0.6 : 0.9
            fade.beginTime = begin + (layer === fire ? 1.0 : 0)
            fade.fillMode = .both
            fade.isRemovedOnCompletion = false
            layer.add(fade, forKey: "out")
        }
        goesAt = show.now + 1.65
    }

    // MARK: - Laying it

    private func lay() {
        let perches = show.perches(atLeast: Heat.campfireRoom, margin: 8)
        let dock = show.surface(of: .dock)
        guard let spot = Heat.campfirePlace(
            among: perches, dockMiddle: dock.map { $0.originX + $0.width / 2 }, screenMiddle: show.size.width / 2,
            avoiding: show.standingThings
        ), let surface = show.surface(of: spot.owner), let anchor = show.anchor(for: spot.owner) else { return }

        let whole = CALayer()
        whole.actions = CALayer.noImplicitAnimations
        whole.anchorPoint = .zero
        whole.bounds = .zero
        whole.position = CGPoint(x: spot.x - surface.originX, y: 0)

        let glow = CALayer()
        glow.actions = CALayer.noImplicitAnimations
        glow.contents = Artwork.fireGlow()
        glow.bounds = CGRect(x: 0, y: 0, width: 250, height: 250)
        glow.position = CGPoint(x: 0, y: 20)
        whole.addSublayer(glow)
        light = glow

        let bed = CALayer()
        bed.actions = CALayer.noImplicitAnimations
        bed.contents = Artwork.campfireBase()
        bed.bounds = CGRect(origin: .zero, size: Artwork.campfireBaseSize)
        bed.anchorPoint = CGPoint(x: 0.5, y: 0)
        bed.position = CGPoint(x: 0, y: -1)
        whole.addSublayer(bed)

        anchor.addSublayer(whole)
        fire = whole
        place = (spot.owner, spot.x - surface.originX)
        kindle(grows: true)
        tellOfIt()
        Narrator.say("campfire: lit on \(spot.owner) at \(Int(spot.x))")
    }

    private func takeAway() {
        CALayer.withoutAnimation { fire?.removeFromSuperlayer() }
        fire = nil
        burning = nil
        light = nil
        place = nil
        goesAt = nil
        // One that was put out said so then, and another may have been lit since.
        guard !isRetired else { return }
        show.fire = nil
        show.setHeat(.campfire, nil)
    }

    /// Says where it is burning, for what comes to it and for what melts near it.
    private func tellOfIt() {
        guard let place, !isRetired, let foot = show.point(on: place.owner, at: place.offset) else { return }
        show.fire = (place.owner, foot.x)
        show.setHeat(.campfire, HeatSource.campfire(at: foot, low: isLow))
    }

    // MARK: - Burning

    /// Makes the flames, the sparks and the smoke, as the wind and the wet now have them.
    /// - Parameter grows: It has just been lit, and grows from nothing.
    private func kindle(grows: Bool) {
        guard let fire else { return }
        CALayer.withoutAnimation { burning?.removeFromSuperlayer() }
        leansWith = show.wind
        let wind = CGFloat(min(max(show.wind, -1), 1))
        let begin = show.layer.convertTime(CACurrentMediaTime(), from: nil)
        var generator = SystemRandomNumberGenerator()

        let holder = CALayer()
        holder.actions = CALayer.noImplicitAnimations
        holder.anchorPoint = .zero
        holder.bounds = .zero
        holder.position = CGPoint(x: 0, y: 9)
        if isLow { holder.transform = CATransform3DMakeScale(0.62, 0.62, 1) }

        // Smoke first, so that it goes up behind the flames.
        let puffs = isLow ? 4 : 3
        for index in 0..<puffs {
            let puff = CALayer()
            puff.actions = CALayer.noImplicitAnimations
            puff.contents = Artwork.smokePuff()
            puff.bounds = CGRect(x: 0, y: 0, width: 28, height: 28)
            puff.opacity = 0
            holder.addSublayer(puff)
            let time = Double.random(in: 4.2...5.4, using: &generator)
            let offset = time * Double(index) / Double(puffs)
            let top = CGPoint(
                x: wind * 70 + .random(in: -12...12, using: &generator), y: .random(in: 150...180, using: &generator)
            )
            let rise = CAKeyframeAnimation(keyPath: "position")
            rise.values = [
                CGPoint(x: 0, y: 40), CGPoint(x: top.x * 0.35 + .random(in: -6...6, using: &generator), y: 90), top,
            ].map { NSValue(point: $0) }
            rise.calculationMode = .cubic
            let swell = CABasicAnimation(keyPath: "transform.scale")
            swell.fromValue = 0.45
            swell.toValue = 1.8
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0, isLow ? 0.8 : 0.55, 0.3, 0]
            fade.keyTimes = [0, 0.18, 0.6, 1]
            for animation in [rise, swell, fade] as [CAAnimation] {
                animation.duration = time
                animation.repeatCount = .infinity
                animation.beginTime = begin
                animation.timeOffset = offset
                animation.preferredFrameRateRange = Self.flicker
            }
            puff.add(rise, forKey: "rise")
            puff.add(swell, forKey: "swell")
            puff.add(fade, forKey: "fade")
        }

        // The flames: the big one behind, two smaller beside it, and the pale heart in front.
        let lean = -wind * 0.32
        let tongues: [(tone: Int, scale: CGFloat, x: CGFloat, time: Double)] = [
            (0, 1, 0, 1.13), (1, 0.74, -8, 0.87), (1, 0.66, 8.5, 0.97), (2, 0.46, 0.5, 0.71),
        ]
        for tongue in tongues {
            let flame = CALayer()
            flame.actions = CALayer.noImplicitAnimations
            flame.contents = Artwork.flame(tone: tongue.tone)
            flame.bounds = CGRect(
                x: 0, y: 0, width: Artwork.flameSize.width * tongue.scale, height: Artwork.flameSize.height * tongue.scale
            )
            flame.anchorPoint = CGPoint(x: 0.5, y: 0)
            flame.position = CGPoint(x: tongue.x, y: 0)
            flame.setAffineTransform(CGAffineTransform(rotationAngle: lean))
            holder.addSublayer(flame)

            let tall = CAKeyframeAnimation(keyPath: "transform.scale.y")
            tall.values = [1, 1.2, 0.9, 1.12, 0.84, 1.06, 1]
            tall.duration = tongue.time
            let wide = CAKeyframeAnimation(keyPath: "transform.scale.x")
            wide.values = [1, 0.9, 1.08, 0.93, 1.1, 0.96, 1]
            wide.duration = tongue.time * 0.83
            let sway = CAKeyframeAnimation(keyPath: "transform.rotation.z")
            sway.values = [lean - 0.07, lean + 0.06, lean - 0.03, lean + 0.08, lean - 0.07]
            sway.duration = tongue.time * 1.41
            for animation in [tall, wide, sway] {
                animation.calculationMode = .cubic
                animation.repeatCount = .infinity
                animation.beginTime = begin
                animation.timeOffset = .random(in: 0...1, using: &generator)
                animation.preferredFrameRateRange = Self.flicker
            }
            flame.add(tall, forKey: "tall")
            flame.add(wide, forKey: "wide")
            flame.add(sway, forKey: "sway")
        }

        // Sparks go up, and drift off with the wind.
        for _ in 0..<(isLow ? 2 : 5) {
            let spark = CALayer()
            spark.actions = CALayer.noImplicitAnimations
            spark.contents = Artwork.ember()
            let size = CGFloat.random(in: 2.6...4.2, using: &generator)
            spark.bounds = CGRect(x: 0, y: 0, width: size, height: size)
            spark.opacity = 0
            holder.addSublayer(spark)
            let time = Double.random(in: 1.2...2.1, using: &generator)
            let offset = Double.random(in: 0...time, using: &generator)
            let start = CGPoint(x: .random(in: -7...7, using: &generator), y: .random(in: 14...24, using: &generator))
            let end = CGPoint(
                x: start.x + wind * 46 + .random(in: -16...16, using: &generator), y: .random(in: 74...116, using: &generator)
            )
            let rise = CAKeyframeAnimation(keyPath: "position")
            rise.values = [
                start,
                CGPoint(x: (start.x + end.x) / 2 + .random(in: -9...9, using: &generator), y: (start.y + end.y) / 2),
                end,
            ].map { NSValue(point: $0) }
            rise.calculationMode = .cubic
            let glow = CAKeyframeAnimation(keyPath: "opacity")
            glow.values = [0, 1, 0.9, 0]
            glow.keyTimes = [0, 0.1, 0.6, 1]
            for animation in [rise, glow] {
                animation.duration = time
                animation.repeatCount = .infinity
                animation.beginTime = begin
                animation.timeOffset = offset
                animation.preferredFrameRateRange = Self.flicker
            }
            spark.add(rise, forKey: "rise")
            spark.add(glow, forKey: "glow")
        }

        fire.addSublayer(holder)
        burning = holder

        // The light it throws flickers with it, and shows most at night.
        if let light {
            let strength: Float = (isDark ? 1 : 0.55) * (isLow ? 0.6 : 1)
            light.opacity = strength
            let waver = CAKeyframeAnimation(keyPath: "opacity")
            waver.values = [0.82, 1, 0.88, 0.97, 0.78, 0.94, 0.82].map { $0 * strength }
            waver.calculationMode = .cubic
            waver.duration = 1.7
            waver.repeatCount = .infinity
            waver.beginTime = begin
            waver.preferredFrameRateRange = Self.flicker
            light.add(waver, forKey: "waver")
        }

        if grows {
            let grow = CABasicAnimation(keyPath: "transform.scale")
            grow.fromValue = 0.12
            grow.toValue = isLow ? 0.62 : 1
            grow.duration = 1.5
            grow.beginTime = begin
            grow.fillMode = .backwards
            grow.timingFunction = CAMediaTimingFunction(name: .easeOut)
            holder.add(grow, forKey: "grow")
            if let light {
                let dawn = CABasicAnimation(keyPath: "opacity")
                dawn.fromValue = 0
                dawn.toValue = light.opacity
                dawn.duration = 1.5
                dawn.beginTime = begin
                dawn.fillMode = .backwards
                light.add(dawn, forKey: "dawn")
            }
        }
    }
}

/// The warm lamp: a pool of warm light that goes about with the pointer, and melts what it is held near.
///
/// The pointer is looked for a few times a second, and more often while it is on the move. No
/// events are watched: where it is is simply asked.
@MainActor
final class LampAct: SideAct {
    private unowned let show: Sideshow
    private let glow = CALayer()
    /// Where the light was last put.
    private var spot: CGPoint?
    /// Where its warmth was last said to be.
    private var told: CGPoint?
    private var movedAt: CFTimeInterval = -10
    private var isRetired = false
    private var goesAt: CFTimeInterval?

    init(show: Sideshow) {
        self.show = show
        glow.actions = CALayer.noImplicitAnimations
        glow.contents = Artwork.lampGlow()
        glow.bounds = CGRect(x: 0, y: 0, width: Heat.lampRadius * 2.6, height: Heat.lampRadius * 2.6)
        glow.opacity = 0
        glow.zPosition = 2
        show.layer.addSublayer(glow)
    }

    var updatesPerSecond: Int {
        if goesAt != nil { return 4 }
        return show.now - movedAt < 0.8 ? 30 : 6
    }

    var isFinished: Bool { isRetired && goesAt == nil }

    var debugSummary: String {
        spot.map { "lamp=\(Int($0.x)),\(Int($0.y)) " } ?? ""
    }

    var debugSpot: CGPoint? { spot }

    func advance(at now: CFTimeInterval) {
        if let goesAt {
            guard now >= goesAt else { return }
            self.goesAt = nil
            CALayer.withoutAnimation { glow.removeFromSuperlayer() }
            return
        }
        guard !isRetired else { return }
        guard let point = show.pointerNow() else {
            // The pointer is on another screen, and the lamp with it.
            if spot != nil {
                spot = nil
                told = nil
                CALayer.withoutAnimation { glow.opacity = 0 }
                show.setHeat(.lamp, nil)
            }
            return
        }
        if spot.map({ hypot(point.x - $0.x, point.y - $0.y) > 0.5 }) ?? true {
            movedAt = now
            CALayer.withoutAnimation {
                glow.position = point
                if spot == nil { glow.opacity = 1 }
            }
            spot = point
        }
        // Its warmth is told of only when it has moved far enough to matter.
        if told.map({ hypot(point.x - $0.x, point.y - $0.y) > 3 }) ?? true {
            told = point
            show.setHeat(.lamp, HeatSource.lamp(at: point))
        }
    }

    func clear() {
        CALayer.withoutAnimation { glow.removeFromSuperlayer() }
        spot = nil
        told = nil
        goesAt = nil
        show.setHeat(.lamp, nil)
    }

    func retire() {
        isRetired = true
        show.setHeat(.lamp, nil)
        guard spot != nil else {
            CALayer.withoutAnimation { glow.removeFromSuperlayer() }
            return
        }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = 0.5
        fade.beginTime = glow.convertTime(CACurrentMediaTime(), from: nil)
        fade.fillMode = .both
        fade.isRemovedOnCompletion = false
        glow.add(fade, forKey: "out")
        goesAt = show.now + 0.55
    }
}
