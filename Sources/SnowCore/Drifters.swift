import CoreGraphics
import Foundation

/// The way of one soap bubble, or one dandelion seed, through the air: worked out whole
/// before any of it is shown.
public struct Drift: Equatable, Sendable {
    public struct Sample: Equatable, Sendable {
        /// Seconds since it was blown.
        public var time: Double
        public var position: CGPoint

        public init(time: Double, position: CGPoint) {
            self.time = time
            self.position = position
        }
    }

    public enum End: Equatable, Sendable {
        /// It came down on an edge, this far along it from the edge's left end.
        case settled(owner: Surface.Owner, offset: CGFloat)
        /// Its time was up while it was still in the air: a bubble bursts.
        case spent
        /// It left the screen.
        case gone
    }

    public var samples: [Sample]
    public var end: End

    public var duration: Double { samples.last?.time ?? 0 }

    /// Where it is at a time into its way; where it ended, after that.
    public func position(at time: Double) -> CGPoint {
        guard let first = samples.first, let last = samples.last else { return .zero }
        if time <= first.time { return first.position }
        if time >= last.time { return last.position }
        var low = 0
        var high = samples.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if samples[middle].time <= time { low = middle } else { high = middle }
        }
        let a = samples[low]
        let b = samples[high]
        let share = CGFloat((time - a.time) / max(b.time - a.time, 1e-9))
        return CGPoint(
            x: a.position.x + (b.position.x - a.position.x) * share,
            y: a.position.y + (b.position.y - a.position.y) * share
        )
    }
}

/// How soap bubbles and dandelion seeds go through the air.
///
/// Neither has any way of its own to speak of: each is carried by the air about it, which is
/// the wind, never quite steady, and a slow rising and sinking; and each sinks a little
/// through that air, a seed faster than a bubble and a big bubble faster than a small one.
/// What it was blown with is soon spent.
public enum Drifters {
    public enum Kind: String, CaseIterable, Sendable {
        case bubble
        case seed
    }

    /// How fast a full wind carries them, in points a second.
    public static let fullWind: CGFloat = 150
    /// How many of each there are at once.
    public static let mostBubbles = 26
    public static let mostSeeds = 34
    /// How many come of one breath.
    public static let bubblesInABreath = 6...9
    public static let seedsOnAClock = 11...15
    /// How big a bubble is: its radius in points.
    public static let bubbleRadius: ClosedRange<CGFloat> = 5...13
    /// How long a bubble lasts in the air, in seconds, and one that has settled on something.
    public static let bubbleLife: ClosedRange<Double> = 5...13
    public static let bubbleSits: ClosedRange<Double> = 1.2...3.6
    /// A bubble that settles on snow freezes, and stands this long before it falls in.
    public static let frozenFor: ClosedRange<Double> = 14...26
    /// How long a seed lies where it settled before it is gone.
    public static let seedLies: ClosedRange<Double> = 70...120
    /// No seed is in the air longer than this.
    static let seedAloft: Double = 45
    /// How near the pointer comes to touch one, beyond its own size.
    public static let touch: CGFloat = 9
    /// How fast the pointer has to pass a seed that is lying, to lift it, in points a second.
    public static let liftSpeed: CGFloat = 140

    static let step: Double = 1.0 / 30
    static let samplesEvery = 4

    /// How long a bubble of a size lasts in the air: the big ones go first. In the wet none
    /// lasts long: the first drop through it ends it.
    public static func bubbleLife<G: RandomNumberGenerator>(
        radius: CGFloat, isWet: Bool, using generator: inout G
    ) -> Double {
        let big = Double((radius - bubbleRadius.lowerBound) / (bubbleRadius.upperBound - bubbleRadius.lowerBound))
        let whole = Double.random(in: bubbleLife, using: &generator) * (1.1 - 0.4 * min(max(big, 0), 1))
        return isWet ? min(whole * 0.25, 2.6) : whole
    }

    /// Works out the whole way of one.
    /// - Parameters:
    ///   - puff: What it was blown with: how fast it leaves, in points a second.
    ///   - radius: How big it is. Only a bubble's size matters.
    ///   - life: How long it lasts in the air. A seed takes no notice.
    ///   - wind: How fast the air itself is moving to the right, in points a second.
    ///   - isWet: Whether it is raining on it.
    public static func drift<G: RandomNumberGenerator>(
        _ kind: Kind, from start: CGPoint, puff: CGVector, radius: CGFloat = 8, life: Double = 9,
        wind: CGFloat = 0, isWet: Bool = false, in size: CGSize, surfaces: [Surface],
        depth: (Surface.Owner, CGFloat) -> CGFloat = { _, _ in 0 }, using generator: inout G
    ) -> Drift {
        // How quickly it takes up the air's own motion, how fast it sinks through the air,
        // and how the air rises and sinks under it.
        let settling: CGFloat
        var sink: CGFloat
        let swell: CGFloat
        let period: Double
        switch kind {
        case .bubble:
            settling = 0.55
            sink = 9 + radius * 1.5
            swell = 17
            period = .random(in: 3.2...5.5, using: &generator)
        case .seed:
            settling = 0.4
            sink = .random(in: 24...36, using: &generator)
            swell = 9
            period = .random(in: 2.4...4, using: &generator)
        }
        if isWet { sink *= 2.6 }
        let first = Double.random(in: 0...(2 * .pi), using: &generator)
        let second = Double.random(in: 0...(2 * .pi), using: &generator)
        let third = Double.random(in: 0...(2 * .pi), using: &generator)
        // The air is never quite the same for two of them: each has a little way of its own,
        // which is what spreads a clock's seeds along a window top.
        let own = CGFloat.random(in: kind == .seed ? -26...26 : -11...11, using: &generator)
        let longest = kind == .bubble ? life : seedAloft

        var position = start
        var velocity = puff
        var time = 0.0
        var steps = 0
        var samples = [Drift.Sample(time: 0, position: position)]
        var end = Drift.End.spent

        while time < longest {
            let dt = CGFloat(step)
            let air = CGVector(
                dx: wind * CGFloat(1 + 0.3 * sin(time / 2.1 + first)) + 14 * CGFloat(sin(time * 0.8 + second)) + own,
                dy: swell * CGFloat(sin(2 * .pi * time / period + third)) - sink
            )
            velocity.dx += (air.dx - velocity.dx) / settling * dt
            velocity.dy += (air.dy - velocity.dy) / settling * dt
            let before = position
            position.x += velocity.dx * dt
            position.y += velocity.dy * dt
            time += step
            steps += 1

            // Coming down on an edge where it can be seen, it has settled. A bubble sits on
            // its underside, so its middle stops its own radius short.
            if position.y < before.y {
                let foot: CGFloat = kind == .bubble ? radius * 0.8 : 0
                var best: (surface: Surface, top: CGFloat)?
                for surface in surfaces where surface.exposed.contains(where: { $0.contains(position.x) }) {
                    let top = surface.y + max(depth(surface.owner, position.x), 0) + foot
                    guard before.y >= top, position.y < top else { continue }
                    if best == nil || top > best!.top { best = (surface, top) }
                }
                if let best {
                    position.y = best.top
                    end = .settled(owner: best.surface.owner, offset: position.x - best.surface.originX)
                    samples.append(.init(time: time, position: position))
                    return Drift(samples: samples, end: end)
                }
            }
            if position.x < -24 || position.x > size.width + 24 || position.y < -24 || position.y > size.height + 60 {
                end = .gone
                samples.append(.init(time: time, position: position))
                return Drift(samples: samples, end: end)
            }
            if steps % samplesEvery == 0 { samples.append(.init(time: time, position: position)) }
        }
        if let last = samples.last, last.time < time { samples.append(.init(time: time, position: position)) }
        return Drift(samples: samples, end: end)
    }
}
