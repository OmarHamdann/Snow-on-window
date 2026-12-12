import CoreGraphics
import Foundation

/// A duck and her ducklings, who come to paddle on a puddle once enough rain has gathered in it.
///
/// They go to and fro across the water in a line: the duck in front, and each duckling where
/// she was a moment ago, so the line follows her round when she turns at the bank.
public enum DuckFamily {
    /// Water has to be at least this wide, from its middle to its edge, before they come to it.
    public static let leastWater: CGFloat = 32
    /// Once there they stay until it has drawn in to less than this.
    public static let tooLittleWater: CGFloat = 27
    /// How fast they paddle, in points per second, taken over a whole crossing.
    public static let speed: CGFloat = 12

    /// How far from the middle of the puddle they go, on water that is `half` wide from its
    /// middle to its edge. Nil when there is too little left for them, and they leave.
    public static func room(onWaterOfHalfWidth half: CGFloat) -> CGFloat? {
        half >= tooLittleWater ? max(half - 15, 8) : nil
    }

    /// How many ducklings there are, on water of this width: a wide pond has a bigger brood.
    public static func ducklings(onWaterOfHalfWidth half: CGFloat) -> Int {
        half < 44 ? 2 : (half < 60 ? 3 : 4)
    }

    /// How far behind the duck a duckling is along the way they go. The first is number 0.
    public static func gap(ofDuckling index: Int) -> CGFloat {
        17 + CGFloat(max(index, 0)) * 11
    }

    /// Seconds one crossing takes, from one bank to the other.
    public static func crossing(room: CGFloat) -> Double {
        Double(2 * max(room, 1) / speed)
    }

    /// Where one of them is, from the middle of the puddle, and which way it is going.
    ///
    /// - Parameters:
    ///   - time: Seconds since the duck set out from the left bank, going right.
    ///   - gap: How far behind her this one is along the way: nothing for the duck herself.
    /// - Returns: `facing` is 1 going right and -1 going left.
    public static func place(at time: Double, room: CGFloat, behind gap: CGFloat = 0) -> (x: CGFloat, facing: CGFloat) {
        let leg = crossing(room: room)
        var into = (time - Double(gap / speed)).truncatingRemainder(dividingBy: 2 * leg)
        if into < 0 { into += 2 * leg }
        let goingBack = into >= leg
        let share = CGFloat((goingBack ? into - leg : into) / leg)
        // Away from the bank gently and gently in to the other, but never dawdling there.
        let eased = 0.5 * share + 0.5 * share * share * (3 - 2 * share)
        let x = -room + 2 * room * eased
        return goingBack ? (-x, -1) : (x, 1)
    }

    /// The same round trip a share of the way through, for carrying on from where they are
    /// when the water has changed width under them.
    /// - Parameter share: From 0, setting out from the left bank, to 1, back at it.
    public static func time(atShare share: Double, room: CGFloat) -> Double {
        let whole = 2 * crossing(room: room)
        var part = share.truncatingRemainder(dividingBy: 1)
        if part < 0 { part += 1 }
        return part * whole
    }
}
