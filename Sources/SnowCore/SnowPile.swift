import CoreGraphics
import Foundation

/// Snow resting on one surface, stored as a row of column heights.
///
/// Column 0 starts at the surface's `originX`. Heights are measured upward from
/// the surface edge. All amounts of snow are areas in square points, so snow is
/// conserved as it moves between flakes, piles and falling clumps.
public struct SnowPile: Equatable, Sendable {
    public struct Configuration: Equatable, Sendable {
        public var columnWidth: CGFloat
        /// Columns stop accepting snow at this height.
        public var maxHeight: CGFloat
        /// How much the limit varies along the edge, as a share of `maxHeight` (0 gives a flat top).
        /// A full pile then ends in soft drifts rather than a ruler-straight line.
        public var unevenness: CGFloat
        /// Steepest stable slope (rise over run). Steeper snow slides downhill.
        public var maxSlope: CGFloat
        /// Tallest a column may stand at an open end of the edge before snow drops off it.
        /// `.infinity` makes the ends walls (used for the screen bottom).
        public var edgeHeight: CGFloat

        public init(
            columnWidth: CGFloat = 4,
            maxHeight: CGFloat = 28,
            unevenness: CGFloat = 0.35,
            maxSlope: CGFloat = 0.6,
            edgeHeight: CGFloat = 2.5
        ) {
            self.columnWidth = columnWidth
            self.maxHeight = maxHeight
            self.unevenness = unevenness
            self.maxSlope = maxSlope
            self.edgeHeight = edgeHeight
        }
    }

    /// Snow that slid off an open end of the edge.
    public struct Spill: Equatable, Sendable {
        public var column: Int
        public var area: CGFloat
        /// Height above the edge the snow left from.
        public var height: CGFloat
        /// -1 off the left end, +1 off the right end.
        public var direction: CGFloat
    }

    /// A lump of snow removed from the pile, ready to become a falling particle.
    public struct Clump: Equatable, Sendable {
        /// Horizontal position relative to column 0.
        public var localX: CGFloat
        /// Height above the edge.
        public var height: CGFloat
        public var area: CGFloat
    }

    public struct Relaxation: Equatable, Sendable {
        public var spills: [Spill] = []
        /// Total height that changed hands; near zero means the pile has settled.
        public var moved: CGFloat = 0
    }

    public let configuration: Configuration
    public private(set) var heights: [CGFloat]
    /// The most snow each column accepts; between `maxHeight * (1 - unevenness)` and `maxHeight`.
    public let limits: [CGFloat]

    /// - Parameter seed: Picks where the high and low spots of a full pile fall.
    public init(width: CGFloat, configuration: Configuration = Configuration(), seed: UInt64 = 0) {
        self.configuration = configuration
        let count = max(1, Int((max(width, 0) / configuration.columnWidth).rounded(.up)))
        heights = Array(repeating: 0, count: count)
        limits = Self.makeLimits(count: count, configuration: configuration, seed: seed)
    }

    private static func makeLimits(count: Int, configuration: Configuration, seed: UInt64) -> [CGFloat] {
        let unevenness = min(max(configuration.unevenness, 0), 1)
        guard unevenness > 0 else { return Array(repeating: configuration.maxHeight, count: count) }

        var generator = SeededGenerator(seed: seed)
        let phases = (0..<3).map { _ in CGFloat.random(in: 0...(2 * .pi), using: &generator) }
        return (0..<count).map { index in
            let x = CGFloat(index) * configuration.columnWidth
            // Three overlapping waves of different lengths; together they stay within 0...1.
            let wave = 0.5
                + 0.25 * sin(x / 37 + phases[0])
                + 0.15 * sin(x / 93 + phases[1])
                + 0.10 * sin(x / 17 + phases[2])
            return configuration.maxHeight * (1 - unevenness * wave)
        }
    }

    public var columnCount: Int { heights.count }

    public var totalArea: CGFloat {
        heights.reduce(0, +) * configuration.columnWidth
    }

    public var isEmpty: Bool { totalArea < 0.01 }

    public func area(in ranges: [Range<Int>]) -> CGFloat {
        var sum: CGFloat = 0
        for range in ranges {
            for index in range.clamped(to: heights.indices) { sum += heights[index] }
        }
        return sum * configuration.columnWidth
    }

    /// Columns that lie entirely inside a stretch of the edge given relative to column 0.
    public func columnRange(forLocalRange range: ClosedRange<CGFloat>) -> Range<Int> {
        let width = configuration.columnWidth
        let lower = min(heights.count, max(0, Int((range.lowerBound / width).rounded(.up))))
        let upper = min(heights.count, max(0, Int((range.upperBound / width).rounded(.down))))
        return lower < upper ? lower..<upper : lower..<lower
    }

    /// Height of the snow at a point along the edge, interpolated between column centres.
    public func height(atLocalX x: CGFloat) -> CGFloat {
        guard x.isFinite else { return 0 }
        let position = x / configuration.columnWidth - 0.5
        let lower = position.rounded(.down)
        let fraction = position - lower
        let last = heights.count - 1
        let a = heights[min(max(Int(lower), 0), last)]
        let b = heights[min(max(Int(lower) + 1, 0), last)]
        return a + (b - a) * fraction
    }

    private static let kernel: [CGFloat] = [1, 4, 6, 4, 1]

    /// Adds snow around `x`, spread over a few columns so the surface stays smooth.
    ///
    /// - Parameter columns: Columns the snow may go into (an exposed stretch); defaults to all.
    /// - Returns: `false` if the column is full, in which case nothing is added.
    public mutating func deposit(area: CGFloat, atLocalX x: CGFloat, within columns: Range<Int>? = nil) -> Bool {
        let allowed = (columns ?? heights.indices).clamped(to: heights.indices)
        guard !allowed.isEmpty, area > 0, x.isFinite else { return false }

        let raw = Int((x / configuration.columnWidth).rounded(.down))
        let center = min(max(raw, allowed.lowerBound), allowed.upperBound - 1)
        guard heights[center] < limits[center] else { return false }

        var weightSum: CGFloat = 0
        for (offset, weight) in Self.kernel.enumerated() where allowed.contains(center + offset - 2) {
            weightSum += weight
        }
        let heightPerWeight = area / configuration.columnWidth / weightSum
        for (offset, weight) in Self.kernel.enumerated() {
            let index = center + offset - 2
            guard allowed.contains(index) else { continue }
            // Snow that slid in from a neighbour may already stand above the limit; never lower it.
            heights[index] = max(heights[index], min(heights[index] + heightPerWeight * weight, limits[index]))
        }
        return true
    }

    /// Lets over-steep snow slide downhill and drop off open ends.
    ///
    /// Only columns inside `exposed` take part; each range is one unbroken stretch of edge.
    public mutating func relax(exposed: [Range<Int>], passes: Int = 2) -> Relaxation {
        var result = Relaxation()
        let width = configuration.columnWidth
        let maxStep = configuration.maxSlope * width
        let edgeHeight = configuration.edgeHeight

        for pass in 0..<passes {
            for range in exposed {
                let range = range.clamped(to: heights.indices)
                guard !range.isEmpty else { continue }

                // Alternate sweep direction so snow does not drift one way.
                let pairs = range.lowerBound..<(range.upperBound - 1)
                if pass % 2 == 0 {
                    for index in pairs { settle(index, maxStep: maxStep, moved: &result.moved) }
                } else {
                    for index in pairs.reversed() { settle(index, maxStep: maxStep, moved: &result.moved) }
                }

                guard edgeHeight.isFinite else { continue }
                let ends: [(Int, CGFloat)] = range.count == 1
                    ? [(range.lowerBound, 0)]
                    : [(range.lowerBound, -1), (range.upperBound - 1, 1)]
                for (index, direction) in ends {
                    let excess = heights[index] - edgeHeight
                    guard excess > 0.01 else { continue }
                    let amount = excess * 0.5
                    heights[index] -= amount
                    result.moved += amount
                    result.spills.append(Spill(
                        column: index,
                        area: amount * width,
                        height: heights[index],
                        direction: direction
                    ))
                }
            }
        }
        return result
    }

    private mutating func settle(_ index: Int, maxStep: CGFloat, moved: inout CGFloat) {
        let difference = heights[index] - heights[index + 1]
        let excess = abs(difference) - maxStep
        guard excess > 0.01 else { return }
        let amount = excess * 0.4
        if difference > 0 {
            heights[index] -= amount
            heights[index + 1] += amount
        } else {
            heights[index] += amount
            heights[index + 1] -= amount
        }
        moved += amount
    }

    /// Removes a share of the snow in `ranges` and returns it as clumps of roughly `clumpArea` each.
    public mutating func shed(fraction: CGFloat, in ranges: [Range<Int>]? = nil, clumpArea: CGFloat) -> [Clump] {
        let share = min(max(fraction, 0), 1)
        guard share > 0, clumpArea > 0 else { return [] }
        let width = configuration.columnWidth

        var clumps: [Clump] = []
        var carried: CGFloat = 0
        var last: (index: Int, height: CGFloat)?

        for range in ranges ?? [heights.indices] {
            for index in range.clamped(to: heights.indices) where heights[index] > 0 {
                let removed = heights[index] * share
                let remaining = share >= 1 ? 0 : heights[index] - removed
                heights[index] = remaining
                carried += removed * width

                // A tall column yields several clumps, stacked through the slab that was removed.
                var emitted = 0
                let expected = max(1, Int(carried / clumpArea))
                while carried >= clumpArea {
                    let level = (CGFloat(emitted) + 0.5) / CGFloat(expected)
                    clumps.append(Clump(
                        localX: (CGFloat(index) + 0.5) * width,
                        height: remaining + removed * min(level, 1),
                        area: clumpArea
                    ))
                    carried -= clumpArea
                    emitted += 1
                }
                last = (index, remaining + removed * 0.5)
            }
        }

        if let last, carried > 0.01 {
            if let final = clumps.indices.last, carried < clumpArea * 0.25 {
                clumps[final].area += carried
            } else {
                clumps.append(Clump(localX: (CGFloat(last.index) + 0.5) * width, height: last.height, area: carried))
            }
        }
        return clumps
    }
}
