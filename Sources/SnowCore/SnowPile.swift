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

    /// The most snow the columns in `ranges` can hold between them, in square points.
    public func capacity(in ranges: [Range<Int>]) -> CGFloat {
        var sum: CGFloat = 0
        for range in ranges {
            for index in range.clamped(to: limits.indices) { sum += limits[index] }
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

    /// Puts back snow that was lying here before: so deep in each column, from the left end.
    /// Columns there is no word of keep what they have. Nothing is put back deeper than a
    /// column can ever stand, or less deep than nothing.
    public mutating func restore(heights kept: [CGFloat]) {
        for index in heights.indices where index < kept.count {
            let depth = kept[index]
            guard depth.isFinite else { continue }
            heights[index] = min(max(depth, 0), configuration.maxHeight * 1.5)
        }
    }

    /// Adds a fall of snow to the columns given: so much deeper in each, as far as each has room.
    /// - Returns: How much was added, in square points.
    public mutating func addFall(depth: CGFloat, to columns: Range<Int>, unevenness: (Int) -> CGFloat = { _ in 1 }) -> CGFloat {
        var added: CGFloat = 0
        for index in columns.clamped(to: heights.indices) {
            let room = limits[index] - heights[index]
            guard room > 0 else { continue }
            let more = min(max(depth * unevenness(index), 0), room)
            heights[index] += more
            added += more
        }
        return added * configuration.columnWidth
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
    ///
    /// - Parameter open: The columns snow can lie on at all. An exposed stretch that stops short of
    ///   either end of these stops where another window covers the edge, or where the screen ends.
    ///   The snow carries on out of sight there, so nothing drops off: that end is a wall. Nil
    ///   treats every end of every stretch as open.
    /// - Parameter slope: The steepest the snow stands, if not the pile's own `maxSlope`: wet snow
    ///   stands steeper than dry.
    /// - Parameter edges: How high the snow may stand at the left and the right open end, if not
    ///   the pile's own `edgeHeight`: an overhang beyond an end holds that end up.
    public mutating func relax(
        exposed: [Range<Int>], open: Range<Int>? = nil, passes: Int = 2,
        slope: CGFloat? = nil, edges: (left: CGFloat, right: CGFloat)? = nil
    ) -> Relaxation {
        var result = Relaxation()
        let width = configuration.columnWidth
        let maxStep = (slope ?? configuration.maxSlope) * width
        let edgeHeight = configuration.edgeHeight
        let leftEdge = edges?.left ?? edgeHeight
        let rightEdge = edges?.right ?? edgeHeight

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

                guard leftEdge.isFinite || rightEdge.isFinite else { continue }
                let ends: [(Int, CGFloat)] = range.count == 1
                    ? [(range.lowerBound, 0)]
                    : [(range.lowerBound, -1), (range.upperBound - 1, 1)]
                for (index, direction) in ends {
                    if let open {
                        let atLeftEnd = index <= open.lowerBound
                        let atRightEnd = index >= open.upperBound - 1
                        if direction < 0, !atLeftEnd { continue }
                        if direction > 0, !atRightEnd { continue }
                        if direction == 0, !atLeftEnd, !atRightEnd { continue }
                    }
                    // A stretch one column long has both ends at once, and the lower one decides.
                    let limit = direction < 0 ? leftEdge : (direction > 0 ? rightEdge : min(leftEdge, rightEdge))
                    let excess = heights[index] - limit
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

    /// What a wind blowing along the edge did to the snow on it.
    public struct Drifting: Equatable, Sendable {
        /// Total height that changed columns; near zero means the wind moved nothing.
        public var moved: CGFloat = 0
        /// Snow carried clear of the downwind end of the edge, in square points.
        public var carriedOff: CGFloat = 0
    }

    /// Lets a wind blowing along the edge carry loose snow downwind: each column hands a share
    /// of what stands above the sheltered depth to the next. The upwind end is scoured, and the
    /// snow fetches up wherever it can go no further: against a wall, which is where a stretch
    /// stops short of the end of the edge, or over the open end and away.
    ///
    /// - Parameters:
    ///   - share: The share of each column's loose snow that moves on in this step, from 0 to 1.
    ///   - rightward: Which way the wind blows.
    ///   - sheltered: Snow lower than this, in points, lies out of the wind and stays.
    ///   - exposed: The stretches that can be seen; each is one unbroken stretch of edge.
    ///   - open: The columns snow can lie on at all, as for `relax`.
    ///   - headroom: How far above its usual limit a column can be filled by snow blown into it,
    ///     as a share of that limit. A drift against a wall stands deeper than snow that fell there.
    public mutating func drift(
        share: CGFloat, rightward: Bool, sheltered: CGFloat, exposed: [Range<Int>], open: Range<Int>? = nil,
        headroom: CGFloat = 1.3
    ) -> Drifting {
        var result = Drifting()
        let share = min(max(share, 0), 1)
        guard share > 0 else { return result }
        let width = configuration.columnWidth

        for range in exposed {
            let range = range.clamped(to: heights.indices)
            guard !range.isEmpty else { continue }
            // Downwind end first, so that snow moves on by one column in a step and no further.
            let order = rightward ? Array(range.reversed()) : Array(range)
            let last = rightward ? range.upperBound - 1 : range.lowerBound
            for index in order {
                let loose = heights[index] - sheltered
                guard loose > 0.01 else { continue }
                var amount = loose * share
                if index == last {
                    // Over the end, if there is nothing there to stop it.
                    let isOpen = open.map { rightward ? index >= $0.upperBound - 1 : index <= $0.lowerBound } ?? true
                    guard isOpen else { continue }
                    heights[index] -= amount
                    result.moved += amount
                    result.carriedOff += amount * width
                } else {
                    let next = rightward ? index + 1 : index - 1
                    amount = min(amount, max(limits[next] * headroom - heights[next], 0))
                    guard amount > 0.001 else { continue }
                    heights[index] -= amount
                    heights[next] += amount
                    result.moved += amount
                }
            }
        }
        return result
    }

    /// Removes a share of the snow in `ranges` and returns it as clumps of roughly `clumpArea` each.
    public mutating func shed(fraction: CGFloat, in ranges: [Range<Int>]? = nil, clumpArea: CGFloat) -> [Clump] {
        let share = min(max(fraction, 0), 1)
        guard share > 0, clumpArea > 0 else { return [] }
        var crumbler = Crumbler(columnWidth: configuration.columnWidth, clumpArea: clumpArea)
        for range in ranges ?? [heights.indices] {
            for index in range.clamped(to: heights.indices) where heights[index] > 0 {
                let removed = heights[index] * share
                let remaining = share >= 1 ? 0 : heights[index] - removed
                heights[index] = remaining
                crumbler.take(removed, above: remaining, atColumn: index)
            }
        }
        return crumbler.clumps()
    }

    /// How much snow stands higher than `depth` in `ranges`, in square points.
    public func area(above depth: CGFloat, in ranges: [Range<Int>]) -> CGFloat {
        var sum: CGFloat = 0
        for range in ranges {
            for index in range.clamped(to: heights.indices) where heights[index] > depth {
                sum += heights[index] - depth
            }
        }
        return sum * configuration.columnWidth
    }

    /// Takes a share of the snow standing higher than `depth` off the top of the pile, as a wind
    /// that scours the crests does, and returns it as clumps of roughly `clumpArea` each. Snow
    /// lower than `depth` is sheltered and stays.
    public mutating func skim(
        above depth: CGFloat, share: CGFloat, in ranges: [Range<Int>]? = nil, clumpArea: CGFloat
    ) -> [Clump] {
        let share = min(max(share, 0), 1)
        guard share > 0, clumpArea > 0 else { return [] }
        var crumbler = Crumbler(columnWidth: configuration.columnWidth, clumpArea: clumpArea)
        for range in ranges ?? [heights.indices] {
            for index in range.clamped(to: heights.indices) where heights[index] > depth {
                let removed = (heights[index] - depth) * share
                heights[index] -= removed
                crumbler.take(removed, above: heights[index], atColumn: index)
            }
        }
        return crumbler.clumps()
    }

    /// What pressing into the snow did, in square points.
    public struct Press: Equatable, Sendable {
        /// How much snow was under what was pressed in.
        public var pressed: CGFloat = 0
        /// How much of that was squeezed out to the sides and heaped up there.
        public var heaped: CGFloat = 0
        /// How much was squeezed out and found no room: the sides were full, or there were none.
        public var spilled: CGFloat = 0

        public init() {}
    }

    /// The share of snow that is squeezed out to the sides when something is pressed into it.
    /// The rest packs down where it is.
    public static let squeezedShare: CGFloat = 0.55
    /// Of what is squeezed out, the share that goes ahead of something moving along the edge.
    public static let ploughedAhead: CGFloat = 0.72
    /// How many columns either side of a furrow the snow squeezed out of it is heaped over.
    static let heapWidth = 4

    /// Presses something round down into the snow, as a finger does, and leaves the mark of it.
    ///
    /// The snow under it is lowered to its shape. Part of that packs down; the rest is squeezed
    /// out and heaped up either side, more of it ahead if the thing is moving along.
    ///
    /// - Parameters:
    ///   - x: Where its middle is along the edge, relative to column 0.
    ///   - bottom: How high its lowest point is above the edge. Nothing is pressed below the edge.
    ///   - radius: Its radius, in points.
    ///   - push: Which way it is moving along the edge: below zero to the left, above to the right,
    ///     zero for straight down.
    ///   - columns: The columns it can touch and heap snow on; defaults to all.
    @discardableResult
    public mutating func press(
        atLocalX x: CGFloat, bottom: CGFloat, radius: CGFloat, push: CGFloat = 0, within columns: Range<Int>? = nil
    ) -> Press {
        let allowed = (columns ?? heights.indices).clamped(to: heights.indices)
        var result = Press()
        guard !allowed.isEmpty, radius > 0, x.isFinite, bottom.isFinite else { return result }
        let width = configuration.columnWidth
        let first = max(Int(((x - radius) / width).rounded(.down)), allowed.lowerBound)
        let last = min(Int(((x + radius) / width).rounded(.up)), allowed.upperBound - 1)
        guard first <= last else { return result }

        var lowered: CGFloat = 0
        var touched: Range<Int>?
        for index in first...last {
            let off = (CGFloat(index) + 0.5) * width - x
            guard abs(off) < radius else { continue }
            // The underside of a disc: lowest in the middle, rising to the sides.
            let floor = max(bottom + radius - (radius * radius - off * off).squareRoot(), 0)
            guard heights[index] > floor else { continue }
            lowered += heights[index] - floor
            heights[index] = floor
            touched = (touched?.lowerBound ?? index)..<(index + 1)
        }
        guard let touched, lowered > 0 else { return result }
        result.pressed = lowered * width

        // What is squeezed out goes to the columns just beyond the mark, most to the nearest.
        let squeezed = lowered * Self.squeezedShare
        let ahead = push == 0 ? 0.5 : Self.ploughedAhead
        let weights = (0..<Self.heapWidth).map { CGFloat(Self.heapWidth - $0) }
        let weightSum = weights.reduce(0, +)
        for (side, share) in [(1, push >= 0 ? ahead : 1 - ahead), (-1, push >= 0 ? 1 - ahead : ahead)] {
            let edge = side > 0 ? touched.upperBound : touched.lowerBound - 1
            for (step, weight) in weights.enumerated() {
                let index = edge + side * step
                let amount = squeezed * share * weight / weightSum
                guard allowed.contains(index) else {
                    result.spilled += amount * width
                    continue
                }
                // A heap stands no higher than the column can hold.
                let room = max(limits[index] - heights[index], 0)
                let taken = min(amount, room)
                heights[index] += taken
                result.heaped += taken * width
                result.spilled += (amount - taken) * width
            }
        }
        return result
    }

    /// Melts the snow that is near something warm: most right beside it, none beyond its reach.
    ///
    /// - Parameters:
    ///   - x: Where the middle of the warmth is along the edge, in the pile's own coordinates.
    ///   - above: How high the middle of it is above the edge. It may be below it.
    ///   - radius: How far the warmth reaches, in points.
    ///   - depth: How far snow right at the middle of it goes down, in points.
    /// - Returns: How much went, in square points.
    @discardableResult
    public mutating func warm(atLocalX x: CGFloat, above: CGFloat, radius: CGFloat, depth: CGFloat) -> CGFloat {
        guard radius > 0, depth > 0, x.isFinite, above.isFinite, !heights.isEmpty else { return 0 }
        let width = configuration.columnWidth
        let first = max(Int(((x - radius) / width).rounded(.down)), 0)
        let last = min(Int(((x + radius) / width).rounded(.up)), heights.count - 1)
        guard first <= last else { return 0 }
        var gone: CGFloat = 0
        for index in first...last where heights[index] > 0 {
            let off = (CGFloat(index) + 0.5) * width - x
            // How far the top of the snow here is from the middle of the warmth.
            let share = HeatSource.share(atDistance: hypot(off, heights[index] - above), reach: radius)
            guard share > 0 else { continue }
            let lost = min(heights[index], depth * share)
            heights[index] -= lost
            gone += lost
        }
        return gone * width
    }

    /// Lowers the snow everywhere by `depth` points, as a thaw does. What melts is gone.
    /// - Returns: How much went, in square points.
    @discardableResult
    public mutating func melt(by depth: CGFloat) -> CGFloat {
        guard depth > 0 else { return 0 }
        var gone: CGFloat = 0
        for index in heights.indices where heights[index] > 0 {
            let lowered = max(heights[index] - depth, 0)
            gone += heights[index] - lowered
            heights[index] = lowered
        }
        return gone * configuration.columnWidth
    }

    /// Takes the same share off the depth of the snow everywhere, as water seeping out of slush
    /// does: deep slush loses more than shallow. What goes is gone.
    /// - Returns: How much went, in square points.
    @discardableResult
    public mutating func seep(share: CGFloat) -> CGFloat {
        let share = min(max(share, 0), 1)
        guard share > 0 else { return 0 }
        var gone: CGFloat = 0
        for index in heights.indices where heights[index] > 0 {
            // The last film of it goes all at once: there is no such thing as slush a hair deep.
            let lost = heights[index] < 0.15 ? heights[index] : heights[index] * share
            heights[index] -= lost
            gone += lost
        }
        return gone * configuration.columnWidth
    }

    /// Slides all the snow `columns` columns along the edge, as when the edge is jerked from under
    /// it. Positive is towards higher columns.
    ///
    /// - Parameter ledge: The columns snow can lie on. Snow pushed beyond them has nothing under
    ///   it and comes off. Nil is every column.
    /// - Returns: The snow that came off, as clumps placed where it has got to, which is beyond
    ///   the end it went over.
    public mutating func shift(by columns: Int, keeping ledge: Range<Int>? = nil, clumpArea: CGFloat) -> [Clump] {
        guard columns != 0, clumpArea > 0 else { return [] }
        let kept = (ledge ?? heights.indices).clamped(to: heights.indices)

        var shifted = [CGFloat](repeating: 0, count: heights.count)
        var crumbler = Crumbler(columnWidth: configuration.columnWidth, clumpArea: clumpArea)
        for index in heights.indices where heights[index] > 0 {
            let target = index + columns
            if kept.contains(target) {
                shifted[target] += heights[index]
            } else {
                crumbler.take(heights[index], above: 0, atColumn: target)
            }
        }
        heights = shifted
        return crumbler.clumps()
    }

    /// The same snow on an edge that has changed length, or whose left end has moved. Every column
    /// of snow stays where it is on the screen, and what is left with no edge under it comes off.
    ///
    /// - Parameters:
    ///   - width: The edge's new length.
    ///   - columns: How many columns the snow moves relative to the edge's left end. Positive when
    ///     that end moved left.
    ///   - ledge: The stretch of the new edge snow can lie on, measured from its left end. Nil is all of it.
    ///   - seed: The same seed as before keeps the same uneven top.
    /// - Returns: The new pile, and the snow that came off as clumps placed relative to the new left end.
    public func refitted(
        toWidth width: CGFloat,
        movedBy columns: Int,
        keeping ledge: ClosedRange<CGFloat>? = nil,
        seed: UInt64,
        clumpArea: CGFloat
    ) -> (pile: SnowPile, fallen: [Clump]) {
        var pile = SnowPile(width: width, configuration: configuration, seed: seed)
        let kept = ledge.map { pile.columnRange(forLocalRange: $0) } ?? pile.heights.indices

        var crumbler = Crumbler(columnWidth: configuration.columnWidth, clumpArea: max(clumpArea, 0.01))
        for index in heights.indices where heights[index] > 0 {
            let target = index + columns
            if kept.contains(target) {
                pile.heights[target] += heights[index]
            } else {
                crumbler.take(heights[index], above: 0, atColumn: target)
            }
        }
        return (pile, crumbler.clumps())
    }
}

/// Breaks slabs of snow taken off a pile into clumps of roughly equal size.
private struct Crumbler {
    let columnWidth: CGFloat
    let clumpArea: CGFloat
    private var made: [SnowPile.Clump] = []
    private var carried: CGFloat = 0
    private var last: (column: Int, height: CGFloat)?

    init(columnWidth: CGFloat, clumpArea: CGFloat) {
        self.columnWidth = columnWidth
        self.clumpArea = clumpArea
    }

    /// Takes a slab `removed` points thick that stood from `base` upward on one column. The column
    /// may lie beyond either end of the pile, for snow that has been pushed off.
    mutating func take(_ removed: CGFloat, above base: CGFloat, atColumn column: Int) {
        carried += removed * columnWidth

        // A tall column yields several clumps, stacked through the slab that was removed.
        var emitted = 0
        let expected = max(1, Int(carried / clumpArea))
        while carried >= clumpArea {
            let level = (CGFloat(emitted) + 0.5) / CGFloat(expected)
            made.append(SnowPile.Clump(
                localX: (CGFloat(column) + 0.5) * columnWidth,
                height: base + removed * min(level, 1),
                area: clumpArea
            ))
            carried -= clumpArea
            emitted += 1
        }
        last = (column, base + removed * 0.5)
    }

    /// Everything taken so far, with what was left over added to the last clump or made into one more.
    func clumps() -> [SnowPile.Clump] {
        var result = made
        if let last, carried > 0.01 {
            if let final = result.indices.last, carried < clumpArea * 0.25 {
                result[final].area += carried
            } else {
                result.append(SnowPile.Clump(
                    localX: (CGFloat(last.column) + 0.5) * columnWidth, height: last.height, area: carried
                ))
            }
        }
        return result
    }
}
