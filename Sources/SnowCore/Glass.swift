import CoreGraphics
import Foundation

/// What the weather does to the glass of the screen itself: drops land on it, sit there and
/// run down, and in damp weather it mists over.
public struct GlassWeather: Equatable, Sendable {
    /// How many drops sit on the glass at once, for each million square points of it.
    public var beads: Double
    /// How many drops start to run down it each second, for each thousand points of its width.
    public var runs: Double
    /// How far the glass mists over, from 0 (clear) to 1.
    public var mist: Double

    public init(beads: Double = 0, runs: Double = 0, mist: Double = 0) {
        self.beads = max(beads, 0)
        self.runs = max(runs, 0)
        self.mist = min(max(mist, 0), 1)
    }

    /// Dry, clear glass.
    public static let none = GlassWeather()

    public var isNone: Bool { !isWet && mist <= 0 }
    /// Whether there is water on the glass at all, as apart from mist.
    public var isWet: Bool { beads > 0 || runs > 0 }
}

/// The rules for water and mist on the glass. Nothing here draws anything.
public enum Glass {
    /// What a kind of weather does to the glass. Rain wets it most; fog mists it over; dry
    /// weather, and weather too cold for water, leaves it alone.
    public static func weather(for kind: EffectKind, intensity: Double) -> GlassWeather {
        let range = Settings.intensityRange
        let amount = min(max(intensity, range.lowerBound), range.upperBound)
        switch kind {
        case .rain:
            return GlassWeather(beads: 10 + 12 * amount, runs: 0.15 + 0.22 * amount, mist: 0.5)
        case .sleet:
            return GlassWeather(beads: 7 + 6 * amount, runs: 0.12 + 0.16 * amount, mist: 0.65)
        case .hail:
            return GlassWeather(beads: 6 + 5 * amount, runs: 0.1 + 0.12 * amount, mist: 0.4)
        case .fog:
            // Nothing falls, but the damp gathers into a drop now and then.
            return GlassWeather(beads: 5, runs: 0.05, mist: min(0.8 + 0.1 * amount, 1))
        case .snow:
            // Too cold for water. The cold mists the glass over a little all the same.
            return GlassWeather(mist: 0.35)
        case .leaves, .sakura, .fireflies, .meteors, .cloudy, .aurora, .clear, .sandstorm:
            return .none
        }
    }

    // MARK: Drops that sit

    /// How big a drop sitting on the glass is across, in points.
    public static let beadSize: ClosedRange<CGFloat> = 3.5...8
    /// How long one sits before it has dried away, in seconds.
    public static let beadLife: ClosedRange<Double> = 9...26
    /// There are never more than this many on one screen.
    public static let mostBeads = 60

    /// How many drops sit at once on glass of a size.
    public static func beadCount(for weather: GlassWeather, size: CGSize) -> Int {
        guard weather.beads > 0, size.width > 0, size.height > 0 else { return 0 }
        let wanted = weather.beads * Double(size.width * size.height) / 1_000_000
        return min(max(Int(wanted.rounded()), 1), mostBeads)
    }

    /// Seconds from one drop starting to run to the next, on glass `width` points wide. Nil
    /// when none run.
    public static func runInterval(for weather: GlassWeather, width: CGFloat) -> Double? {
        guard weather.runs > 0, width > 0 else { return nil }
        return 1 / (weather.runs * Double(width) / 1000)
    }

    // MARK: Mist

    /// The most mist there ever is, as how opaque it is drawn. It is never much: what is
    /// behind the glass can always be read.
    public static let fullMist: Double = 0.2
    /// Seconds clear glass would take to mist right over. Weather that mists it less gets
    /// there sooner, and a wiped patch mists over again at the same pace.
    public static let mistingTime: Double = 40
    /// Seconds glass misted right over takes to clear, once nothing keeps it misted. A breath
    /// goes at this pace.
    public static let clearingTime: Double = 30
    /// The pointer wipes the glass clear within this many points of where it goes, and the
    /// mist thins out over `wipeFeather` points beyond.
    public static let wipeRadius: CGFloat = 11
    public static let wipeFeather: CGFloat = 10
    /// The size of a cell of the mist, in points. Small enough that the soft edge of a wiped
    /// stroke is a few cells wide and shows no steps.
    public static let mistCell: CGFloat = 3
    /// How far a breath on the glass reaches, in points, the share of that it mists fully,
    /// and the seconds it takes to spread that far.
    public static let breathRadius: CGFloat = 170
    public static let breathCore: CGFloat = 0.45
    public static let breathTime: Double = 0.7

    /// How much mist the weather asks for, as a cell of the glass holds it: out of 255.
    public static func mistLevel(for weather: GlassWeather) -> UInt8 {
        UInt8((weather.mist * 255).rounded())
    }

    // MARK: Drops that run

    /// How long the trail a running drop leaves takes to dry behind it, in seconds.
    public static let trailLife: ClosedRange<Double> = 2.2...4

    /// A drop running down the glass: where it goes, and when it gets there.
    public struct Run: Equatable, Sendable {
        /// The points it passes, from where it starts, downward. Where it hangs for a moment
        /// the same point comes twice.
        public var points: [CGPoint]
        /// When it reaches each, in seconds after it starts.
        public var times: [Double]
        /// How big the drop is across when it sets off, in points.
        public var size: CGFloat

        public var duration: Double { times.last ?? 0 }

        /// How far it goes in all, in points.
        public var length: CGFloat {
            zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
        }

        /// How far along its whole way it has come at each point, from 0 to 1.
        public var progress: [Double] {
            var travelled: [CGFloat] = [0]
            for (from, to) in zip(points, points.dropFirst()) {
                travelled.append((travelled.last ?? 0) + hypot(to.x - from.x, to.y - from.y))
            }
            let whole = travelled.last ?? 0
            guard whole > 0 else { return travelled.map { _ in 0 } }
            return travelled.map { Double($0 / whole) }
        }

        /// When it first comes within a distance of a point, in seconds after it starts, or
        /// nil if it never does. This is how it is known which drops lie in its way.
        public func time(passing point: CGPoint, within distance: CGFloat) -> Double? {
            guard let first = points.first else { return nil }
            if hypot(point.x - first.x, point.y - first.y) <= distance { return 0 }
            for index in points.indices.dropFirst() {
                let from = points[index - 1]
                let to = points[index]
                let dx = to.x - from.x
                let dy = to.y - from.y
                let lengthSquared = dx * dx + dy * dy
                guard lengthSquared > 0 else { continue }
                let along = min(max(((point.x - from.x) * dx + (point.y - from.y) * dy) / lengthSquared, 0), 1)
                guard hypot(point.x - (from.x + along * dx), point.y - (from.y + along * dy)) <= distance else { continue }
                return times[index - 1] + (times[index] - times[index - 1]) * Double(along)
            }
            return nil
        }

        /// Where it is `time` seconds after it starts.
        public func position(at time: Double) -> CGPoint {
            guard let first = points.first else { return .zero }
            guard time > 0, points.count > 1 else { return first }
            for index in 1..<points.count where time < times[index] {
                let span = times[index] - times[index - 1]
                let share = span > 0 ? CGFloat((time - times[index - 1]) / span) : 1
                let from = points[index - 1]
                let to = points[index]
                return CGPoint(x: from.x + (to.x - from.x) * share, y: from.y + (to.y - from.y) * share)
            }
            return points[points.count - 1]
        }
    }

    /// The way one drop runs down the glass. It goes in fits and starts, wanders a little from
    /// side to side, slows as it leaves its water behind it, and stops when it has none left
    /// or reaches the bottom of the glass.
    /// - Parameters:
    ///   - start: Where it sets off, in points from the bottom left of the glass.
    ///   - size: How big it is across. A bigger drop gets further.
    ///   - floor: The bottom of the glass.
    public static func run<G: RandomNumberGenerator>(
        from start: CGPoint, size: CGFloat, floor: CGFloat, using generator: inout G
    ) -> Run {
        let weight = max(size, 1) / 7
        let reach = CGFloat.random(in: 150...460, using: &generator) * weight
        let bottom = max(start.y - reach, floor)
        var points = [start]
        var times = [0.0]
        var point = start
        var sideways: CGFloat = 0
        var time = 0.0
        let whole = max(start.y - bottom, 1)

        while point.y > bottom + 0.5 {
            // It hangs for a moment where it is, as often as not.
            if Double.random(in: 0..<1, using: &generator) < 0.24 {
                time += .random(in: 0.12...0.8, using: &generator)
                points.append(point)
                times.append(time)
            }
            let step = min(CGFloat.random(in: 9...20, using: &generator), point.y - bottom)
            // It wanders a little from side to side, and never turns back up.
            sideways = sideways * 0.55 + .random(in: -2.6...2.6, using: &generator)
            point = CGPoint(x: point.x + sideways, y: point.y - step)
            // Slower as it runs out of water.
            let done = Double((start.y - point.y) / whole)
            let speed = Double(CGFloat.random(in: 110...300, using: &generator) * weight) * (1 - 0.55 * done)
            time += Double(hypot(sideways, step)) / max(speed, 20)
            points.append(point)
            times.append(time)
        }
        return Run(points: points, times: times, size: size)
    }
}

/// The mist on the glass, as a grid of cells with so much mist in each. Weather mists the
/// whole of it over, slowly; a breath mists a patch of it at once; the pointer wipes it away;
/// and left alone it goes back to what the weather makes of it.
public struct MistField: Equatable, Sendable {
    /// Some of the cells: a block of columns and rows.
    public struct Box: Equatable, Sendable {
        public var columns: ClosedRange<Int>
        public var rows: ClosedRange<Int>

        public init(columns: ClosedRange<Int>, rows: ClosedRange<Int>) {
            self.columns = columns
            self.rows = rows
        }

        /// The smallest box that holds this one and one more cell.
        public func including(column: Int, row: Int) -> Box {
            Box(
                columns: min(columns.lowerBound, column)...max(columns.upperBound, column),
                rows: min(rows.lowerBound, row)...max(rows.upperBound, row)
            )
        }

        /// The smallest box that holds both.
        public func union(_ other: Box) -> Box {
            Box(
                columns: min(columns.lowerBound, other.columns.lowerBound)...max(columns.upperBound, other.columns.upperBound),
                rows: min(rows.lowerBound, other.rows.lowerBound)...max(rows.upperBound, other.rows.upperBound)
            )
        }
    }

    /// The size of the glass, in points.
    public let size: CGSize
    /// The size of a cell, in points.
    public let cell: CGFloat
    public let columns: Int
    public let rows: Int
    /// How much mist there is in each cell, from 0 (clear glass) to 255 (as misted as glass
    /// gets). Row by row from the top of the glass, as a picture is stored.
    public private(set) var cover: [UInt8]
    /// While there is the same amount of mist everywhere, that amount.
    public private(set) var even: UInt8?

    /// Clear glass.
    public init(size: CGSize, cell: CGFloat = 4) {
        self.size = size
        self.cell = max(cell, 1)
        columns = max(1, Int((max(size.width, 0) / self.cell).rounded(.up)))
        rows = max(1, Int((max(size.height, 0) / self.cell).rounded(.up)))
        cover = Array(repeating: 0, count: columns * rows)
        even = 0
    }

    /// Whether there is no mist anywhere on it.
    public var isClear: Bool { even == 0 }

    /// Puts the same amount of mist everywhere, at once.
    public mutating func fill(_ amount: UInt8) {
        guard even != amount else { return }
        cover = Array(repeating: amount, count: columns * rows)
        even = amount
    }

    /// The cells a round patch or a stroke can reach, or nil if it is off the glass altogether.
    private func cells(from: CGPoint, to: CGPoint, reach: CGFloat) -> Box? {
        let firstColumn = max(Int(((min(from.x, to.x) - reach) / cell).rounded(.down)), 0)
        let lastColumn = min(Int(((max(from.x, to.x) + reach) / cell).rounded(.down)), columns - 1)
        // Rows count down from the top of the glass.
        let firstRow = max(Int(((size.height - max(from.y, to.y) - reach) / cell).rounded(.down)), 0)
        let lastRow = min(Int(((size.height - min(from.y, to.y) + reach) / cell).rounded(.down)), rows - 1)
        guard firstColumn <= lastColumn, firstRow <= lastRow else { return nil }
        return Box(columns: firstColumn...lastColumn, rows: firstRow...lastRow)
    }

    /// Wipes the glass along a stroke from one point to another, in points from the bottom
    /// left of the glass. The same point twice is a dab.
    /// - Parameters:
    ///   - radius: The glass is wiped clear within this distance of the stroke.
    ///   - feather: Beyond that the mist thins out over this distance.
    /// - Returns: The cells that changed, or nil if none did.
    @discardableResult
    public mutating func wipe(from: CGPoint, to: CGPoint, radius: CGFloat, feather: CGFloat) -> Box? {
        let feather = max(feather, 0)
        let radius = max(radius, 0)
        let reach = radius + feather
        guard !isClear, let box = cells(from: from, to: to, reach: reach) else { return nil }

        let dx = to.x - from.x
        let dy = to.y - from.y
        let lengthSquared = dx * dx + dy * dy
        var changed: Box?
        for row in box.rows {
            let y = size.height - (CGFloat(row) + 0.5) * cell
            for column in box.columns {
                let x = (CGFloat(column) + 0.5) * cell
                // How far the middle of the cell is from the nearest point of the stroke.
                var along: CGFloat = 0
                if lengthSquared > 0 {
                    along = min(max(((x - from.x) * dx + (y - from.y) * dy) / lengthSquared, 0), 1)
                }
                let distance = hypot(x - (from.x + along * dx), y - (from.y + along * dy))
                guard distance < reach else { continue }
                var left: CGFloat = 0
                if distance > radius, feather > 0 {
                    let share = (distance - radius) / feather
                    // Thinning out smoothly, with no edge to be seen at either end.
                    left = share * share * (3 - 2 * share)
                }
                // No more than that much mist is left there. Going over the same place again
                // takes no more of it, so the edge of a stroke stays soft however slowly it is drawn.
                let index = row * columns + column
                let value = UInt8((left * 255).rounded())
                guard value < cover[index] else { continue }
                cover[index] = value
                changed = changed?.including(column: column, row: row) ?? Box(columns: column...column, rows: row...row)
            }
        }
        if changed != nil { even = nil }
        return changed
    }

    /// Where a stroke bends on its way from one place to the next, given where it came to the
    /// first of them from. The pointer is only seen now and then, and between two sightings a
    /// hand goes on round the curve it was drawing, not straight across it.
    /// - Returns: The point the stretch from `from` to `to` is pulled toward. Half way between
    ///   the two when the stroke was going straight on, or there is no telling where it was going.
    public static func bend(before: CGPoint, from: CGPoint, to: CGPoint) -> CGPoint {
        let heading = CGVector(dx: to.x - before.x, dy: to.y - before.y)
        let span = hypot(heading.dx, heading.dy)
        let stretch = hypot(to.x - from.x, to.y - from.y)
        guard span > 0.001, stretch > 0.001 else {
            return CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2)
        }
        // It leaves `from` the way it was heading there, which is the way from the place
        // before it to the place after. No further out than half the stretch, or a hand that
        // has slowed down would be drawn swinging wide.
        let reach = min(span / 4, stretch / 2)
        return CGPoint(x: from.x + heading.dx / span * reach, y: from.y + heading.dy / span * reach)
    }

    /// Wipes the glass along a stroke that bends: from one point to another, pulled toward a
    /// third on the way, as `bend` gives it.
    /// - Returns: The cells that changed, as the boxes of the short stretches the stroke was
    ///   wiped in. None if nothing changed.
    @discardableResult
    public mutating func wipe(
        from: CGPoint, bendingToward control: CGPoint, to: CGPoint, radius: CGFloat, feather: CGFloat
    ) -> [Box] {
        // In straight stretches short enough to show no corners, and few enough to cost nothing.
        let length = hypot(control.x - from.x, control.y - from.y) + hypot(to.x - control.x, to.y - control.y)
        let pieces = min(max(Int((length / 12).rounded(.up)), 1), 24)
        var changed: [Box] = []
        var last = from
        for piece in 1...pieces {
            let t = CGFloat(piece) / CGFloat(pieces)
            let u = 1 - t
            let next = piece == pieces ? to : CGPoint(
                x: u * u * from.x + 2 * u * t * control.x + t * t * to.x,
                y: u * u * from.y + 2 * u * t * control.y + t * t * to.y
            )
            if let box = wipe(from: last, to: next, radius: radius, feather: feather) { changed.append(box) }
            last = next
        }
        return changed
    }

    /// Mists a round patch of the glass over, as a breath does. Where there is more mist
    /// already, it stays.
    /// - Parameters:
    ///   - radius: How far out the breath reaches.
    ///   - core: The share of that within which the glass is misted fully; from there it
    ///     thins out to nothing at the edge.
    ///   - strength: How much mist a full breath leaves, out of 255.
    /// - Returns: The cells that changed, or nil if none did.
    @discardableResult
    public mutating func breathe(at point: CGPoint, radius: CGFloat, core: CGFloat = 0.5, strength: UInt8 = 255) -> Box? {
        guard radius > 0, strength > 0, let box = cells(from: point, to: point, reach: radius) else { return nil }
        let inner = radius * min(max(core, 0), 1)
        var changed: Box?
        for row in box.rows {
            let y = size.height - (CGFloat(row) + 0.5) * cell
            for column in box.columns {
                let x = (CGFloat(column) + 0.5) * cell
                let distance = hypot(x - point.x, y - point.y)
                guard distance < radius else { continue }
                var share: CGFloat = 1
                if distance > inner {
                    let out = (distance - inner) / (radius - inner)
                    share = 1 - out * out * (3 - 2 * out)
                }
                let value = UInt8((share * CGFloat(strength)).rounded())
                let index = row * columns + column
                guard value > cover[index] else { continue }
                cover[index] = value
                changed = changed?.including(column: column, row: row) ?? Box(columns: column...column, rows: row...row)
            }
        }
        if changed != nil { even = nil }
        return changed
    }

    /// The glass goes a step back toward what the weather makes of it: every cell with less
    /// mist than `level` gains up to `rise`, and every cell with more loses up to `fall`.
    /// - Returns: The smallest box that holds every cell that changed, or nil if none did.
    @discardableResult
    public mutating func settle(toward level: UInt8, rise: Int, fall: Int) -> Box? {
        // The whole glass as one block.
        let changed = settle(toward: level, rise: rise, fall: fall, blocks: max(columns, rows))
        guard var box = changed.first else { return nil }
        for other in changed.dropFirst() { box = box.union(other) }
        return box
    }

    /// The same step, saying what changed block by block. The glass is taken in square blocks
    /// of `side` cells, counted from its top left corner. Where only wiped strokes are misting
    /// over again, the blocks they run through are far less of the glass than one box round
    /// all of them would be.
    /// - Returns: For each block in which a cell changed, the smallest box that holds the
    ///   cells of that block that did. Empty if none did. While the glass is misted alike all
    ///   over it changes all together, and that is reported as one box: the whole of it.
    @discardableResult
    public mutating func settle(toward level: UInt8, rise: Int, fall: Int, blocks side: Int) -> [Box] {
        guard even != level else { return [] }
        let target = Int(level)
        let rise = max(rise, 0)
        let fall = max(fall, 0)
        if let same = even {
            let value = Int(same)
            let next = value < target ? min(value + rise, target) : max(value - fall, target)
            guard next != value else { return [] }
            fill(UInt8(next))
            return [Box(columns: 0...(columns - 1), rows: 0...(rows - 1))]
        }
        let side = max(side, 1)
        let columns = self.columns
        let rows = self.rows
        let across = (columns + side - 1) / side
        let down = (rows + side - 1) / side
        var found = [Box?](repeating: nil, count: across * down)
        var settled = true
        cover.withUnsafeMutableBufferPointer { cells in
            for row in 0..<rows {
                let base = row * columns
                for block in 0..<across {
                    let first = block * side
                    let last = min(first + side, columns) - 1
                    var low = -1
                    var high = -1
                    for column in first...last {
                        let value = Int(cells[base + column])
                        if value == target { continue }
                        let next = value < target ? min(value + rise, target) : max(value - fall, target)
                        if next != value {
                            cells[base + column] = UInt8(next)
                            if low < 0 { low = column }
                            high = column
                        }
                        if next != target { settled = false }
                    }
                    guard high >= 0 else { continue }
                    let index = (row / side) * across + block
                    if let box = found[index] {
                        found[index] = Box(
                            columns: min(box.columns.lowerBound, low)...max(box.columns.upperBound, high),
                            rows: box.rows.lowerBound...row
                        )
                    } else {
                        found[index] = Box(columns: low...high, rows: row...row)
                    }
                }
            }
        }
        if settled { even = level }
        return found.compactMap { $0 }
    }

    /// How much mist there is at a point, from 0 (clear) to 1. Off the glass there is none.
    public func mist(at point: CGPoint) -> Double {
        let column = Int((point.x / cell).rounded(.down))
        let row = Int(((size.height - point.y) / cell).rounded(.down))
        guard column >= 0, column < columns, row >= 0, row < rows else { return 0 }
        return Double(cover[row * columns + column]) / 255
    }

    /// How much mist there is on the glass taken all together, from 0 to 1.
    public var share: Double {
        if let even { return Double(even) / 255 }
        let whole = cover.reduce(0) { $0 + Int($1) }
        return Double(whole) / Double(255 * cover.count)
    }
}
