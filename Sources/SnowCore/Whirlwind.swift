import CoreGraphics
import Foundation

/// A small whirlwind: a funnel of spinning air that forms at one end of an edge, runs along
/// it lifting what lies there, and dies away at the other end.
public struct Whirlwind: Equatable, Sendable {
    /// How tall the funnel stands, and how wide it is at the foot and at the top, in points.
    public static let height: CGFloat = 84
    public static let footWidth: CGFloat = 16
    public static let topWidth: CGFloat = 46
    /// Seconds it takes to spin up out of nothing, and to die away.
    public static let formTime: Double = 0.9
    public static let fadeTime: Double = 1.2
    /// It has been spinning this share of `formTime` before it sets off.
    public static let headStart: Double = 0.4
    /// How fast one travels, in points a second.
    public static let speed: ClosedRange<CGFloat> = 60...105
    /// It takes what lies within this far of its foot, and this often, in seconds.
    public static let reach: CGFloat = 15
    public static let biteInterval: Double = 0.15
    /// The share of what lies under it that it takes each time, and how fast it flings that
    /// out, in points a second.
    public static let share: CGFloat = 0.8
    public static let fling: CGFloat = 400
    /// An edge shorter than this is not worth a whirlwind's while, and it never runs
    /// further than `longestRun` however long the edge.
    public static let leastRun: CGFloat = 150
    public static let longestRun: CGFloat = 640

    /// The edge it runs along.
    public var owner: Surface.Owner
    /// Where along the screen it forms, and where it dies.
    public var from: CGFloat
    public var to: CGFloat
    public var speed: CGFloat
    /// When it began to form.
    public var start: Double
    /// How far it wanders either side of a straight run, in points, and how fast.
    public var wander: CGFloat
    public var wanderRate: CGFloat

    public init(
        owner: Surface.Owner, from: CGFloat, to: CGFloat, speed: CGFloat, start: Double,
        wander: CGFloat = 0, wanderRate: CGFloat = 0
    ) {
        self.owner = owner
        self.from = from
        self.to = to
        self.speed = max(speed, 1)
        self.start = start
        self.wander = wander
        self.wanderRate = wanderRate
    }

    /// +1 running to the right, -1 to the left.
    public var direction: CGFloat { to >= from ? 1 : -1 }
    /// Seconds it is on the move.
    public var travelTime: Double { Double(abs(to - from) / speed) }
    /// When it gets to where it is going, and when the last of it has gone.
    public var arrival: Double { start + Self.formTime * Self.headStart + travelTime }
    public var end: Double { arrival + Self.fadeTime }

    public func isOver(at time: Double) -> Bool { time >= end }

    /// How far along its run it is, from 0 to 1.
    public func progress(at time: Double) -> CGFloat {
        guard travelTime > 0 else { return 1 }
        return CGFloat(min(max((time - start - Self.formTime * Self.headStart) / travelTime, 0), 1))
    }

    /// Where its foot is along the screen. It wanders most in the middle of its run and not
    /// at all at either end, so that it never leaves the stretch it was given.
    public func x(at time: Double) -> CGFloat {
        let along = progress(at: time)
        let sway = wander * sin(wanderRate * CGFloat(time - start)) * sin(.pi * along)
        return from + (to - from) * along + sway
    }

    /// How strongly it is spinning, from 0 to 1: it spins up, runs, and dies away.
    public func strength(at time: Double) -> CGFloat {
        if time <= start || time >= end { return 0 }
        if time < start + Self.formTime { return CGFloat((time - start) / Self.formTime) }
        if time > arrival { return CGFloat(max(1 - (time - arrival) / Self.fadeTime, 0)) }
        return 1
    }

    /// Whether it is strong enough to lift anything.
    public func lifts(at time: Double) -> Bool { strength(at: time) >= 0.6 }

    /// How wide the funnel is `height` points above its foot.
    public static func width(atHeight height: CGFloat) -> CGFloat {
        let share = min(max(height / Self.height, 0), 1)
        return footWidth + (topWidth - footWidth) * pow(share, 1.3)
    }
}

/// When whirlwinds come, where they run, and what they are seen to be made of.
public enum Whirlwinds {
    /// What a whirlwind has in it, which is what there is lying about for it to pick up.
    public enum Load: String, Sendable {
        case snow, sand, leaves, petals, dust
    }

    public static func load(in kind: EffectKind) -> Load {
        switch kind {
        case .snow, .sleet, .hail, .aurora: return .snow
        case .sandstorm: return .sand
        case .leaves: return .leaves
        case .sakura: return .petals
        case .rain, .fireflies, .meteors, .fog, .cloudy, .clear: return .dust
        }
    }

    /// Whether whirlwinds come by themselves in a kind of weather: in the kinds that leave
    /// something lying for one to lift, and that have wind in them.
    public static func comeBy(in kind: EffectKind) -> Bool {
        switch kind {
        case .snow, .sandstorm, .leaves, .sakura: return true
        case .sleet, .rain, .hail, .fireflies, .meteors, .fog, .cloudy, .aurora, .clear: return false
        }
    }

    /// Seconds from one coming by itself to the next.
    public static let interval: ClosedRange<Double> = 80...220

    /// Picks the run for a whirlwind: an edge long enough, and which end it starts from.
    ///
    /// - Parameters:
    ///   - perches: The stretches of edge there are, each already kept clear of its ends.
    ///   - wind: The wind setting. A whirlwind goes with the wind, and either way in a calm.
    ///   - point: Where one was asked for, if it was: it then runs along whatever is below
    ///     that spot, if that is long enough.
    /// - Returns: Nil when nothing on the screen is long enough.
    public static func route<Generator: RandomNumberGenerator>(
        among perches: [AnimalPerch], wind: Double, near point: CGPoint? = nil, using generator: inout Generator
    ) -> (owner: Surface.Owner, from: CGFloat, to: CGFloat)? {
        let long = perches.filter { $0.stretch.upperBound - $0.stretch.lowerBound >= Whirlwind.leastRun }
        guard !long.isEmpty else { return nil }

        var chosen: AnimalPerch?
        if let point {
            chosen = long
                .filter { $0.stretch.contains(point.x) && $0.y <= point.y + 20 }
                .max { $0.y < $1.y }
        }
        if chosen == nil {
            // A longer edge is likelier, as it is likelier to be crossed by anything.
            let total = long.reduce(CGFloat(0)) { $0 + ($1.stretch.upperBound - $1.stretch.lowerBound) }
            var pick = CGFloat.random(in: 0..<total, using: &generator)
            for perch in long {
                pick -= perch.stretch.upperBound - perch.stretch.lowerBound
                if pick < 0 {
                    chosen = perch
                    break
                }
            }
        }
        guard let run = chosen ?? long.last else { return nil }
        var low = run.stretch.lowerBound
        var high = run.stretch.upperBound
        if high - low > Whirlwind.longestRun {
            // Only part of a very long edge: about the spot it was asked for, or anywhere.
            let half = Whirlwind.longestRun / 2
            let centre = point.map { min(max($0.x, low + half), high - half) }
                ?? CGFloat.random(in: (low + half)...(high - half), using: &generator)
            low = centre - half
            high = centre + half
        }
        let rightward = abs(wind) > 0.05 ? wind > 0 : Bool.random(using: &generator)
        return rightward ? (run.owner, low, high) : (run.owner, high, low)
    }
}
