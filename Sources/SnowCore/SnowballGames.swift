import CoreGraphics
import Foundation

/// Something set up to be knocked down with snowballs: a stack of tin cans, or a row of ice
/// skittles. This is the game itself: what stands where, what a snowball brings down, and how
/// many snowballs it has taken.
public struct KnockGame: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        /// Six cans in a pyramid: three, two and one.
        case tinCans
        /// Five skittles of ice in a row.
        case skittles
    }

    public let kind: Kind
    /// Which of the pieces are still standing.
    public private(set) var standing: [Bool]
    /// How many snowballs have been spent on it since it was last set up.
    public private(set) var throwsTaken = 0
    /// Whether everything that is down was brought down by a snowball. A shaken window that
    /// takes some of it off spoils the round: it can still be cleared, but not for the record.
    public private(set) var isFair = true

    public init(kind: Kind) {
        self.kind = kind
        standing = Array(repeating: true, count: Self.frames(for: kind).count)
    }

    // MARK: - What stands where

    /// How big one piece is, in points.
    public static func pieceSize(of kind: Kind) -> CGSize {
        switch kind {
        case .tinCans: return CGSize(width: 15, height: 19)
        case .skittles: return CGSize(width: 11, height: 27)
        }
    }

    /// Where each piece stands when it is set up: x is measured from the middle of the set, and
    /// y up from what the set stands on.
    public static func frames(for kind: Kind) -> [CGRect] {
        let size = pieceSize(of: kind)
        switch kind {
        case .tinCans:
            // A pyramid, each can resting on the two below it.
            let step = size.width + 1.5
            let middles: [(x: CGFloat, row: CGFloat)] = [
                (-step, 0), (0, 0), (step, 0), (-step / 2, 1), (step / 2, 1), (0, 2),
            ]
            return middles.map {
                CGRect(x: $0.x - size.width / 2, y: $0.row * size.height, width: size.width, height: size.height)
            }
        case .skittles:
            return (-2...2).map {
                CGRect(x: CGFloat($0) * 17 - size.width / 2, y: 0, width: size.width, height: size.height)
            }
        }
    }

    /// How wide the whole set is.
    public static func width(of kind: Kind) -> CGFloat {
        let frames = frames(for: kind)
        return (frames.map(\.maxX).max() ?? 0) - (frames.map(\.minX).min() ?? 0)
    }

    /// The pieces a piece rests on. Take either of them away and it comes down too.
    public static func supports(of index: Int, in kind: Kind) -> [Int] {
        guard kind == .tinCans else { return [] }
        switch index {
        case 3: return [0, 1]
        case 4: return [1, 2]
        case 5: return [3, 4]
        default: return []
        }
    }

    public var count: Int { standing.count }
    public var knocked: Int { standing.filter { !$0 }.count }
    public var isCleared: Bool { !standing.contains(true) }
    /// The number of snowballs to write down, once it has been cleared with snowballs alone.
    public var score: Int? {
        isCleared && isFair && throwsTaken > 0 ? throwsTaken : nil
    }

    // MARK: - Snowballs

    /// How much of a thrown snowball counts when it comes down among the pieces: its heart,
    /// about half of what is seen to splash. With the whole of it one throw at the middle would
    /// always clear the lot; with this the best that can be done to the cans is two, and that
    /// takes hitting where two of the bottom row meet.
    public static let thrownRadius: CGFloat = 6.5

    /// How near the middle of the set a snowball has to come to count as one spent on it, hit
    /// or miss: across, and up from what it stands on.
    public static let reach = CGSize(width: 70, height: 90)

    /// Whether a snowball that arrives at `ball`, measured as the pieces are, was meant for the set.
    public static func isAimed(_ ball: CGPoint) -> Bool {
        abs(ball.x) <= reach.width && ball.y >= -20 && ball.y <= reach.height
    }

    /// The standing pieces a snowball touches.
    /// - Parameter ball: Its middle, measured as the pieces are.
    public func touched(by ball: CGPoint, radius: CGFloat) -> [Int] {
        let frames = Self.frames(for: kind)
        return frames.indices.filter { index in
            guard standing[index] else { return false }
            let frame = frames[index]
            // How far the ball's middle is from the nearest point of the piece.
            let dx = max(frame.minX - ball.x, 0, ball.x - frame.maxX)
            let dy = max(frame.minY - ball.y, 0, ball.y - frame.maxY)
            return dx * dx + dy * dy <= radius * radius
        }
    }

    /// A snowball has hit these pieces. They go down, and so does whatever was resting on them.
    /// - Returns: Everything that comes down, in the order it goes: those hit, then those left
    ///   with nothing under them.
    /// - Parameter counting: Whether this is a new snowball. One that knocks pieces over one
    ///   after another as it rolls through is counted the first time only.
    @discardableResult
    public mutating func strike(_ hit: [Int], counting: Bool = true) -> [Int] {
        if counting { throwsTaken += 1 }
        return bringDown(hit)
    }

    /// A snowball came for the set and touched none of it.
    public mutating func miss() {
        throwsTaken += 1
    }

    /// What it stands on was jerked from under it. A hard jerk takes the top of the stack, a
    /// harder one the row below as well, and a very hard one the lot. Skittles are steadier: it
    /// takes a hard jerk to have any of them over, and then the one at the end they are
    /// slipping towards goes first.
    ///
    /// No snowball is counted.
    /// - Parameter slip: How fast what stands on the edge is slipping along it, in points per
    ///   second: towards +x when positive.
    /// - Returns: What comes down.
    @discardableResult
    public mutating func shake(slip: CGFloat) -> [Int] {
        let force = abs(slip)
        var going: [Int] = []
        switch kind {
        case .tinCans:
            if force >= Self.shakeLoose { going = [5] }
            if force >= Self.shakeLoose * 1.6 { going = [3, 4, 5] }
            if force >= Self.shakeLoose * 2.4 { going = [0, 1, 2, 3, 4, 5] }
        case .skittles:
            guard force >= Self.shakeLoose * 1.5 else { break }
            let many = min(Int(force / (Self.shakeLoose * 1.5)), standing.count)
            let order = slip > 0 ? Array(standing.indices.reversed()) : Array(standing.indices)
            going = Array(order.filter { standing[$0] }.prefix(many))
        }
        let down = bringDown(going)
        if !down.isEmpty { isFair = false }
        return down
    }

    /// The slowest slip that takes the top can off the stack: well above anything an ordinary
    /// move of a window gives.
    public static let shakeLoose: CGFloat = 170

    /// Stands everything up again, with no snowballs spent.
    public mutating func setUp() {
        standing = Array(repeating: true, count: standing.count)
        throwsTaken = 0
        isFair = true
    }

    private mutating func bringDown(_ first: [Int]) -> [Int] {
        var down: [Int] = []
        for index in first where standing.indices.contains(index) && standing[index] {
            standing[index] = false
            down.append(index)
        }
        // Whatever has lost something it rested on follows, and whatever rested on that.
        var changed = !down.isEmpty
        while changed {
            changed = false
            for index in standing.indices where standing[index] {
                let supports = Self.supports(of: index, in: kind)
                if supports.contains(where: { !standing[$0] }) {
                    standing[index] = false
                    down.append(index)
                    changed = true
                }
            }
        }
        return down
    }

    // MARK: - Keeping score

    /// Whether clearing the set with this many snowballs beats the best so far.
    public static func isBetter(_ throwsTaken: Int, than best: Int?) -> Bool {
        guard throwsTaken > 0 else { return false }
        guard let best, best > 0 else { return true }
        return throwsTaken < best
    }

    /// How slowly a rolling snowball can be going and still knock a piece over, in points per
    /// second. Slower than this it comes to rest against it.
    public static let knockingSpeed: CGFloat = 70
    /// The share of its speed a snowball keeps for each piece it knocks over.
    public static let speedKept: CGFloat = 0.8
}
