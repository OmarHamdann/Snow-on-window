import CoreGraphics
import Foundation

/// Frost creeping out of one corner of a screen: a handful of stems fanning out from the corner,
/// each feathered with branches, and the longer branches with twigs.
///
/// The pattern is worked out once from a seed. It is drawn with its corner at the origin, growing
/// into positive x and y; whoever draws it turns it to face the corner it belongs in. Every
/// stroke knows how far from the corner it starts, which is the order frost grows in.
public struct FrostPattern: Equatable, Sendable {
    public struct Stroke: Equatable, Sendable {
        public var points: [CGPoint]
        /// How far from the corner it starts, in points.
        public var reach: CGFloat
        /// 0 for a stem, 1 for a branch off a stem, 2 for a twig off a branch.
        public var order: Int

        public var length: CGFloat {
            zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
        }
    }

    /// How far the frost reaches along each edge from the corner when full grown.
    public let extent: CGSize
    /// Every stroke, nearest the corner first.
    public let strokes: [Stroke]

    public init(extent: CGSize, seed: UInt64) {
        self.extent = extent
        var generator = SeededGenerator(seed: seed)
        var made: [Stroke] = []

        /// How far from the corner the frost reaches in a given direction: a quarter of an oval.
        func limit(at angle: CGFloat) -> CGFloat {
            let across = cos(angle) / max(extent.width, 1)
            let up = sin(angle) / max(extent.height, 1)
            return 1 / max((across * across + up * up).squareRoot(), 0.0001)
        }
        func isInside(_ point: CGPoint) -> Bool {
            guard point.x >= 0, point.y >= 0 else { return false }
            let across = point.x / max(extent.width, 1)
            let up = point.y / max(extent.height, 1)
            return across * across + up * up <= 1
        }

        /// A line that sets off from `start` along `heading` and wanders a little as it goes.
        func line(
            from start: CGPoint, heading: CGFloat, length: CGFloat, step: CGFloat, wander: CGFloat, bend: CGFloat
        ) -> [CGPoint] {
            var points = [start]
            var point = start
            var angle = heading
            var travelled: CGFloat = 0
            while travelled < length {
                angle += bend + .random(in: -wander...wander, using: &generator)
                let stride = min(step, length - travelled)
                point = CGPoint(x: point.x + cos(angle) * stride, y: point.y + sin(angle) * stride)
                guard isInside(point) else { break }
                points.append(point)
                travelled += stride
            }
            return points
        }

        /// The heading of a line at each of its points.
        func headings(of points: [CGPoint]) -> [CGFloat] {
            points.indices.map { index in
                let a = points[max(index - 1, 0)]
                let b = points[min(index + 1, points.count - 1)]
                return atan2(b.y - a.y, b.x - a.x)
            }
        }

        let stems = Int.random(in: 5...7, using: &generator)
        for stem in 0..<stems {
            let spread = CGFloat(stem) / CGFloat(max(stems - 1, 1))
            let angle = (0.09 + 1.39 * spread) + .random(in: -0.07...0.07, using: &generator)
            let reach = limit(at: angle) * .random(in: 0.72...1, using: &generator)
            let spine = line(from: .zero, heading: angle, length: reach, step: 6, wander: 0.05, bend: 0)
            guard spine.count > 2 else { continue }
            made.append(Stroke(points: spine, reach: 0, order: 0))

            // Branches leave the stem on alternate sides, shorter the further out they start.
            let directions = headings(of: spine)
            var side: CGFloat = Bool.random(using: &generator) ? 1 : -1
            var index = 2
            while index < spine.count - 1 {
                let root = spine[index]
                let out = hypot(root.x, root.y)
                let left = max(reach - out, 0)
                let length = min(left * .random(in: 0.24...0.42, using: &generator), 44)
                if length > 5 {
                    let heading = directions[index] + side * .random(in: 0.75...1.0, using: &generator)
                    // Each curls back a little towards the way its stem is going.
                    let branch = line(from: root, heading: heading, length: length, step: 4, wander: 0.04, bend: -side * 0.035)
                    if branch.count > 1 {
                        made.append(Stroke(points: branch, reach: out, order: 1))
                        if length > 15 {
                            let turns = headings(of: branch)
                            var twigSide = side
                            var at = 1
                            while at < branch.count - 1 {
                                let twigRoot = branch[at]
                                let twigLength = min((length - CGFloat(at) * 4) * 0.38, 11)
                                if twigLength > 3 {
                                    let twig = line(
                                        from: twigRoot, heading: turns[at] + twigSide * 0.85,
                                        length: twigLength, step: 3, wander: 0.03, bend: 0
                                    )
                                    if twig.count > 1 {
                                        made.append(Stroke(points: twig, reach: hypot(twigRoot.x, twigRoot.y), order: 2))
                                    }
                                }
                                twigSide = -twigSide
                                at += Int.random(in: 1...2, using: &generator)
                            }
                        }
                    }
                }
                side = -side
                index += Int.random(in: 1...2, using: &generator)
            }
        }

        strokes = made.sorted { $0.reach < $1.reach }
    }

    /// The furthest from the corner any stroke starts.
    public var furthestReach: CGFloat { strokes.last?.reach ?? 0 }

    /// The strokes sorted into `count` bands by how far from the corner they start, nearest first.
    /// Frost that has grown part of the way shows the nearer bands and not yet the further ones.
    ///
    /// A stem runs the whole way out from the corner, so it is cut into the pieces that lie in
    /// each band; branches and twigs are short, and each goes whole into the band it starts in.
    public func bands(_ count: Int) -> [[Stroke]] {
        let count = max(count, 1)
        var result = [[Stroke]](repeating: [], count: count)
        let furthest = max(furthestReach, 1)
        func band(at reach: CGFloat) -> Int {
            min(max(Int(reach / furthest * CGFloat(count)), 0), count - 1)
        }
        for stroke in strokes {
            guard stroke.order == 0, stroke.points.count > 2 else {
                result[band(at: stroke.reach)].append(stroke)
                continue
            }
            var piece = [stroke.points[0]]
            var current = band(at: 0)
            for index in 1..<stroke.points.count {
                let start = stroke.points[index - 1]
                let reach = hypot(start.x, start.y)
                let next = band(at: reach)
                if next != current, piece.count > 1 {
                    result[current].append(Stroke(points: piece, reach: hypot(piece[0].x, piece[0].y), order: 0))
                    piece = [start]
                }
                current = next
                piece.append(stroke.points[index])
            }
            if piece.count > 1 {
                result[current].append(Stroke(points: piece, reach: hypot(piece[0].x, piece[0].y), order: 0))
            }
        }
        return result
    }
}

/// How much frost a snowfall lays on the glass.
public enum Frost {
    /// How much of the full pattern a snowfall of this strength grows, from 0 to 1. Ordinary snow
    /// leaves the glass clear; it takes a heavy fall to frost it, and a blizzard to frost it right over.
    public static func cover(forIntensity intensity: Double) -> CGFloat {
        CGFloat(min(max((intensity - 1.15) / 0.6, 0), 1))
    }

    /// Moves `cover` towards `target` over `dt` seconds. Frost forms slowly and goes faster.
    /// - Parameter thawing: It has turned mild, and the frost goes quickly.
    public static func advance(_ cover: CGFloat, towards target: CGFloat, by dt: CGFloat, thawing: Bool = false) -> CGFloat {
        guard dt > 0 else { return cover }
        if target > cover {
            return min(target, cover + dt / 80)
        }
        return max(target, cover - dt / (thawing ? 12 : 40))
    }
}
