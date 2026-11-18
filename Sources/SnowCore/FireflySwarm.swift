import CoreGraphics
import Foundation

/// One firefly: a wandering loop it flies forever, and the rhythm it glows to.
public struct Firefly: Equatable, Sendable {
    public var center: CGPoint
    /// The wander is two circular motions laid over each other, a wide slow one and a small quick one.
    public var wideRadius: CGSize
    public var smallRadius: CGSize
    /// How many times each motion goes round in one loop. Whole numbers, so the loop joins up.
    public var wideTurns: (x: Int, y: Int)
    public var smallTurns: (x: Int, y: Int)
    public var phases: (wideX: CGFloat, wideY: CGFloat, smallX: CGFloat, smallY: CGFloat)
    /// Seconds for one whole loop.
    public var period: CGFloat
    /// Seconds from one glow to the next.
    public var glowPeriod: CGFloat
    /// Where in its glow it starts, from 0 to 1.
    public var glowPhase: CGFloat
    public var size: CGFloat

    public static func == (a: Firefly, b: Firefly) -> Bool {
        a.center == b.center && a.wideRadius == b.wideRadius && a.smallRadius == b.smallRadius
            && a.wideTurns == b.wideTurns && a.smallTurns == b.smallTurns && a.phases == b.phases
            && a.period == b.period && a.glowPeriod == b.glowPeriod && a.glowPhase == b.glowPhase && a.size == b.size
    }

    /// Where the firefly is `time` seconds into its loop.
    public func position(at time: CGFloat) -> CGPoint {
        let angle = 2 * CGFloat.pi * time / period
        return CGPoint(
            x: center.x
                + wideRadius.width * sin(CGFloat(wideTurns.x) * angle + phases.wideX)
                + smallRadius.width * sin(CGFloat(smallTurns.x) * angle + phases.smallX),
            y: center.y
                + wideRadius.height * sin(CGFloat(wideTurns.y) * angle + phases.wideY)
                + smallRadius.height * sin(CGFloat(smallTurns.y) * angle + phases.smallY)
        )
    }

    /// The whole loop as `samples` evenly spaced points, ending back where it began.
    public func loop(samples: Int) -> [CGPoint] {
        let count = max(samples, 2)
        return (0...count).map { position(at: period * CGFloat($0) / CGFloat(count)) }
    }
}

/// A screenful of fireflies. Their paths are fixed loops, so once drawn they need no further work.
public struct FireflySwarm {
    /// Fireflies per square point of screen.
    public static let density: CGFloat = 1.0 / 45000

    public private(set) var size: CGSize
    public private(set) var fireflies: [Firefly] = []
    private var rng: SeededGenerator

    public init(size: CGSize, seed: UInt64 = UInt64.random(in: 1...UInt64.max)) {
        self.size = size
        rng = SeededGenerator(seed: seed)
    }

    public static func targetCount(for size: CGSize, intensity: CGFloat, limit: Int) -> Int {
        max(0, min(Int(size.width * size.height * density * max(intensity, 0)), limit))
    }

    /// Adds or removes fireflies to reach `count`. Those already flying are left alone.
    public mutating func setCount(_ count: Int) {
        if fireflies.count > count {
            fireflies.removeLast(fireflies.count - count)
        }
        while fireflies.count < count {
            fireflies.append(makeFirefly())
        }
    }

    public mutating func resize(to newSize: CGSize) {
        let count = fireflies.count
        size = newSize
        fireflies.removeAll()
        setCount(count)
    }

    private mutating func makeFirefly() -> Firefly {
        let wide = CGSize(width: .random(in: 60...220, using: &rng), height: .random(in: 40...150, using: &rng))
        let small = CGSize(width: .random(in: 15...60, using: &rng), height: .random(in: 15...60, using: &rng))
        // Keep the whole loop on the screen.
        let reachX = wide.width + small.width
        let reachY = wide.height + small.height
        let center = CGPoint(
            x: .random(in: min(reachX, size.width / 2)...max(size.width - reachX, size.width / 2), using: &rng),
            y: .random(in: min(reachY, size.height / 2)...max(size.height - reachY, size.height / 2), using: &rng)
        )
        let twoPi = 2 * CGFloat.pi
        return Firefly(
            center: center,
            wideRadius: wide,
            smallRadius: small,
            wideTurns: (Int.random(in: 1...2, using: &rng), Int.random(in: 1...3, using: &rng)),
            smallTurns: (Int.random(in: 4...7, using: &rng), Int.random(in: 3...6, using: &rng)),
            phases: (
                .random(in: 0...twoPi, using: &rng), .random(in: 0...twoPi, using: &rng),
                .random(in: 0...twoPi, using: &rng), .random(in: 0...twoPi, using: &rng)
            ),
            period: .random(in: 45...80, using: &rng),
            glowPeriod: .random(in: 2.4...5.2, using: &rng),
            glowPhase: .random(in: 0..<1, using: &rng),
            size: .random(in: 16...26, using: &rng)
        )
    }
}
