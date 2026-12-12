import CoreGraphics
import Foundation

/// How much cloud there is in the sky, and how dark it is.
public struct CloudCover: Equatable, Sendable {
    /// The share of the sky that is cloud, from 0 (none) to 1 (overcast).
    public var amount: CGFloat
    /// How dark the cloud is, from 0 (the white of fair-weather cloud) to 1 (a thunderstorm's).
    public var darkness: CGFloat

    /// A sky with no cloud in it.
    public static let none = CloudCover(amount: 0, darkness: 0)

    public init(amount: CGFloat, darkness: CGFloat) {
        self.amount = min(max(amount, 0), 1)
        self.darkness = min(max(darkness, 0), 1)
    }
}

/// One of the clouds a screen keeps in stock. The stock is made once; how much of it is out
/// at any time is what the weather decides.
public struct Cloud: Equatable, Sendable {
    /// Which of the cloud pictures it is.
    public var shape: Int
    /// How tall it is, as a share of the height of the screen.
    public var height: CGFloat
    /// How many times as wide as it is tall.
    public var stretch: CGFloat
    /// How high it rides in the band of sky the clouds keep to: 0 at the bottom of the band,
    /// 1 at the top.
    public var level: CGFloat
    /// How fast it drifts beside the others: 1 is the usual pace. Low clouds are nearer, and
    /// pass a little faster.
    public var pace: CGFloat
    /// How far along its way across the screen it is when it is first put up, from 0 to 1.
    public var start: CGFloat
    /// How much cloud the sky must have for this one to be out, from 0 to 1. The sky fills in
    /// the order of these, and clears in the reverse order.
    public var rank: CGFloat
}

/// How the clouds are shown for a sky: how solid they are as a whole, and how much of their
/// dark side shows.
public struct CloudLook: Equatable, Sendable {
    /// How solid the whole of the cloud is drawn, from 0 to 1.
    public var opacity: CGFloat
    /// How much of the dark picture of each cloud shows over the light one, from 0 to 1.
    public var shade: CGFloat
    /// How solid the lid over an overcast sky is, from 0 to 1: nothing until the sky is more
    /// than half cloud.
    public var lid: CGFloat

    /// Clouds are never solid: what is under them on the desktop can always be read through
    /// them.
    /// - Parameter isNight: At night clouds are dark shapes against the sky whatever the
    ///   weather, and fainter, so that they do not glow over a dark desktop.
    public init(cover: CloudCover, isNight: Bool) {
        opacity = cover.amount <= 0 ? 0 : (isNight ? 0.5 : 0.64)
        shade = isNight ? max(cover.darkness, 0.8) : cover.darkness
        lid = min(max((cover.amount - 0.55) / 0.45, 0), 1)
    }
}

/// The rules the clouds go by. There is no forecast in any of this: each kind of weather has
/// the cloud that suits it, and the sky fills or clears when the weather changes.
public enum Clouds {
    /// How many cloud pictures there are to choose from.
    public static let shapeCount = 4

    /// The cloud that goes with a kind of weather: thick and dark over rain, darker still
    /// over hail, pale over snow, a few white clouds over falling leaves. The kinds of weather
    /// that want a sky to be seen through, and fog, have none.
    /// - Parameter intensity: How much of the weather there is, as the Intensity setting has it.
    public static func cover(for kind: EffectKind, intensity: Double) -> CloudCover {
        let range = Settings.intensityRange
        let amount = CGFloat(min(max(intensity, range.lowerBound), range.upperBound))
        switch kind {
        case .cloudy: return CloudCover(amount: 0.3 + 0.4 * amount, darkness: 0.1 + 0.2 * amount)
        case .rain: return CloudCover(amount: 0.55 + 0.25 * amount, darkness: 0.45 + 0.25 * amount)
        case .sleet: return CloudCover(amount: 0.6 + 0.2 * amount, darkness: 0.45 + 0.15 * amount)
        case .hail: return CloudCover(amount: 0.65 + 0.2 * amount, darkness: 0.7 + 0.15 * amount)
        case .snow: return CloudCover(amount: 0.45 + 0.28 * amount, darkness: 0.12 + 0.08 * amount)
        case .leaves: return CloudCover(amount: 0.25, darkness: 0.12)
        // In a sandstorm the sky is hidden by what is blowing, not by cloud.
        case .sakura, .fireflies, .meteors, .fog, .aurora, .clear, .sandstorm: return .none
        }
    }

    /// Seconds the sky takes to go from clear to overcast, and from overcast to clear. Cloud
    /// gathers faster than it breaks up.
    public static let gatherTime: CGFloat = 16
    public static let clearingTime: CGFloat = 50
    /// Seconds one cloud takes to come out of nothing, and to melt away.
    public static let comeTime: CGFloat = 6
    public static let goTime: CGFloat = 10

    /// How long a change from one amount of cloud to another takes, not counting the last
    /// cloud's own coming or going.
    public static func changeTime(from old: CGFloat, to new: CGFloat) -> CGFloat {
        let change = new - old
        return abs(change) * (change > 0 ? gatherTime : clearingTime)
    }

    /// Whether the cloud of `rank` is out in a sky with `amount` of cloud.
    public static func isOut(rank: CGFloat, amount: CGFloat) -> Bool {
        rank < amount
    }

    /// When the cloud of `rank` comes or goes in a change from `old` to `new`, in seconds from
    /// the start of the change. Nil if the change leaves it as it is. As the sky fills the
    /// clouds come in the order of their ranks; as it clears, the last to come is the first to go.
    public static func moment(ofRank rank: CGFloat, from old: CGFloat, to new: CGFloat) -> CGFloat? {
        guard isOut(rank: rank, amount: old) != isOut(rank: rank, amount: new) else { return nil }
        let span = abs(new - old)
        guard span > 0 else { return nil }
        let share = new > old ? (rank - old) / span : (old - rank) / span
        return min(max(share, 0), 1) * changeTime(from: old, to: new)
    }

    /// How many clouds a screen of this width keeps in stock: enough to close the sky over
    /// when all of them are out.
    public static func stockCount(screenWidth: CGFloat) -> Int {
        min(max(Int((screenWidth / 140).rounded()), 6), 16)
    }

    /// The stock of clouds for a screen. The same seed always gives the same clouds.
    public static func stock(count: Int, seed: UInt64) -> [Cloud] {
        guard count > 0 else { return [] }
        var generator = SeededGenerator(seed: seed)
        // Ranks, heights in the sky and places along the way are each spread evenly, and dealt
        // out in orders of their own, so that the first clouds to come are neither all at one
        // height nor all in one part of the sky.
        func dealt() -> [CGFloat] {
            (0..<count).map { (CGFloat($0) + .random(in: 0.2...0.8, using: &generator)) / CGFloat(count) }
                .shuffled(using: &generator)
        }
        let ranks = (0..<count).map { (CGFloat($0) + 0.5) / CGFloat(count) }.shuffled(using: &generator)
        let levels = dealt()
        let starts = dealt()
        return (0..<count).map { index in
            Cloud(
                shape: index % shapeCount,
                height: .random(in: 0.085...0.14, using: &generator),
                stretch: .random(in: 2.5...3.4, using: &generator),
                level: levels[index],
                pace: 0.75 + 0.4 * (1 - levels[index]) + .random(in: 0...0.1, using: &generator),
                start: starts[index],
                rank: ranks[index]
            )
        }
    }

    /// The band of sky the clouds keep to, as shares of the height of the screen measured from
    /// the bottom: where the middle of the lowest cloud rides, and of the highest. The lower
    /// two thirds of the screen are never clouded.
    public static let band: ClosedRange<CGFloat> = 0.79...0.975

    /// How high the middle of a cloud rides on a screen `screenHeight` tall.
    public static func height(of cloud: Cloud, screenHeight: CGFloat) -> CGFloat {
        screenHeight * (band.lowerBound + (band.upperBound - band.lowerBound) * min(max(cloud.level, 0), 1))
    }

    /// How fast the clouds drift for a wind setting, in points per second: to the right when
    /// positive. In still air they are still carried along, slowly.
    public static func drift(wind: Double) -> CGFloat {
        let speed = 5 + 26 * CGFloat(min(abs(wind), 1))
        return wind < 0 ? -speed : speed
    }

    /// Where the middle of a cloud `width` wide is when it is `progress` of its way across a
    /// screen `screenWidth` wide. It starts just out of sight on one side and ends just out of
    /// sight on the other, so that when it goes round again nothing is seen to jump.
    public static func position(progress: CGFloat, width: CGFloat, screenWidth: CGFloat, rightward: Bool) -> CGFloat {
        let left = -width / 2
        let right = screenWidth + width / 2
        let share = min(max(progress, 0), 1)
        return rightward ? left + (right - left) * share : right - (right - left) * share
    }

    /// The other way about: how far along its way a cloud is whose middle is at `x`.
    public static func progress(at x: CGFloat, width: CGFloat, screenWidth: CGFloat, rightward: Bool) -> CGFloat {
        let left = -width / 2
        let right = screenWidth + width / 2
        guard right > left else { return 0 }
        let share = (x - left) / (right - left)
        return min(max(rightward ? share : 1 - share, 0), 1)
    }

    /// Seconds a cloud takes to cross a screen at `speed` points per second, either way.
    public static func crossing(width: CGFloat, screenWidth: CGFloat, speed: CGFloat) -> CGFloat {
        (screenWidth + width) / max(abs(speed), 0.5)
    }
}
