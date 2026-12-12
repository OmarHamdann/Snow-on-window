import CoreGraphics
import Foundation

/// A puddle on the ground that has frozen over and is wide enough to skate on.
///
/// New ice is thin. It will not carry a penguin, and a snowball that comes down on it cracks
/// it: the first leaves a crack, and the second, or a big one, goes through and leaves a hole
/// of open water. A hole freezes over again in a while, and the ice is thin once more. Left
/// alone, thin ice thickens, and thick ice carries anything and is cracked by nothing.
public struct IceRink: Equatable, Sendable {
    /// What a snowball coming down did.
    public enum Strike: Equatable, Sendable {
        /// It came down somewhere else.
        case missed
        /// The ice took it.
        case held
        /// It left a crack.
        case cracked
        /// It went through.
        case brokeThrough
    }

    /// Where the middle of it is along the ground, in scene coordinates.
    public let center: CGFloat
    public let halfWidth: CGFloat
    /// Seconds since it froze, or froze over again.
    public private(set) var age: Double = 0
    /// Where it has been cracked, from its middle.
    public private(set) var cracks: [CGFloat] = []
    /// Where it has been broken through, from its middle.
    public private(set) var hole: CGFloat?
    /// Seconds the hole has been open.
    public private(set) var holeAge: Double = 0

    /// A frozen puddle narrower than this, from its middle to its edge, is no rink.
    public static let leastHalfWidth: CGFloat = 24
    /// Seconds new ice stays thin.
    public static let thinFor: Double = 45
    /// Seconds a hole stays open.
    public static let mendTime: Double = 35
    /// Seconds after the ice has thickened that the cracks in it can still be seen.
    public static let scarTime: Double = 20
    /// A snowball this big, in points of radius, goes through thin ice at the first go.
    public static let heavyBall: CGFloat = 17
    /// A hole is this wide, from its middle to its edge.
    public static let holeHalfWidth: CGFloat = 12

    public init(center: CGFloat, halfWidth: CGFloat) {
        self.center = center
        self.halfWidth = halfWidth
    }

    public var isThin: Bool { age < Self.thinFor }
    public var isBroken: Bool { hole != nil }
    /// Whether it will carry a penguin.
    public var bears: Bool { !isThin && !isBroken }
    public var stretch: ClosedRange<CGFloat> { (center - halfWidth)...(center + halfWidth) }

    /// Lets `seconds` go by in the cold.
    public mutating func advance(by seconds: Double) {
        let dt = max(seconds, 0)
        if hole != nil {
            holeAge += dt
            if holeAge >= Self.mendTime {
                // Frozen over: new ice, and thin.
                hole = nil
                holeAge = 0
                cracks = []
                age = 0
            }
        } else {
            age += dt
            if !cracks.isEmpty, age >= Self.thinFor + Self.scarTime { cracks = [] }
        }
    }

    /// A snowball of `radius` has come down on the ground at `x`.
    public mutating func strike(at x: CGFloat, radius: CGFloat) -> Strike {
        guard abs(x - center) <= halfWidth else { return .missed }
        guard isThin, !isBroken else { return .held }
        // Kept clear of the rim, where there is hardly any ice to crack.
        let reach = max(halfWidth - Self.holeHalfWidth - 2, 0)
        let offset = min(max(x - center, -reach), reach)
        if radius >= Self.heavyBall || !cracks.isEmpty {
            hole = offset
            holeAge = 0
            return .brokeThrough
        }
        cracks.append(offset)
        return .cracked
    }
}
