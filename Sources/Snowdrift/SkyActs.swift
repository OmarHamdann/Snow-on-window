import AppKit
import QuartzCore
import SnowCore

/// What the sky's own calendar puts on the screen at night: shooting stars on the nights of the
/// yearly showers, a sky full of stars on the longest night, and at full moon the moon itself
/// and the glitter of its light on whatever snow is lying.
///
/// The stars and the moon are put up once and left to the system. A shooting star's whole flight
/// is handed over the moment it appears, and so is each glint's. The act is woken once or twice
/// a second, and only while there are shooting stars to send or snow to glitter.
@MainActor
final class SkyAct: SideAct {
    private unowned let show: Sideshow
    private var generator = SystemRandomNumberGenerator()

    private var night: SkyNight?
    private var showsSky = false
    private var snowLies = false

    private var stars: CALayer?
    private var moon: CALayer?
    /// When the next shooting star is due, on the show's clock.
    private var nextStar: CFTimeInterval?
    private var nextGlint: CFTimeInterval = 0
    /// What has had its moment, and when each can be cleared away.
    private var passing: [(layer: CALayer, gone: CFTimeInterval)] = []
    /// How many glints are on the snow just now, and how many there have been.
    private var glints = 0
    private var glinted = 0
    private var sent = 0
    private var isRetired = false

    private let streakImage = Artwork.meteor()
    private let twinkleImage = Artwork.twinkle()
    private let glintImage = Artwork.snowGlint()

    /// One star of the longest night's sky to this many square points of screen.
    private static let starRoom: CGFloat = 16000

    init(show: Sideshow) {
        self.show = show
    }

    private var wantsStars: Bool { !isRetired && showsSky && night?.isLongestNight == true }
    private var wantsMoon: Bool { !isRetired && showsSky && night?.isFullMoon == true }
    private var wantsShooting: Bool { !isRetired && showsSky && night?.shootingStarEvery != nil }
    // Moonlight only where the moon can be seen.
    private var wantsGlints: Bool { !isRetired && showsSky && snowLies && night?.isFullMoon == true }

    /// Says what tonight's sky has in it.
    /// - Parameters:
    ///   - night: Nil by day, and when nothing is wanted of the calendar.
    ///   - showsSky: The weather leaves some sky to be seen.
    ///   - snowLies: There is snow about for moonlight to fall on.
    func set(_ night: SkyNight?, showsSky: Bool, snowLies: Bool) {
        self.night = night
        self.showsSky = showsSky
        self.snowLies = snowLies
        bringInLine()
    }

    private func bringInLine() {
        if wantsStars, stars == nil {
            stars = makeStars()
        } else if !wantsStars, let old = stars {
            fadeAway(old, over: 2.5)
            stars = nil
        }
        if wantsMoon, moon == nil {
            moon = makeMoon()
        } else if !wantsMoon, let old = moon {
            fadeAway(old, over: 2.5)
            moon = nil
        }
        if wantsShooting {
            if nextStar == nil { nextStar = show.now + .random(in: 3...9, using: &generator) }
        } else {
            nextStar = nil
        }
    }

    var updatesPerSecond: Int {
        if wantsGlints { return 2 }
        return wantsShooting || !passing.isEmpty ? 1 : 0
    }

    var isFinished: Bool { isRetired && passing.isEmpty }

    var debugSummary: String {
        guard let night else { return "" }
        var parts: [String] = []
        if let shower = night.shower { parts.append("\(shower.rawValue) \(Int(night.showerShare * 100))% sent \(sent)") }
        if night.isLongestNight { parts.append("longest night" + (stars == nil ? "" : " stars \(stars?.sublayers?.count ?? 0)")) }
        if night.isFullMoon { parts.append("full moon" + (moon == nil ? "" : " up") + (wantsGlints ? " glints \(glints)" : "")) }
        return parts.isEmpty ? "" : "sky=" + parts.joined(separator: ", ") + " "
    }

    func debugTrigger(_ name: String) -> Bool {
        guard name == "shooting-star", night?.shower != nil, showsSky else { return false }
        shoot(at: show.now)
        return true
    }

    func advance(at now: CFTimeInterval) {
        if !passing.isEmpty {
            let done = passing.filter { $0.gone <= now }
            if !done.isEmpty {
                CALayer.withoutAnimation { done.forEach { $0.layer.removeFromSuperlayer() } }
                glints -= done.filter { $0.layer.name == "glint" }.count
                passing.removeAll { $0.gone <= now }
            }
        }
        if wantsShooting, let due = nextStar, now >= due {
            shoot(at: now)
            let every = night?.shootingStarEvery ?? 30...60
            nextStar = now + .random(in: every, using: &generator)
        }
        if wantsGlints, now >= nextGlint {
            nextGlint = now + 0.45
            let perches = show.perches(atLeast: 30, margin: 3)
            let room = perches.map { $0.stretch.upperBound - $0.stretch.lowerBound }.reduce(0, +)
            // One to every stride or two of edge, wherever there is snow on it. Each lasts a
            // second and a bit, so about a third of them are new each time.
            let wanted = min(max(Int(room / 130), 4), 22)
            let new = max(Int((Double(wanted) * 0.36).rounded()), 1)
            for _ in 0..<new where glints < wanted { glint(among: perches, room: room, at: now) }
        }
    }

    func surfacesDidChange() {
        // The screen may have changed its size: the stars and the moon are put up afresh.
        guard let field = stars, field.bounds.size != show.size else { return }
        CALayer.withoutAnimation { field.removeFromSuperlayer() }
        stars = wantsStars ? makeStars() : nil
        if let old = moon {
            CALayer.withoutAnimation { old.removeFromSuperlayer() }
            moon = wantsMoon ? makeMoon() : nil
        }
    }

    func clear() {
        CALayer.withoutAnimation {
            stars?.removeFromSuperlayer()
            moon?.removeFromSuperlayer()
            passing.forEach { $0.layer.removeFromSuperlayer() }
        }
        stars = nil
        moon = nil
        passing.removeAll()
        glints = 0
        nextStar = nil
    }

    func retire() {
        isRetired = true
        bringInLine()
    }

    // MARK: - The longest night

    /// A sky full of stars over the upper part of the screen. A third of them twinkle, slowly.
    private func makeStars() -> CALayer {
        let size = show.size
        let field = CALayer()
        field.actions = CALayer.noImplicitAnimations
        field.frame = CGRect(origin: .zero, size: size)
        field.zPosition = -20
        let top = size.height - show.topInset - 6
        let bottom = size.height * 0.36
        let count = min(max(Int(size.width * (top - bottom) / Self.starRoom), 16), 70)
        let begin = show.layer.convertTime(CACurrentMediaTime(), from: nil)
        for index in 0..<count {
            let star = CALayer()
            star.actions = CALayer.noImplicitAnimations
            star.contents = twinkleImage
            // Most are small and faint; a few are bright.
            let bright = CGFloat.random(in: 0...1, using: &generator)
            let side = 5 + 11 * bright * bright
            star.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            // More of them the higher up, where the sky is darker.
            let height = 1 - pow(CGFloat.random(in: 0...1, using: &generator), 1.6)
            star.position = CGPoint(
                x: .random(in: 8...(size.width - 8), using: &generator), y: bottom + (top - bottom) * height
            )
            let steady = Float(0.32 + 0.5 * bright)
            star.opacity = steady
            if index % 3 == 0 {
                let twinkle = CAKeyframeAnimation(keyPath: "opacity")
                twinkle.values = [steady, min(steady + 0.4, 1), steady * 0.45, steady]
                twinkle.keyTimes = [0, 0.3, 0.7, 1]
                twinkle.duration = .random(in: 2.2...5.5, using: &generator)
                twinkle.beginTime = begin - .random(in: 0...5, using: &generator)
                twinkle.repeatCount = .infinity
                // Slow enough that a few pictures a second show all there is to it.
                twinkle.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 15, preferred: 12)
                star.add(twinkle, forKey: "twinkle")
            }
            field.addSublayer(star)
        }
        show.layer.addSublayer(field)
        fadeIn(field, over: 3, at: begin)
        show.note(.longestNight)
        Narrator.say("sky: the longest night, \(count) stars")
        return field
    }

    // MARK: - The full moon

    private func makeMoon() -> CALayer {
        let size = show.size
        let disc = CALayer()
        disc.actions = CALayer.noImplicitAnimations
        disc.contents = Artwork.fullMoon()
        disc.contentsScale = 3
        disc.bounds = CGRect(x: 0, y: 0, width: Artwork.moonSide, height: Artwork.moonSide)
        disc.position = CGPoint(x: size.width - 132, y: size.height - show.topInset - 92)
        disc.zPosition = -19
        show.layer.addSublayer(disc)
        fadeIn(disc, over: 3, at: show.layer.convertTime(CACurrentMediaTime(), from: nil))
        Narrator.say("sky: the full moon is up")
        return disc
    }

    /// A glint off the snow somewhere it is lying.
    private func glint(among perches: [AnimalPerch], room: CGFloat, at now: CFTimeInterval) {
        guard !perches.isEmpty else { return }
        // Where there is more room there is more snow to catch the light.
        var pick = CGFloat.random(in: 0..<max(room, 1), using: &generator)
        var chosen = perches[0]
        for perch in perches {
            let length = perch.stretch.upperBound - perch.stretch.lowerBound
            if pick < length {
                chosen = perch
                break
            }
            pick -= length
        }
        let x = CGFloat.random(in: chosen.stretch, using: &generator)
        let depth = show.snowDepth(chosen.owner, x)
        guard depth >= 2.5, let anchor = show.anchor(for: chosen.owner), let origin = show.origin(of: chosen.owner) else { return }

        let spark = CALayer()
        spark.name = "glint"
        spark.actions = CALayer.noImplicitAnimations
        spark.contents = glintImage
        let side = CGFloat.random(in: 12...23, using: &generator)
        spark.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        // On the top of the snow, where half of it stands against the dark, or a little way
        // down its face.
        let down = Bool.random(using: &generator) ? 0 : CGFloat.random(in: 0...min(depth - 1, 6), using: &generator)
        spark.position = CGPoint(x: x - origin.x, y: chosen.y - origin.y + depth - down)
        spark.zPosition = 30
        spark.opacity = 0

        let lasts = Double.random(in: 0.9...1.7, using: &generator)
        let shine = CAKeyframeAnimation(keyPath: "opacity")
        shine.values = [0, 1, 0.85, 0]
        shine.keyTimes = [0, 0.3, 0.55, 1]
        let grow = CAKeyframeAnimation(keyPath: "transform.scale")
        grow.values = [0.3, 1, 0.55]
        grow.keyTimes = [0, 0.35, 1]
        let whole = CAAnimationGroup()
        whole.animations = [shine, grow]
        whole.duration = lasts
        whole.beginTime = anchor.convertTime(CACurrentMediaTime(), from: nil)
        whole.fillMode = .both
        whole.isRemovedOnCompletion = false
        whole.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
        spark.add(whole, forKey: "glint")
        anchor.addSublayer(spark)
        if glinted == 0 { show.note(.moonlitSnow) }
        glinted += 1
        glints += 1
        passing.append((spark, now + lasts + 0.1))
    }

    // MARK: - Shooting stars

    /// One of tonight's shower crosses the upper part of the screen, the way all of that
    /// shower's do, and burns out.
    private func shoot(at now: CFTimeInterval) {
        guard let shower = night?.shower else { return }
        let size = show.size
        let flight = shower.flight
        // They do not all come down quite alike.
        let steepness = (flight.steepness + .random(in: -4...4, using: &generator)) * .pi / 180
        let way: CGFloat = flight.goesRight ? 1 : -1
        let travel = CGFloat.random(in: 240...520, using: &generator)
        let step = CGVector(dx: way * travel * CGFloat(cos(steepness)), dy: -travel * CGFloat(sin(steepness)))
        let top = size.height - show.topInset - 10
        // It starts where the whole of its flight stays on the screen, in the upper part of it.
        let room = max(size.width - abs(step.dx) - 40, 40)
        let startX = (way > 0 ? 20 : 20 + abs(step.dx)) + .random(in: 0...room, using: &generator)
        let startY = top - .random(in: 0...(size.height * 0.3), using: &generator)
        let start = CGPoint(x: startX, y: startY)
        let end = CGPoint(x: start.x + step.dx, y: start.y + step.dy)
        let bright = CGFloat.random(in: 0.35...1, using: &generator)

        let streak = CALayer()
        streak.name = "shooting star"
        streak.actions = CALayer.noImplicitAnimations
        streak.contents = streakImage
        let length = (70 + 110 * bright) * (travel / 400)
        streak.bounds = CGRect(x: 0, y: 0, width: length, height: Artwork.meteorSize.height * (0.6 + 0.5 * bright))
        // The picture's head follows the path, and its tail trails behind.
        streak.anchorPoint = CGPoint(x: Artwork.meteorHead / Artwork.meteorSize.width, y: 0.5)
        streak.position = start
        streak.setAffineTransform(CGAffineTransform(rotationAngle: atan2(step.dy, step.dx)))
        streak.zPosition = -18
        streak.opacity = 0

        let lasts = Double(travel / .random(in: 520...760, using: &generator))
        let move = CABasicAnimation(keyPath: "position")
        move.fromValue = NSValue(point: start)
        move.toValue = NSValue(point: end)
        move.timingFunction = CAMediaTimingFunction(name: .easeOut)
        let glow = CAKeyframeAnimation(keyPath: "opacity")
        let peak = 0.5 + 0.5 * Double(bright)
        glow.values = [0, peak, peak * 0.85, 0]
        glow.keyTimes = [0, 0.15, 0.6, 1]
        let whole = CAAnimationGroup()
        whole.animations = [move, glow]
        whole.duration = lasts
        whole.beginTime = show.layer.convertTime(CACurrentMediaTime(), from: nil)
        whole.fillMode = .both
        whole.isRemovedOnCompletion = false
        streak.add(whole, forKey: "flight")
        show.layer.addSublayer(streak)
        passing.append((streak, now + lasts + 0.1))
        sent += 1
        if sent == 1 { show.note(.shootingStars) }
        Narrator.say("sky: a shooting star of the \(shower.rawValue), from \(Int(start.x)),\(Int(start.y)) to \(Int(end.x)),\(Int(end.y))")
    }

    // MARK: - Coming and going

    private func fadeIn(_ layer: CALayer, over seconds: Double, at begin: CFTimeInterval) {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = layer.opacity
        fade.duration = seconds
        fade.beginTime = begin
        fade.fillMode = .backwards
        layer.add(fade, forKey: "in")
    }

    private func fadeAway(_ layer: CALayer, over seconds: Double) {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = layer.presentation()?.opacity ?? layer.opacity
        fade.toValue = 0
        fade.duration = seconds
        fade.beginTime = show.layer.convertTime(CACurrentMediaTime(), from: nil)
        fade.fillMode = .both
        fade.isRemovedOnCompletion = false
        layer.add(fade, forKey: "out")
        passing.append((layer, show.now + seconds + 0.1))
    }
}
