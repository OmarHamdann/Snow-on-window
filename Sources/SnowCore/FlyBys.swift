import CoreGraphics
import Foundation

/// The things that cross the sky now and then: one for each kind of weather that has one.
public enum FlyBy: String, CaseIterable, Sendable {
    /// A sleigh drawn by reindeer, in the snow.
    case sleigh
    /// Wild geese in a V, in autumn and in the rain.
    case geese
    /// A kite that has got away from somebody, on a spring day.
    case kite
    /// A hot-air balloon, on summer evenings and on clear days.
    case balloon
    /// A comet, on starry nights.
    case comet

    /// What flies past in a kind of weather. Nothing in hail or sleet, which nothing would fly
    /// through, or in fog, in which nothing could be seen.
    /// - Parameter isNight: Whether it is dark out, which only a clear sky goes by: the kinds of
    ///   weather that belong to the night are night whatever the hour.
    public static func of(_ kind: EffectKind, isNight: Bool) -> FlyBy? {
        switch kind {
        case .snow: return .sleigh
        case .leaves, .rain: return .geese
        case .sakura: return .kite
        case .fireflies: return .balloon
        case .meteors, .aurora: return .comet
        case .clear: return isNight ? .comet : .balloon
        // Geese fly under cloud as they do in the rain; at night there is nothing to see them by.
        case .cloudy: return isNight ? nil : .geese
        case .hail, .sleet, .fog, .sandstorm: return nil
        }
    }

    /// How long it takes over its way, in seconds.
    public var crossing: ClosedRange<Double> {
        switch self {
        case .sleigh: return 13...13
        case .geese: return 15...19
        case .kite: return 12...16
        case .balloon: return 40...54
        case .comet: return 8...11
        }
    }

    /// Whether it comes in at one side of the screen and goes out at the other. A comet does
    /// not: it shows in the sky, crosses part of it, and fades.
    public var crossesTheScreen: Bool { self != .comet }

    /// Whether it is carried by the wind, and so goes the way the wind is blowing.
    public var goesWithTheWind: Bool { self == .kite || self == .balloon }

    /// Seconds from one going by to the next: every few minutes, never on a fixed beat.
    public static let wait: ClosedRange<Double> = 240...540

    /// Which way one goes: 1 to the right, -1 to the left.
    /// - Parameter wind: The wind setting, from -1 to 1, blowing to the right when positive.
    public func heading<G: RandomNumberGenerator>(wind: Double, using generator: inout G) -> CGFloat {
        if goesWithTheWind, abs(wind) >= 0.05 { return wind > 0 ? 1 : -1 }
        return Bool.random(using: &generator) ? 1 : -1
    }

    /// The way across: a curve from `start` to `end`, bent towards `control`.
    public struct Route: Equatable, Sendable {
        public var start: CGPoint
        public var control: CGPoint
        public var end: CGPoint

        /// Where along it something is, from 0 at the start to 1 at the end.
        public func point(at share: CGFloat) -> CGPoint {
            let rest = 1 - share
            return CGPoint(
                x: rest * rest * start.x + 2 * rest * share * control.x + share * share * end.x,
                y: rest * rest * start.y + 2 * rest * share * control.y + share * share * end.y
            )
        }
    }

    /// A way across a screen for one of these, with y pointing up. All of them keep to the sky:
    /// the upper part of the screen, clear of the menu bar.
    /// - Parameters:
    ///   - span: How long the thing is, in points. One that crosses the screen starts and ends
    ///     that far beyond its sides, out of sight.
    ///   - heading: 1 to go to the right, -1 to the left.
    public func route<G: RandomNumberGenerator>(
        in size: CGSize, span: CGFloat, heading: CGFloat, using generator: inout G
    ) -> Route {
        let width = size.width
        let height = size.height
        func share(_ range: ClosedRange<CGFloat>) -> CGFloat { CGFloat.random(in: range, using: &generator) }
        // Worked out as if going to the right, and turned round at the end if it is not.
        var route: Route
        switch self {
        case .sleigh:
            // A long, shallow arc that is highest in the middle.
            route = Route(
                start: CGPoint(x: -span, y: height * share(0.56...0.70)),
                control: CGPoint(x: width / 2, y: height * 0.98),
                end: CGPoint(x: width + span, y: height * share(0.62...0.80))
            )
        case .geese:
            // High and nearly level: they are going somewhere.
            let from = share(0.72...0.86)
            let to = min(max(from + share(-0.06...0.06), 0.70), 0.88)
            route = Route(
                start: CGPoint(x: -span, y: height * from),
                control: CGPoint(x: width / 2, y: height * (max(from, to) + 0.03)),
                end: CGPoint(x: width + span, y: height * to)
            )
        case .kite:
            // Low where it got away, and climbing as the wind takes it.
            route = Route(
                start: CGPoint(x: -span, y: height * share(0.48...0.60)),
                control: CGPoint(x: width * share(0.35...0.65), y: height * share(0.56...0.88)),
                end: CGPoint(x: width + span, y: height * share(0.78...0.90))
            )
        case .balloon:
            // Drifting, hardly rising or sinking.
            let from = share(0.62...0.76)
            let to = min(max(from + share(-0.07...0.07), 0.58), 0.80)
            route = Route(
                start: CGPoint(x: -span, y: height * from),
                control: CGPoint(x: width / 2, y: height * ((from + to) / 2 + share(-0.04...0.04))),
                end: CGPoint(x: width + span, y: height * to)
            )
        case .comet:
            // Across a part of the sky, sinking a little, and not near its edges.
            let from = CGPoint(x: width * share(0.12...0.30), y: height * share(0.84...0.91))
            let to = CGPoint(x: from.x + width * share(0.40...0.52), y: from.y - height * share(0.14...0.22))
            route = Route(
                start: from,
                control: CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2 + height * 0.025),
                end: to
            )
        }
        guard heading < 0 else { return route }
        route.start.x = width - route.start.x
        route.control.x = width - route.control.x
        route.end.x = width - route.end.x
        return route
    }

    /// Where each goose of a skein flies, measured from the one in front: x is how far behind
    /// it (negative), y how far to one side, in points. The first is the leader.
    ///
    /// A V with one arm longer than the other, as they mostly are, and nobody quite in line.
    public static func skein(of count: Int) -> [CGPoint] {
        guard count > 0 else { return [] }
        var places = [CGPoint.zero]
        var upper = 0
        var lower = 0
        for index in 1..<max(count, 1) {
            // Two to the upper arm for each one to the lower.
            let goesUp = index % 3 != 0
            if goesUp { upper += 1 } else { lower += 1 }
            let rank = CGFloat(goesUp ? upper : lower)
            let ragged = CGFloat((index * 7) % 5) - 2
            places.append(CGPoint(
                x: -(rank * 25 + ragged * 1.5),
                y: (goesUp ? 1 : -1) * (rank * 12.5 + ragged * 0.8)
            ))
        }
        return places
    }
}
