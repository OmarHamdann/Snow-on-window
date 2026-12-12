import AppKit
import QuartzCore
import SnowCore

/// The things built of snowballs besides a snowman: a wall, an arch, and a lantern with a
/// candle in it.
///
/// Each goes up ball by ball on an edge. The balls roll in along it, gathering the snow that
/// lies in their way as a snowman's do, and are lifted into place; the whole of that is handed
/// to the system when the building starts, and the act is woken only to take the snow from
/// under the rolling balls.
///
/// Once up it stands on its edge and goes where that goes. A snowball knocks out the ball it
/// hits, and whatever rested on that comes down with it. A hard jerk of the window shakes the
/// top off and a harder one brings the lot down, though moving the window about in the
/// ordinary way leaves it be. What comes down breaks where it lands and is loose snow again.
/// It thaws in the warm: by the fire, under the lamp, and when the snow stops.
@MainActor
final class SnowWorkAct: SideAct {
    private unowned let show: Sideshow

    /// One of them, standing or going up.
    private final class Work {
        let id: Int
        let plan: SnowWorkPlan
        let owner: Surface.Owner
        /// How far along its edge the middle of its foot is.
        let offset: CGFloat
        let began: CFTimeInterval
        /// Everything of it: its origin is the middle of its foot, on the edge.
        let holder = CALayer()
        /// Every ball that is still part of it, rolling in or in place.
        var balls: [Int: CALayer] = [:]
        /// Those that are in place.
        var standing: Set<Int> = []
        var isBuilt = false
        /// A lantern's candle and the light it gives: behind the balls, and over them.
        var light: CALayer?
        var shine: CALayer?
        var litDark: Bool?
        /// How far it has thawed, from 0 to 1, when that was last reckoned, and how fast it
        /// was thawing then: the share of it that goes in a second.
        var thaw: CGFloat = 0
        var thawRate: CGFloat = 0
        var thawedAt: CFTimeInterval
        /// Where on the screen its foot was at the last look.
        var foot: CGPoint
        /// Fading away: gone at this time.
        var goesAt: CFTimeInterval?

        init(id: Int, plan: SnowWorkPlan, owner: Surface.Owner, offset: CGFloat, began: CFTimeInterval, foot: CGPoint) {
            self.id = id
            self.plan = plan
            self.owner = owner
            self.offset = offset
            self.began = began
            self.foot = foot
            thawedAt = began
        }

        /// How far it has thawed by now.
        func thawed(at now: CFTimeInterval) -> CGFloat {
            min(thaw + thawRate * CGFloat(max(now - thawedAt, 0)), 1)
        }
    }

    /// A ball that has been knocked out and is on its way down.
    private struct Loose {
        let layer: CALayer
        let radius: CGFloat
        let lands: CFTimeInterval
        let at: CGPoint
        let velocity: CGVector
        let landsOn: Surface.Owner?
    }

    private var works: [Work] = []
    private var loose: [Loose] = []
    private var nextID = 1
    private var generator = SystemRandomNumberGenerator()

    private static let ballPicture = Artwork.snowball()
    private static let marksPicture = Artwork.snowballMarks()
    private static let gravity: CGFloat = 900
    private static let flicker = CAFrameRateRange(minimum: 8, maximum: 15, preferred: 12)

    init(show: Sideshow) {
        self.show = show
    }

    var isFinished: Bool { works.isEmpty && loose.isEmpty }

    var updatesPerSecond: Int {
        if works.isEmpty, loose.isEmpty { return 0 }
        // Balls rolling in have the snow taken from under them, and ones in the air are followed.
        if !loose.isEmpty || works.contains(where: { !$0.isBuilt }) { return 10 }
        return works.contains(where: { $0.thawRate > 0 || $0.goesAt != nil }) ? 2 : 1
    }

    var debugSummary: String {
        guard !works.isEmpty || !loose.isEmpty else { return "" }
        let parts = works.map { work -> String in
            let state = work.isBuilt ? "" : " going up"
            let thawing = work.thawRate > 0 ? String(format: " thawing %.2f", Double(work.thawed(at: show.now))) : ""
            return "\(work.plan.kind.rawValue) \(work.standing.count)/\(work.plan.balls.count)\(state)\(thawing)"
        }
        return "built=[\(parts.joined(separator: ", "))]\(loose.isEmpty ? "" : " falling=\(loose.count)") "
    }

    var debugSpot: CGPoint? {
        works.first.map { CGPoint(x: $0.foot.x, y: $0.foot.y + $0.plan.height / 2) }
    }

    /// The stretch of its edge each one takes up, in scene coordinates.
    var spans: [(owner: Surface.Owner, across: ClosedRange<CGFloat>, kind: SnowWork)] {
        works.map { work in
            let foot = show.point(on: work.owner, at: work.offset) ?? work.foot
            return (work.owner, (foot.x - work.plan.width / 2)...(foot.x + work.plan.width / 2), work.plan.kind)
        }
    }

    // MARK: - Building

    /// Starts building one.
    /// - Parameter point: The spot it is wanted under, in scene coordinates; nil for anywhere.
    /// - Returns: False if there is nowhere with the room for it.
    @discardableResult
    func build(_ kind: SnowWork, near point: CGPoint?) -> Bool {
        let now = show.now
        let footprint = SnowWorkPlan.footprint(of: kind)
        let perches = show.perches(atLeast: footprint + SnowWorkPlan.rollingRoom, margin: 6)
        let taken = show.standingThings + (show.campfireSpan.map { [$0] } ?? [])
        guard let site = SnowWorkPlan.site(
            for: kind, among: perches, near: point, avoiding: taken, using: &generator
        ), let surface = show.surface(of: site.owner), let anchor = show.anchor(for: site.owner) else {
            Narrator.say("snow building: nowhere with room for a \(kind.rawValue)")
            return false
        }
        // No more than so many at once: the oldest comes down to make room.
        if works.count >= SnowWorkPlan.most, let oldest = works.first {
            Narrator.say("snow building: the oldest comes down to make room")
            bringDown(Set(oldest.balls.keys), of: oldest, towards: Bool.random() ? 1 : -1, force: 0.4, at: now)
        }

        let plan = SnowWorkPlan.make(kind, room: site.room, using: &generator)
        let work = Work(
            id: nextID, plan: plan, owner: site.owner, offset: site.x - surface.originX, began: now,
            foot: CGPoint(x: site.x, y: site.y)
        )
        nextID += 1
        CALayer.withoutAnimation {
            work.holder.actions = CALayer.noImplicitAnimations
            work.holder.anchorPoint = .zero
            work.holder.bounds = .zero
            work.holder.position = CGPoint(x: work.offset, y: 0)
            for index in plan.balls.indices {
                let ball = makeBall(index, of: work)
                work.holder.addSublayer(ball)
                work.balls[index] = ball
            }
            anchor.addSublayer(work.holder)
        }
        works.append(work)
        Narrator.say("snow building: \(kind == .arch ? "an" : "a") \(kind.rawValue) of \(plan.balls.count) on \(KeptPile.name(of: site.owner)) at \(Int(site.x)),\(Int(site.y))")
        return true
    }

    /// One snowball, with the whole of its rolling in and being lifted handed to the system.
    private func makeBall(_ index: Int, of work: Work) -> CALayer {
        let ball = work.plan.balls[index]
        // The picture has a little clear space round the ball.
        let side = ball.radius * 2 * (24.0 / 22.0)
        let layer = CALayer()
        layer.actions = CALayer.noImplicitAnimations
        layer.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        layer.contents = Self.ballPicture
        // Those lower down are in front, as each course is laid against the one below.
        layer.zPosition = CGFloat(-ball.course) * 0.01
        // The flecks turn; the light on the ball does not.
        let marks = CALayer()
        marks.actions = CALayer.noImplicitAnimations
        marks.frame = layer.bounds
        marks.contents = Self.marksPicture
        layer.addSublayer(marks)

        let duration = ball.placedAt - ball.rollsAt
        let samples = max(2, Int((duration * 30).rounded(.up)))
        var places: [NSValue] = []
        var sizes: [NSNumber] = []
        var turns: [NSNumber] = []
        var last = work.plan.state(of: index, at: ball.placedAt)
        for sample in 0...samples {
            let state = work.plan.state(of: index, at: ball.rollsAt + duration * Double(sample) / Double(samples))
            places.append(NSValue(point: state.center))
            sizes.append(NSNumber(value: Double(state.scale)))
            turns.append(NSNumber(value: Double(state.angle)))
            last = state
        }
        // Where it is once the rolling is over, which is what shows when the animation has gone.
        layer.position = ball.center
        marks.setAffineTransform(CGAffineTransform(rotationAngle: last.angle))

        let travel = CAKeyframeAnimation(keyPath: "position")
        travel.values = places
        let growth = CAKeyframeAnimation(keyPath: "transform.scale")
        growth.values = sizes
        let appear = CAKeyframeAnimation(keyPath: "opacity")
        appear.values = [0, 1, 1]
        appear.keyTimes = [0, 0.1, 1]
        let whole = CAAnimationGroup()
        whole.animations = [travel, growth, appear]
        whole.duration = duration
        whole.beginTime = work.began + ball.rollsAt
        // Out of sight until its turn comes.
        whole.fillMode = .backwards
        layer.add(whole, forKey: "roll")

        let spin = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        spin.values = turns
        spin.duration = duration
        spin.beginTime = whole.beginTime
        spin.fillMode = .backwards
        marks.add(spin, forKey: "spin")
        return layer
    }

    // MARK: - Being woken

    func advance(at now: CFTimeInterval) {
        settle(at: now)
        for work in works {
            if let foot = show.point(on: work.owner, at: work.offset) { work.foot = foot }
            if let goes = work.goesAt {
                if now >= goes { takeAway(work) }
                continue
            }
            if !work.isBuilt { goUp(work, at: now) }
            guard work.isBuilt else { continue }
            warm(work, at: now)
            tendLight(of: work, at: now)
        }
        works.removeAll { $0.balls.isEmpty || $0.holder.superlayer == nil }
    }

    /// Moves the building of one along: the rolling balls gather the snow under them, and each
    /// counts as standing once it is in place.
    private func goUp(_ work: Work, at now: CFTimeInterval) {
        let time = now - work.began
        for stretch in work.plan.rollingStretches(at: time) {
            _ = show.gatherSnow(work.owner, (work.foot.x + stretch.lowerBound)...(work.foot.x + stretch.upperBound))
        }
        var unsupported: Set<Int> = []
        for (index, ball) in work.plan.balls.enumerated()
        where time >= ball.placedAt && work.balls[index] != nil && !work.standing.contains(index) {
            // What it was to rest on has been knocked away meanwhile: it comes straight down.
            if ball.restsOn.allSatisfy(work.standing.contains) {
                work.standing.insert(index)
            } else {
                unsupported.insert(index)
            }
        }
        if !unsupported.isEmpty {
            bringDown(unsupported, of: work, towards: Bool.random() ? 1 : -1, force: 0.3, at: now)
        }
        guard time >= work.plan.finishTime, !work.balls.isEmpty else { return }
        work.isBuilt = true
        work.thawedAt = now
        // Half a span does not stand.
        let span = Set(work.plan.balls.indices.filter { work.plan.balls[$0].isSpan })
        if !span.isEmpty, !span.isSubset(of: work.standing) {
            bringDown(span.intersection(work.standing), of: work, towards: Bool.random() ? 1 : -1, force: 0.3, at: now)
        }
        Narrator.say("snow building: the \(work.plan.kind.rawValue) is up, \(work.standing.count) of \(work.plan.balls.count) standing")
    }

    // MARK: - The lantern's light

    /// Lights a finished lantern's candle, puts it out when too little is left standing to
    /// shelter it, and has it show more in the dark.
    private func tendLight(of work: Work, at now: CFTimeInterval) {
        guard work.plan.kind == .lantern else { return }
        let sheltered = work.standing.count >= SnowWorkPlan.shelters && work.thawed(at: now) < 0.5
        guard sheltered else {
            if work.light != nil { putOut(work) }
            return
        }
        let dark = show.isDark
        if work.light == nil {
            light(work, at: now)
        } else if work.litDark == dark {
            return
        }
        work.litDark = dark
        CALayer.withoutAnimation {
            work.light?.opacity = dark ? 1 : 0.4
            work.shine?.opacity = dark ? 0.6 : 0.12
        }
        if dark, work.standing.count == work.plan.balls.count {
            show.note(.snowLantern)
            Narrator.say("snow building: the lantern is alight in the dark")
        }
    }

    private func light(_ work: Work, at now: CFTimeInterval) {
        let behind = CALayer()
        behind.actions = CALayer.noImplicitAnimations
        behind.anchorPoint = .zero
        behind.bounds = .zero
        behind.zPosition = -1

        // The pool of light it throws round itself.
        let pool = CALayer()
        pool.actions = CALayer.noImplicitAnimations
        pool.contents = Artwork.lampGlow()
        pool.bounds = CGRect(x: 0, y: 0, width: 190, height: 190)
        pool.position = CGPoint(x: 0, y: work.plan.height * 0.4)
        behind.addSublayer(pool)
        // The inside of it, which shows through the doorway and between the balls.
        let heart = CALayer()
        heart.actions = CALayer.noImplicitAnimations
        heart.contents = Artwork.ember()
        heart.bounds = CGRect(x: 0, y: 0, width: 46, height: 46)
        heart.position = CGPoint(x: 0, y: work.plan.height * 0.3)
        behind.addSublayer(heart)
        // And the candle itself, in the doorway.
        let flame = CALayer()
        flame.actions = CALayer.noImplicitAnimations
        flame.contents = Artwork.flame(tone: 2)
        flame.anchorPoint = CGPoint(x: 0.5, y: 0)
        flame.bounds = CGRect(x: 0, y: 0, width: 6, height: 10.5)
        flame.position = CGPoint(x: 0, y: 1)
        behind.addSublayer(flame)

        // The warm light on the balls themselves.
        let shine = CALayer()
        shine.actions = CALayer.noImplicitAnimations
        shine.contents = Artwork.lampGlow()
        shine.bounds = CGRect(x: 0, y: 0, width: 104, height: 104)
        shine.position = CGPoint(x: 0, y: work.plan.height * 0.36)
        shine.zPosition = 1

        CALayer.withoutAnimation {
            work.holder.addSublayer(behind)
            work.holder.addSublayer(shine)
        }
        work.light = behind
        work.shine = shine

        // It comes alight, and then flickers for as long as it burns.
        let begin = now
        for layer in [behind, shine] {
            let kindle = CABasicAnimation(keyPath: "opacity")
            kindle.fromValue = 0
            kindle.duration = 0.7
            kindle.beginTime = begin
            layer.add(kindle, forKey: "kindle")
        }
        let waver = CAKeyframeAnimation(keyPath: "opacity")
        waver.values = [1, 0.82, 0.96, 0.74, 0.9, 1]
        waver.keyTimes = [0, 0.18, 0.4, 0.57, 0.8, 1]
        waver.duration = 1.9
        waver.repeatCount = .infinity
        waver.preferredFrameRateRange = Self.flicker
        heart.add(waver, forKey: "waver")
        let lean = CAKeyframeAnimation(keyPath: "transform.scale.y")
        lean.values = [1, 1.18, 0.9, 1.1, 1]
        lean.duration = 1.3
        lean.repeatCount = .infinity
        lean.preferredFrameRateRange = Self.flicker
        flame.add(lean, forKey: "lean")
        Narrator.say("snow building: the lantern's candle is lit")
    }

    private func putOut(_ work: Work) {
        CALayer.withoutAnimation {
            work.light?.removeFromSuperlayer()
            work.shine?.removeFromSuperlayer()
        }
        work.light = nil
        work.shine = nil
        work.litDark = nil
        Narrator.say("snow building: the lantern's candle is out")
    }

    // MARK: - Thawing

    /// How much of one goes in a second in the warmth there is where it stands.
    private func thawRate(of work: Work) -> CGFloat {
        let middle = CGPoint(x: work.foot.x, y: work.foot.y + work.plan.height / 2)
        // A little warmth does nothing to packed snow. In steps, so that a lamp going about
        // does not have the thaw started afresh at every look.
        let warmth = max(Heat.warmth(at: middle, from: show.heat) - 0.2, 0) / 0.8
        var rate = (warmth * 5).rounded(.up) / 5 / SnowWorkPlan.fireTime
        if let thaw = show.toyWeather.thawTime {
            // It is too mild for snow to keep: slowly in sleet, and rain makes short work of it.
            rate += 1 / thaw
        }
        return rate
    }

    /// How one that has thawed so far is drawn: sunk, spread, and at the last fading.
    private static func slump(_ thaw: CGFloat) -> (across: CGFloat, up: CGFloat, opacity: Float) {
        (1 + 0.16 * thaw, 1 - 0.62 * thaw, Float(min(max((1 - thaw) / 0.35, 0), 1)))
    }

    private func warm(_ work: Work, at now: CFTimeInterval) {
        let rate = thawRate(of: work)
        let thawed = work.thawed(at: now)
        if thawed >= 1 {
            Narrator.say("snow building: the \(work.plan.kind.rawValue) has thawed away")
            takeAway(work)
            return
        }
        guard abs(rate - work.thawRate) > 0.0001 else { return }
        work.thaw = thawed
        work.thawedAt = now
        work.thawRate = rate
        let from = Self.slump(thawed)
        CALayer.withoutAnimation {
            work.holder.removeAnimation(forKey: "thaw")
            work.holder.setAffineTransform(CGAffineTransform(scaleX: from.across, y: from.up))
            work.holder.opacity = from.opacity
        }
        guard rate > 0 else { return }
        // The rest of the way, handed over whole.
        let left = Double((1 - thawed) / rate)
        let steps = 12
        var across: [NSNumber] = []
        var up: [NSNumber] = []
        var shows: [NSNumber] = []
        for step in 0...steps {
            let slump = Self.slump(thawed + (1 - thawed) * CGFloat(step) / CGFloat(steps))
            across.append(NSNumber(value: Double(slump.across)))
            up.append(NSNumber(value: Double(slump.up)))
            shows.append(NSNumber(value: slump.opacity))
        }
        let wide = CAKeyframeAnimation(keyPath: "transform.scale.x")
        wide.values = across
        let low = CAKeyframeAnimation(keyPath: "transform.scale.y")
        low.values = up
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = shows
        let whole = CAAnimationGroup()
        whole.animations = [wide, low, fade]
        whole.duration = left
        whole.beginTime = now
        whole.fillMode = .forwards
        whole.isRemovedOnCompletion = false
        whole.preferredFrameRateRange = Self.flicker
        work.holder.add(whole, forKey: "thaw")
    }

    // MARK: - Snowballs

    /// Where a spot on the screen is in a work's own terms, as it would be were it not slumped.
    private func local(_ point: CGPoint, in work: Work) -> CGPoint {
        let foot = show.point(on: work.owner, at: work.offset) ?? work.foot
        let slump = Self.slump(work.thawed(at: show.now))
        return CGPoint(x: (point.x - foot.x) / slump.across, y: (point.y - foot.y) / max(slump.up, 0.2))
    }

    /// A thrown snowball has come down at `point`.
    /// - Returns: Whether it knocked anything out.
    func strike(at point: CGPoint, velocity: CGVector) -> Bool {
        let now = show.now
        var struck = false
        for work in works where work.goesAt == nil {
            guard let index = work.plan.ball(
                at: local(point, in: work), of: work.standing, reach: KnockGame.thrownRadius
            ) else { continue }
            let down = work.plan.falling(when: index, isKnockedOutOf: work.standing)
            Narrator.say("snow building: a snowball took ball \(index) out of the \(work.plan.kind.rawValue), \(down.count) down")
            bringDown(down, of: work, struck: [index], towards: velocity.dx < 0 ? -1 : 1, force: 1, at: now)
            struck = true
        }
        return struck
    }

    /// A snowball that is rolling along or flying through is at `point`.
    /// - Returns: The share of its speed it keeps: all of it if it touched nothing, none if it
    ///   has come to rest against a ball it was too slow to knock out.
    func meet(ball id: String, at point: CGPoint, radius: CGFloat, velocity: CGVector) -> CGFloat {
        var kept: CGFloat = 1
        let now = show.now
        for work in works where work.goesAt == nil {
            guard let index = work.plan.ball(at: local(point, in: work), of: work.standing, reach: radius) else { continue }
            let speed = hypot(velocity.dx, velocity.dy)
            guard speed >= SnowWorkPlan.knockingSpeed else {
                // Rolling up gently it stops against it. One falling slowly is left to fall.
                if abs(velocity.dy) < 1 { kept = 0 }
                continue
            }
            let down = work.plan.falling(when: index, isKnockedOutOf: work.standing)
            Narrator.say("snow building: ball \(id) at \(Int(speed)) took ball \(index) out of the \(work.plan.kind.rawValue), \(down.count) down")
            bringDown(
                down, of: work, struck: [index], towards: velocity.dx < 0 ? -1 : 1,
                force: min(max(speed / 260, 0.5), 1.4), at: now
            )
            kept *= SnowWorkPlan.speedKept
        }
        return kept
    }

    // MARK: - Being shaken, covered and left behind

    func jolt(_ owner: Surface.Owner, by step: RestingLoad.Step) {
        let force = max(step.slipSpeed, step.separation)
        guard force >= SnowWorkPlan.topples else { return }
        // Left behind by an edge that was pulled away, it goes the way it was slipping.
        let way: CGFloat = step.slide < 0 ? -1 : 1
        let now = show.now
        for work in works where work.owner == owner && work.goesAt == nil {
            var down: Set<Int> = []
            if force >= SnowWorkPlan.collapses || !work.isBuilt {
                down = Set(work.balls.keys)
            } else {
                // The top comes off, and with the keystone of an arch the whole span.
                for index in work.plan.topmost(of: work.standing) {
                    down.formUnion(work.plan.falling(when: index, isKnockedOutOf: work.standing))
                }
            }
            guard !down.isEmpty else { continue }
            Narrator.say("snow building: the \(work.plan.kind.rawValue) shaken, slip \(Int(step.slipSpeed)) drop \(Int(step.separation)), \(down.count) down")
            bringDown(down, of: work, towards: way, force: 0.5, at: now)
        }
    }

    func surfacesDidChange() {
        let now = show.now
        for work in works where work.goesAt == nil {
            guard let surface = show.surface(of: work.owner) else { continue }
            // The edge has shrunk from under it: what is left over the end comes down.
            let half = work.plan.width / 2
            if work.offset - half < -6 || work.offset + half > surface.width + 6 {
                Narrator.say("snow building: the edge has gone from under the \(work.plan.kind.rawValue)")
                bringDown(Set(work.balls.keys), of: work, towards: work.offset < surface.width / 2 ? -1 : 1, force: 0.3, at: now)
                continue
            }
            // Another window has come in front of it: it is not drawn on top of that.
            let covered = show.stretch(on: work.owner, at: work.offset, margin: 0) == nil
            if work.holder.isHidden != covered {
                CALayer.withoutAnimation { work.holder.isHidden = covered }
            }
        }
        works.removeAll { $0.balls.isEmpty }
    }

    func forget(_ owner: Surface.Owner) {
        // The layer that rode the edge has gone, and with it everything that stood there: it
        // is loose snow in the air where it stood, and falls like any other.
        let gone = works.filter { $0.owner == owner }
        guard !gone.isEmpty else { return }
        for work in gone {
            let time = show.now - work.began
            for index in work.balls.keys.sorted() {
                let state = work.plan.state(of: index, at: time)
                guard state.isOut else { continue }
                show.scatterSnow(
                    work.plan.balls[index].radius * state.scale,
                    CGPoint(x: work.foot.x + state.center.x, y: work.foot.y + state.center.y), .zero, false
                )
            }
            Narrator.say("snow building: the \(work.plan.kind.rawValue) lost its edge and came down as snow")
        }
        works.removeAll { $0.owner == owner }
    }

    // MARK: - Balls coming down

    /// Knocks balls out of one. Each goes through the air to wherever it comes down, and
    /// breaks there.
    /// - Parameters:
    ///   - struck: Those a snowball hit. The others have only lost what they rested on, and
    ///     tumble down where they are.
    ///   - towards: The way they go: 1 to the right, -1 to the left.
    private func bringDown(
        _ down: Set<Int>, of work: Work, struck: Set<Int> = [], towards: CGFloat, force: CGFloat, at now: CFTimeInterval
    ) {
        guard !down.isEmpty else { return }
        let foot = show.point(on: work.owner, at: work.offset) ?? work.foot
        let slump = Self.slump(work.thawed(at: now))
        let time = now - work.began
        for index in down.sorted() {
            guard let layer = work.balls.removeValue(forKey: index) else { continue }
            work.standing.remove(index)
            let state = work.plan.state(of: index, at: time)
            guard state.isOut, !work.holder.isHidden else {
                // It had not rolled in yet, or nobody can see it: it is simply gone.
                CALayer.withoutAnimation { layer.removeFromSuperlayer() }
                continue
            }
            let radius = work.plan.balls[index].radius * state.scale * min(slump.up + 0.2, 1)
            let start = CGPoint(x: foot.x + state.center.x * slump.across, y: foot.y + state.center.y * slump.up)
            CALayer.withoutAnimation {
                layer.removeAllAnimations()
                layer.sublayers?.forEach { $0.removeAllAnimations() }
                layer.opacity = 1
                layer.zPosition = 0
                layer.setAffineTransform(CGAffineTransform(scaleX: state.scale, y: state.scale))
                layer.position = start
                show.layer.addSublayer(layer)
            }
            let velocity: CGVector
            if struck.contains(index) {
                velocity = CGVector(
                    dx: towards * .random(in: 80...190) * force, dy: .random(in: 90...200) * min(force, 1.2)
                )
            } else {
                // Not hit: it comes down more or less where it was, a little the way the others went.
                velocity = CGVector(dx: towards * .random(in: 8...60) * max(force, 0.5) + .random(in: -16...16), dy: .random(in: 0...70))
            }
            fling(layer, radius: radius, from: start, velocity: velocity, at: now)
        }
        // A lantern with too little left of it loses its candle at once.
        if work.plan.kind == .lantern, work.light != nil, work.standing.count < SnowWorkPlan.shelters { putOut(work) }
        if work.balls.isEmpty { takeAway(work) }
    }

    /// One ball goes through the air to wherever it comes down.
    private func fling(_ layer: CALayer, radius: CGFloat, from start: CGPoint, velocity: CGVector, at now: CFTimeInterval) {
        // Followed by its underside, so that it comes down on an edge and not in it.
        let landing = RainWater.landing(
            from: CGPoint(x: start.x, y: start.y - radius + 0.5), velocity: velocity, gravity: Self.gravity,
            surfaces: show.surfaces, ignoring: nil, bottom: -60
        )
        let time = max(CFTimeInterval(landing.time), 0.06)
        let end = CGPoint(x: landing.point.x, y: landing.point.y + radius)
        // The path of something thrown is a curve with one control point, halfway along the
        // straight line it would have followed with nothing pulling it down.
        let path = CGMutablePath()
        path.move(to: start)
        path.addQuadCurve(to: end, control: CGPoint(
            x: start.x + velocity.dx * CGFloat(time) / 2, y: start.y + velocity.dy * CGFloat(time) / 2
        ))
        let move = CAKeyframeAnimation(keyPath: "position")
        move.path = path
        move.calculationMode = .linear
        move.duration = time
        move.beginTime = now
        CALayer.withoutAnimation { layer.position = end }
        layer.add(move, forKey: "fall")
        if let marks = layer.sublayers?.first {
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.byValue = (velocity.dx < 0 ? 1 : -1) * time * 5
            spin.duration = time
            spin.beginTime = now
            marks.add(spin, forKey: "tumble")
        }
        loose.append(Loose(
            layer: layer, radius: radius, lands: now + time, at: end,
            velocity: CGVector(dx: velocity.dx, dy: velocity.dy - Self.gravity * CGFloat(time)), landsOn: landing.owner
        ))
    }

    /// Sees to the balls that have come down: each breaks where it lands, and what it was made
    /// of is loose snow again.
    private func settle(at now: CFTimeInterval) {
        guard !loose.isEmpty else { return }
        let landed = loose.filter { now >= $0.lands }
        guard !landed.isEmpty else { return }
        loose.removeAll { now >= $0.lands }
        CALayer.withoutAnimation {
            for ball in landed { ball.layer.removeFromSuperlayer() }
        }
        for ball in landed where ball.landsOn != nil {
            show.scatterSnow(ball.radius, CGPoint(x: ball.at.x, y: ball.at.y - ball.radius * 0.5), ball.velocity, true)
        }
    }

    // MARK: - Going

    private func takeAway(_ work: Work) {
        CALayer.withoutAnimation { work.holder.removeFromSuperlayer() }
        work.balls.removeAll()
        work.standing.removeAll()
        work.light = nil
        work.shine = nil
    }

    func clear() {
        CALayer.withoutAnimation {
            for work in works { work.holder.removeFromSuperlayer() }
            for ball in loose { ball.layer.removeFromSuperlayer() }
        }
        works.removeAll()
        loose.removeAll()
    }

    /// Everything fades away where it stands.
    func retire() {
        let now = show.now
        for work in works where work.goesAt == nil {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.toValue = 0
            fade.duration = 0.6
            fade.beginTime = now
            fade.fillMode = .forwards
            fade.isRemovedOnCompletion = false
            work.holder.add(fade, forKey: "leave")
            work.goesAt = now + 0.6
        }
    }

    // MARK: - Trying it

    func debugTrigger(_ name: String) -> Bool {
        guard let work = works.last else { return false }
        let now = show.now
        let foot = show.point(on: work.owner, at: work.offset) ?? work.foot
        func spot(of index: Int) -> CGPoint {
            let ball = work.plan.balls[index]
            return CGPoint(x: foot.x + ball.center.x, y: foot.y + ball.center.y)
        }
        switch name {
        case "work-hit":
            // As a snowball would that came down on the highest ball standing.
            guard let top = work.standing.max(by: { work.plan.balls[$0].center.y < work.plan.balls[$1].center.y }) else { return false }
            return strike(at: spot(of: top), velocity: CGVector(dx: 300, dy: -200))
        case "work-hit-low":
            // And on one at the foot of it, nearest the middle.
            guard let low = work.standing.filter({ work.plan.balls[$0].course == 0 })
                .min(by: { abs(work.plan.balls[$0].center.x) < abs(work.plan.balls[$1].center.x) }) else { return false }
            return strike(at: spot(of: low), velocity: CGVector(dx: -300, dy: -200))
        case "work-roll":
            // As a snowball rolled hard along the edge into the end of it would.
            guard let end = work.standing.filter({ work.plan.balls[$0].course == 0 })
                .min(by: { work.plan.balls[$0].center.x < work.plan.balls[$1].center.x }) else { return false }
            let kept = meet(ball: "trial", at: spot(of: end), radius: 9, velocity: CGVector(dx: 300, dy: 0))
            Narrator.say("snow building: the rolled ball keeps \(String(format: "%.2f", Double(kept))) of its speed")
            return true
        case "work-shake":
            jolt(work.owner, by: RestingLoad.Step(slide: 30, slipSpeed: SnowWorkPlan.topples + 20, separation: 0))
            return true
        case "work-crash":
            jolt(work.owner, by: RestingLoad.Step(slide: -30, slipSpeed: SnowWorkPlan.collapses + 20, separation: 0))
            return true
        case "work-list":
            Narrator.say("snow building: \(debugSummary), at \(Int(foot.x)),\(Int(foot.y)), thaw rate \(String(format: "%.3f", Double(work.thawRate))) at \(String(format: "%.1f", now))")
            return true
        default:
            return false
        }
    }
}
