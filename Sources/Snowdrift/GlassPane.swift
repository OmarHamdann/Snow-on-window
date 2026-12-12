import AppKit
import QuartzCore
import SnowCore

/// The glass of the screen itself: the drops of water that land on it, sit there and run
/// down, and the mist that gathers on it in damp or cold weather, which the pointer wipes
/// away and a breath puts back.
///
/// Like everything else here it is drawn by handing the system finished animations. A drop
/// that sits is given its whole life at once, and a drop that runs its whole way down, with
/// the trail it leaves. The mist is a patchwork of small pictures, a cell to every three
/// points, stretched over the screen. A patch is only made again when the pointer has been
/// through it, or, once a second, while the mist in it is on its way to what the weather
/// makes of it; the rest are left as they are.
@MainActor
final class GlassPane {
    /// Root of everything on the glass. It is in front of all the weather.
    let layer = CALayer()

    private let mistLayer = CALayer()
    private let wetLayer = CALayer()
    private let clock: LayerClock
    private let size: CGSize
    private let beadImage = Artwork.glassBead()

    /// The glass stops short of the menu bar.
    var topInset: CGFloat = 0
    var contentsScale: CGFloat = 2
    /// How smoothly the screen is being drawn. Drops on the glass are slow, and are drawn at
    /// half that at most.
    var framesPerSecond = 60

    /// What the weather is doing to the glass.
    private(set) var weather = GlassWeather.none
    /// Whether the warm lamp is on: the mist dries round the pointer while it is.
    var lampIsOn = false
    private var lampDriedAt: CFTimeInterval = 0

    // MARK: Mist

    private var field: MistField?
    /// How much mist the weather asks for everywhere, as a cell holds it.
    private var level: UInt8 = 0
    /// One patch of the picture of the mist, and the cells of the glass it shows.
    private struct Tile {
        let layer: CALayer
        let columns: Range<Int>
        let rows: Range<Int>
    }

    /// The picture of the mist is made in patches, so that a stroke of the pointer through it
    /// means making one or two small pictures again and not one the size of the screen.
    private var tiles: [Tile] = []
    /// How many cells a patch is across, and down.
    private static let tileCells = 48
    /// How thick the mist is from one cell to the next, so that it is not one flat tint. The
    /// same pattern in every patch, which is what lets patches that are misted alike share
    /// one picture.
    private var grain: [UInt8] = []
    /// The colours this screen shows. The pictures of the mist are made in them, because a
    /// picture in any others is matched to the screen's every time it is handed over, and
    /// that costs more than making the picture did.
    var colorSpace: CGColorSpace = Artwork.colorSpace {
        didSet {
            guard colorSpace != oldValue else { return }
            shades = []
            if field != nil { paintMist(nil) }
        }
    }
    /// What each strength of mist looks like in a picture, from none to full: one pixel apiece,
    /// in the colour the picture is in.
    private var shades: [UInt32] = []
    /// Whether the picture is in the colour for a dark screen.
    private var paintedForDark = false
    private var lastPointer: (place: CGPoint, time: CFTimeInterval)?
    /// Where the pointer was the time before that, while it is drawing one stroke: the stroke
    /// goes on round the curve through the three.
    private var strokeBefore: CGPoint?
    private var pointerMovedAt: CFTimeInterval = -100
    private var settleDue: CFTimeInterval = 0
    /// The cells that have changed since the picture of the mist was last brought up to date.
    private var unpainted: [MistField.Box] = []
    private var paintedAt: CFTimeInterval = -100
    /// In weather with a great deal on the move, the picture of the mist is brought up to
    /// date no more often than this.
    private static let paintInterval: Double = 0.1
    /// A breath that is still spreading over the glass.
    private var breath: (place: CGPoint, since: CFTimeInterval)?

    /// Once a second the mist goes a step toward what the weather makes of it. A step is too
    /// small to be seen as one: a two-hundredth of what full mist hides, at the most.
    private static let settleInterval: Double = 1
    /// The colour of mist. A screen of pale windows shows a grey mist best, and a screen of
    /// dark ones a pale mist.
    private static let mistOnLight: (red: Int, green: Int, blue: Int) = (138, 154, 178)
    private static let mistOnDark: (red: Int, green: Int, blue: Int) = (218, 229, 245)

    // MARK: Water

    private struct Bead {
        let layer: CALayer
        var goneAt: CFTimeInterval
        let place: CGPoint
        let size: CGFloat
    }

    private struct Running {
        let drop: CALayer
        let trail: CAShapeLayer
        let goneAt: CFTimeInterval
    }

    private var beads: [Bead] = []
    private var running: [Running] = []
    private var nextBead: CFTimeInterval = 0
    private var nextRun: CFTimeInterval = 0
    private var generator = SystemRandomNumberGenerator()

    private static let slowRate = CAFrameRateRange(minimum: 8, maximum: 15, preferred: 10)

    init(size: CGSize) {
        self.size = size
        clock = LayerClock(layer: layer)
        for sublayer in [layer, mistLayer, wetLayer] {
            sublayer.actions = CALayer.noImplicitAnimations
            sublayer.frame = CGRect(origin: .zero, size: size)
        }
        layer.zPosition = 4
        mistLayer.isHidden = true
        layer.addSublayer(mistLayer)
        layer.addSublayer(wetLayer)
    }

    /// The glass itself: the screen below the menu bar.
    private var glass: CGSize {
        CGSize(width: size.width, height: max(size.height - topInset, 1))
    }

    /// Whether there is anything on the glass, or on its way on or off it.
    var isUp: Bool {
        field != nil || weather.isWet || !beads.isEmpty || !running.isEmpty
    }

    // MARK: - What the weather does to the glass

    /// - Parameter animated: False puts the mist as the weather has it at once, for a screen
    ///   nobody has seen yet. Otherwise it gathers and clears slowly.
    func set(weather new: GlassWeather, animated: Bool) {
        let old = weather
        weather = new
        level = Glass.mistLevel(for: new)
        if level > 0, field == nil { buildMist() }
        if !animated, field != nil {
            field?.fill(level)
            paintMist(nil)
            if level == 0 { putMistAway() }
        }
        if new.isWet, !old.isWet {
            // The first drops come soon, and not all at once.
            let now = clock.now
            nextBead = now + 0.5
            nextRun = now + (Glass.runInterval(for: new, width: size.width) ?? 0) * 0.6
        }
    }

    // MARK: - Mist

    private var screenIsDark: Bool {
        NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    private func buildMist() {
        let field = MistField(size: glass, cell: Glass.mistCell)
        self.field = field
        // A little thicker here and thinner there, cell by cell: the fine grain of mist on
        // glass. Broad patches would show as bands, so slight is the tint.
        var seeded = SeededGenerator(seed: 0x61A55)
        let side = Self.tileCells
        grain = (0..<(side * side)).map { _ in UInt8.random(in: 236...255, using: &seeded) }
        // A whole number of cells, from the top of the glass down, so that a cell of the
        // picture is where the same cell of the field is.
        let height = CGFloat(field.rows) * field.cell
        mistLayer.frame = CGRect(
            x: 0, y: glass.height - height, width: CGFloat(field.columns) * field.cell, height: height
        )
        tiles.forEach { $0.layer.removeFromSuperlayer() }
        tiles = []
        for top in stride(from: 0, to: field.rows, by: side) {
            for left in stride(from: 0, to: field.columns, by: side) {
                let columns = left..<min(left + side, field.columns)
                let rows = top..<min(top + side, field.rows)
                let tile = CALayer()
                tile.actions = CALayer.noImplicitAnimations
                // Each patch is as faint as the mist is, so that nothing has to be put together
                // out of sight before it can be faded.
                tile.opacity = Float(Glass.fullMist)
                tile.contentsGravity = .resize
                // Its picture has one cell more on every side than the patch shows, so that
                // where two patches meet the mist of one runs into the mist of the other.
                let across = CGFloat(columns.count + 2)
                let down = CGFloat(rows.count + 2)
                tile.contentsRect = CGRect(
                    x: 1 / across, y: 1 / down, width: CGFloat(columns.count) / across, height: CGFloat(rows.count) / down
                )
                tile.frame = CGRect(
                    x: CGFloat(columns.lowerBound) * field.cell, y: height - CGFloat(rows.upperBound) * field.cell,
                    width: CGFloat(columns.count) * field.cell, height: CGFloat(rows.count) * field.cell
                )
                mistLayer.addSublayer(tile)
                tiles.append(Tile(layer: tile, columns: columns, rows: rows))
            }
        }
        mistLayer.isHidden = false
        lastPointer = nil
        strokeBefore = nil
        settleDue = 0
        unpainted = []
        paintMist(nil)
    }

    /// Brings the picture of the mist up to date where some of its cells have changed, or
    /// everywhere, and shows it. Only the patches those cells are in are made again.
    /// - Parameter boxes: The cells that changed, as so many boxes of them; nil for all of them.
    private func paintMist(_ boxes: [MistField.Box]?) {
        guard let field else { return }
        // Whether the screen has turned dark or light is looked into when the whole picture
        // is made, and once a second where the mist settles. Not at every stroke: asking is
        // not free.
        let dark = boxes == nil ? screenIsDark : paintedForDark
        // A change of colour is a change everywhere.
        let whole = boxes == nil || dark != paintedForDark
        if shades.isEmpty || dark != paintedForDark {
            shades = Self.shades(of: dark ? Self.mistOnDark : Self.mistOnLight, in: colorSpace)
        }
        paintedForDark = dark
        // Glass that is misted alike all over has the same picture in every patch of a size.
        var alike: [Int: CGImage] = [:]
        for tile in tiles {
            if !whole, let boxes {
                // The cell beyond each edge of a patch is in its picture too.
                let touched = boxes.contains { box in
                    box.columns.upperBound >= tile.columns.lowerBound - 1
                        && box.columns.lowerBound <= tile.columns.upperBound
                        && box.rows.upperBound >= tile.rows.lowerBound - 1
                        && box.rows.lowerBound <= tile.rows.upperBound
                }
                guard touched else { continue }
            }
            if field.even != nil {
                let size = tile.columns.count * 1000 + tile.rows.count
                if alike[size] == nil { alike[size] = picture(of: tile, in: field) }
                tile.layer.contents = alike[size]
            } else {
                tile.layer.contents = picture(of: tile, in: field)
            }
        }
    }

    /// One pixel for every strength of mist, in a colour: blue, green, red and how solid it
    /// is, each already scaled by how solid it is. That is the layout Core Animation shows as
    /// it stands; given any other, it makes its own copy of every picture it is handed.
    /// - Parameter space: The colours the picture is in. The colour of mist is the same
    ///   colour to look at in any of them, which means different numbers in each.
    private static func shades(of colour: (red: Int, green: Int, blue: Int), in space: CGColorSpace) -> [UInt32] {
        var parts = [CGFloat(colour.red) / 255, CGFloat(colour.green) / 255, CGFloat(colour.blue) / 255]
        if space != Artwork.colorSpace,
           let named = CGColor(colorSpace: Artwork.colorSpace, components: parts + [1]),
           let matched = named.converted(to: space, intent: .defaultIntent, options: nil)?.components,
           matched.count >= 3 {
            parts = Array(matched[0..<3])
        }
        let whole = parts.map { Int((min(max($0, 0), 1) * 255).rounded()) }
        return (0...255).map { alpha in
            UInt32(alpha) << 24 | UInt32(alpha * whole[0] / 255) << 16
                | UInt32(alpha * whole[1] / 255) << 8 | UInt32(alpha * whole[2] / 255)
        }
    }

    /// The picture of one patch of the mist: the cells it shows, and one more all round.
    private func picture(of tile: Tile, in field: MistField) -> CGImage? {
        let side = Self.tileCells
        let width = tile.columns.count + 2
        let height = tile.rows.count + 2
        // Which column of the field, and which of the grain, each column of the picture shows.
        // Beyond the edge of the glass the mist is taken to go on as it is at the edge.
        let coverColumns = (0..<width).map { min(max(tile.columns.lowerBound - 1 + $0, 0), field.columns - 1) }
        let grainColumns = (0..<width).map { ((tile.columns.lowerBound - 1 + $0) % side + side) % side }
        let grain = grain
        let shades = shades
        var pixels = [UInt32](repeating: 0, count: width * height)
        pixels.withUnsafeMutableBufferPointer { pixels in
            field.cover.withUnsafeBufferPointer { cover in
                grain.withUnsafeBufferPointer { grain in
                    shades.withUnsafeBufferPointer { shades in
                        for y in 0..<height {
                            let row = tile.rows.lowerBound - 1 + y
                            let coverRow = min(max(row, 0), field.rows - 1) * field.columns
                            let grainRow = ((row % side + side) % side) * side
                            let line = y * width
                            for x in 0..<width {
                                // As much mist as there is here, in the colour of mist.
                                let mist = Int(cover[coverRow + coverColumns[x]])
                                pixels[line + x] = shades[mist * Int(grain[grainRow + grainColumns[x]]) / 255]
                            }
                        }
                    }
                }
            }
        }
        let data = pixels.withUnsafeBufferPointer { Data(buffer: $0) }
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: width * 4, space: colorSpace,
            bitmapInfo: CGBitmapInfo(
                rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            ),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )
    }

    private func putMistAway() {
        tiles.forEach { $0.layer.removeFromSuperlayer() }
        tiles = []
        mistLayer.isHidden = true
        field = nil
        grain = []
        unpainted = []
        lastPointer = nil
        breath = nil
    }

    /// Mists the glass over round a spot, as breathing on it does. It spreads out from there
    /// in under a second, and then goes the way of all mist.
    func breathe(at point: CGPoint) {
        if field == nil { buildMist() }
        let now = clock.now
        breath = (point, now)
        spreadBreath(at: now)
        // The pointer is most likely about to write in it.
        pointerMovedAt = now
    }

    /// Takes a breath that is spreading a step further.
    /// - Returns: The cells it changed.
    @discardableResult
    private func spreadBreath(at now: CFTimeInterval, painting: Bool = true) -> MistField.Box? {
        guard let breath else { return nil }
        let share = min(max((now - breath.since) / Glass.breathTime, 0), 1)
        let changed = field?.breathe(
            at: breath.place,
            radius: Glass.breathRadius * CGFloat(0.4 + 0.6 * share),
            core: Glass.breathCore,
            strength: UInt8((255 * (0.55 + 0.45 * share)).rounded())
        )
        if share >= 1 { self.breath = nil }
        if painting, let changed { paintMist([changed]) }
        return changed
    }

    // MARK: - Being woken

    /// How often the glass needs looking at just now, in times a second. Not at all while it
    /// is dry and clear.
    var updatesPerSecond: Int {
        if field != nil {
            // The pointer is followed closely while it is on the move through the mist, and
            // only looked for a few times a second while it is not.
            return breath != nil || clock.now - pointerMovedAt < 1.5 ? 20 : 5
        }
        return isUp ? 2 : 0
    }

    /// Looks after the glass: a breath spreading, the pointer's wiping, the mist coming and
    /// going, and drops coming and going.
    /// - Parameters:
    ///   - pointer: Where the pointer is on this screen, in scene coordinates.
    ///   - busy: Whether the weather has a great deal on the move: rain, snow, hail, leaves.
    ///     That is what makes showing a change dear, since everything sent to the screen is
    ///     looked through for it.
    func advance(pointer: CGPoint?, busy: Bool) {
        let now = clock.now
        advanceMist(pointer: pointer, busy: busy, at: now)
        advanceWater(at: now)
    }

    private func advanceMist(pointer: CGPoint?, busy: Bool, at now: CFTimeInterval) {
        guard field != nil else { return }
        var dirty: [MistField.Box] = []
        if let spread = spreadBreath(at: now, painting: false) { dirty.append(spread) }

        // Where the pointer has been since it was last looked for, it has wiped. One that has
        // not been looked for in a while has come from who knows where, and wipes nothing.
        if let pointer, let last = lastPointer, now - last.time < 0.5,
           hypot(pointer.x - last.place.x, pointer.y - last.place.y) > 0.5 {
            pointerMovedAt = now
            if let before = strokeBefore {
                // Round the curve the hand was drawing, not straight across from where the
                // pointer was last seen: it is seen ten or twenty times a second, and a quick
                // stroke would be all corners.
                dirty += field?.wipe(
                    from: last.place,
                    bendingToward: MistField.bend(before: before, from: last.place, to: pointer),
                    to: pointer, radius: Glass.wipeRadius, feather: Glass.wipeFeather
                ) ?? []
            } else if let wiped = field?.wipe(
                from: last.place, to: pointer, radius: Glass.wipeRadius, feather: Glass.wipeFeather
            ) {
                dirty.append(wiped)
            }
            strokeBefore = last.place
        } else {
            strokeBefore = nil
        }
        lastPointer = pointer.map { ($0, now) }

        // The lamp dries the glass round it, whether or not it is moving.
        if lampIsOn, let pointer, now - lampDriedAt >= 0.3 {
            lampDriedAt = now
            if let dried = field?.wipe(
                from: pointer, to: pointer, radius: Heat.lampRadius * 0.85, feather: Heat.lampRadius * 0.5
            ) {
                dirty.append(dried)
            }
        }

        var everywhere = false
        if now >= settleDue {
            // Once a second on the average, however the glass happens to be woken: the next
            // step is due so long after this one was, not so long after it was taken.
            settleDue = settleDue + Self.settleInterval > now ? settleDue + Self.settleInterval : now + Self.settleInterval
            let rise = max(1, Int((255 * Self.settleInterval / Glass.mistingTime).rounded()))
            let fall = max(1, Int((255 * Self.settleInterval / Glass.clearingTime).rounded()))
            // A breath that is still spreading is not yet on its way out.
            // Patch by patch: strokes misting over again are seldom in more than a few.
            if breath == nil,
               let settled = field?.settle(toward: level, rise: rise, fall: fall, blocks: Self.tileCells) {
                dirty += settled
            }
            if screenIsDark != paintedForDark { everywhere = true }
            if level == 0, breath == nil, field?.isClear == true {
                putMistAway()
                return
            }
        }
        if everywhere {
            unpainted = []
            paintedAt = now
            paintMist(nil)
            return
        }
        unpainted += dirty
        // Where the pointer has been is noted every time it is looked for, so a stroke keeps
        // its shape. The picture is brought up to date every time in quiet weather such as
        // fog, where the mist is thickest and there is little else to pay for. In weather with
        // hundreds of things on the move it is brought up to date ten times a second: handing
        // the screen a new picture is most of what wiping costs, and in snow, where the mist
        // is thinnest, that was thirty times a second for a stroke that can hardly be seen.
        // A tick that comes a little early still counts.
        guard !unpainted.isEmpty, !busy || now - paintedAt >= Self.paintInterval * 0.7 else { return }
        paintMist(unpainted)
        unpainted = []
        paintedAt = now
    }

    private func advanceWater(at now: CFTimeInterval) {
        // Drops that have dried or been swept up, and runs that are over, are taken away.
        if beads.contains(where: { $0.goneAt <= now }) {
            for bead in beads where bead.goneAt <= now { bead.layer.removeFromSuperlayer() }
            beads.removeAll { $0.goneAt <= now }
        }
        if running.contains(where: { $0.goneAt <= now }) {
            for run in running where run.goneAt <= now {
                run.drop.removeFromSuperlayer()
                run.trail.removeFromSuperlayer()
            }
            running.removeAll { $0.goneAt <= now }
        }
        guard weather.isWet else { return }

        if beads.count < Glass.beadCount(for: weather, size: glass), now >= nextBead {
            addBead(at: now)
            nextBead = now + .random(in: 0.3...0.9, using: &generator)
        }
        if let interval = Glass.runInterval(for: weather, width: size.width), now >= nextRun {
            startRun(at: now)
            nextRun = now + interval * .random(in: 0.5...1.5, using: &generator)
        }
    }

    // MARK: - Water

    /// A drop lands on the glass and stays, until it has dried.
    private func addBead(at now: CFTimeInterval) {
        guard let beadImage else { return }
        let width = CGFloat.random(in: Glass.beadSize, using: &generator)
        let place = CGPoint(
            x: .random(in: 0...size.width, using: &generator),
            y: .random(in: 0...glass.height, using: &generator)
        )
        let life = Double.random(in: Glass.beadLife, using: &generator)

        let bead = CALayer()
        bead.actions = CALayer.noImplicitAnimations
        bead.contents = beadImage
        bead.contentsScale = contentsScale
        // A little taller than it is wide: it sags.
        bead.bounds = CGRect(x: 0, y: 0, width: width, height: width * 1.16)
        bead.position = place
        bead.opacity = 0

        let show = CAKeyframeAnimation(keyPath: "opacity")
        show.values = [0, 1, 1, 0]
        show.keyTimes = [0, NSNumber(value: 0.5 / life), NSNumber(value: 1 - 2.5 / life), 1]
        show.duration = life
        show.beginTime = now
        show.preferredFrameRateRange = Self.slowRate
        bead.add(show, forKey: "life")
        wetLayer.addSublayer(bead)
        beads.append(Bead(layer: bead, goneAt: now + life, place: place, size: width))
    }

    /// A drop grows too heavy to stay where it is, and runs down the glass, taking with it
    /// the drops in its way.
    private func startRun(at now: CFTimeInterval) {
        guard let beadImage else { return }
        let top = glass.height
        var start = CGPoint(x: .random(in: 0...size.width, using: &generator), y: top * .random(in: 0.3...1, using: &generator))
        var width = CGFloat.random(in: 5.5...9, using: &generator)
        // More often than not it is a drop that was sitting there already.
        let ready = beads.indices.filter { beads[$0].goneAt - now > 3 && beads[$0].place.y > top * 0.25 }
        if let index = ready.randomElement(using: &generator), Double.random(in: 0..<1, using: &generator) < 0.7 {
            let bead = beads.remove(at: index)
            bead.layer.removeFromSuperlayer()
            start = bead.place
            width = max(bead.size, 5.5)
        }
        let run = Glass.run(from: start, size: width, floor: 0, using: &generator)
        let duration = run.duration
        guard run.points.count > 1, duration > 0, let end = run.points.last else { return }
        let keyTimes = run.times.map { NSNumber(value: $0 / duration) }
        let rate = Float(max(min(framesPerSecond / 2, 30), 10))
        let smooth = CAFrameRateRange(minimum: min(rate, 15), maximum: rate, preferred: rate)

        // The drops in its way go with it as it reaches them.
        for index in beads.indices where beads[index].goneAt > now {
            let bead = beads[index]
            guard let reached = run.time(passing: bead.place, within: (bead.size + width) / 2),
                  now + reached < bead.goneAt else { continue }
            let swept = CABasicAnimation(keyPath: "opacity")
            swept.fromValue = 1
            swept.toValue = 0
            swept.beginTime = now + reached
            swept.duration = 0.12
            swept.fillMode = .forwards
            swept.isRemovedOnCompletion = false
            swept.preferredFrameRateRange = smooth
            bead.layer.add(swept, forKey: "swept")
            beads[index].goneAt = now + reached + 0.3
        }

        let drop = CALayer()
        drop.actions = CALayer.noImplicitAnimations
        drop.contents = beadImage
        drop.contentsScale = contentsScale
        // On the move it is drawn out longer.
        drop.bounds = CGRect(x: 0, y: 0, width: width * 0.9, height: width * 1.4)
        drop.position = end
        drop.opacity = 0

        let move = CAKeyframeAnimation(keyPath: "position")
        move.values = run.points.map { NSValue(point: $0) }
        move.keyTimes = keyTimes
        move.calculationMode = .linear
        // It leaves its water behind it, and has little left by the end.
        let shrink = CABasicAnimation(keyPath: "transform.scale")
        shrink.fromValue = 1
        shrink.toValue = 0.55
        let show = CAKeyframeAnimation(keyPath: "opacity")
        show.values = [1, 1, 0]
        show.keyTimes = [0, 0.9, 1]
        for animation in [move, shrink, show] as [CAAnimation] {
            animation.duration = duration
            animation.beginTime = now
            animation.preferredFrameRateRange = smooth
        }
        drop.add(move, forKey: "run")
        drop.add(shrink, forKey: "shrink")
        drop.add(show, forKey: "show")

        // The trail: a thin line of water along the way it came, which dries from the top.
        // It bends where the drop turned, and has no corners.
        let trail = CAShapeLayer()
        trail.actions = CALayer.noImplicitAnimations
        let path = CGMutablePath()
        path.move(to: run.points[0])
        for index in 1..<(run.points.count - 1) {
            let corner = run.points[index]
            let next = run.points[index + 1]
            path.addQuadCurve(to: CGPoint(x: (corner.x + next.x) / 2, y: (corner.y + next.y) / 2), control: corner)
        }
        path.addLine(to: end)
        trail.path = path
        trail.fillColor = nil
        // Pale on a dark screen and dark on a pale one, or it would not be seen.
        trail.strokeColor = screenIsDark
            ? CGColor(srgbRed: 0.88, green: 0.94, blue: 1, alpha: 0.3)
            : CGColor(srgbRed: 0.3, green: 0.38, blue: 0.52, alpha: 0.3)
        trail.lineWidth = max(width * 0.22, 1.1)
        trail.lineCap = .round
        trail.lineJoin = .round
        trail.contentsScale = contentsScale
        // Once both ends have been all the way down there is nothing left of it.
        trail.strokeStart = 1
        trail.strokeEnd = 1

        let progress = run.progress.map { NSNumber(value: $0) }
        let dries = Double.random(in: Glass.trailLife, using: &generator)
        let head = CAKeyframeAnimation(keyPath: "strokeEnd")
        let tail = CAKeyframeAnimation(keyPath: "strokeStart")
        for animation in [head, tail] {
            animation.values = progress
            animation.keyTimes = keyTimes
            animation.calculationMode = .linear
            animation.duration = duration
            animation.preferredFrameRateRange = smooth
        }
        head.beginTime = now
        // The dry end follows the drop down, so much later. Until it sets off there is no dry end.
        tail.beginTime = now + dries
        tail.fillMode = .backwards
        trail.add(head, forKey: "head")
        trail.add(tail, forKey: "tail")

        wetLayer.addSublayer(trail)
        wetLayer.addSublayer(drop)
        running.append(Running(drop: drop, trail: trail, goneAt: now + duration + dries + 0.2))
    }

    // MARK: - Starting afresh, and stopping

    /// Takes everything off the glass at once, as when the weather is switched off.
    func clear() {
        CALayer.withoutAnimation {
            for bead in beads { bead.layer.removeFromSuperlayer() }
            for run in running {
                run.drop.removeFromSuperlayer()
                run.trail.removeFromSuperlayer()
            }
            putMistAway()
        }
        beads.removeAll()
        running.removeAll()
        weather = .none
        level = 0
    }

    func setPaused(_ paused: Bool) {
        clock.setPaused(paused)
        // Where the pointer was before is no guide to where it has been since.
        lastPointer = nil
    }

    // MARK: - Developer aids

    var debugSummary: String {
        guard isUp else { return "" }
        let mist = Int(((field?.share ?? 0) * 100).rounded())
        let asked = Int((Double(level) / 255 * 100).rounded())
        return "glass: beads=\(beads.count) runs=\(running.count) mist=\(mist)% of \(asked)%"
    }

    /// Developer aid: wipes a wavy stroke across the middle of the glass, as a pointer would.
    func debugWipe() {
        guard field != nil else { return }
        var previous: CGPoint?
        var dirty: MistField.Box?
        for step in 0...80 {
            let share = CGFloat(step) / 80
            let point = CGPoint(x: size.width * (0.2 + 0.6 * share), y: glass.height * (0.5 + 0.1 * sin(share * 4 * .pi)))
            if let previous, let changed = field?.wipe(
                from: previous, to: point, radius: Glass.wipeRadius, feather: Glass.wipeFeather
            ) {
                dirty = dirty?.union(changed) ?? changed
            }
            previous = point
        }
        if let dirty { paintMist([dirty]) }
    }

    /// Developer aid: sets a drop running now.
    func debugRun() {
        startRun(at: clock.now)
    }

    /// Developer aid: draws the glass as it is at this moment into a picture.
    func debugDraw(in context: CGContext) {
        guard isUp else { return }
        LayerPainter.draw(layer, in: context)
    }
}
