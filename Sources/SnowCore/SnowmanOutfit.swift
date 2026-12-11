import CoreGraphics
import Foundation

/// The things a snowman wears. Each one comes off and goes back on.
public enum SnowmanGarment: String, Codable, CaseIterable, Sendable {
    case hat
    case scarf
    /// The carrot.
    case nose
    /// The stick on the left of the picture, and the one on the right, which is the one that waves.
    case leftArm
    case rightArm

    /// Whether it is one of the two sticks, which are the same thing until one is put on.
    public var isArm: Bool { self == .leftArm || self == .rightArm }
}

/// What one snowman is wearing.
public struct SnowmanOutfit: Codable, Equatable, Sendable {
    /// Which hat it has on, and which scarf: nil for none. The number is the look, counted as a
    /// snowman's variant is, so a hat taken from one snowman keeps its look on another.
    public var hat: Int?
    public var scarf: Int?
    public var nose: Bool
    public var leftArm: Bool
    public var rightArm: Bool

    public init(hat: Int?, scarf: Int?, nose: Bool = true, leftArm: Bool = true, rightArm: Bool = true) {
        self.hat = hat
        self.scarf = scarf
        self.nose = nose
        self.leftArm = leftArm
        self.rightArm = rightArm
    }

    /// Everything on, as a snowman of this variant is made.
    public static func complete(variant: Int) -> SnowmanOutfit {
        SnowmanOutfit(hat: variant, scarf: variant)
    }

    public var isComplete: Bool { hat != nil && scarf != nil && nose && leftArm && rightArm }

    public func wears(_ garment: SnowmanGarment) -> Bool {
        switch garment {
        case .hat: return hat != nil
        case .scarf: return scarf != nil
        case .nose: return nose
        case .leftArm: return leftArm
        case .rightArm: return rightArm
        }
    }

    /// What it has on, in the order they are listed.
    public var worn: [SnowmanGarment] { SnowmanGarment.allCases.filter(wears) }

    /// The look of a garment it has on: which hat, which scarf. 0 for the ones that have only one look.
    public func look(of garment: SnowmanGarment) -> Int? {
        switch garment {
        case .hat: return hat
        case .scarf: return scarf
        case .nose, .leftArm, .rightArm: return wears(garment) ? 0 : nil
        }
    }

    /// Takes a garment off.
    /// - Returns: Which look it was, or nil if it was not being worn.
    @discardableResult
    public mutating func remove(_ garment: SnowmanGarment) -> Int? {
        let look = look(of: garment)
        switch garment {
        case .hat: hat = nil
        case .scarf: scarf = nil
        case .nose: nose = false
        case .leftArm: leftArm = false
        case .rightArm: rightArm = false
        }
        return look
    }

    /// Puts a garment on.
    /// - Returns: False, and nothing changed, if one is being worn already.
    @discardableResult
    public mutating func wear(_ garment: SnowmanGarment, look: Int = 0) -> Bool {
        guard !wears(garment) else { return false }
        switch garment {
        case .hat: hat = look
        case .scarf: scarf = look
        case .nose: nose = true
        case .leftArm: leftArm = true
        case .rightArm: rightArm = true
        }
        return true
    }

    /// Which of its places a loose garment would go to. A stick is an arm for whichever side has
    /// none: the side it was let go on, if that one is free.
    /// - Parameter onTheRight: Whether it was let go over the right half of the snowman.
    /// - Returns: Nil if the snowman has that already.
    public func place(for garment: SnowmanGarment, onTheRight: Bool) -> SnowmanGarment? {
        guard garment.isArm else { return wears(garment) ? nil : garment }
        let first: SnowmanGarment = onTheRight ? .rightArm : .leftArm
        let second: SnowmanGarment = onTheRight ? .leftArm : .rightArm
        if !wears(first) { return first }
        if !wears(second) { return second }
        return nil
    }
}

/// Where on a snowman each garment is, and what takes one off.
///
/// Places are in the points of the standard picture of a snowman: 88 wide and 118 high, measured
/// from its bottom-left corner, with its feet at (44, 6).
public enum SnowmanDressing {
    /// The garment under `point`, of those the snowman has on: what the pointer takes hold of
    /// there. Nil over the snowballs themselves, which is where the whole snowman is picked up.
    ///
    /// - Parameter hatBase: How high the underside of the hat it wears is in the picture.
    public static func garment(at point: CGPoint, wearing outfit: SnowmanOutfit, hatBase: CGFloat) -> SnowmanGarment? {
        // The carrot first: it is small, and in front of everything.
        if outfit.nose, CGRect(x: 43, y: 82.5, width: 16, height: 8.5).contains(point) { return .nose }
        if outfit.hat != nil, CGRect(x: 27, y: hatBase - 1, width: 34, height: 119 - hatBase).contains(point) { return .hat }
        if outfit.scarf != nil {
            // The band round its neck, and the end that hangs down.
            if CGRect(x: 29.5, y: 72, width: 29, height: 8.5).contains(point) { return .scarf }
            if CGRect(x: 48, y: 57, width: 8.5, height: 17).contains(point) { return .scarf }
        }
        if outfit.leftArm, CGRect(x: 5, y: 59, width: 20.5, height: 19).contains(point) { return .leftArm }
        if outfit.rightArm, CGRect(x: 62.5, y: 59, width: 21, height: 21).contains(point) { return .rightArm }
        return nil
    }

    /// How high up a snowman its neck is: a snowball that lands above this has hit it on the head.
    public static let neckHeight: CGFloat = 73

    /// Whether something arriving at `point` has hit the snowman on the head or the hat.
    /// - Parameters:
    ///   - point: In the picture's points.
    ///   - radius: How big the thing is, in the same.
    public static func hitsHead(at point: CGPoint, radius: CGFloat) -> Bool {
        point.y + radius * 0.5 >= neckHeight && abs(point.x - 44) <= 16 + radius
    }

    /// A blow on the head at this speed or more, in points per second, knocks the hat off.
    public static let knockingSpeed: CGFloat = 420

    /// And one this hard jolts the hat off whatever part of the snowman it lands on.
    public static let joltingSpeed: CGFloat = 1600

    /// Whether a blow takes the hat off.
    /// - Parameters:
    ///   - point: Where the middle of the thing that hit it was, in the picture's points.
    ///   - radius: How big that thing is, in the same.
    ///   - speed: How fast they met.
    public static func knocksHatOff(at point: CGPoint, radius: CGFloat, speed: CGFloat) -> Bool {
        speed >= joltingSpeed || (speed >= knockingSpeed && hitsHead(at: point, radius: radius))
    }

    /// Leaning further than this, in radians, a snowman's hat slides off. It is most of the way
    /// to going over: only a window that is jerked hard does it.
    public static let hatLosingLean: CGFloat = 0.34

    /// How hard things a snowman wore are pulled down while they are in the air, in points per
    /// second squared. Far less than a snowball: a hat sails.
    public static let gravity: CGFloat = 900

    /// What a hat does when it is knocked off by something going at `velocity`: it goes the same
    /// way, up and over.
    public static func hatFlight(knockedBy velocity: CGVector) -> CGVector {
        let side: CGFloat = velocity.dx < 0 ? -1 : 1
        return CGVector(dx: side * min(max(abs(velocity.dx) * 0.3, 140), 380), dy: 260)
    }

    /// And when a squall blowing at `wind` points a second lifts it off.
    public static func hatFlight(blownBy wind: CGFloat) -> CGVector {
        let side: CGFloat = wind < 0 ? -1 : 1
        return CGVector(dx: side * min(max(abs(wind) * 2.4, 200), 420), dy: 230)
    }

    /// And when the snowman leans so far that it slides off: it drops the way the snowman leans.
    /// - Parameter lean: In radians, positive towards +x.
    public static func hatFlight(slidingOffAt lean: CGFloat) -> CGVector {
        CGVector(dx: (lean < 0 ? -1 : 1) * 110, dy: 60)
    }

    /// Where something tossed at `velocity` from `start` has got to after `time` seconds, kept
    /// between `sides`: at the side of the last screen it drops straight down.
    public static func flight(
        from start: CGPoint, at velocity: CGVector, after time: CGFloat, sides: ClosedRange<CGFloat>
    ) -> CGPoint {
        CGPoint(
            x: min(max(start.x + velocity.dx * time, sides.lowerBound), sides.upperBound),
            y: start.y + velocity.dy * time - 0.5 * gravity * time * time
        )
    }

    /// Where on a snowman a garment is worn: the middle of its underside, in the picture's points.
    /// It is where one that has just come off starts from.
    public static func place(of garment: SnowmanGarment, hatBase: CGFloat) -> CGPoint {
        switch garment {
        case .hat: return CGPoint(x: 44, y: hatBase)
        case .scarf: return CGPoint(x: 44, y: 57.5)
        case .nose: return CGPoint(x: 50, y: 84)
        case .leftArm: return CGPoint(x: 18, y: 61)
        case .rightArm: return CGPoint(x: 70.5, y: 61)
        }
    }

    /// A spot on each garment as it is worn, in the picture's points: where a hand that takes
    /// hold of it might be.
    public static func handle(of garment: SnowmanGarment, hatBase: CGFloat) -> CGPoint {
        switch garment {
        case .hat: return CGPoint(x: 44, y: hatBase + 8)
        case .scarf: return CGPoint(x: 36, y: 76)
        case .nose: return CGPoint(x: 52, y: 86.5)
        case .leftArm: return CGPoint(x: 14, y: 70)
        case .rightArm: return CGPoint(x: 74, y: 70)
        }
    }

    /// Whether a squall takes a hat. Not often: a hat that blew off in every squall would spend
    /// its life on the ground.
    /// - Parameters:
    ///   - strength: How hard it is blowing next to a single squall at its peak.
    ///   - roll: A random number from 0 up to 1.
    public static func squallTakesHat(strength: CGFloat, roll: CGFloat) -> Bool {
        roll < min(max(strength - 0.5, 0) * 0.24, 0.2)
    }
}
