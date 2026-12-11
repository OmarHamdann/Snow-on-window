import CoreGraphics
import Foundation

/// The igloo the penguins shelter in: its shape, the blocks it is built of, where it can stand,
/// and when a penguin goes indoors.
public enum Igloo {
    /// How wide it is across its foot, and how tall, in points.
    public static let width: CGFloat = 112
    public static let height: CGFloat = 62
    /// The way in: an arch in the middle of the front.
    public static let doorWidth: CGFloat = 30
    public static let doorHeight: CGFloat = 36
    /// How tall a course of blocks is: five of them make the dome.
    public static let courseHeight: CGFloat = 12.4
    /// The clear room it needs along an edge.
    public static let room: CGFloat = 132
    /// How long it takes to build, in seconds.
    public static let buildTime: CGFloat = 3.6
    /// How long after the first block the last one is laid. The rest is the patting into shape.
    static let layingTime: CGFloat = 3.0

    /// Half the dome's width at a height above its foot: half an ellipse, upright.
    public static func halfWidth(at height: CGFloat) -> CGFloat {
        guard height > 0 else { return width / 2 }
        guard height < Self.height else { return 0 }
        let share = height / Self.height
        return width / 2 * (1 - share * share).squareRoot()
    }

    /// One block of snow in its wall.
    public struct Block: Equatable, Sendable {
        /// Within the igloo: x from its left side, y up from its foot.
        public var frame: CGRect
        /// Which course it is in, counting from the bottom.
        public var course: Int
        /// When it is laid, in seconds from the start of the building.
        public var laidAt: CGFloat
    }

    /// The blocks it is built of, in the order they are laid: a course at a time from the bottom,
    /// each course from its two ends in to the middle. The joints of each course lie over the
    /// middles of the blocks below, as in any wall that is meant to stand.
    public static func blocks() -> [Block] {
        var laid: [(frame: CGRect, course: Int)] = []
        let courses = Int((height / courseHeight).rounded(.up))
        for course in 0..<courses {
            let bottom = CGFloat(course) * courseHeight
            let top = min(bottom + courseHeight, height)
            let half = halfWidth(at: bottom)
            let left = width / 2 - half
            // About nineteen points to a block. Every other course has a block in the middle, and
            // the ones between have a joint there, so that no joint stands over another.
            let ideal = 2 * half / 19
            var count = max(1, Int(ideal.rounded()))
            let middleBlock = course.isMultiple(of: 2)
            if count.isMultiple(of: 2) == middleBlock { count += ideal > CGFloat(count) ? 1 : -1 }
            count = max(count, middleBlock ? 1 : 2)
            let blockWidth = 2 * half / CGFloat(count)
            let frames = (0..<count).map { index in
                CGRect(x: left + CGFloat(index) * blockWidth, y: bottom, width: blockWidth, height: top - bottom)
            }
            // From the two ends in to the middle.
            var low = 0
            var high = frames.count - 1
            while low <= high {
                laid.append((frames[low], course))
                if high != low { laid.append((frames[high], course)) }
                low += 1
                high -= 1
            }
        }
        let last = CGFloat(max(laid.count - 1, 1))
        return laid.enumerated().map { index, block in
            Block(frame: block.frame, course: block.course, laidAt: 0.2 + (layingTime - 0.2) * CGFloat(index) / last)
        }
    }

    /// Whether it is a time for penguins to be indoors: at night, and in a blizzard.
    public static func isShelterTime(isNight: Bool, snowfall: CGFloat) -> Bool {
        isNight || PenguinColony.isBlizzard(snowfall: snowfall)
    }

    /// Where along an edge an igloo can stand: the middle of its foot, as near to `wanted` as
    /// there is clear room for it. It needs `room` points that can all be seen, with nothing
    /// else standing in them.
    ///
    /// - Parameter taken: The stretches of the edge something else stands on.
    /// - Returns: Nil if there is no room for it anywhere along the edge.
    public static func site(near wanted: CGFloat, on surface: Surface, avoiding taken: [ClosedRange<CGFloat>] = []) -> CGFloat? {
        var best: CGFloat?
        for stretch in surface.exposed {
            // What is left of this stretch once everything standing in it is taken out.
            var free = [stretch]
            for fence in taken {
                free = free.flatMap { piece -> [ClosedRange<CGFloat>] in
                    guard fence.overlaps(piece) else { return [piece] }
                    var parts: [ClosedRange<CGFloat>] = []
                    if fence.lowerBound > piece.lowerBound { parts.append(piece.lowerBound...fence.lowerBound) }
                    if fence.upperBound < piece.upperBound { parts.append(fence.upperBound...piece.upperBound) }
                    return parts
                }
            }
            for piece in free where piece.upperBound - piece.lowerBound >= room {
                let spot = min(max(wanted, piece.lowerBound + room / 2), piece.upperBound - room / 2)
                if best.map({ abs(spot - wanted) < abs($0 - wanted) }) ?? true { best = spot }
            }
        }
        return best
    }
}
