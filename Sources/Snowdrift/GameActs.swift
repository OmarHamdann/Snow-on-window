import AppKit
import QuartzCore
import SnowCore

/// Where the games' best scores are kept.
struct ScoreBook {
    /// The fewest snowballs a game has ever been cleared with.
    var best: (KnockGame.Kind) -> Int? = { _ in nil }
    /// Writes a score down if it beats the best, and says whether it did.
    var record: (KnockGame.Kind, Int) -> Bool = { _, _ in false }
}

/// A game set up on one screen: six tin cans stacked on top of a window, or five skittles of
/// ice at the bottom of the screen, with a board beside it that keeps the score.
///
/// The cans and skittles stand on an edge as an animal does, and go where it goes. A snowball
/// that reaches them sends them flying; so does jerking the window they stand on, top of the
/// stack first, though moving it about in the ordinary way leaves them be. What is knocked off
/// falls to whatever is below, lies there a moment, and is gone. When the last is down they are
/// all stood up again.
@MainActor
final class KnockGameAct: SideAct {
    let kind: KnockGame.Kind
    private unowned let show: Sideshow
    private var game: KnockGame

    /// The edge it stands on, and how far along it the middle of the set is.
    private var owner: Surface.Owner?
    private var offset: CGFloat = 0
    /// Everything that stands: its origin is the middle of the set, on the edge.
    private let holder = CALayer()
    /// The pieces that are standing, by their number.
    private var pieces: [Int: CALayer] = [:]
    private let sign = CALayer()
    private var shown: (spent: Int, best: Int?)?

    /// A piece that has been knocked off.
    private struct Loose {
        let layer: CALayer
        /// When it comes down, and where and on what: nothing if it falls off the screen.
        let lands: CFTimeInterval
        let landsOn: Surface.Owner?
        var hasLanded = false
        /// When it has faded away.
        var goes: CFTimeInterval
    }
    private var loose: [Loose] = []

    /// When next to look for somewhere to stand.
    private var looksAt: CFTimeInterval = 0
    /// When everything is to be stood up again.
    private var standsUpAt: CFTimeInterval?
    /// When it was last hit or shaken.
    private var touchedAt: CFTimeInterval = 0
    /// The rolling snowballs that have lately been through, and when: one that takes several
    /// pieces as it goes is one snowball.
    private var rollers: [String: CFTimeInterval] = [:]
    private var isRetiring = false
    private var leavesAt: CFTimeInterval?
    private var generator = SystemRandomNumberGenerator()

    /// Room either side of the set, and how far the board stands from it.
    private static let margin: CGFloat = 14
    private static let signGap: CGFloat = 9
    private static let gravity: CGFloat = 900
    /// Seconds a round is left half finished before it is tidied up.
    private static let patience: CFTimeInterval = 45

    init(kind: KnockGame.Kind, show: Sideshow) {
        self.kind = kind
        self.show = show
        game = KnockGame(kind: kind)
        for layer in [holder, sign] { layer.actions = CALayer.noImplicitAnimations }
        holder.anchorPoint = .zero
        holder.bounds = .zero
        sign.anchorPoint = CGPoint(x: 0.5, y: 0)
        sign.bounds = CGRect(origin: .zero, size: Artwork.scoreSignSize)
    }

    private var isOut: Bool { owner != nil }
    var isFinished: Bool { isRetiring && !isOut && loose.isEmpty }

    var updatesPerSecond: Int {
        if isFinished { return 0 }
        // Things in the air are followed closely; otherwise a look now and then is enough.
        return loose.isEmpty && standsUpAt == nil && leavesAt == nil ? 1 : 10
    }

    private var name: String { kind == .tinCans ? "cans" : "skittles" }

    var debugSummary: String {
        guard isOut else { return isRetiring ? "" : "\(name)=away" }
        let best = show.scores.best(kind).map { " best=\($0)" } ?? ""
        return "\(name)=\(game.count - game.knocked)/\(game.count) spent=\(game.throwsTaken)\(best)"
    }

    /// The middle of the highest piece that is standing.
    var debugSpot: CGPoint? { spot(ofPiece: nil) }

    /// Where the middle of a piece is on the screen: the highest one standing, if none is named.
    func spot(ofPiece wanted: Int?) -> CGPoint? {
        guard let origin else { return nil }
        let frames = KnockGame.frames(for: kind)
        let index = wanted ?? game.standing.indices.filter { game.standing[$0] }.max { frames[$0].midY < frames[$1].midY }
        guard let index, frames.indices.contains(index) else { return nil }
        return CGPoint(x: origin.x + frames[index].midX, y: origin.y + frames[index].midY)
    }

    /// Developer aid: where it stands, in words.
    var debugPlace: String {
        guard let owner, let origin else { return "\(name): away" }
        return "\(name): on \(owner) at \(Int(origin.x)),\(Int(origin.y)), standing \(game.standing.map { $0 ? "1" : "0" }.joined())"
            + ", spent \(game.throwsTaken), fair \(game.isFair), loose \(loose.count)"
    }

    /// Where the middle of the set is on the screen at this instant.
    private var origin: CGPoint? {
        owner.flatMap { show.point(on: $0, at: offset) }
    }

    /// How much of an edge the set and its board take up between them, with room to spare.
    private var footprint: CGFloat {
        KnockGame.width(of: kind) + (Artwork.scoreSignSize.width + Self.signGap) * 2
    }

    /// The edge it is on and the stretch of the screen it takes up there, for the other game to keep clear of.
    var span: (owner: Surface.Owner, across: ClosedRange<CGFloat>)? {
        guard let owner, let origin else { return nil }
        return (owner, (origin.x - footprint / 2)...(origin.x + footprint / 2))
    }

    // MARK: - Being woken

    func advance(at now: CFTimeInterval) {
        settle(at: now)
        if let leaves = leavesAt, now >= leaves {
            leavesAt = nil
            takeAway()
        }
        guard !isRetiring else { return }

        guard let owner else {
            if now >= looksAt { place(at: now) }
            return
        }
        // Its place may have been covered by another window, or have shrunk under it.
        let room = (KnockGame.width(of: kind) + Artwork.scoreSignSize.width + Self.signGap) / 2
        guard let stretch = show.stretch(on: owner, at: offset, margin: Self.margin),
              stretch.upperBound - stretch.lowerBound >= room else {
            Narrator.say("\(name): the place has gone")
            takeAway()
            looksAt = now + 1.5
            return
        }
        // A snowman or the igloo has been put where it stands: it moves elsewhere.
        if let mine = span?.across, show.obstacles().contains(where: {
            $0.owner == owner && $0.across.upperBound > mine.lowerBound + Artwork.scoreSignSize.width
                && $0.across.lowerBound < mine.upperBound - Artwork.scoreSignSize.width
        }) {
            Narrator.say("\(name): something else stands here now")
            takeAway()
            looksAt = now + 1
            return
        }
        if let due = standsUpAt, now >= due {
            standUp(at: now)
        } else if standsUpAt == nil, game.knocked > 0, now - touchedAt > Self.patience {
            // Left half knocked down: tidied up for the next comer.
            standUp(at: now)
        }
        rollers = rollers.filter { now - $0.value < 5 }
    }

    // MARK: - Standing somewhere

    private func place(at now: CFTimeInterval) {
        let width = KnockGame.width(of: kind)
        let board = Artwork.scoreSignSize.width
        let needed = footprint
        let onWindow: (AnimalPerch) -> Bool = {
            if case .window = $0.owner { return true }
            return false
        }
        // The places there are, less what the other game has taken.
        let taken = show.gameSpans(apartFrom: self)
        var places: [AnimalPerch] = []
        for perch in show.perches(atLeast: needed, margin: Self.margin) {
            var free = [perch.stretch]
            for span in taken where span.owner == perch.owner {
                free = free.flatMap { stretch -> [ClosedRange<CGFloat>] in
                    guard span.across.upperBound > stretch.lowerBound, span.across.lowerBound < stretch.upperBound else {
                        return [stretch]
                    }
                    var left: [ClosedRange<CGFloat>] = []
                    if span.across.lowerBound > stretch.lowerBound { left.append(stretch.lowerBound...span.across.lowerBound) }
                    if span.across.upperBound < stretch.upperBound { left.append(span.across.upperBound...stretch.upperBound) }
                    return left
                }
            }
            for stretch in free where stretch.upperBound - stretch.lowerBound >= needed {
                places.append(AnimalPerch(
                    owner: perch.owner, x: (stretch.lowerBound + stretch.upperBound) / 2, y: perch.y, stretch: stretch
                ))
            }
        }
        // Cans go on a window if there is one, skittles at the bottom of the screen if there is room.
        let wantsWindow = kind == .tinCans
        guard let perch = AnimalPerches.choose(
            from: places, prefers: { onWindow($0) == wantsWindow }, using: &generator
        ), let surface = show.surface(of: perch.owner), let anchor = show.anchor(for: perch.owner) else {
            looksAt = now + 3
            return
        }
        // The middle of the set, with room for the board on whichever side it goes.
        let lower = perch.stretch.lowerBound + needed / 2
        let upper = perch.stretch.upperBound - needed / 2
        let middle = upper > lower ? CGFloat.random(in: lower...upper, using: &generator) : (lower + upper) / 2
        owner = perch.owner
        offset = middle - surface.originX
        game.setUp()
        touchedAt = now
        standsUpAt = nil
        shown = nil

        CALayer.withoutAnimation {
            holder.removeAllAnimations()
            holder.opacity = 1
            holder.position = CGPoint(x: offset, y: 0)
            // The board on the side that has more room, which is the side nearer the middle of the edge.
            let side: CGFloat = middle < (perch.stretch.lowerBound + perch.stretch.upperBound) / 2 ? 1 : -1
            sign.position = CGPoint(x: side * (width / 2 + Self.signGap + board / 2), y: 0)
            holder.addSublayer(sign)
            anchor.addSublayer(holder)
        }
        refreshSign()
        standPieces(at: now)
        Narrator.say("\(name): set up on \(perch.owner) at \(Int(middle)),\(Int(perch.y))")
    }

    /// Puts every piece that should be standing in its place, each popping up a moment after the last.
    private func standPieces(at now: CFTimeInterval) {
        let frames = KnockGame.frames(for: kind)
        let size = KnockGame.pieceSize(of: kind)
        CALayer.withoutAnimation {
            for (index, frame) in frames.enumerated() where game.standing[index] && pieces[index] == nil {
                let piece = CALayer()
                piece.actions = CALayer.noImplicitAnimations
                piece.contents = kind == .tinCans ? Artwork.tinCan(index) : Artwork.skittle()
                piece.bounds = CGRect(origin: .zero, size: size)
                piece.anchorPoint = CGPoint(x: 0.5, y: 0)
                piece.position = CGPoint(x: frame.midX, y: frame.minY)
                holder.insertSublayer(piece, below: sign)
                pieces[index] = piece

                let pop = CAKeyframeAnimation(keyPath: "transform.scale")
                pop.values = [0.01, 0.01, 1.12, 1]
                // Bottom row first, as anyone would stack them.
                let wait = 0.07 * Double(index)
                let whole = wait + 0.26
                pop.keyTimes = [0, NSNumber(value: wait / whole), NSNumber(value: (wait + 0.17) / whole), 1]
                pop.duration = whole
                pop.beginTime = now
                piece.add(pop, forKey: "pop")
            }
        }
    }

    private func refreshSign(bouncing: Bool = false) {
        let best = show.scores.best(kind)
        if shown?.spent != game.throwsTaken || shown?.best != best {
            shown = (game.throwsTaken, best)
            CALayer.withoutAnimation { sign.contents = Artwork.scoreSign(spent: game.throwsTaken, best: best) }
        }
        if bouncing {
            let bounce = CAKeyframeAnimation(keyPath: "transform.scale")
            bounce.values = [1, 1.28, 0.94, 1.08, 1]
            bounce.keyTimes = [0, 0.3, 0.55, 0.8, 1]
            bounce.duration = 0.6
            sign.add(bounce, forKey: "bounce")
        }
    }

    /// Stands everything up again for a new round.
    private func standUp(at now: CFTimeInterval) {
        standsUpAt = nil
        game.setUp()
        touchedAt = now
        refreshSign()
        standPieces(at: now)
        Narrator.say("\(name): stood up again")
    }

    /// Takes away what is standing. What is in the air or lying about is left to finish.
    private func takeAway() {
        CALayer.withoutAnimation {
            for piece in pieces.values { piece.removeFromSuperlayer() }
            holder.removeFromSuperlayer()
        }
        pieces.removeAll()
        owner = nil
        standsUpAt = nil
        game.setUp()
    }

    // MARK: - Snowballs

    private func local(_ point: CGPoint) -> CGPoint? {
        origin.map { CGPoint(x: point.x - $0.x, y: point.y - $0.y) }
    }

    /// A thrown snowball has come down at `point`.
    /// - Returns: Whether it brought anything down.
    func strike(at point: CGPoint, velocity: CGVector) -> Bool {
        guard !isRetiring, !game.isCleared, let ball = local(point), KnockGame.isAimed(ball) else { return false }
        let now = show.now
        touchedAt = now
        let hit = game.touched(by: ball, radius: KnockGame.thrownRadius)
        guard !hit.isEmpty else {
            game.miss()
            refreshSign()
            Narrator.say("\(name): a miss at \(Int(ball.x)),\(Int(ball.y)), spent \(game.throwsTaken)")
            return false
        }
        let down = game.strike(hit)
        Narrator.say("\(name): hit \(hit), down \(down), spent \(game.throwsTaken)")
        // It comes in from one side or the other, never quite straight on.
        let across: CGFloat = velocity.dx < 0 ? -1 : 1
        topple(down, struck: Set(hit), towards: across, force: 1, at: now)
        return true
    }

    /// A snowball that is rolling along or flying through is at `point`.
    /// - Returns: The share of its speed it keeps: all of it if it touched nothing, none if it
    ///   has come to rest against a piece it was too slow to knock over.
    func meet(ball id: String, at point: CGPoint, radius: CGFloat, velocity: CGVector) -> CGFloat {
        guard !isRetiring, !game.isCleared, let ball = local(point) else { return 1 }
        let hit = game.touched(by: ball, radius: radius)
        guard !hit.isEmpty else { return 1 }
        let speed = hypot(velocity.dx, velocity.dy)
        let isRolling = abs(velocity.dy) < 1
        guard speed >= KnockGame.knockingSpeed else {
            // Rolling up gently it stops against them. One falling slowly is left to fall.
            return isRolling ? 0 : 1
        }
        let now = show.now
        touchedAt = now
        // One ball going through several pieces is counted once.
        let isNew = rollers[id].map { now - $0 > 3 } ?? true
        rollers[id] = now
        let down = game.strike(hit, counting: isNew)
        Narrator.say("\(name): ball \(id) at \(Int(speed)) took \(hit), down \(down), spent \(game.throwsTaken)")
        topple(down, struck: Set(hit), towards: velocity.dx < 0 ? -1 : 1, force: min(max(speed / 260, 0.5), 1.5), at: now)
        return pow(KnockGame.speedKept, CGFloat(hit.count))
    }

    // MARK: - Being shaken

    func jolt(_ owner: Surface.Owner, by step: RestingLoad.Step) {
        guard owner == self.owner, !isRetiring, !game.isCleared else { return }
        let force = max(step.slipSpeed, step.separation)
        // Left behind by an edge that was pulled away, they go the way they were slipping.
        let way: CGFloat = step.slide < 0 ? -1 : 1
        let down = game.shake(slip: force * way)
        guard !down.isEmpty else { return }
        let now = show.now
        touchedAt = now
        Narrator.say("\(name): shaken, slip \(Int(step.slipSpeed)) drop \(Int(step.separation)), down \(down)")
        topple(down, struck: [], towards: way, force: 0.55, at: now)
    }

    func forget(_ owner: Surface.Owner) {
        // The layer that rode the edge has gone, and whatever lay on it.
        loose.removeAll { $0.hasLanded && $0.landsOn == owner }
        guard owner == self.owner else { return }
        pieces.removeAll()
        self.owner = nil
        standsUpAt = nil
        leavesAt = nil
        game.setUp()
        looksAt = show.now + 1.5
    }

    // MARK: - Pieces coming down

    /// Sends pieces flying.
    /// - Parameters:
    ///   - struck: Those the snowball itself hit. The others have only lost what they stood on,
    ///     and tumble down where they are.
    ///   - towards: The way they go: 1 to the right, -1 to the left.
    private func topple(_ down: [Int], struck: Set<Int>, towards: CGFloat, force: CGFloat, at now: CFTimeInterval) {
        guard !down.isEmpty, let origin else { return }
        let frames = KnockGame.frames(for: kind)
        let size = KnockGame.pieceSize(of: kind)
        for index in down {
            guard let piece = pieces.removeValue(forKey: index) else { continue }
            let frame = frames[index]
            let start = CGPoint(x: origin.x + frame.midX, y: origin.y + frame.midY)
            CALayer.withoutAnimation {
                piece.removeAllAnimations()
                piece.anchorPoint = CGPoint(x: 0.5, y: 0.5)
                piece.position = start
                show.layer.addSublayer(piece)
            }
            let velocity: CGVector
            if struck.contains(index) {
                velocity = CGVector(
                    dx: towards * .random(in: 90...210) * force, dy: .random(in: 130...250) * min(force, 1.2)
                )
            } else {
                // Not hit: it comes down more or less where it was, a little the way the others went.
                velocity = CGVector(dx: towards * .random(in: 10...75) + .random(in: -18...18), dy: .random(in: 15...90))
            }
            fling(piece, from: start, velocity: velocity, lyingHalf: size.width / 2, at: now)
        }
        show.cue(kind == .tinCans ? .clatter : .clack)
        refreshSign()

        guard game.isCleared else { return }
        if let score = game.score {
            let isBest = show.scores.record(kind, score)
            Narrator.say("\(name): cleared with \(score)\(isBest ? ", the best yet" : "")")
            show.cue(.chime)
            refreshSign(bouncing: isBest)
        } else {
            Narrator.say("\(name): all down, not by snowballs alone")
        }
        standsUpAt = now + 3.6
    }

    /// One piece goes through the air to wherever it comes down, turning over as it goes, lies
    /// there a little while and fades.
    private func fling(_ piece: CALayer, from start: CGPoint, velocity: CGVector, lyingHalf: CGFloat, at now: CFTimeInterval) {
        // Followed by its underside as it will lie, so that it comes to rest on the edge and not in it.
        let landing = RainWater.landing(
            from: CGPoint(x: start.x, y: start.y - lyingHalf), velocity: velocity, gravity: Self.gravity,
            surfaces: show.surfaces, ignoring: nil, bottom: -60
        )
        let time = max(CFTimeInterval(landing.time), 0.1)
        let end = CGPoint(x: landing.point.x, y: landing.point.y + lyingHalf)
        // The path of something thrown is a curve with one control point, halfway along the
        // straight line it would have followed with nothing pulling it down.
        let path = CGMutablePath()
        path.move(to: start)
        path.addQuadCurve(to: end, control: CGPoint(
            x: start.x + velocity.dx * CGFloat(time) / 2, y: start.y + velocity.dy * CGFloat(time) / 2
        ))
        let move = CAKeyframeAnimation(keyPath: "position")
        move.path = path
        move.calculationMode = .linear
        move.duration = time
        move.beginTime = now
        // Over and over, to end on its side.
        let way: CGFloat = velocity.dx < 0 ? 1 : -1
        let turns = CGFloat((time / 0.45).rounded(.down))
        let lying = way * (.pi / 2 + .pi * 2 * turns)
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = 0
        spin.toValue = lying
        spin.duration = time
        spin.beginTime = now
        CALayer.withoutAnimation {
            piece.position = end
            piece.setAffineTransform(CGAffineTransform(rotationAngle: lying))
        }
        piece.add(move, forKey: "fly")
        piece.add(spin, forKey: "spin")
        loose.append(Loose(layer: piece, lands: now + time, landsOn: landing.owner, goes: now + time + 4))
    }

    /// Sees to the pieces that have come down: each is handed to the edge it landed on, so that
    /// it goes where that goes, and taken away when it has faded.
    private func settle(at now: CFTimeInterval) {
        guard !loose.isEmpty else { return }
        for index in loose.indices where !loose[index].hasLanded && now >= loose[index].lands {
            loose[index].hasLanded = true
            let piece = loose[index].layer
            guard let owner = loose[index].landsOn, let anchor = show.anchor(for: owner),
                  let edge = show.origin(of: owner) else {
                // Off the bottom of the screen.
                loose[index].goes = now
                continue
            }
            let lies = CFTimeInterval.random(in: 2.2...3.4)
            CALayer.withoutAnimation {
                piece.position = CGPoint(x: piece.position.x - edge.x, y: piece.position.y - edge.y)
                piece.opacity = 0
                anchor.addSublayer(piece)
            }
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [1, 1, 0]
            fade.keyTimes = [0, NSNumber(value: lies / (lies + 0.5)), 1]
            fade.duration = lies + 0.5
            fade.beginTime = now
            piece.add(fade, forKey: "fade")
            // It rocks once as it comes to rest.
            let rock = CAKeyframeAnimation(keyPath: "transform.rotation.z")
            rock.values = [0.16, -0.09, 0.04, 0]
            rock.isAdditive = true
            rock.duration = 0.34
            rock.beginTime = now
            piece.add(rock, forKey: "rock")
            loose[index].goes = now + lies + 0.5
        }
        let gone = loose.filter { $0.hasLanded && now >= $0.goes }
        guard !gone.isEmpty else { return }
        CALayer.withoutAnimation {
            for item in gone { item.layer.removeFromSuperlayer() }
        }
        loose.removeAll { $0.hasLanded && now >= $0.goes }
    }

    // MARK: - Going

    func clear() {
        CALayer.withoutAnimation {
            for item in loose { item.layer.removeFromSuperlayer() }
        }
        loose.removeAll()
        takeAway()
        leavesAt = nil
    }

    func retire() {
        guard !isRetiring else { return }
        isRetiring = true
        guard isOut else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = 0.5
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        holder.add(fade, forKey: "leave")
        leavesAt = show.now + 0.5
    }
}
