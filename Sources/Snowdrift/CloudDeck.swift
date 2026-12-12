import AppKit
import QuartzCore
import SnowCore

/// The clouds over one screen: a layer of their own behind the weather, so that whatever falls
/// passes in front of them.
///
/// They belong to the screen and not to any one kind of weather, which is what lets them carry
/// on across a change of weather: the sky fills as the rain comes on and clears, a cloud at a
/// time, after it has stopped.
///
/// Like everything else here they are not redrawn as they move. Each cloud is set drifting
/// across the screen once and goes round for ever; its coming, its going and its darkening are
/// each handed to the system as one animation. The app looks in once a second, and then only to
/// put the clouds away when the sky has been clear for a while.
@MainActor
final class CloudDeck {
    /// Root of everything drawn here.
    let layer = CALayer()
    private let clock: LayerClock
    private let size: CGSize
    /// The height of the strip along the top of the screen that the menu bar covers. The clouds
    /// keep below it.
    var topInset: CGFloat = 0

    private struct Piece {
        let cloud: Cloud
        /// Carries the cloud across the screen, and fades it in and out.
        let body: CALayer
        /// The dark picture of it, lying over the light one.
        let shade: CALayer
        let width: CGFloat
        /// The run across the screen it is on: when that began, on this layer's clock, how
        /// long it takes, and which way it goes.
        var runStart: CFTimeInterval = 0
        var runTime: CFTimeInterval = 1
        var rightward = true
    }

    private var pieces: [Piece] = []
    /// The lid over an overcast sky, light and dark as the clouds are.
    private var lid: (body: CALayer, shade: CALayer)?
    /// The sky as it was last asked for. Clouds on their way in or out are heading for this.
    private(set) var cover = CloudCover.none
    private var wind: Double = 0
    private var isNight = false
    /// When the last cloud of a sky that is clearing will have gone. After that everything is put away.
    private var emptyAt: CFTimeInterval?

    /// Clouds take most of a minute to cross the screen, and need not be drawn often.
    private static let slowRate = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 20)
    private static let driftKey = "drift"
    private static let presenceKey = "presence"
    private static let shadeKey = "shade"

    init(size: CGSize) {
        self.size = size
        clock = LayerClock(layer: layer)
        layer.actions = CALayer.noImplicitAnimations
        layer.frame = CGRect(origin: .zero, size: size)
        // Behind the weather, and behind whatever earlier weather left lying.
        layer.zPosition = -1
    }

    /// Whether any cloud is up, seen or not.
    var isUp: Bool { !pieces.isEmpty }

    // MARK: - What the sky is asked to be

    /// Sets how much cloud there is to be, how dark, and how it drifts.
    /// - Parameter animated: False puts the sky as asked at once, for when nobody has seen it
    ///   yet. Otherwise it fills or clears a cloud at a time.
    func set(cover new: CloudCover, wind newWind: Double, isNight night: Bool, animated: Bool) {
        if pieces.isEmpty {
            wind = newWind
            isNight = night
            cover = .none
            // Nothing is made until there is first some cloud to show.
            guard new.amount > 0 else { return }
            build(at: clock.now)
            // None of them is out yet, so how they are to look can simply be set.
            let look = CloudLook(cover: new, isNight: night)
            CALayer.withoutAnimation {
                layer.opacity = Float(look.opacity)
                for piece in pieces { piece.shade.opacity = Float(look.shade) }
                lid?.shade.opacity = Float(look.shade)
            }
        }
        guard new != cover || newWind != wind || night != isNight else { return }
        let now = clock.now
        if Clouds.drift(wind: newWind) != Clouds.drift(wind: wind) {
            wind = newWind
            retime(at: now)
        }
        wind = newWind

        let old = cover
        let look = CloudLook(cover: new, isNight: night)
        var lastChange: CGFloat = 0
        CALayer.withoutAnimation {
            for piece in pieces {
                let out = Clouds.isOut(rank: piece.cloud.rank, amount: new.amount)
                let delay = animated ? (Clouds.moment(ofRank: piece.cloud.rank, from: old.amount, to: new.amount) ?? 0) : 0
                let seconds = animated ? (out ? Clouds.comeTime : Clouds.goTime) : 0
                if fade(piece.body, to: out ? 1 : 0, after: delay, over: seconds, key: Self.presenceKey, at: now) {
                    lastChange = max(lastChange, delay + seconds)
                }
                // Clouds darken faster than they come: the light goes before the rain does.
                // Going, they go as they are.
                if new.amount > 0 {
                    fade(piece.shade, to: Float(look.shade), after: 0, over: animated ? 8 : 0, key: Self.shadeKey, at: now)
                }
            }
            if let lid {
                let seconds = max(Clouds.changeTime(from: old.amount, to: new.amount), 4)
                fade(lid.body, to: Float(look.lid), after: 0, over: animated ? seconds : 0, key: Self.presenceKey, at: now)
                if new.amount > 0 {
                    fade(lid.shade, to: Float(look.shade), after: 0, over: animated ? 8 : 0, key: Self.shadeKey, at: now)
                }
            }
            // A sky that is clearing keeps its look while the last of the cloud goes.
            if new.amount > 0 {
                fade(layer, to: Float(look.opacity), after: 0, over: animated ? 8 : 0, key: Self.presenceKey, at: now)
            }
        }
        cover = new
        isNight = night
        // A sky with nothing left in it is put away once the last cloud has gone. Clouds that
        // were already on their way out are given the time they were promised.
        emptyAt = new.amount > 0 ? nil : max(emptyAt ?? 0, now + CFTimeInterval(lastChange) + 1)
    }

    /// Changes how see-through a layer is, as one animation handed to the system: it starts
    /// from whatever the layer is showing now, waits, and then goes to the new value.
    /// - Returns: Whether there was anything to change.
    @discardableResult
    private func fade(_ target: CALayer, to value: Float, after delay: CGFloat, over seconds: CGFloat, key: String, at now: CFTimeInterval) -> Bool {
        let underWay = target.animation(forKey: key) != nil
        // One that is already on its way there is left to arrive in its own time.
        if target.opacity == value, !underWay || seconds > 0 { return false }
        let shown = underWay ? (target.presentation()?.opacity ?? target.opacity) : target.opacity
        target.removeAnimation(forKey: key)
        target.opacity = value
        guard seconds > 0, shown != value else { return shown != value }
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = shown
        animation.toValue = value
        animation.duration = CFTimeInterval(seconds)
        animation.beginTime = now + CFTimeInterval(delay)
        // Until its turn comes it stays as it is, not as it will be.
        animation.fillMode = .backwards
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        animation.preferredFrameRateRange = Self.slowRate
        target.add(animation, forKey: key)
        return true
    }

    /// Lightning lights the clouds from within for an instant.
    func flash() {
        guard !pieces.isEmpty, cover.amount > 0 else { return }
        let now = clock.now
        for piece in pieces where piece.body.opacity > 0 {
            let dark = CGFloat(piece.shade.opacity)
            guard dark > 0.05 else { continue }
            let flicker = CAKeyframeAnimation(keyPath: "opacity")
            flicker.values = [dark, dark * 0.3, dark * 0.75, dark * 0.25, dark]
            flicker.keyTimes = [0, 0.12, 0.3, 0.42, 1]
            flicker.duration = 0.55
            flicker.beginTime = now + .random(in: 0...0.06)
            piece.shade.add(flicker, forKey: "flash")
        }
    }

    // MARK: - Putting the clouds up and taking them down

    private func build(at now: CFTimeInterval) {
        let lightLid = Artwork.cloudLid(tone: .light)
        let darkLid = Artwork.cloudLid(tone: .shade)
        let light = (0..<Clouds.shapeCount).map { Artwork.cloud(seed: UInt64($0) + 1, tone: .light) }
        let dark = (0..<Clouds.shapeCount).map { Artwork.cloud(seed: UInt64($0) + 1, tone: .shade) }
        let speed = Clouds.drift(wind: wind)
        // The same clouds every time on a screen of the same size.
        let seed = UInt64(max(size.width, 1)) &* 8191 &+ UInt64(max(size.height, 1))
        let stock = Clouds.stock(count: Clouds.stockCount(screenWidth: size.width), seed: seed)

        CALayer.withoutAnimation {
            let sky = size.height - topInset
            let lidBody = picture(lightLid)
            lidBody.frame = CGRect(x: 0, y: sky * 0.72, width: size.width, height: sky * 0.28)
            lidBody.opacity = 0
            let lidShade = picture(darkLid)
            lidShade.frame = lidBody.bounds
            lidShade.opacity = 0
            lidBody.addSublayer(lidShade)
            layer.addSublayer(lidBody)
            lid = (lidBody, lidShade)

            for cloud in stock {
                let height = sky * cloud.height
                let width = height * cloud.stretch
                let body = picture(light[cloud.shape % light.count])
                body.bounds = CGRect(x: 0, y: 0, width: width, height: height)
                body.opacity = 0
                let shade = picture(dark[cloud.shape % dark.count])
                shade.frame = body.bounds
                shade.opacity = 0
                body.addSublayer(shade)
                // Low clouds are nearer, and pass in front of high ones.
                body.zPosition = 1 - cloud.level
                layer.addSublayer(body)

                var piece = Piece(cloud: cloud, body: body, shade: shade, width: width)
                piece.rightward = speed >= 0
                piece.runTime = CFTimeInterval(Clouds.crossing(width: width, screenWidth: size.width, speed: speed * cloud.pace))
                piece.runStart = now - piece.runTime * CFTimeInterval(cloud.start)
                body.position = CGPoint(
                    x: Clouds.position(progress: cloud.start, width: width, screenWidth: size.width, rightward: piece.rightward),
                    y: Clouds.height(of: cloud, screenHeight: sky)
                )
                setDrifting(piece)
                pieces.append(piece)
            }
        }
    }

    private func picture(_ image: CGImage?) -> CALayer {
        let made = CALayer()
        made.actions = CALayer.noImplicitAnimations
        made.contents = image
        return made
    }

    /// Sets a cloud going round on the run it has been given.
    private func setDrifting(_ piece: Piece) {
        let drift = CABasicAnimation(keyPath: "position.x")
        drift.fromValue = Clouds.position(progress: 0, width: piece.width, screenWidth: size.width, rightward: piece.rightward)
        drift.toValue = Clouds.position(progress: 1, width: piece.width, screenWidth: size.width, rightward: piece.rightward)
        drift.duration = piece.runTime
        drift.repeatCount = .infinity
        drift.beginTime = piece.runStart
        drift.preferredFrameRateRange = Self.slowRate
        piece.body.add(drift, forKey: Self.driftKey)
    }

    /// How far along its run a cloud is at `now`.
    private func progress(of piece: Piece, at now: CFTimeInterval) -> CGFloat {
        let turns = (now - piece.runStart) / max(piece.runTime, 0.01)
        return CGFloat(turns - turns.rounded(.down))
    }

    /// The wind has changed. Every cloud carries on from exactly where it is, at the new pace,
    /// and the other way if the wind has swung round.
    private func retime(at now: CFTimeInterval) {
        let speed = Clouds.drift(wind: wind)
        CALayer.withoutAnimation {
            for index in pieces.indices {
                var piece = pieces[index]
                let x = Clouds.position(
                    progress: progress(of: piece, at: now), width: piece.width, screenWidth: size.width,
                    rightward: piece.rightward
                )
                piece.rightward = speed >= 0
                piece.runTime = CFTimeInterval(
                    Clouds.crossing(width: piece.width, screenWidth: size.width, speed: speed * piece.cloud.pace)
                )
                let along = Clouds.progress(at: x, width: piece.width, screenWidth: size.width, rightward: piece.rightward)
                piece.runStart = now - piece.runTime * CFTimeInterval(along)
                piece.body.position.x = x
                setDrifting(piece)
                pieces[index] = piece
            }
        }
    }

    private func putAway() {
        CALayer.withoutAnimation {
            for sublayer in layer.sublayers ?? [] {
                sublayer.removeAllAnimations()
                sublayer.removeFromSuperlayer()
            }
        }
        pieces.removeAll()
        lid = nil
        emptyAt = nil
    }

    /// Takes every cloud away at once, as when the weather is switched off.
    func clear() {
        putAway()
        cover = .none
    }

    /// Once a second: a sky that has finished clearing is put away, so that nothing goes on
    /// being animated that cannot be seen.
    func tick() {
        guard let emptyAt, clock.now >= emptyAt, cover.amount <= 0 else { return }
        putAway()
    }

    func setPaused(_ paused: Bool) {
        clock.setPaused(paused)
    }

    // MARK: - Developer aids

    /// How many clouds are out, or on their way out or in.
    private var outCount: Int {
        pieces.filter { $0.body.opacity > 0 }.count
    }

    var debugSummary: String {
        guard !pieces.isEmpty else { return "" }
        return String(
            format: "clouds=%d/%d cover=%.2f dark=%.2f", outCount, pieces.count, Double(cover.amount), Double(cover.darkness)
        ) + (isNight ? " night" : "")
    }

    /// Where the middle of each cloud that is out is at this instant, and how solid it is.
    var debugLines: [String] {
        let now = clock.now
        return pieces.enumerated().compactMap { index, piece in
            let shown = CGFloat((piece.body.presentation() ?? piece.body).opacity)
            guard shown > 0.01 || piece.body.opacity > 0 else { return nil }
            let x = Clouds.position(
                progress: progress(of: piece, at: now), width: piece.width, screenWidth: size.width,
                rightward: piece.rightward
            )
            return String(
                format: "cloud %d rank=%.2f x=%.0f y=%.0f width=%.0f shown=%.2f", index, Double(piece.cloud.rank),
                Double(x), Double(piece.body.position.y), Double(piece.width), Double(shown)
            )
        }
    }

    /// Debugging and postcards: draws the clouds where they are at this instant.
    func debugDraw(in context: CGContext) {
        guard !pieces.isEmpty else { return }
        LayerPainter.draw(layer, in: context)
    }
}
