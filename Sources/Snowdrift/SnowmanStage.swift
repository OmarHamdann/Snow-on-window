import AppKit
import SnowCore

/// A small window holding one snowman or snowball. It never takes focus from the app being used.
private final class PiecePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    // Let it be carried anywhere, including partly off a screen edge.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

/// The picture of a snowman or snowball, and the mouse handling that lets it be picked up and put down.
private final class PieceView: NSView {
    /// The mouse has begun to drag it. Passes where in the window the pointer took hold.
    var onGrab: ((_ hold: CGPoint) -> Void)?
    /// The mouse moved while holding it. Passes where the pointer is, and where the window's corner
    /// would be if the piece simply followed the pointer.
    var onCarry: ((_ pointer: CGPoint, _ origin: CGPoint) -> Void)?
    var onDrop: (() -> Void)?
    var onClick: (() -> Void)?
    var onRemove: (() -> Void)?
    var removeTitle: () -> String = { "" }
    /// Whatever else its menu offers just now, above "Remove", and what each does.
    var extraMenu: () -> [(title: String, action: () -> Void)] = { [] }
    private var extraActions: [() -> Void] = []

    /// Where in the window the pointer took hold, so the piece does not jump under it.
    private var hold = CGPoint.zero
    private var wasCarried = false

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        let pointer = NSEvent.mouseLocation
        hold = CGPoint(x: pointer.x - window.frame.minX, y: pointer.y - window.frame.minY)
        wasCarried = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window else { return }
        let pointer = NSEvent.mouseLocation
        let origin = CGPoint(x: pointer.x - hold.x, y: pointer.y - hold.y)
        if !wasCarried {
            // A few points of slack, so a click with an unsteady hand is still a click.
            guard hypot(origin.x - window.frame.minX, origin.y - window.frame.minY) > 3 else { return }
            wasCarried = true
            onGrab?(hold)
        }
        onCarry?(pointer, origin)
    }

    override func mouseUp(with event: NSEvent) {
        if wasCarried { onDrop?() } else { onClick?() }
        wasCarried = false
    }

    override func rightMouseDown(with event: NSEvent) {
        let menu = NSMenu()
        menu.userInterfaceLayoutDirection = Localizer.shared.layoutDirection
        let extras = extraMenu()
        extraActions = extras.map(\.action)
        for (index, extra) in extras.enumerated() {
            let item = NSMenuItem(title: extra.title, action: #selector(runExtra(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
            menu.addItem(item)
        }
        let item = NSMenuItem(title: removeTitle(), action: #selector(remove), keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    @objc private func remove() {
        onRemove?()
    }

    @objc private func runExtra(_ sender: NSMenuItem) {
        guard extraActions.indices.contains(sender.tag) else { return }
        extraActions[sender.tag]()
    }

    // A click on a snowman acts on the snowman; it does not first have to "activate" anything.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The snowmen standing about the screen, and the snowballs being rolled to make more.
///
/// Each one is a small window of its own, in front of everything, which is what lets it be picked
/// up with the mouse while the weather overlay stays click-through. Every piece stands on
/// something: the top of a window, the Dock, or the bottom of the screen. One standing on a window
/// rides along when the window is moved, steps out of sight while its spot is covered, and drops
/// down if the window is closed or shrinks from under it.
///
/// What they do is worked out by a `SnowballField`, and this class draws it. A loose snowball has
/// weight: let go in the air it falls in an arc, set rolling it rolls on until the snow slows it,
/// it runs into other snowballs, and it goes off the end of whatever it is on. One that comes down
/// hard breaks, and what it was made of falls as snow again. A snowman rocks when its window is
/// moved or a snowball hits it, and hit hard enough it goes over and comes apart into snowballs.
///
/// Sweeping the pointer through settled snow rolls it up into a snowball, which the pointer then
/// pushes along; no click is needed. A snowball can also be picked up: dragged along the snow it
/// rolls and grows, let go over another it stacks, and let go mid-swing it is thrown. Three stacked
/// become a snowman.
///
/// What a snowman wears comes off: its hat, its scarf, its carrot and each of its arms can be
/// taken hold of and pulled away, carried about, tossed, and put on another snowman that has
/// none. A snowball on the head knocks a hat off, a squall now and then takes one, and a snowman
/// rocked almost over loses it.
///
/// Where each snowman stands and what it wears are saved in the app's settings. Loose snowballs
/// are not: they melt when the snow stops. Nor are the things lying about that snowmen wore:
/// those go back on the snowman they came off.
@MainActor
final class SnowmanStage {
    /// A snowball that has broken, for the weather to turn back into snow.
    struct Burst {
        /// Where it broke, in AppKit screen coordinates.
        var point: CGPoint
        var radius: CGFloat
        /// What it was doing as it broke, with y pointing up.
        var velocity: CGVector
        /// It broke by coming down on something flat, not against something in its way.
        var onAnEdge: Bool
    }

    /// Snow knocked into the air by something landing on it.
    struct Kick {
        var owner: Surface.Owner
        /// The stretch of the edge it landed on, and a point on it, in AppKit screen coordinates.
        var stretch: ClosedRange<CGFloat>
        var point: CGPoint
        /// How much of the snow lying there is knocked up, from 0 to 1, and about how fast.
        var share: CGFloat
        var speed: CGFloat
    }

    private enum Kind {
        case snowman
        /// One snowball, or two stacked, on the way to being a snowman. Radii from the bottom up.
        case snowballs([CGFloat])
        /// Something a snowman wears that is off the snowman: lying about, in the air or in the hand.
        /// `look` is which hat or scarf it is. `owner` is the snowman it came off, which gets it
        /// back if it is still lying about when the snow stops.
        case garment(SnowmanGarment, look: Int, owner: String?)
    }

    private struct Standing {
        let panel: PiecePanel
        /// A snowman is drawn at the standard size inside this and scaled as a whole.
        let sizer: CALayer?
        /// Leans everything about the middle of its bottom ball, as it rocks.
        let rocker: CALayer
        /// The whole figure: sways gently, and squashes when it lands.
        let figure: CALayer
        var kind: Kind
        /// A snowman's raised arm, which waves.
        var arm: CALayer?
        /// A single snowball's flecks, which turn as it rolls, and how far it has rolled.
        var marks: CALayer?
        var roll = RolledSnowball()
        /// Where along an edge it was last seen rolling under the hand, to measure how far it has gone since.
        var rollingFrom: (owner: Surface.Owner, x: CGFloat)?
        /// Where the middle of its underside is within its window.
        var feet: CGPoint
        /// Where the middle of its underside is on the screen, going by where the windows were last read to be.
        var spot: CGPoint
        /// How far from there it is drawn just now. On a window that is being dragged it is drawn
        /// where the window is in this frame, which is ahead of the last reading.
        var drawn = CGVector.zero
        /// How big a snowman is, next to the standard one.
        var scale: CGFloat = 1
        /// What it is standing on, and where and how wide that edge was when last looked at.
        var perch: Surface.Owner?
        var perchOrigin = CGPoint.zero
        var perchWidth: CGFloat = 0
        /// Out of sight because its spot on a window is covered, or the window is away on another Space.
        var isCovered = false
        var isCarried = false
        var fall: Timer?
        /// Clear width at each side of its window, for it to lean into. Nothing is drawn there
        /// until it leans, and a click there goes to whatever is behind.
        var room: CGFloat = 0
        /// The lean it is drawn with.
        var shownLean: CGFloat = 0
        /// The size a single snowball's window was last fitted to.
        var fittedRadius: CGFloat = 0
        /// A snowman's parts that melt each in their own way.
        var parts: Parts?
        /// How far a snowman has melted: from 0, whole, to 1, a heap of slush with its hat on top.
        var melt = Ramp()
        /// How far what it left has dried up: at 1 there is nothing more to see.
        var dry = Ramp()
        /// How much snow has settled on its hat, as a share of all that will lie there.
        var cap = Ramp()
        /// Melted and dried up. Its window is put away until the snow comes back.
        var isAway = false
        /// What a snowman has on.
        var outfit = SnowmanOutfit.complete(variant: 0)
        /// For something tossed: how long it had been in the air when it was last moved.
        var flownFor: CGFloat = 0
    }

    /// The layers of a snowman that melt each in their own way.
    private struct Parts {
        /// The balls, the face, the scarf and the arms: they sink and spread.
        let trunk: CALayer
        /// What is left when it has gone, and the layer that fades that out as it dries up.
        let slush: CALayer
        let slushHolder: CALayer
        /// The hat comes down with the head, and tips over at the last.
        let hatCarrier: CALayer
        let hat: CALayer
        /// The snow on the hat. A hat of another shape gets a new one, as wide as its top.
        var cap: CALayer
        /// The other things it wears that come off: they melt with the rest of it. The arm that
        /// waves is the fourth, and is kept with the piece.
        let scarf: CALayer
        let nose: CALayer
        let leftArm: CALayer
        /// Which hat the hat layer is showing, once it has shown one.
        var hatLook: Int?
        /// How far above its feet the hat sits, and where the top of the hat is in its picture,
        /// both at the standard size.
        var headHeight: CGFloat
        var hatTop: CGPoint
    }

    private let settings: Settings
    private var standing: [String: Standing] = [:]
    /// The things snowmen wore that are off them, oldest first.
    private var looseGarments: [String] = []
    /// Those of them that a blow or the wind took, and no hand has touched since: they find
    /// their way back by and by.
    private var strays: Set<String> = []
    /// A drag that began on something a snowman was wearing: the snowman's window goes on getting
    /// the mouse, and what it reports is about the thing that came off in the hand.
    private var redirect: [String: String] = [:]
    /// Developer aid: how long things lie about before they go home or fade, to save waiting.
    var debugPatience: TimeInterval?
    /// Loose snowballs in the order they were made.
    private var looseOrder: [String] = []
    /// Everything a piece can stand on, in AppKit screen coordinates (y up).
    private var surfaces: [Surface] = []
    /// What the snowballs and snowmen are doing: rolling, flying, rocking, lying still.
    private var field = SnowballField()
    /// Runs only while something in the field is moving.
    private var physicsTimer: Timer?
    private var lastTick: CFTimeInterval = 0
    /// Where the top edge of each window being dragged right now really is, frame by frame, as
    /// each screen it is on reports it.
    private var followed: [Surface.Owner: [String: CGPoint]] = [:]
    private var isVisible = false
    private var hidesFromScreenCapture: Bool
    private var saveTimer: Timer?
    /// Seconds a snowman takes to melt in the weather there is now. Nil while it is cold enough
    /// for snow to keep.
    private var thawTime: CGFloat?
    /// Seconds the puddle a melted snowman leaves takes to dry up. Nil while it stays, as in the rain.
    private var dryTime: CGFloat?
    /// How hard it is snowing, for the snow that settles on hats. Nothing when it is not.
    private var snowfall: CGFloat = 0
    /// Looks in once a second while anything is melting, drying up or growing back.
    private var thawTimer: Timer?

    /// Whether sweeping the pointer through settled snow rolls it into snowballs.
    var sweepsSnow = true {
        didSet { updateSweeping() }
    }

    /// Whether the pointer leaves its mark in settled snow as it goes through it.
    var drawsInSnow = true {
        didSet { updateSweeping() }
    }

    /// Told that the pointer went from one spot to another, in AppKit screen coordinates, so that
    /// any settled snow on the way can take the mark of it.
    var onPress: ((_ from: CGPoint, _ to: CGPoint) -> Void)?
    /// When the pointer was last looked at. After a gap, where it was before means nothing.
    private var lastSweepLook: CFTimeInterval = 0

    /// Asked how deep the snow is on an edge at a spot, in AppKit screen coordinates.
    var onSnowDepth: ((Surface.Owner, CGPoint) -> CGFloat)?
    /// Told that a snowball broke, so that what it was made of can fall as snow again.
    var onBurst: ((Burst) -> Void)?
    /// Asked to show a puff of snow at a spot, in AppKit screen coordinates.
    var onPuff: ((CGPoint) -> Void)?
    /// Told that something landed in the snow lying on an edge.
    var onKick: ((Kick) -> Void)?

    /// A snowball on the move, for whatever else on the desktop it might run into.
    struct MovingBall {
        var id: String
        /// Its middle, in AppKit screen coordinates.
        var center: CGPoint
        var radius: CGFloat
        /// In the air, what it is doing; on an edge, how fast it is rolling along it. With y pointing up.
        var velocity: CGVector
    }

    /// Told where the moving snowballs are, at each step in which any is moving.
    var onBallsMoved: (([MovingBall]) -> Void)?

    /// Watches where the pointer is while it snows. It looks more often while a ball is being pushed.
    private var sweepTimer: Timer?
    private var sweepRate = 0
    private var watch = PointerWatch()
    /// The ball the pointer is pushing along at the moment.
    private var pushing: String?
    /// Where the pointer entered the snow it is sweeping through, and on which edge.
    private var sweepStart: (owner: Surface.Owner, x: CGFloat)?
    /// When each loose piece was last made, moved or touched. Ones left alone long enough melt.
    private var touched: [String: CFTimeInterval] = [:]
    private var lastMeltCheck: CFTimeInterval = 0
    /// Where the pointer has just been while carrying a piece, to tell a throw from a putting-down.
    private var carrySamples: [(time: Double, point: CGPoint)] = []
    private var lastHop: [String: CFTimeInterval] = [:]

    private static let idleSweepRate = 20
    private static let pushingSweepRate = 60
    /// Most single snowballs lying about at once; the oldest melts to make room for a new one.
    private static let looseLimit = 8
    /// Seconds a single snowball lies untouched before it melts; much sooner for a tiny leftover one.
    private static let meltAfter: CFTimeInterval = 600
    private static let meltLeftoverAfter: CFTimeInterval = 40

    /// Asked to take the snow off a stretch of an edge as a snowball rolls over it. Given the edge,
    /// the stretch and a point on it, all in AppKit screen coordinates; answers with how much snow
    /// there was, in square points.
    var onGather: ((Surface.Owner, ClosedRange<CGFloat>, CGPoint) -> CGFloat)?

    /// Where a snowman's feet are within its picture, at the standard size.
    private static let snowmanFeet = CGPoint(x: 44, y: 6)
    /// Clear height above a snowman's picture inside its window, at the standard size: room for
    /// the snow that settles on its hat, and for it to hop.
    private static let headroom: CGFloat = 16
    /// The radius of a standard snowman's bottom ball, which it rocks on.
    private static let snowmanBase = SnowmanBuild.Shape().radii.first ?? 25
    private static let fallGravity: CGFloat = 2600
    /// Clear space around a snowball inside its window.
    private static let ballMargin: CGFloat = 3
    /// However hard the swing, a thrown snowball stays catchable by eye.
    private static let fastestThrow: CGFloat = 2600
    /// And one bowled along an edge, or pushed by the pointer, goes no faster than this.
    private static let fastestRoll: CGFloat = 1500
    /// How far above what it lands on a new snowball appears, in points.
    private static let newBallDrop: CGFloat = 50
    /// A window going up or down faster than this, in points per second, jolts what stands on it into a hop.
    private static let joltingSpeed: CGFloat = 700
    /// How many things snowmen wore may lie about at once. One more, and the oldest goes home.
    private static let garmentLimit = 12
    /// The clear part of a loose garment's picture under the thing itself, at the standard size.
    private static let garmentFoot: CGFloat = 2
    /// Let go while the hand is moving at least this fast, in points per second, a garment is tossed.
    private static let tossingSpeed: CGFloat = 170
    private static let fastestToss: CGFloat = 1100
    /// What a blow or the wind took goes back to its snowman after lying this long untouched,
    /// and what belongs to no snowman any more fades away after this long.
    private static let strayTime: TimeInterval = 180
    private static let ownerlessTime: TimeInterval = 600
    /// A snowman that has melted further than this cannot be dressed or undressed: there is not
    /// enough of it left in shape.
    private static let dressableMelt: CGFloat = 0.05

    /// A snowman rocked further over than this, in radians, loses the snow off its hat.
    private static let capLosingLean: CGFloat = 0.12

    init(settings: Settings) {
        self.settings = settings
        hidesFromScreenCapture = settings.hidesFromScreenCapture
    }

    /// How many snowmen and loose snowballs there are, and things lying about that snowmen wore.
    var count: Int { settings.snowmen.count + looseOrder.count + looseGarments.count }

    /// Shows or hides everything. These are winter things, so they are out only while it snows.
    func setVisible(_ visible: Bool) {
        // Going out of sight closes their windows, so where they stand is written down first.
        if !visible, isVisible { saveNow() }
        isVisible = visible
        sync()
        updateSweeping()
        if visible {
            wakeIfBusy()
            // A fire that was lit while they were out of sight is still burning.
            if !heat.isEmpty { wakeThaw() }
        } else {
            physicsTimer?.invalidate()
            physicsTimer = nil
            thawTimer?.invalidate()
            thawTimer = nil
            field.removeAll()
            followed.removeAll()
        }
    }

    // MARK: - Adding and removing

    /// Told each time a snowman is built, however it was.
    var onBuilt: (() -> Void)?

    /// Stands a new snowman with its feet at `feet`, in AppKit screen coordinates.
    func addSnowman(atFeet feet: CGPoint, variant: Int, scale: CGFloat = 1) {
        var all = settings.snowmen
        let snowman = PlacedCharacter(
            x: Double(feet.x - Self.snowmanFeet.x * scale), y: Double(feet.y - Self.snowmanFeet.y * scale),
            variant: variant, scale: abs(scale - 1) < 0.01 ? nil : Double(scale)
        )
        all.append(snowman)
        settings.snowmen = all
        onBuilt?()
        sync()
        guard let made = standing[snowman.id] else { return }
        // It pops into being where the snowballs were stacked.
        let pop = CABasicAnimation(keyPath: "transform.scale")
        pop.fromValue = 0.86
        pop.toValue = 1
        pop.duration = 0.22
        pop.timingFunction = CAMediaTimingFunction(name: .easeOut)
        made.figure.add(pop, forKey: "pop")
        wave(snowman.id)
    }

    /// Stands a new snowman on the main screen without the building of it, for when the weather is
    /// not in a state to show that.
    func addSnowman() {
        guard let spot = startingSpot() else { return }
        addSnowman(atFeet: spot, variant: Int.random(in: 0..<Artwork.snowmanVariants))
    }

    /// Drops a small snowball in, ready to be rolled: onto whatever is under `point` (AppKit
    /// screen coordinates), or somewhere along the bottom of the main screen.
    func addSnowball(near point: CGPoint? = nil) {
        guard isVisible else { return }
        // Asked for nowhere in particular, it comes down somewhere along the bottom of the main screen.
        guard let from = point ?? startingSpot().map({ CGPoint(x: $0.x, y: $0.y + 100) }),
              let edge = Perching.landing(below: from, in: surfaces, reach: 0) else { return }
        // It appears a little above what it will land on: far enough to be seen to drop, not so
        // far that it breaks.
        let underside = CGPoint(x: from.x, y: max(min(from.y, edge.y + Self.newBallDrop), edge.y + 2))
        makeRoomForNewBall()
        let id = "ball-" + UUID().uuidString
        standing[id] = makeSnowballs([RolledSnowball.startRadius], id: id, underside: underside)
        looseOrder.append(id)
        touched[id] = CACurrentMediaTime()
        // It falls from where it appears onto the snow below.
        launch(id, velocity: .zero, fragile: false)
        // And does not last, if it is not cold enough.
        if thawTime != nil { wakeThaw() }
    }

    /// Where along the bottom of a screen snowmen and stacks of snowballs stand already, so that
    /// another is not built on top of one. The x of each, in AppKit screen coordinates.
    func standingAlongBottom(of frame: CGRect) -> [CGFloat] {
        standing.values.compactMap { piece -> CGFloat? in
            guard !isSingleBall(piece), !isGarment(piece), piece.perch == .ground || piece.perch == .dock,
                  piece.spot.x >= frame.minX, piece.spot.x <= frame.maxX else { return nil }
            return piece.spot.x
        }
    }

    /// The window tops, the Dock and the bottom of each screen as the stage has them: in AppKit
    /// screen coordinates, with the Dock a solid block. Others that stand on the desktop share them.
    var edges: [Surface] { surfaces }

    /// The stretch of its edge that each snowman and snowball out on the desktop takes up, for
    /// whatever else walks about there to go round.
    /// - Parameter ballsToo: Without them, only what stays where it is put: the snowmen.
    func footprints(ballsToo: Bool = true) -> [(owner: Surface.Owner, stretch: ClosedRange<CGFloat>)] {
        standing.values.compactMap { piece in
            // A hat lying on the ground is stepped over.
            guard let owner = piece.perch, !piece.isCovered, !piece.isCarried, !isSlush(piece), !isGarment(piece) else {
                return nil
            }
            if !ballsToo, isSingleBall(piece) { return nil }
            let half = max((piece.panel.frame.width - piece.room * 2) / 2, 4)
            return (owner, (piece.spot.x - half)...(piece.spot.x + half))
        }
    }

    /// Takes some of the speed off a snowball that has just run into something soft.
    /// - Parameter share: How much of its speed it keeps, from 0 to 1.
    func slowBall(_ id: String, keeping share: CGFloat) {
        field.change(ball: id) { ball in
            ball.velocity.dx *= share
            ball.velocity.dy *= share
        }
    }

    /// Somewhere near the middle of the main screen, a little above its bottom edge.
    private func startingSpot() -> CGPoint? {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return nil }
        let area = screen.frame
        let reach = min(260, area.width / 3)
        return CGPoint(x: area.midX + .random(in: -reach...reach), y: area.minY + 40)
    }

    func removeAll() {
        for id in looseOrder { discard(id) }
        looseOrder.removeAll()
        for id in looseGarments { discard(id) }
        looseGarments.removeAll()
        strays.removeAll()
        settings.snowmen = []
        sync()
    }

    private func remove(_ id: String) {
        if looseOrder.contains(id) {
            discard(id)
            looseOrder.removeAll { $0 == id }
        } else if looseGarments.contains(id) {
            // Thrown away, it is gone for good: the snowman it came off goes without.
            let owner = garmentOwner(id)
            looseGarments.removeAll { $0 == id }
            discard(id)
            if let owner { saveOutfit(owner) }
        } else {
            settings.snowmen = settings.snowmen.filter { $0.id != id }
            sync()
        }
    }

    /// Closes a piece's window and forgets it.
    private func discard(_ id: String) {
        withdraw(id)
        touched[id] = nil
        lastHop[id] = nil
        redirect[id] = nil
        strays.remove(id)
        if pushing == id { pushing = nil }
        guard let piece = standing.removeValue(forKey: id) else { return }
        piece.fall?.invalidate()
        piece.panel.orderOut(nil)
        piece.panel.close()
    }

    func close() {
        saveNow()
        isVisible = false
        physicsTimer?.invalidate()
        physicsTimer = nil
        thawTimer?.invalidate()
        thawTimer = nil
        sync()
        updateSweeping()
        field.removeAll()
    }

    // MARK: - Keeping windows in step with what is saved

    /// Makes the windows on screen match the saved snowmen.
    func sync() {
        let saved = isVisible ? settings.snowmen : []
        let wanted = Set(saved.map(\.id))

        if !isVisible {
            // Unfinished snowballs melt when the snow stops.
            looseOrder.forEach(discard)
            looseOrder.removeAll()
            // And what was lying about goes back on the snowman it came off: that is how it is
            // written down, so there is nothing to do but put the loose thing away.
            looseGarments.forEach(discard)
            looseGarments.removeAll()
            redirect.removeAll()
        }
        for id in Array(standing.keys)
        where !wanted.contains(id) && !looseOrder.contains(id) && !looseGarments.contains(id) {
            discard(id)
            // What it wore that is lying about belongs to nobody now.
            disown(id)
        }

        let screens = NSScreen.screens.map(\.frame)
        var added = false
        for snowman in saved where standing[snowman.id] == nil {
            // If the screen it stood on has gone, it comes back into view on the nearest one.
            let scale = snowman.relativeSize
            let size = CGSize(width: Artwork.snowmanSize.width * scale, height: Artwork.snowmanSize.height * scale)
            let origin = PlacedCharacter.visibleOrigin(for: snowman.origin, size: size, screens: screens)
            var made = makeSnowman(snowman, at: origin, shown: thawTime == nil)
            let now = CACurrentMediaTime()
            if thawTime != nil {
                // It melted while nobody was looking, and is back when the snow is.
                made.melt.set(1, at: CGFloat(now))
                made.dry.set(1, at: CGFloat(now))
                made.isAway = true
            } else {
                growCap(&made, at: CGFloat(now))
            }
            standing[snowman.id] = made
            showThaw(made, at: now)
            added = true
        }
        if hidesFromScreenCapture != settings.hidesFromScreenCapture {
            hidesFromScreenCapture = settings.hidesFromScreenCapture
            standing.values.forEach { $0.panel.sharingType = hidesFromScreenCapture ? .none : .readOnly }
        }
        if added { follow() }
    }

    /// A window for one piece, with a view that reports what the mouse does to it.
    private func makePanel(frame: NSRect, id: String, removeTitle: @escaping () -> String) -> (PiecePanel, PieceView) {
        let panel = PiecePanel(
            contentRect: frame,
            // Non-activating: picking a piece up never pulls focus away from the app in use.
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = false
        // Moved by this class, not by the system, so it knows when one is picked up and put down.
        panel.isMovableByWindowBackground = false
        panel.animationBehavior = .none
        panel.isExcludedFromWindowsMenu = true
        // In front of windows, the Dock and the snow, so a piece is never lost behind something
        // and can always be reached with the mouse.
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        panel.sharingType = hidesFromScreenCapture ? .none : .readOnly

        let view = PieceView(frame: NSRect(origin: .zero, size: frame.size))
        view.autoresizingMask = [.width, .height]
        view.removeTitle = removeTitle
        view.onGrab = { [weak self] hold in self?.grab(id, hold: hold) }
        view.onCarry = { [weak self] pointer, origin in self?.carryHeld(id, pointer: pointer, origin: origin) }
        view.onDrop = { [weak self] in self?.dropHeld(id, pointer: NSEvent.mouseLocation) }
        view.onClick = { [weak self] in self?.poke(id) }
        view.onRemove = { [weak self] in self?.remove(id) }
        view.extraMenu = { [weak self] in self?.menuExtras(for: id) ?? [] }
        view.layer = CALayer()
        view.wantsLayer = true
        panel.contentView = view
        return (panel, view)
    }

    /// - Parameter shown: False for one that is made already melted away: its window stays out of sight.
    private func makeSnowman(_ snowman: PlacedCharacter, at origin: CGPoint, shown: Bool = true) -> Standing {
        let scale = snowman.relativeSize
        let base = Artwork.snowmanSize
        let size = CGSize(width: base.width * scale, height: base.height * scale)
        // Its window is wider than its picture, so that it has room to lean either way, and a
        // little taller, for the snow on its hat.
        let room = Self.leaningRoom(forHeight: size.height)
        let frame = NSRect(
            x: origin.x - room, y: origin.y, width: size.width + room * 2, height: size.height + Self.headroom * scale
        )
        let (panel, view) = makePanel(frame: frame, id: snowman.id) {
            L10n.text("snowman.remove", "Remove Snowman")
        }

        // Everything inside is drawn at the standard size and scaled as a whole.
        let sizer = CALayer()
        sizer.actions = CALayer.noImplicitAnimations
        sizer.anchorPoint = .zero
        sizer.position = CGPoint(x: room, y: 0)
        sizer.bounds = CGRect(origin: .zero, size: base)
        sizer.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))

        // It rocks on its bottom ball, so that is what it leans about.
        let rocker = CALayer()
        rocker.actions = CALayer.noImplicitAnimations
        rocker.bounds = CGRect(origin: .zero, size: base)
        let pivot = CGPoint(x: Self.snowmanFeet.x, y: Self.snowmanFeet.y + Self.snowmanBase)
        rocker.anchorPoint = CGPoint(x: pivot.x / base.width, y: pivot.y / base.height)
        rocker.position = pivot

        // The figure sways and squashes about its feet.
        let figure = CALayer()
        figure.actions = CALayer.noImplicitAnimations
        figure.bounds = CGRect(origin: .zero, size: base)
        figure.anchorPoint = CGPoint(x: Self.snowmanFeet.x / base.width, y: Self.snowmanFeet.y / base.height)
        figure.position = Self.snowmanFeet

        // What is left of it when it has melted lies under everything else, and shows as the rest goes.
        let slushHolder = CALayer()
        slushHolder.actions = CALayer.noImplicitAnimations
        slushHolder.frame = figure.bounds
        let slush = CALayer()
        slush.actions = CALayer.noImplicitAnimations
        slush.contents = Artwork.snowmanSlush(variant: snowman.variant)
        slush.frame = figure.bounds
        slush.opacity = 0
        slushHolder.addSublayer(slush)
        figure.addSublayer(slushHolder)

        // The balls, the face, the scarf and the arms melt together: they sink and spread about its feet.
        let trunk = CALayer()
        trunk.actions = CALayer.noImplicitAnimations
        trunk.bounds = figure.bounds
        trunk.anchorPoint = figure.anchorPoint
        trunk.position = Self.snowmanFeet
        figure.addSublayer(trunk)

        // The raised arm is a layer of its own behind the body, hinged at the shoulder, so it can wave.
        let arm = CALayer()
        arm.actions = CALayer.noImplicitAnimations
        arm.contents = Artwork.snowmanArm()
        arm.bounds = figure.bounds
        let shoulder = Artwork.snowmanShoulder
        arm.anchorPoint = CGPoint(x: shoulder.x / base.width, y: shoulder.y / base.height)
        arm.position = shoulder
        trunk.addSublayer(arm)

        // So are the other arm, the scarf and the carrot, so that each can come off. The arm lies
        // behind the body and the other two in front of it.
        // Each is as big as the whole picture, and is pinned where the thing itself is, so that
        // it grows from there when it is put on.
        func garmentLayer(_ picture: CGImage?, about pin: CGPoint) -> CALayer {
            let layer = CALayer()
            layer.actions = CALayer.noImplicitAnimations
            layer.contents = picture
            layer.bounds = figure.bounds
            layer.anchorPoint = CGPoint(x: pin.x / base.width, y: pin.y / base.height)
            layer.position = pin
            return layer
        }
        let leftArm = garmentLayer(Artwork.snowmanLeftArm(), about: CGPoint(x: 27, y: 62))
        trunk.addSublayer(leftArm)

        let body = garmentLayer(
            Artwork.snowman(variant: snowman.variant, raisedArm: false, hat: false, dressed: false),
            about: CGPoint(x: base.width / 2, y: base.height / 2)
        )
        trunk.addSublayer(body)

        let scarf = garmentLayer(nil, about: CGPoint(x: 44, y: 76))
        trunk.addSublayer(scarf)
        let nose = garmentLayer(Artwork.snowmanNose(), about: CGPoint(x: 44, y: 86.8))
        trunk.addSublayer(nose)

        // The hat is a layer of its own too. It does not melt: it comes down with the head, tips
        // over, and ends up lying on the heap. Which hat it is, and the snow that settles on it,
        // are filled in with the rest of what it wears.
        let look = abs(snowman.variant) % Artwork.snowmanVariants
        let hatBase = Artwork.snowmanHatBase[look]
        let hatCarrier = CALayer()
        hatCarrier.actions = CALayer.noImplicitAnimations
        hatCarrier.frame = figure.bounds
        let hat = CALayer()
        hat.actions = CALayer.noImplicitAnimations
        hat.bounds = figure.bounds
        hat.anchorPoint = CGPoint(x: Self.snowmanFeet.x / base.width, y: hatBase / base.height)
        hat.position = CGPoint(x: Self.snowmanFeet.x, y: hatBase)
        hatCarrier.addSublayer(hat)
        figure.addSublayer(hatCarrier)

        let seat = Artwork.snowmanHatTops[look]
        let cap = SnowCapLayer.make(width: seat.width)
        cap.position = CGPoint(x: seat.x, y: seat.y)
        hat.addSublayer(cap)

        // Rocks very slightly. The system runs this; it costs the app nothing.
        let sway = CABasicAnimation(keyPath: "transform.rotation.z")
        sway.fromValue = -0.022
        sway.toValue = 0.022
        sway.duration = 3.2 + Double(abs(snowman.variant % 3)) * 0.5
        sway.autoreverses = true
        sway.repeatCount = .infinity
        sway.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        figure.add(sway, forKey: "sway")

        // And gives a wave every so often, also left to the system.
        let period = Double.random(in: 16...34)
        let greeting = CAAnimationGroup()
        greeting.animations = [Self.waveAnimation()]
        greeting.duration = period
        greeting.repeatCount = .infinity
        greeting.beginTime = CACurrentMediaTime() + Double.random(in: 4...period)
        arm.add(greeting, forKey: "greeting")

        rocker.addSublayer(figure)
        sizer.addSublayer(rocker)
        view.layer?.addSublayer(sizer)
        if shown { panel.orderFrontRegardless() }
        let feet = CGPoint(x: Self.snowmanFeet.x * scale + room, y: Self.snowmanFeet.y * scale)
        var made = Standing(
            panel: panel, sizer: sizer, rocker: rocker, figure: figure, kind: .snowman, arm: arm,
            feet: feet, spot: CGPoint(x: frame.minX + feet.x, y: frame.minY + feet.y), scale: scale, room: room
        )
        made.parts = Parts(
            trunk: trunk, slush: slush, slushHolder: slushHolder, hatCarrier: hatCarrier, hat: hat, cap: cap,
            scarf: scarf, nose: nose, leftArm: leftArm,
            headHeight: hatBase - Self.snowmanFeet.y, hatTop: CGPoint(x: seat.x, y: seat.y)
        )
        made.outfit = snowman.worn
        showOutfit(&made)
        return made
    }

    /// Shows a snowman in what it has on: each thing in the look it has, and nothing of what
    /// it has not.
    private func showOutfit(_ piece: inout Standing) {
        guard var parts = piece.parts else { return }
        let outfit = piece.outfit
        let base = Artwork.snowmanSize
        let arm = piece.arm
        CALayer.withoutAnimation {
            parts.scarf.isHidden = outfit.scarf == nil
            if let look = outfit.scarf { parts.scarf.contents = Artwork.snowmanScarf(look: look) }
            parts.nose.isHidden = !outfit.nose
            parts.leftArm.isHidden = !outfit.leftArm
            arm?.isHidden = !outfit.rightArm
            parts.hat.isHidden = outfit.hat == nil
            // What is left of it when it melts has the scarf and the carrot in it only if it wore them.
            parts.slush.contents = Artwork.snowmanSlush(scarf: outfit.scarf, nose: outfit.nose)
            guard let look = outfit.hat, look != parts.hatLook else { return }
            // Each hat sits at its own height on a head, and holds its own width of snow.
            let index = abs(look) % Artwork.snowmanVariants
            let hatBase = Artwork.snowmanHatBase[index]
            let seat = Artwork.snowmanHatTops[index]
            parts.hat.contents = Artwork.snowmanHat(variant: look)
            parts.hat.anchorPoint = CGPoint(x: Self.snowmanFeet.x / base.width, y: hatBase / base.height)
            parts.hat.position = CGPoint(x: Self.snowmanFeet.x, y: hatBase)
            parts.cap.removeFromSuperlayer()
            let cap = SnowCapLayer.make(width: seat.width)
            cap.position = CGPoint(x: seat.x, y: seat.y)
            parts.hat.addSublayer(cap)
            parts.cap = cap
            parts.headHeight = hatBase - Self.snowmanFeet.y
            parts.hatTop = CGPoint(x: seat.x, y: seat.y)
            parts.hatLook = look
        }
        piece.parts = parts
    }

    /// The clear width something that tall needs at each side to lean as far as it can before it goes over.
    private static func leaningRoom(forHeight height: CGFloat) -> CGFloat {
        (height * 0.5).rounded(.up)
    }

    // MARK: - Snowballs

    /// The size of window a stack of snowballs needs. A single snowball's fits it closely; a
    /// stack's is wider than the stack, so that it has room to lean either way.
    private static func ballsSize(_ radii: [CGFloat]) -> (size: CGSize, room: CGFloat) {
        let widest = radii.max() ?? RolledSnowball.startRadius
        let height = SnowballStack.height(of: radii)
        let room = radii.count > 1 ? leaningRoom(forHeight: height) : 0
        return (CGSize(
            width: (widest * 2 + ballMargin * 2 + room * 2).rounded(.up),
            height: (height + ballMargin * 2).rounded(.up)
        ), room)
    }

    /// Makes the window for one snowball or a stack of two, with the middle of its underside at `underside`.
    private func makeSnowballs(_ radii: [CGFloat], id: String, underside: CGPoint) -> Standing {
        let size = Self.ballsSize(radii).size
        let frame = NSRect(
            x: underside.x - size.width / 2, y: underside.y - Self.ballMargin, width: size.width, height: size.height
        )
        let (panel, view) = makePanel(frame: frame, id: id) {
            L10n.text("snowball.remove", "Remove Snowball")
        }
        let rocker = CALayer()
        rocker.actions = CALayer.noImplicitAnimations
        let figure = CALayer()
        figure.actions = CALayer.noImplicitAnimations
        rocker.addSublayer(figure)
        view.layer?.addSublayer(rocker)
        panel.orderFrontRegardless()

        var piece = Standing(
            panel: panel, sizer: nil, rocker: rocker, figure: figure, kind: .snowballs(radii),
            roll: RolledSnowball(radius: radii[0]), feet: CGPoint(x: size.width / 2, y: Self.ballMargin), spot: underside
        )
        layoutBalls(&piece)
        return piece
    }

    /// Draws a piece's snowballs at their present sizes, and fits its window round them without
    /// moving the spot it stands on.
    private func layoutBalls(_ piece: inout Standing) {
        guard case .snowballs(let radii) = piece.kind else { return }
        let (size, room) = Self.ballsSize(radii)
        piece.room = room
        piece.feet = CGPoint(x: size.width / 2, y: Self.ballMargin)
        piece.fittedRadius = radii[0]
        piece.panel.setFrame(NSRect(origin: origin(of: piece), size: size), display: false)

        CALayer.withoutAnimation {
            // It leans about the middle of its bottom ball.
            let rocker = piece.rocker
            let pivot = CGPoint(x: size.width / 2, y: piece.feet.y + radii[0])
            rocker.bounds = CGRect(origin: .zero, size: size)
            rocker.anchorPoint = CGPoint(x: 0.5, y: pivot.y / size.height)
            rocker.position = pivot

            let figure = piece.figure
            figure.bounds = CGRect(origin: .zero, size: size)
            // It squashes about the spot it stands on.
            figure.anchorPoint = CGPoint(x: 0.5, y: piece.feet.y / size.height)
            figure.position = piece.feet

            let wanted = radii.count
            while (figure.sublayers?.count ?? 0) > wanted { figure.sublayers?.last?.removeFromSuperlayer() }
            while (figure.sublayers?.count ?? 0) < wanted {
                let ball = CALayer()
                ball.actions = CALayer.noImplicitAnimations
                ball.contents = Artwork.snowball()
                // The flecks turn as the ball rolls; the light on the ball does not.
                let marks = CALayer()
                marks.actions = CALayer.noImplicitAnimations
                marks.contents = Artwork.snowballMarks()
                ball.addSublayer(marks)
                figure.addSublayer(ball)
            }
            let heights = SnowballStack.centerHeights(for: radii)
            for (index, ball) in (figure.sublayers ?? []).enumerated() {
                // The picture has a little clear space around the ball itself.
                let side = radii[index] * 2 * (24.0 / 22.0)
                ball.bounds = CGRect(x: 0, y: 0, width: side, height: side)
                ball.position = CGPoint(x: size.width / 2, y: piece.feet.y + heights[index])
                ball.sublayers?.first?.frame = ball.bounds
            }
            // Only a single ball rolls.
            piece.marks = radii.count == 1 ? figure.sublayers?.first?.sublayers?.first : nil
            piece.marks?.setAffineTransform(CGAffineTransform(rotationAngle: piece.roll.angle))
        }
    }

    /// Whether a piece is one loose snowball, which is what rolls, flies and breaks.
    private func isSingleBall(_ piece: Standing) -> Bool {
        if case .snowballs(let radii) = piece.kind { return radii.count == 1 }
        return false
    }

    // MARK: - Where a piece is

    /// Where the corner of a piece's window belongs.
    private func origin(of piece: Standing) -> CGPoint {
        CGPoint(
            x: piece.spot.x + piece.drawn.dx - piece.feet.x,
            y: piece.spot.y + piece.drawn.dy - piece.feet.y
        )
    }

    /// Puts a piece's window where the piece is.
    private func place(_ piece: Standing) {
        let wanted = origin(of: piece)
        if piece.panel.frame.origin != wanted { piece.panel.setFrameOrigin(wanted) }
    }

    /// The middle of a piece's underside as it is drawn, which is where the user sees it.
    private func shownSpot(of piece: Standing) -> CGPoint {
        CGPoint(x: piece.spot.x + piece.drawn.dx, y: piece.spot.y + piece.drawn.dy)
    }

    // MARK: - What the field knows

    /// Tells the field about a piece as it now stands or lies, so that other things can run into
    /// it and whatever it is on can shake it. Its rocking, if it is rocking, goes on.
    private func enroll(_ id: String) {
        guard let piece = standing[id], !piece.isCarried, piece.fall == nil, !piece.isCovered else { return }
        // A snowman that has gone to slush is in nothing's way.
        guard !isSlush(piece) else {
            withdraw(id)
            return
        }
        switch piece.kind {
        case .snowman:
            var stander = SnowballField.Stander.snowman(feet: piece.spot, scale: piece.scale, on: piece.perch)
            if let balance = field.standers[id]?.balance { stander.balance = balance }
            field.stand(stander, as: id)
        case .snowballs(let radii) where radii.count > 1:
            var stander = SnowballField.Stander.stack(feet: piece.spot, radii: radii, on: piece.perch)
            if let balance = field.standers[id]?.balance { stander.balance = balance }
            field.removeBall(id)
            field.stand(stander, as: id)
        case .snowballs:
            field.removeStander(id)
            field.put(SnowballBody(
                center: CGPoint(x: piece.spot.x, y: piece.spot.y + piece.roll.radius), roll: piece.roll,
                phase: piece.perch.map { .resting(on: $0) } ?? .airborne
            ), as: id)
        case .garment:
            // A hat lying about is in nothing's way, and nothing knocks it.
            break
        }
    }

    /// Takes a piece out of the field: it is in a hand, out of sight, or gone.
    private func withdraw(_ id: String) {
        field.removeBall(id)
        field.removeStander(id)
    }

    /// Lets a single snowball go into the air from where it is.
    /// - Parameters:
    ///   - fragile: A hand let go of it in mid-air, so it breaks wherever it comes down.
    ///   - thrown: It was let fly, and for an instant is still leaving the hand.
    private func launch(_ id: String, velocity: CGVector, fragile: Bool, thrown: Bool = false) {
        guard var piece = standing[id], isSingleBall(piece) else { return }
        // It is where it is seen to be.
        piece.spot = shownSpot(of: piece)
        piece.drawn = .zero
        piece.perch = nil
        piece.isCovered = false
        standing[id] = piece
        field.removeStander(id)
        field.put(SnowballBody(
            center: CGPoint(x: piece.spot.x, y: piece.spot.y + piece.roll.radius), velocity: velocity,
            roll: piece.roll, isFragile: fragile
        ), as: id, launchedAt: thrown ? CGFloat(CACurrentMediaTime()) : nil)
        show(id)
        wake()
    }

    /// Starts the clock that moves the field on, if it is not running.
    private func wake() {
        guard isVisible, physicsTimer == nil else { return }
        lastTick = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        // .common keeps it going while a window is being dragged.
        RunLoop.main.add(timer, forMode: .common)
        physicsTimer = timer
    }

    private func wakeIfBusy() {
        if field.isBusy { wake() }
    }

    /// One step of everything that is moving.
    private func tick() {
        let now = CACurrentMediaTime()
        let interval = min(CGFloat(now - lastTick), 0.05)
        lastTick = now
        guard interval > 0 else { return }

        let events = field.step(interval, at: CGFloat(now), surfaces: surfaces) { [weak self] owner, stretch in
            guard let self else { return 0 }
            let middle = (stretch.lowerBound + stretch.upperBound) / 2
            let height = self.surfaces.first { $0.owner == owner && Perching.isExposed(middle, on: $0) }?.y
                ?? self.surfaces.first { $0.owner == owner }?.y ?? 0
            return self.onGather?(owner, stretch, CGPoint(x: middle, y: height)) ?? 0
        }
        for event in events { handle(event, at: now) }
        mirror(at: now)
        if let onBallsMoved {
            let moving = field.balls.compactMap { id, body -> MovingBall? in
                if case .resting = body.phase { return nil }
                guard standing[id]?.isCovered != true, hypot(body.velocity.dx, body.velocity.dy) > 20 else { return nil }
                return MovingBall(id: id, center: body.center, radius: body.radius, velocity: body.velocity)
            }
            if !moving.isEmpty { onBallsMoved(moving) }
        }
        if !field.isBusy {
            physicsTimer?.invalidate()
            physicsTimer = nil
        }
    }

    /// Acts on something the field says happened.
    private func handle(_ event: SnowballField.Event, at now: CFTimeInterval) {
        switch event {
        case .landed(let id, let owner, let speed):
            // Where it is drawn must be settled before the snow under it is disturbed.
            mirror(id, at: now)
            guard let piece = standing[id] else { return }
            land(id, hard: speed > 420)
            if speed > 150 {
                let radius = piece.roll.radius
                onKick?(Kick(
                    owner: owner, stretch: (piece.spot.x - radius)...(piece.spot.x + radius), point: piece.spot,
                    share: min(speed / 1100, 0.6), speed: min(speed * 0.3, 220)
                ))
            }

        case .broke(let id, let ball, let point, let velocity, let onAnEdge):
            let offset = standing[id]?.drawn ?? .zero
            onBurst?(Burst(
                point: CGPoint(x: point.x + offset.dx, y: point.y + offset.dy),
                radius: ball.radius, velocity: velocity, onAnEdge: onAnEdge
            ))
            looseOrder.removeAll { $0 == id }
            discard(id)

        case .rolledOff, .cameToRest:
            break

        case .bumped(let first, let second, let speed):
            guard speed > 200 else { return }
            land(first, hard: false)
            land(second, hard: false)

        case .struck(let id, let speed, let point, let velocity):
            // It flinches, and a snowman throws up its arm.
            if speed > 500 { land(id, hard: true) }
            // And the snow is knocked off its hat.
            if speed > 300 { dropCap(id) }
            wave(id)
            touched[id] = now
            // A blow on the head takes the hat with it.
            knockHat(off: id, at: point, velocity: velocity, speed: speed)

        case .stacked(let id, let target):
            looseOrder.removeAll { $0 == id }
            discard(id)
            guard var below = standing[target], let stander = field.standers[target] else { return }
            // A ball that was still rolling stopped where it was, under the weight.
            below.spot = stander.feet
            below.kind = .snowballs(stander.radii)
            layoutBalls(&below)
            standing[target] = below
            touched[target] = now
            land(target, hard: false)
            if stander.radii.count >= SnowballStack.complete { finish(target, radii: stander.radii) }

        case .toppled(let id, let names):
            comeApart(id, into: names, at: now)
        }
    }

    /// Something standing has gone over: its window goes, and the snowballs it was made of get
    /// windows of their own, already tumbling.
    private func comeApart(_ id: String, into names: [String], at now: CFTimeInterval) {
        guard let piece = standing[id] else {
            names.forEach { field.removeBall($0) }
            return
        }
        for name in names {
            guard var body = field.balls[name] else { continue }
            var drawn = CGVector.zero
            if body.owner != nil {
                // The one still on the edge is drawn with the edge, as the snowman was.
                drawn = piece.drawn
            } else if piece.drawn != .zero {
                // The ones in the air are where they are seen to be.
                field.shift(name, by: piece.drawn)
                body = field.balls[name] ?? body
            }
            var ball = makeSnowballs(
                [body.radius], id: name, underside: CGPoint(x: body.center.x, y: body.center.y - body.radius)
            )
            ball.roll = body.roll
            ball.drawn = drawn
            ball.perch = body.owner
            ball.perchOrigin = piece.perchOrigin
            ball.perchWidth = piece.perchWidth
            layoutBalls(&ball)
            standing[name] = ball
            looseOrder.append(name)
            touched[name] = now
        }
        // A puff of loose snow where it came apart.
        let middle = shownSpot(of: piece)
        onPuff?(CGPoint(x: middle.x, y: middle.y + piece.panel.frame.height * 0.45))

        let wasSnowman = !looseOrder.contains(id)
        // What it wore lands round about.
        if wasSnowman { scatterOutfit(of: id) }
        looseOrder.removeAll { $0 == id }
        discard(id)
        // The snowballs it came apart into do not last, if it is not cold enough.
        if thawTime != nil { wakeThaw() }
        // Last, because saving it tells the rest of the app, which may look at the stage again.
        if wasSnowman { settings.snowmen = settings.snowmen.filter { $0.id != id } }
    }

    /// Puts every snowball where the field has it, and leans whatever is rocking.
    private func mirror(at now: CFTimeInterval) {
        for id in looseOrder { mirror(id, at: now) }
        for id in Array(field.standers.keys) { showLean(id) }
        // A lean that has died away is put straight.
        for (id, piece) in standing where piece.shownLean != 0 && field.standers[id] == nil { showLean(id) }

        // Thrown clean off every screen, a snowball is gone.
        for id in looseOrder {
            guard let ball = field.balls[id], ball.isAirborne else { continue }
            let onSomeScreen = NSScreen.screens.contains { $0.frame.insetBy(dx: -260, dy: -260).contains(ball.center) }
            if !onSomeScreen {
                looseOrder.removeAll { $0 == id }
                discard(id)
            }
        }
    }

    /// Puts one snowball where the field has it.
    private func mirror(_ id: String, at now: CFTimeInterval) {
        guard var piece = standing[id], !piece.isCarried, let body = field.balls[id] else { return }
        let underside = CGPoint(x: body.center.x, y: body.center.y - body.radius)
        guard underside != piece.spot || body.roll != piece.roll || body.owner != piece.perch else { return }

        if body.owner != piece.perch {
            if let owner = body.owner, let edge = edge(of: owner, under: underside) {
                // It has come down on something, and from now on is drawn with it.
                piece.perch = owner
                piece.perchOrigin = CGPoint(x: edge.originX, y: edge.y)
                piece.perchWidth = edge.width
                piece.drawn = drawOffset(for: owner)
            } else {
                // It has left what it was on, from where it was seen to be.
                if piece.drawn != .zero {
                    field.shift(id, by: piece.drawn)
                    piece.spot = shownSpot(of: piece)
                    piece.drawn = .zero
                    piece.perch = nil
                    standing[id] = piece
                    mirror(id, at: now)
                    return
                }
                piece.perch = body.owner
                // Its edge is not to be found just now. It lies at the height of its own
                // underside, and that is remembered, so that when the edge is found again the
                // ball is not taken to have been lifted or lowered by it.
                piece.perchOrigin = underside
            }
        }
        piece.spot = underside
        piece.roll = body.roll
        piece.kind = .snowballs([body.radius])
        piece.isCovered = false
        if abs(body.radius - piece.fittedRadius) >= 0.25 {
            layoutBalls(&piece)
        } else {
            place(piece)
            let angle = piece.roll.angle
            let marks = piece.marks
            CALayer.withoutAnimation { marks?.setAffineTransform(CGAffineTransform(rotationAngle: angle)) }
        }
        standing[id] = piece
        touched[id] = now
    }

    /// Draws something standing at the lean the field has it at.
    private func showLean(_ id: String) {
        guard var piece = standing[id], !piece.isCarried else { return }
        let lean = field.standers[id]?.balance.tilt ?? 0
        guard lean != piece.shownLean else { return }
        let base: CGFloat
        switch piece.kind {
        case .snowman: base = Self.snowmanBase
        case .snowballs(let radii): base = radii[0]
        case .garment: return
        }
        // It rocks the way anything with a round bottom does: the bottom ball rolls a little
        // along what it stands on, and everything above turns with it. Leaning towards +x is clockwise.
        let rocker = piece.rocker
        CALayer.withoutAnimation {
            rocker.setAffineTransform(
                lean == 0
                    ? .identity
                    : CGAffineTransform(rotationAngle: -lean).concatenating(CGAffineTransform(translationX: base * lean, y: 0))
            )
        }
        piece.shownLean = lean
        standing[id] = piece
        // Rocked that far, it loses the snow off its hat.
        if abs(lean) > Self.capLosingLean { dropCap(id) }
        // And rocked almost over, the hat itself.
        if abs(lean) > SnowmanDressing.hatLosingLean, piece.outfit.hat != nil, isDressable(piece) {
            sendFlying(.hat, from: id, at: SnowmanDressing.hatFlight(slidingOffAt: lean))
        }
    }

    // MARK: - What a piece stands on

    /// Tells the stage where the window tops, the Dock and the bottom of each screen are now.
    /// - Parameters:
    ///   - displaySurfaces: In global display coordinates (y down), as the window list reports them.
    ///   - velocities: How fast each window that moved is going, in points per second with y pointing up.
    func setSurfaces(_ displaySurfaces: [Surface], velocities: [Surface.Owner: CGVector] = [:]) {
        // Flip to the coordinates windows are placed in: origin at the bottom-left of the main screen.
        let mainHeight = NSScreen.screens.first?.frame.height ?? 0
        let flip = CGRect(x: 0, y: 0, width: 0, height: mainHeight)
        // For what stands and rolls, the Dock is a solid block with the bottom of the screen right beside it.
        var edges = Perching.withSolidDock(displaySurfaces.map { $0.inScene(of: flip) })
        // Under everything there is the bottom of the screen, whether or not the weather is
        // showing on that screen. Nothing falls for ever.
        for screen in NSScreen.screens {
            let frame = screen.frame
            let hasFloor = edges.contains {
                $0.owner == .ground && abs($0.y - frame.minY) < 2
                    && $0.originX < frame.maxX - 1 && $0.originX + $0.width > frame.minX + 1
            }
            guard !hasFloor else { continue }
            edges.append(Surface(
                owner: .ground, y: frame.minY, originX: frame.minX, width: frame.width, exposed: [frame.minX...frame.maxX]
            ))
        }
        surfaces = edges
        follow()

        guard isVisible, !velocities.isEmpty else { return }
        let now = CACurrentMediaTime()
        for (owner, velocity) in velocities {
            field.ledgeMoved(owner, at: velocity, time: CGFloat(now))
            // Jolted by a window that is thrown up or yanked down, what stands on it gives a hop.
            guard abs(velocity.dy) >= Self.joltingSpeed else { continue }
            for (id, piece) in standing where piece.perch == owner && !piece.isCovered && piece.fall == nil {
                guard now - (lastHop[id] ?? 0) > 0.55, field.balls[id]?.isAirborne != true else { continue }
                lastHop[id] = now
                hop(piece)
                dropCap(id)
            }
        }
        wakeIfBusy()
    }

    /// A window is being dragged right now, and this is where the left end of its top edge is in
    /// this frame, in AppKit screen coordinates; `nil` once it has stopped. What stands on the
    /// window is drawn there, and not where the window was last read to be.
    /// - Parameter screen: Which screen's overlay is reporting. A window can be on two at once.
    func follow(_ owner: Surface.Owner, to origin: CGPoint?, screen: String) {
        if let origin {
            followed[owner, default: [:]][screen] = origin
        } else {
            followed[owner]?[screen] = nil
            if followed[owner]?.isEmpty == true { followed[owner] = nil }
        }
        let offset = drawOffset(for: owner)
        for (id, piece) in standing where piece.perch == owner && !piece.isCarried && piece.drawn != offset {
            var piece = piece
            piece.drawn = offset
            place(piece)
            standing[id] = piece
        }
    }

    /// How far from where a window was last read to be its top edge really is in this frame.
    private func drawOffset(for owner: Surface.Owner) -> CGVector {
        guard let origin = followed[owner]?.values.first, let edge = surfaces.first(where: { $0.owner == owner }) else {
            return .zero
        }
        return CGVector(dx: origin.x - edge.originX, dy: origin.y - edge.y)
    }

    /// The edge with this owner that is under a spot. A window that straddles two screens has an
    /// edge on each, and every screen has a bottom of its own, so there can be several.
    private func edge(of owner: Surface.Owner, under spot: CGPoint) -> Surface? {
        let edges = surfaces.filter { $0.owner == owner }
        if case .window = owner { return edges.first }
        // The top of the Dock carries a little further than its own edge is known to reach
        // (`Perching.withSolidDock`), so a spot is on it if it is on what shows of it too.
        return edges
            .filter { (spot.x >= $0.originX && spot.x <= $0.originX + $0.width) || Perching.isExposed(spot.x, on: $0) }
            .min { abs($0.y - spot.y) < abs($1.y - spot.y) }
    }

    /// Brings every piece in line with what it stands on: moved along with it, hidden while its
    /// spot is covered, dropped if it has gone.
    private func follow() {
        guard isVisible, !surfaces.isEmpty else { return }
        for id in Array(standing.keys) {
            guard var piece = standing[id], !piece.isCarried, piece.fall == nil else { continue }
            // A snowball in the air is the field's to move.
            let body = field.balls[id]
            if body?.isAirborne == true { continue }

            guard let owner = piece.perch else {
                // Not standing on anything yet: just made, or just loaded from the saved positions.
                settle(id)
                continue
            }

            if let surface = edge(of: owner, under: piece.spot) {
                // A window carries what stands on it wherever it goes. The Dock only ever lifts or
                // lowers it: when the Dock grows, a snowman on it stays where it is.
                var shift = CGVector(dx: surface.originX - piece.perchOrigin.x, dy: surface.y - piece.perchOrigin.y)
                if case .window = owner {
                    // And a window that is being resized leaves it where it is on the screen.
                    if abs(surface.width - piece.perchWidth) > 0.5 { shift.dx = 0 }
                } else {
                    shift.dx = 0
                }
                if shift != .zero {
                    piece.spot.x += shift.dx
                    piece.spot.y += shift.dy
                    field.shift(id, by: shift)
                    scheduleSave()
                }
                piece.perchOrigin = CGPoint(x: surface.originX, y: surface.y)
                piece.perchWidth = surface.width
                piece.drawn = drawOffset(for: owner)
                place(piece)

                var isRolling = false
                if case .rolling? = body?.phase { isRolling = true }
                if isRolling {
                    // A ball that is rolling finds the end of its edge by itself.
                    standing[id] = piece
                    continue
                }

                let support = surface.support
                let onLedge = piece.spot.x >= support.lowerBound - 2 && piece.spot.x <= support.upperBound + 2
                let margin: CGFloat = isSingleBall(piece) ? 0 : 4
                let showing = surfaces.contains {
                    $0.owner == owner && abs($0.y - surface.y) < 1 && Perching.isExposed(piece.spot.x, on: $0, margin: margin)
                }
                var hasWindow = false
                if case .window = owner { hasWindow = true }
                if !showing, !hasWindow || !onLedge {
                    // The window has shrunk from under it, or it is off the end of the Dock, or the
                    // Dock has gone: it drops rather than hiding.
                    drop(from: owner, id, &piece)
                    continue
                }
                setCovered(!showing, id, &piece)
            } else if case .window(let windowID) = owner, Self.windowExists(windowID) {
                // Its window is still open, only covered, minimised or on another Space. It waits there.
                setCovered(true, id, &piece)
            } else {
                // What it stood on has gone: it drops to whatever is below.
                drop(from: owner, id, &piece)
            }
        }
        wakeIfBusy()
    }

    /// What a piece stood on is no longer under it.
    private func drop(from owner: Surface.Owner, _ id: String, _ piece: inout Standing) {
        piece.spot = shownSpot(of: piece)
        piece.drawn = .zero
        piece.perch = nil
        piece.isCovered = false
        standing[id] = piece
        withdraw(id)
        show(id)
        settle(id)
    }

    /// Hides a piece whose spot is covered and brings it back when it shows again. Out of sight
    /// it is out of the way too: nothing runs into what cannot be seen.
    private func setCovered(_ covered: Bool, _ id: String, _ piece: inout Standing) {
        let changed = covered != piece.isCovered
        piece.isCovered = covered
        standing[id] = piece
        show(id)
        guard changed else { return }
        if covered { withdraw(id) } else { enroll(id) }
    }

    private func show(_ id: String) {
        guard let piece = standing[id] else { return }
        if isVisible, !piece.isCovered, !piece.isAway {
            if !piece.panel.isVisible { piece.panel.orderFrontRegardless() }
        } else if piece.panel.isVisible {
            piece.panel.orderOut(nil)
        }
    }

    /// Whether a window is still open anywhere, on screen or not. Asks for nothing but its existence.
    private static func windowExists(_ id: WindowID) -> Bool {
        let found = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(id)) as? [[String: Any]]
        return !(found ?? []).isEmpty
    }

    /// Finds what is under a piece and stands it there, dropping it if that is some way down.
    ///
    /// A single snowball falls as the field has it fall, and breaks if it comes down hard. A
    /// snowman or a stack drops straight down and lands whole.
    private func settle(_ id: String) {
        guard var piece = standing[id] else { return }
        let below = Perching.landing(below: piece.spot, in: surfaces)
        let drop = below.map { piece.spot.y - $0.y } ?? 0

        if isSingleBall(piece), below == nil || drop > 1.5 {
            launch(id, velocity: .zero, fragile: false)
            return
        }
        guard let surface = below else { return }
        piece.perch = surface.owner
        piece.perchOrigin = CGPoint(x: surface.originX, y: surface.y)
        piece.perchWidth = surface.width
        piece.isCovered = false
        // What is left of a melted snowman has nothing to fall with: it is simply found lower down.
        if drop > 1.5, !isSlush(piece) {
            standing[id] = piece
            fall(id, by: drop)
            return
        }
        piece.spot.y = surface.y
        piece.drawn = drawOffset(for: surface.owner)
        place(piece)
        standing[id] = piece
        enroll(id)
        // Anything it was set down on top of eases out from under it.
        wake()
        scheduleSave()
    }

    /// Drops a snowman or a stack `distance` points, speeding up as it goes, with a squash as it lands.
    private func fall(_ id: String, by distance: CGFloat) {
        guard var piece = standing[id] else { return }
        piece.fall?.invalidate()
        withdraw(id)
        let start = piece.spot
        let began = CACurrentMediaTime()
        // A hat comes down more slowly than a snowman.
        let gravity = isGarment(piece) ? SnowmanDressing.gravity : Self.fallGravity
        let duration = (2 * distance / gravity).squareRoot()

        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, var falling = self.standing[id] else {
                    timer.invalidate()
                    return
                }
                let elapsed = CGFloat(CACurrentMediaTime() - began)
                if elapsed >= duration {
                    timer.invalidate()
                    falling.spot = CGPoint(x: start.x, y: start.y - distance)
                    falling.fall = nil
                    self.place(falling)
                    self.standing[id] = falling
                    self.arrive(id, after: distance)
                } else {
                    falling.spot = CGPoint(x: start.x, y: start.y - 0.5 * gravity * elapsed * elapsed)
                    self.place(falling)
                    self.standing[id] = falling
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        piece.fall = timer
        standing[id] = piece
    }

    /// A snowman or a stack has come down after a fall of `distance` points.
    private func arrive(_ id: String, after distance: CGFloat) {
        guard let piece = standing[id] else { return }
        guard !isGarment(piece) else {
            touchDown(id, after: distance)
            return
        }
        let hard = distance > 60
        land(id, hard: hard)
        if distance > 12 { dropCap(id) }
        if let owner = piece.perch, distance > 12 {
            // It thumps down into the snow, and some of it flies.
            let reach = (piece.panel.frame.width - piece.room * 2) * 0.3
            onKick?(Kick(
                owner: owner, stretch: (piece.spot.x - reach)...(piece.spot.x + reach), point: piece.spot,
                share: min(distance / 400, 0.7), speed: min(60 + distance * 0.5, 260)
            ))
        }
        enroll(id)
        // A hard landing leaves it rocking.
        if hard { field.nudge(id, by: (Bool.random() ? 1 : -1) * min(distance / 90, 3)) }
        scheduleSave()
        // Whatever it stands on may have moved while it was in the air.
        follow()
        wake()
    }

    /// The squash and spring back of a landing.
    private func land(_ id: String, hard: Bool) {
        guard let figure = standing[id]?.figure else { return }
        let depth: CGFloat = hard ? 0.16 : 0.08
        let squash = CAKeyframeAnimation(keyPath: "transform.scale.y")
        squash.values = [1, 1 - depth, 1 + depth * 0.45, 1 - depth * 0.2, 1]
        let spread = CAKeyframeAnimation(keyPath: "transform.scale.x")
        spread.values = [1, 1 + depth * 0.7, 1 - depth * 0.25, 1 + depth * 0.1, 1]
        let bounce = CAAnimationGroup()
        bounce.animations = [squash, spread]
        bounce.duration = hard ? 0.5 : 0.36
        bounce.timingFunction = CAMediaTimingFunction(name: .easeOut)
        figure.add(bounce, forKey: "land")
    }

    // MARK: - Picking up, carrying, putting down

    /// - Parameter hold: Where in the piece's window the pointer took hold, when a real mouse did.
    private func grab(_ id: String, hold: CGPoint? = nil) {
        guard var piece = standing[id] else { return }
        guard !isGarment(piece) else {
            grabGarment(id)
            return
        }
        // There is nothing of a melted snowman to take hold of.
        guard !isSlush(piece) else { return }
        // Taken hold of by something it wears, that comes off in the hand and the snowman stays.
        if let hold, let garment = garment(under: hold, on: piece), let loose = pluck(garment, from: id) {
            redirect[id] = loose
            grabGarment(loose)
            // It was pulled at, and rocks a little.
            if field.standers[id] != nil {
                field.nudge(id, by: (Bool.random() ? 1 : -1) * 0.7)
                wake()
            }
            return
        }
        piece.fall?.invalidate()
        piece.fall = nil
        // Taken from where it is seen to be, and standing straight in the hand.
        piece.spot = shownSpot(of: piece)
        piece.drawn = .zero
        piece.isCarried = true
        piece.isCovered = false
        piece.perch = nil
        piece.rollingFrom = nil
        if let body = field.balls[id] { piece.roll = body.roll }
        if piece.shownLean != 0 {
            let rocker = piece.rocker
            CALayer.withoutAnimation { rocker.setAffineTransform(.identity) }
            piece.shownLean = 0
        }
        standing[id] = piece
        withdraw(id)
        if pushing == id { pushing = nil }
        touched[id] = CACurrentMediaTime()
        carrySamples.removeAll()
        guard case .snowman = piece.kind else { return }
        // Picked up, it loses the snow off its hat.
        dropCap(id)
        // A snowman lifts a little while it is carried.
        let lift = CABasicAnimation(keyPath: "transform.scale")
        lift.fromValue = 1
        lift.toValue = 1.05
        lift.duration = 0.12
        lift.fillMode = .forwards
        lift.isRemovedOnCompletion = false
        piece.figure.add(lift, forKey: "carried")
    }

    /// The mouse moved while holding a piece.
    private func carry(_ id: String, pointer: CGPoint, origin: CGPoint) {
        guard var piece = standing[id], piece.isCarried else { return }
        carrySamples.append((CACurrentMediaTime(), pointer))
        if carrySamples.count > 12 { carrySamples.removeFirst(carrySamples.count - 12) }
        guard isSingleBall(piece) else {
            // Snowmen and stacks simply go where the pointer takes them.
            piece.spot = CGPoint(x: origin.x + piece.feet.x, y: origin.y + piece.feet.y)
            place(piece)
            standing[id] = piece
            return
        }

        // A single snowball is held by its middle. Near an edge it stays on the edge and rolls;
        // pulled clear, it comes away and is carried.
        let radius = piece.roll.radius
        var center = pointer
        if let surface = Perching.rollingSurface(under: center, radius: radius, in: surfaces) {
            center.y = surface.y + radius
            if let last = piece.rollingFrom, last.owner == surface.owner {
                let distance = center.x - last.x
                if abs(distance) >= 0.5 {
                    // A full-size ball leaves the snow where it is.
                    let snow = piece.roll.isFullSize ? 0 : onGather?(
                        surface.owner, piece.roll.track(from: last.x, to: center.x), CGPoint(x: center.x, y: surface.y)
                    ) ?? 0
                    piece.roll.roll(by: distance, gathering: snow)
                    piece.kind = .snowballs([piece.roll.radius])
                    piece.rollingFrom = (surface.owner, center.x)
                }
            } else {
                piece.rollingFrom = (surface.owner, center.x)
            }
            center.y = surface.y + piece.roll.radius
        } else {
            piece.rollingFrom = nil
        }

        // Put the window so the ball's underside is where it should be, then fit it to the ball.
        piece.spot = CGPoint(x: center.x, y: center.y - piece.roll.radius)
        layoutBalls(&piece)
        standing[id] = piece
    }

    /// - Parameter pointer: Where the pointer is as the mouse button comes up, when a real mouse let go.
    private func drop(_ id: String, pointer: CGPoint? = nil) {
        guard var piece = standing[id] else { return }
        let rolledOn = piece.rollingFrom?.owner
        piece.isCarried = false
        piece.rollingFrom = nil
        standing[id] = piece
        piece.figure.removeAnimation(forKey: "carried")
        touched[id] = CACurrentMediaTime()
        defer { showLean(id) }

        if isSingleBall(piece) {
            if let pointer { carrySamples.append((CACurrentMediaTime(), pointer)) }
            let velocity = ThrownSnowball.releaseVelocity(from: carrySamples)
            let pace = hypot(velocity.dx, velocity.dy)
            let radius = piece.roll.radius
            let edge = rolledOn.flatMap { owner in
                Perching.rollingSurface(
                    under: CGPoint(x: piece.spot.x, y: piece.spot.y + radius), radius: radius, in: surfaces
                ).flatMap { $0.owner == owner ? $0 : nil }
            }

            // Let go mid-swing, it is thrown. Off an edge it has to be swung upwards for that:
            // swung along the edge it is bowled.
            let isThrown = pace >= ThrownSnowball.throwingSpeed && (edge == nil || velocity.dy > pace * 0.45)
            if isThrown {
                let scale = min(Self.fastestThrow / pace, 1)
                launch(
                    id, velocity: CGVector(dx: velocity.dx * scale, dy: velocity.dy * scale), fragile: true, thrown: true
                )
                return
            }
            // Let go on an edge, it rolls on with the speed the hand gave it.
            if let edge {
                piece.perch = edge.owner
                piece.perchOrigin = CGPoint(x: edge.originX, y: edge.y)
                piece.perchWidth = edge.width
                piece.spot.y = edge.y
                standing[id] = piece
                enroll(id)
                let speed = min(max(velocity.dx, -Self.fastestRoll), Self.fastestRoll)
                field.change(ball: id) { $0.shove(at: speed) }
                wake()
                return
            }
            // Let go over another one, it stacks on it.
            if stack(id) { return }
            // Anywhere else it falls, and a snowball that is dropped breaks where it lands. Only
            // one set down, let go a finger's width above what it will rest on, stays whole.
            let height = Perching.landing(below: piece.spot, in: surfaces).map { piece.spot.y - $0.y } ?? .infinity
            if height <= 1.5 {
                settle(id)
            } else {
                launch(id, velocity: velocity, fragile: SnowballDrop.breaks(fallingFrom: height))
            }
            return
        }

        // A stack let go over another snowball goes on top of it.
        if case .snowballs = piece.kind, stack(id) { return }
        // A snowman or a stack drops straight down and lands whole.
        settle(id)
        // Put down where nothing was below it: it stays put, and its place is still remembered.
        if standing[id]?.perch == nil { scheduleSave() }
    }

    /// Puts the snowballs of piece `id` on top of another piece they were let go over, if there is one
    /// and the sizes allow. Three stacked become a snowman.
    /// - Returns: Whether they were stacked.
    private func stack(_ id: String) -> Bool {
        guard let dropped = standing[id], case .snowballs(let upper) = dropped.kind else { return false }
        let underside = shownSpot(of: dropped)
        let center = CGPoint(x: underside.x, y: underside.y + upper[0])

        var best: (id: String, distance: CGFloat)?
        for other in looseOrder where other != id {
            guard let below = standing[other], case .snowballs(let lower) = below.kind,
                  !below.isCarried, below.fall == nil, !below.isCovered, field.balls[other]?.isAirborne != true,
                  lower.count + upper.count <= SnowballStack.complete,
                  let topRadius = lower.last, SnowballStack.canRest(upper[0], on: topRadius) else { continue }
            let foot = shownSpot(of: below)
            let top = CGPoint(x: foot.x, y: foot.y + SnowballStack.height(of: lower))
            guard SnowballStack.lands(ballAt: center, radius: upper[0], onStackWithTop: top, topRadius: topRadius) else { continue }
            let distance = hypot(center.x - top.x, center.y - top.y)
            if best == nil || distance < best!.distance { best = (other, distance) }
        }
        guard let target = best?.id, var below = standing[target], case .snowballs(let lower) = below.kind else {
            return false
        }

        let merged = lower + upper
        discard(id)
        looseOrder.removeAll { $0 == id }
        // A ball that was still rolling stops where it is, under the weight.
        if let body = field.balls[target] {
            below.spot = CGPoint(x: body.center.x, y: body.center.y - body.radius)
            below.roll = body.roll
        }
        below.kind = .snowballs(merged)
        layoutBalls(&below)
        standing[target] = below
        touched[target] = CACurrentMediaTime()
        enroll(target)
        land(target, hard: false)

        if merged.count >= SnowballStack.complete { finish(target, radii: merged) }
        return true
    }

    /// Turns a finished stack of three into a snowman standing in the same spot.
    private func finish(_ id: String, radii: [CGFloat]) {
        guard let piece = standing[id] else { return }
        let spot = shownSpot(of: piece)
        discard(id)
        looseOrder.removeAll { $0 == id }
        addSnowman(
            atFeet: spot, variant: Int.random(in: 0..<Artwork.snowmanVariants),
            scale: SnowballStack.snowmanScale(for: radii)
        )
    }

    // MARK: - What a snowman wears

    private func isGarment(_ piece: Standing) -> Bool {
        if case .garment = piece.kind { return true }
        return false
    }

    /// The snowman a loose garment came off, if it still belongs to one.
    private func garmentOwner(_ id: String) -> String? {
        if case .garment(_, _, let owner)? = standing[id]?.kind { return owner }
        return nil
    }

    /// Whether a snowman is in a state to have things put on it or taken off: standing in view,
    /// and not melting.
    private func isDressable(_ piece: Standing) -> Bool {
        guard case .snowman = piece.kind, piece.parts != nil, !piece.isCovered, !piece.isCarried, !piece.isAway,
              piece.fall == nil else { return false }
        return piece.melt.value(at: CGFloat(CACurrentMediaTime())) <= Self.dressableMelt
    }

    /// How high the underside of the hat a snowman has on is in its picture.
    private func hatBase(of piece: Standing) -> CGFloat {
        Artwork.snowmanHatBase[abs(piece.outfit.hat ?? 0) % Artwork.snowmanVariants]
    }

    /// What a snowman is wearing at a spot in its window, if the pointer could take that off.
    private func garment(under hold: CGPoint, on piece: Standing) -> SnowmanGarment? {
        guard isDressable(piece) else { return nil }
        let point = CGPoint(x: (hold.x - piece.room) / piece.scale, y: hold.y / piece.scale)
        return SnowmanDressing.garment(at: point, wearing: piece.outfit, hatBase: hatBase(of: piece))
    }

    /// Makes the window for something a snowman wore, with the middle of its underside at `underside`.
    private func makeGarment(
        _ garment: SnowmanGarment, look: Int, owner: String?, scale: CGFloat, id: String, underside: CGPoint
    ) -> Standing {
        let base = Artwork.looseGarmentSize(garment)
        let size = CGSize(width: base.width * scale, height: base.height * scale)
        // Its window is square, and big enough for it to turn right over in.
        let side = (hypot(size.width, size.height) + 2).rounded(.up)
        let feet = CGPoint(x: side / 2, y: (side - size.height) / 2 + Self.garmentFoot * scale)
        let frame = NSRect(x: underside.x - feet.x, y: underside.y - feet.y, width: side, height: side)
        let (panel, view) = makePanel(frame: frame, id: id) {
            switch garment {
            case .hat: return L10n.text("garment.remove.hat", "Remove Hat")
            case .scarf: return L10n.text("garment.remove.scarf", "Remove Scarf")
            case .nose: return L10n.text("garment.remove.nose", "Remove Carrot")
            case .leftArm, .rightArm: return L10n.text("garment.remove.arm", "Remove Stick")
            }
        }
        // It turns about its middle as it flies.
        let rocker = CALayer()
        rocker.actions = CALayer.noImplicitAnimations
        rocker.frame = CGRect(x: 0, y: 0, width: side, height: side)
        let figure = CALayer()
        figure.actions = CALayer.noImplicitAnimations
        figure.contents = Artwork.looseGarment(garment, look: look)
        figure.frame = CGRect(
            x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height
        )
        rocker.addSublayer(figure)
        view.layer?.addSublayer(rocker)
        if isVisible { panel.orderFrontRegardless() }
        return Standing(
            panel: panel, sizer: nil, rocker: rocker, figure: figure, kind: .garment(garment, look: look, owner: owner),
            feet: feet, spot: underside, scale: scale
        )
    }

    /// Takes something off a snowman and makes a loose thing of it, where it was being worn.
    /// - Parameter makingRoom: False when several come off at once, and the oldest are not to be
    ///   sent home one by one to make way.
    /// - Returns: The name of the loose thing, or nil if the snowman was not wearing one.
    @discardableResult
    private func pluck(_ garment: SnowmanGarment, from id: String, makingRoom: Bool = true) -> String? {
        guard standing[id]?.outfit.wears(garment) == true else { return nil }
        // The snow on a hat comes off as the hat does.
        if garment == .hat { dropCap(id) }
        guard var piece = standing[id], piece.parts != nil else { return nil }
        let now = CACurrentMediaTime()
        let place = SnowmanDressing.place(of: garment, hatBase: hatBase(of: piece))
        guard let look = piece.outfit.remove(garment) else { return nil }
        if garment == .hat { piece.cap.set(0, at: CGFloat(now)) }
        showOutfit(&piece)
        standing[id] = piece
        showCap(piece, at: now)

        if makingRoom { makeRoomForGarment() }
        let feet = shownSpot(of: piece)
        let name = "garment-" + UUID().uuidString
        standing[name] = makeGarment(
            garment, look: look, owner: id, scale: piece.scale, id: name,
            underside: CGPoint(
                x: feet.x + (place.x - Self.snowmanFeet.x) * piece.scale,
                y: feet.y + (place.y - Self.snowmanFeet.y) * piece.scale
            )
        )
        looseGarments.append(name)
        touched[name] = now
        return name
    }

    /// One more thing is about to lie about. If that is one too many, the oldest goes home.
    private func makeRoomForGarment() {
        guard looseGarments.count >= Self.garmentLimit,
              let oldest = looseGarments.first(where: { standing[$0]?.isCarried == false }) else { return }
        sendHome(oldest)
    }

    /// Writes down what a snowman wears. What it had on that is only lying about still counts as
    /// its own, so that nothing is lost if the app is closed while a hat is on the ground.
    private func saveOutfit(_ id: String) {
        guard let piece = standing[id], piece.parts != nil,
              let index = settings.snowmen.firstIndex(where: { $0.id == id }) else { return }
        var outfit = piece.outfit
        for name in looseGarments {
            guard case .garment(let garment, let look, let owner)? = standing[name]?.kind, owner == id else { continue }
            outfit.wear(garment, look: look)
        }
        var all = settings.snowmen
        // Nothing is written for one that wears just what it was made with.
        let wanted: SnowmanOutfit? = outfit == .complete(variant: all[index].variant) ? nil : outfit
        guard all[index].outfit != wanted else { return }
        all[index].outfit = wanted
        settings.snowmen = all
    }

    /// The things lying about that came off this snowman belong to nobody now: it is gone.
    private func disown(_ owner: String) {
        for name in looseGarments {
            guard var piece = standing[name], case .garment(let garment, let look, let was) = piece.kind,
                  was == owner else { continue }
            piece.kind = .garment(garment, look: look, owner: nil)
            standing[name] = piece
            strays.remove(name)
            lookBack(on: name)
        }
    }

    // MARK: Taking hold of one, carrying it, letting go

    private func grabGarment(_ id: String) {
        guard var piece = standing[id] else { return }
        piece.fall?.invalidate()
        piece.fall = nil
        piece.spot = shownSpot(of: piece)
        piece.drawn = .zero
        piece.isCarried = true
        piece.isCovered = false
        piece.perch = nil
        standing[id] = piece
        piece.rocker.removeAnimation(forKey: "turning")
        show(id)
        // In a hand, it is the hand's business where it ends up.
        strays.remove(id)
        touched[id] = CACurrentMediaTime()
        carrySamples.removeAll()
    }

    /// The mouse moved while holding whatever was taken hold of in piece `id`'s window.
    private func carryHeld(_ id: String, pointer: CGPoint, origin: CGPoint) {
        if let loose = redirect[id] {
            // What came off in the hand is held by its middle.
            carryGarment(loose, pointer: pointer, origin: nil)
        } else if let piece = standing[id], isGarment(piece) {
            carryGarment(id, pointer: pointer, origin: origin)
        } else {
            carry(id, pointer: pointer, origin: origin)
        }
    }

    /// - Parameter origin: Where the corner of its window goes, for one held where it was taken
    ///   hold of. Nil holds it by its middle.
    private func carryGarment(_ id: String, pointer: CGPoint, origin: CGPoint?) {
        guard var piece = standing[id], piece.isCarried else { return }
        carrySamples.append((CACurrentMediaTime(), pointer))
        if carrySamples.count > 12 { carrySamples.removeFirst(carrySamples.count - 12) }
        if let origin {
            piece.spot = CGPoint(x: origin.x + piece.feet.x, y: origin.y + piece.feet.y)
        } else {
            piece.spot = CGPoint(x: pointer.x, y: pointer.y - piece.panel.frame.height / 2 + piece.feet.y)
        }
        place(piece)
        standing[id] = piece
    }

    /// The mouse button came up on whatever was taken hold of in piece `id`'s window.
    private func dropHeld(_ id: String, pointer: CGPoint?) {
        if let loose = redirect.removeValue(forKey: id) {
            dropGarment(loose, pointer: pointer)
        } else if let piece = standing[id], isGarment(piece) {
            dropGarment(id, pointer: pointer)
        } else {
            drop(id, pointer: pointer)
        }
    }

    /// A garment was let go. Over a snowman that has none it goes on; let go mid-swing it is
    /// tossed; anywhere else it drops to whatever is under it.
    private func dropGarment(_ id: String, pointer: CGPoint?) {
        guard var piece = standing[id], case .garment(let garment, let look, let owner) = piece.kind,
              piece.isCarried else { return }
        piece.isCarried = false
        standing[id] = piece
        let now = CACurrentMediaTime()
        touched[id] = now
        if let pointer { carrySamples.append((now, pointer)) }
        let velocity = ThrownSnowball.releaseVelocity(from: carrySamples)
        carrySamples.removeAll()

        let middle = CGPoint(x: piece.spot.x, y: piece.spot.y - piece.feet.y + piece.panel.frame.height / 2)
        if let (wearer, place) = wearer(for: garment, at: middle) {
            looseGarments.removeAll { $0 == id }
            discard(id)
            wear(place, look: look, on: wearer)
            // The one it came off is not waiting for it any more.
            if let owner, owner != wearer { saveOutfit(owner) }
            return
        }
        let pace = hypot(velocity.dx, velocity.dy)
        if pace >= Self.tossingSpeed {
            let scale = min(Self.fastestToss / pace, 1)
            toss(id, velocity: CGVector(dx: velocity.dx * scale, dy: velocity.dy * scale))
        } else {
            settle(id)
            // Set down right on something, it has not fallen and there is no landing to wait for.
            if standing[id]?.fall == nil { lookBack(on: id) }
        }
    }

    /// The snowman a garment let go at `point` goes on: one it is over that has none, the nearest
    /// if there are two. And which of its places it takes there.
    private func wearer(for garment: SnowmanGarment, at point: CGPoint) -> (id: String, place: SnowmanGarment)? {
        var best: (id: String, place: SnowmanGarment, distance: CGFloat)?
        for saved in settings.snowmen {
            guard let piece = standing[saved.id], isDressable(piece) else { continue }
            let feet = shownSpot(of: piece)
            let across = (point.x - feet.x) / piece.scale
            let up = (point.y - feet.y) / piece.scale
            // Anywhere over the snowman will do: it knows where a hat goes.
            guard abs(across) <= 46, up >= -10, up <= 122,
                  let place = piece.outfit.place(for: garment, onTheRight: across > 0) else { continue }
            if best == nil || abs(across) < (best?.distance ?? 0) { best = (saved.id, place, abs(across)) }
        }
        return best.map { ($0.id, $0.place) }
    }

    /// The layer a snowman wears a garment as.
    private func layer(of garment: SnowmanGarment, on piece: Standing) -> CALayer? {
        switch garment {
        case .hat: return piece.parts?.hat
        case .scarf: return piece.parts?.scarf
        case .nose: return piece.parts?.nose
        case .leftArm: return piece.parts?.leftArm
        case .rightArm: return piece.arm
        }
    }

    /// Puts a garment on a snowman that has none.
    private func wear(_ garment: SnowmanGarment, look: Int, on id: String) {
        guard var piece = standing[id], piece.parts != nil, piece.outfit.wear(garment, look: look) else { return }
        let now = CACurrentMediaTime()
        showOutfit(&piece)
        if garment == .hat {
            // Snow starts to gather on it from nothing.
            piece.cap.set(0, at: CGFloat(now))
            growCap(&piece, at: CGFloat(now), after: 0.6)
        }
        standing[id] = piece
        showThaw(piece, at: now)
        // It is pressed on, and the snowman takes it with a little start.
        if let layer = layer(of: garment, on: piece) {
            let press = CAKeyframeAnimation(keyPath: "transform.scale")
            press.values = [1.4, 0.9, 1.04, 1]
            press.keyTimes = [0, 0.55, 0.8, 1]
            press.duration = 0.3
            press.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(press, forKey: "put-on")
        }
        land(id, hard: false)
        if garment == .rightArm { wave(id) }
        touched[id] = now
        saveOutfit(id)
    }

    // MARK: In the air, and where it comes down

    /// Lets a garment go into the air from where it is: tossed by a hand, knocked off a head, or
    /// taken by the wind. It turns over as it goes, and comes down on whatever is under it.
    private func toss(_ id: String, velocity: CGVector) {
        guard var piece = standing[id] else { return }
        piece.fall?.invalidate()
        piece.spot = shownSpot(of: piece)
        piece.drawn = .zero
        piece.perch = nil
        piece.isCovered = false
        piece.isCarried = false
        piece.flownFor = 0
        let start = piece.spot
        let began = CACurrentMediaTime()
        // It does not leave the screens: at the side of the last one it drops straight down.
        let screens = NSScreen.screens.map(\.frame).reduce(CGRect.null) { $0.union($1) }
        let half = piece.panel.frame.width / 2
        let sides = screens.isNull || screens.width <= half * 2
            ? start.x...start.x : (screens.minX + half)...(screens.maxX - half)
        // Under everything is the bottom of the lowest screen. Let go in front of the Dock, where
        // no edge is under it, a garment comes to lie there.
        let bottom = screens.isNull ? start.y - 2000 : screens.minY

        if abs(velocity.dx) > 30 {
            let turn = CABasicAnimation(keyPath: "transform.rotation.z")
            // Thrown towards +x it turns clockwise.
            turn.byValue = (velocity.dx > 0 ? -2 : 2) * CGFloat.pi
            turn.duration = Double(max(0.45, 1.5 - abs(velocity.dx) / 300))
            turn.repeatCount = .infinity
            piece.rocker.add(turn, forKey: "turning")
        }

        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, var flying = self.standing[id] else {
                    timer.invalidate()
                    return
                }
                let elapsed = CGFloat(CACurrentMediaTime() - began)
                let before = SnowmanDressing.flight(from: start, at: velocity, after: flying.flownFor, sides: sides)
                let point = SnowmanDressing.flight(from: start, at: velocity, after: elapsed, sides: sides)
                // On its way down, the first thing under it that it reaches holds it.
                if point.y < before.y,
                   let surface = Perching.landing(below: CGPoint(x: point.x, y: before.y), in: self.surfaces, reach: 0),
                   surface.y >= point.y {
                    timer.invalidate()
                    flying.spot = CGPoint(x: point.x, y: surface.y)
                    flying.fall = nil
                    flying.perch = surface.owner
                    flying.perchOrigin = CGPoint(x: surface.originX, y: surface.y)
                    flying.perchWidth = surface.width
                    flying.drawn = self.drawOffset(for: surface.owner)
                    self.place(flying)
                    self.standing[id] = flying
                    // How far it fell, as far as the landing is concerned: from the top of its flight.
                    let top = start.y + max(velocity.dy, 0) * max(velocity.dy, 0) / (2 * SnowmanDressing.gravity)
                    self.touchDown(id, after: max(top - surface.y, 0))
                    return
                }
                guard point.y > bottom else {
                    timer.invalidate()
                    flying.spot = CGPoint(x: point.x, y: bottom)
                    flying.fall = nil
                    self.place(flying)
                    self.standing[id] = flying
                    self.touchDown(id, after: 0)
                    return
                }
                flying.spot = point
                flying.flownFor = elapsed
                self.place(flying)
                self.standing[id] = flying
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        piece.fall = timer
        standing[id] = piece
        place(piece)
        show(id)
    }

    /// A garment has come down on something after falling `distance` points.
    private func touchDown(_ id: String, after distance: CGFloat) {
        guard let piece = standing[id] else { return }
        piece.rocker.removeAnimation(forKey: "turning")
        land(id, hard: false)
        if let owner = piece.perch, distance > 30 {
            // It is light, and stirs the snow only a little.
            let reach = max(piece.figure.frame.width * 0.4, 6)
            onKick?(Kick(
                owner: owner, stretch: (piece.spot.x - reach)...(piece.spot.x + reach), point: piece.spot,
                share: min(distance / 1600, 0.15), speed: min(30 + distance * 0.2, 90)
            ))
        }
        touched[id] = CACurrentMediaTime()
        lookBack(on: id)
        // Whatever it came down on may have moved while it was in the air.
        follow()
    }

    /// Sees to it that a garment does not lie about for ever: what a blow or the wind took goes
    /// back to its snowman by and by, and what belongs to no snowman fades away. What a hand put
    /// down stays where it was put.
    private func lookBack(on id: String, after wait: TimeInterval? = nil) {
        guard case .garment(_, _, let owner)? = standing[id]?.kind else { return }
        let patience: TimeInterval
        if let wait {
            patience = wait
        } else if owner == nil {
            patience = debugPatience ?? Self.ownerlessTime
        } else if strays.contains(id) {
            patience = debugPatience ?? Self.strayTime
        } else {
            return
        }
        let stamp = touched[id]
        DispatchQueue.main.asyncAfter(deadline: .now() + patience) { [weak self] in
            // Touched since, it is somebody's business again, and this look is out of date.
            guard let self, self.standing[id] != nil, self.touched[id] == stamp else { return }
            self.sendHome(id)
        }
    }

    /// Puts a garment that is lying about back on the snowman it came off, if that one is still
    /// there and has none. Otherwise it fades away.
    private func sendHome(_ id: String) {
        guard let piece = standing[id], case .garment(let garment, let look, let owner) = piece.kind,
              !piece.isCarried else { return }
        if let owner, let home = standing[owner], home.parts != nil, !home.outfit.wears(garment) {
            guard isDressable(home) else {
                // Not just now: it is melting, or out of sight, or in a hand. Later.
                lookBack(on: id, after: 60)
                return
            }
            piece.fall?.invalidate()
            looseGarments.removeAll { $0 == id }
            discard(id)
            wear(garment, look: look, on: owner)
            return
        }
        melt(id)
    }

    // MARK: What takes one off

    /// Takes a garment off a snowman and sends it flying.
    private func sendFlying(_ garment: SnowmanGarment, from id: String, at velocity: CGVector) {
        guard let loose = pluck(garment, from: id) else { return }
        strays.insert(loose)
        toss(loose, velocity: velocity)
    }

    /// A blow on the head knocks a snowman's hat off, and a hard enough one anywhere jolts it off.
    /// - Parameter point: Where the middle of what hit it was, in the field's coordinates.
    private func knockHat(off id: String, at point: CGPoint, velocity: CGVector, speed: CGFloat) {
        guard let piece = standing[id], piece.outfit.hat != nil, isDressable(piece) else { return }
        let place = CGPoint(
            x: (point.x - piece.spot.x) / piece.scale + Self.snowmanFeet.x,
            y: (point.y - piece.spot.y) / piece.scale + Self.snowmanFeet.y
        )
        guard SnowmanDressing.knocksHatOff(at: place, radius: 12 / piece.scale, speed: speed) else { return }
        sendFlying(.hat, from: id, at: SnowmanDressing.hatFlight(knockedBy: velocity))
    }

    /// A squall is at its height, blowing at `wind` points a second, towards +x when that is
    /// positive. Now and then it takes a hat with it.
    /// - Parameters:
    ///   - frame: The screen it is blowing on, in AppKit screen coordinates. Nil for all of them.
    ///   - certain: Developer aid: every hat goes.
    func squall(blowing wind: CGFloat, on frame: CGRect?, certain: Bool = false) {
        guard isVisible, wind != 0 else { return }
        for saved in settings.snowmen {
            guard let piece = standing[saved.id], piece.outfit.hat != nil, isDressable(piece),
                  frame?.insetBy(dx: -2, dy: -2).contains(shownSpot(of: piece)) ?? true else { continue }
            guard certain || SnowmanDressing.squallTakesHat(strength: 1, roll: .random(in: 0..<1)) else { continue }
            sendFlying(.hat, from: saved.id, at: SnowmanDressing.hatFlight(blownBy: wind))
        }
    }

    /// A snowman has gone over: what it wore lands round about, and belongs to nobody now.
    private func scatterOutfit(of id: String) {
        if let piece = standing[id], piece.parts != nil, !piece.isCovered, !piece.isAway, !isSlush(piece) {
            for garment in piece.outfit.worn {
                guard let loose = pluck(garment, from: id, makingRoom: false) else { continue }
                toss(loose, velocity: CGVector(dx: .random(in: -170...170), dy: .random(in: 90...240)))
            }
        }
        disown(id)
    }

    // MARK: Dressing them again

    /// Whether any snowman is missing something, or anything a snowman wore is lying about.
    var canDress: Bool {
        guard isVisible else { return false }
        return !looseGarments.isEmpty || settings.snowmen.contains { standing[$0.id]?.outfit.isComplete == false }
    }

    /// Gives every snowman back whatever it is missing, and tidies away what is lying about.
    func dressAll() {
        for saved in settings.snowmen { dress(saved.id) }
        // What is left belonged to snowmen that are gone, or was one too many.
        for name in looseGarments where standing[name]?.isCarried == false { melt(name) }
    }

    /// Gives a snowman back whatever it is missing: its own things if they are lying about, and
    /// new ones like those it was made with if they are gone.
    private func dress(_ id: String) {
        guard var piece = standing[id], piece.parts != nil else { return }
        // Its own things come in off the ground.
        var outfit = piece.outfit
        for name in looseGarments {
            guard let loose = standing[name], !loose.isCarried,
                  case .garment(let garment, let look, let owner) = loose.kind, owner == id else { continue }
            outfit.wear(garment, look: look)
            loose.fall?.invalidate()
            discard(name)
        }
        looseGarments.removeAll { standing[$0] == nil }
        // And whatever is still missing is made new.
        let variant = settings.snowmen.first { $0.id == id }?.variant ?? 0
        for garment in SnowmanGarment.allCases where !outfit.wears(garment) {
            outfit.wear(garment, look: variant)
        }
        guard outfit != piece.outfit else {
            saveOutfit(id)
            return
        }
        let now = CACurrentMediaTime()
        let gotHat = piece.outfit.hat == nil
        let gotArm = !piece.outfit.rightArm
        piece.outfit = outfit
        showOutfit(&piece)
        if gotHat {
            piece.cap.set(0, at: CGFloat(now))
            growCap(&piece, at: CGFloat(now), after: 0.6)
        }
        standing[id] = piece
        showThaw(piece, at: now)
        if !isSlush(piece) {
            land(id, hard: false)
            if gotArm { wave(id) }
        }
        touched[id] = now
        saveOutfit(id)
    }

    /// What the menu of a piece offers besides removing it.
    private func menuExtras(for id: String) -> [(title: String, action: () -> Void)] {
        guard let piece = standing[id], case .snowman = piece.kind, !piece.outfit.isComplete else { return [] }
        return [(L10n.text("snowman.dress", "Dress Snowman"), { [weak self] in self?.dress(id) })]
    }

    // MARK: - Waving

    private static func waveAnimation() -> CAKeyframeAnimation {
        let wave = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        wave.values = [0, 0.5, -0.12, 0.46, -0.12, 0.4, 0]
        wave.keyTimes = [0, 0.16, 0.34, 0.5, 0.68, 0.84, 1]
        wave.duration = 1.3
        wave.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 6)
        return wave
    }

    /// A snowman waves its arm.
    private func wave(_ id: String) {
        standing[id]?.arm?.add(Self.waveAnimation(), forKey: "wave")
    }

    /// A click on a piece: it gives a little jump, a snowman waves, and whatever can rock is set rocking.
    private func poke(_ id: String) {
        guard let piece = standing[id], !isSlush(piece) else { return }
        dropCap(id)
        wave(id)
        hop(piece)
        touched[id] = CACurrentMediaTime()
        // A hat that is only prodded is still waiting to go home.
        lookBack(on: id)
        if field.standers[id] != nil {
            field.nudge(id, by: (Bool.random() ? 1 : -1) * 1.6)
            wake()
        }
    }

    private func hop(_ piece: Standing) {
        let jump = CAKeyframeAnimation(keyPath: "transform.translation.y")
        jump.values = [0, 12, 0, 4, 0]
        jump.keyTimes = [0, 0.3, 0.6, 0.8, 1]
        jump.duration = 0.5
        jump.timingFunctions = [
            CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeIn),
            CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeIn),
        ]
        piece.figure.add(jump, forKey: "jump")
    }

    // MARK: - Sweeping snow into snowballs

    /// The loose pieces that are a single snowball.
    private func singleBalls() -> [String] {
        looseOrder.filter { id in standing[id].map(isSingleBall) ?? false }
    }

    /// Starts, stops or re-paces the watching of the pointer.
    private func updateSweeping() {
        // There is no rolling snowballs out of snow that is melting, though a finger still marks it.
        let wanted = isVisible && (rollsSnow || drawsInSnow)
            ? (pushing == nil ? Self.idleSweepRate : Self.pushingSweepRate) : 0
        guard wanted != sweepRate else { return }
        sweepRate = wanted
        sweepTimer?.invalidate()
        sweepTimer = nil
        guard wanted > 0 else {
            pushing = nil
            sweepStart = nil
            return
        }
        // This reads where the pointer is and whether a mouse button is down, and nothing else.
        let timer = Timer(timeInterval: 1.0 / Double(wanted), repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.sweepStep(
                    pointer: NSEvent.mouseLocation, time: CACurrentMediaTime(),
                    buttonDown: NSEvent.pressedMouseButtons != 0
                )
            }
        }
        timer.tolerance = 0.2 / Double(wanted)
        RunLoop.main.add(timer, forMode: .common)
        sweepTimer = timer
    }

    /// Whether the pointer rolls snow up into balls just now.
    private var rollsSnow: Bool { sweepsSnow && thawTime == nil }

    /// One look at the pointer: push the ball it is against, or gather a new one from the snow it
    /// is in, or leave its mark there.
    private func sweepStep(pointer: CGPoint, time: CFTimeInterval, buttonDown: Bool) {
        defer { updateSweeping() }
        // After a gap in the looking, it is not known how the pointer got to where it is.
        let previous = time - lastSweepLook <= 0.3 ? (watch.position ?? pointer) : pointer
        lastSweepLook = time
        watch.update(position: pointer, at: CGFloat(time))
        meltForgotten(at: time)
        // With a button down the user is dragging something, perhaps a snowball; that is handled elsewhere.
        guard !buttonDown, !surfaces.isEmpty else {
            pushing = nil
            sweepStart = nil
            return
        }
        let velocity = watch.velocity

        // A ball the pointer is already pushing, or has just run into.
        let against = !rollsSnow ? nil : pushing ?? singleBalls().first { id in
            guard let ball = standing[id], !ball.isCarried, !ball.isCovered, let body = field.balls[id],
                  body.owner != nil else { return false }
            let foot = shownSpot(of: ball)
            return SnowSweep.pushes(
                from: previous, to: pointer, ballAt: CGPoint(x: foot.x, y: foot.y + body.radius), radius: body.radius
            )
        }
        if let against, push(against, from: previous, to: pointer, time: time) {
            pushing = against
            sweepStart = nil
            return
        }
        pushing = nil

        // Going gently, the pointer leaves its mark in the snow, as a finger drawn through it does.
        let sweeping = rollsSnow && abs(velocity.dx) >= SnowSweep.sweepingSpeed
        if drawsInSnow, !sweeping, hypot(pointer.x - previous.x, pointer.y - previous.y) >= 0.5 {
            onPress?(previous, pointer)
        }

        // Swept through briskly, settled snow is gathered into a new ball.
        guard sweeping, let (edge, depth) = snowEdge(under: pointer) else {
            sweepStart = nil
            return
        }
        // A deliberate sweep, not the pointer merely crossing an edge on its way somewhere else:
        // it has to keep going along the same edge, the same way, for a little distance.
        let direction: CGFloat = velocity.dx > 0 ? 1 : -1
        guard let start = sweepStart, start.owner == edge.owner, (pointer.x - start.x) * direction > 0 else {
            // A sweep begins where there is snow to sweep.
            sweepStart = SnowSweep.canStartSweep(depth: depth) ? (edge.owner, pointer.x) : nil
            return
        }
        guard abs(pointer.x - start.x) >= SnowSweep.sweepToForm else { return }

        // The snow swept so far is what the ball starts out made of. Too little, and the sweep
        // simply carries on from here.
        let swept = onGather?(edge.owner, min(start.x, pointer.x)...max(start.x, pointer.x), CGPoint(x: pointer.x, y: edge.y)) ?? 0
        guard swept >= SnowSweep.snowToForm else {
            sweepStart = (edge.owner, pointer.x)
            return
        }
        sweepStart = nil
        makeRoomForNewBall()
        var roll = RolledSnowball(radius: SnowSweep.startRadius)
        roll.roll(by: pointer.x - start.x, gathering: swept)

        // The pointer is where it is seen to be; the ball belongs with the edge as it was last read.
        let offset = drawOffset(for: edge.owner)
        let id = "ball-" + UUID().uuidString
        var ball = makeSnowballs(
            [roll.radius], id: id, underside: CGPoint(x: pointer.x + direction * (roll.radius + 2) - offset.dx, y: edge.y)
        )
        ball.roll = roll
        ball.perch = edge.owner
        ball.perchOrigin = CGPoint(x: edge.originX, y: edge.y)
        ball.perchWidth = edge.width
        ball.drawn = offset
        layoutBalls(&ball)
        standing[id] = ball
        looseOrder.append(id)
        touched[id] = time
        enroll(id)
        // It is going as fast as what is pushing it.
        let speed = min(max(velocity.dx, -Self.fastestRoll), Self.fastestRoll)
        field.change(ball: id) { $0.shove(at: speed) }
        wake()
        pushing = id
    }

    /// The edge whose settled snow the pointer is down in, if any, and how deep the snow is there.
    private func snowEdge(under pointer: CGPoint) -> (edge: Surface, depth: CGFloat)? {
        for surface in surfaces {
            // A quick test first, so the snow's depth is only asked for when the pointer is near an edge.
            guard pointer.y >= surface.y - 4, pointer.y <= surface.y + 36,
                  Perching.isExposed(pointer.x, on: surface) else { continue }
            let depth = onSnowDepth?(surface.owner, CGPoint(x: pointer.x, y: surface.y)) ?? 0
            if SnowSweep.isInSnow(pointer, on: surface, depth: depth) { return (surface, depth) }
        }
        return nil
    }

    /// Rolls a snowball along its edge ahead of the pointer. It is as heavy as it is big: what the
    /// pointer gives it, it keeps, and when the pointer stops or turns away it rolls on by itself.
    /// - Returns: Whether the pointer is pushing it.
    private func push(_ id: String, from previous: CGPoint, to pointer: CGPoint, time: CFTimeInterval) -> Bool {
        guard let piece = standing[id], isSingleBall(piece), !piece.isCarried, !piece.isCovered,
              var body = field.balls[id], let owner = body.owner else { return false }
        let radius = body.radius
        // The pointer meets the ball where the ball is seen to be.
        let shown = CGPoint(x: body.center.x + piece.drawn.dx, y: body.center.y + piece.drawn.dy)
        guard SnowSweep.pushes(from: previous, to: pointer, ballAt: shown, radius: radius) else { return false }

        let direction: CGFloat = pointer.x >= previous.x ? 1 : -1
        let x = SnowSweep.pushedCenterX(from: previous, to: pointer, radius: radius) - piece.drawn.dx
        let distance = x - body.center.x
        // A ball already rolling away faster than the pointer is left to roll.
        if distance * direction >= 0.5 {
            let underside = body.center.y - radius
            // A full-size ball leaves the snow where it is.
            let snow = body.roll.isFullSize ? 0 : onGather?(
                owner, body.roll.track(from: body.center.x, to: x), CGPoint(x: x, y: underside)
            ) ?? 0
            body.roll.roll(by: distance, gathering: snow)
            body.center = CGPoint(x: x, y: underside + body.radius)
        }
        let speed = min(max(watch.velocity.dx, -Self.fastestRoll), Self.fastestRoll)
        if speed * direction > body.velocity.dx * direction { body.shove(at: speed) }
        field.put(body, as: id)
        touched[id] = time
        mirror(id, at: time)
        wake()
        return true
    }

    /// Keeps the number of single snowballs lying about within bounds: the one left alone longest melts.
    private func makeRoomForNewBall() {
        let singles = singleBalls().filter { $0 != pushing && standing[$0]?.isCarried == false }
        guard singles.count >= Self.looseLimit,
              let oldest = singles.min(by: { (touched[$0] ?? 0) < (touched[$1] ?? 0) }) else { return }
        melt(oldest)
    }

    /// Single snowballs nobody has touched for a long while melt away.
    private func meltForgotten(at time: CFTimeInterval) {
        guard time - lastMeltCheck >= 5 else { return }
        lastMeltCheck = time
        for id in singleBalls() where id != pushing {
            guard let ball = standing[id], !ball.isCarried else { continue }
            // One that is rolling or in the air has not been forgotten.
            if let body = field.balls[id] {
                guard case .resting = body.phase else { continue }
            }
            let patience = ball.roll.radius < SnowSweep.keepingRadius ? Self.meltLeftoverAfter : Self.meltAfter
            if time - (touched[id] ?? time) > patience { melt(id) }
        }
    }

    /// Fades a piece away and removes it.
    private func melt(_ id: String) {
        guard let piece = standing[id] else { return }
        looseOrder.removeAll { $0 == id }
        if looseGarments.contains(id) {
            let owner = garmentOwner(id)
            looseGarments.removeAll { $0 == id }
            strays.remove(id)
            // Its snowman is no longer waiting for it.
            if let owner { saveOutfit(owner) }
        }
        // It fades where it is, whatever it was in the middle of.
        piece.fall?.invalidate()
        piece.rocker.removeAnimation(forKey: "turning")
        withdraw(id)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        let sink = CABasicAnimation(keyPath: "transform.scale")
        sink.fromValue = 1
        sink.toValue = 0.55
        let melting = CAAnimationGroup()
        melting.animations = [fade, sink]
        melting.duration = 0.8
        melting.fillMode = .forwards
        melting.isRemovedOnCompletion = false
        piece.figure.add(melting, forKey: "melt")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) { [weak self] in
            self?.discard(id)
        }
    }

    // MARK: - Thawing, growing back, and the snow on their hats

    /// Says what the weather does to things made of snow.
    ///
    /// While it is cold enough they stand. In anything milder a snowman melts where it stands,
    /// down to a heap of slush with its hat lying on top, and loose snowballs melt away. The
    /// snowmen are not forgotten: when it is cold again, each one grows back in its place.
    /// - Parameters:
    ///   - seconds: How long a snowman takes to melt. Nil while it is cold enough for snow to keep.
    ///   - drying: How long the puddle it leaves takes to dry up, taking the hat with it. Nil
    ///     while it stays, as it does in the rain.
    func setThaw(over seconds: CGFloat?, drying: CGFloat?) {
        guard seconds != thawTime || drying != dryTime else { return }
        thawTime = seconds
        dryTime = drying
        guard isVisible else { return }
        applyThaw()
        updateSweeping()
    }

    // MARK: - Heat

    /// What is warm on the desktop: a fire, a lamp. In AppKit screen coordinates.
    private var heat: [HeatSource] = []
    private var heatLookedAt: CFTimeInterval = 0

    /// Says where the warmth now is. A snowman near a fire sags, one the lamp is held to melts
    /// right down, and a snowball lying in the warmth melts away. When the warmth has gone and
    /// it is still cold, they grow back.
    func setHeat(_ sources: [HeatSource]) {
        guard sources != heat else { return }
        heat = sources
        guard isVisible else { return }
        let now = CACurrentMediaTime()
        // The lamp moves many times a second, and this is looked into a few times a second at most.
        if now - heatLookedAt >= 0.3 { applyHeat(at: now) }
        wakeThaw()
    }

    /// How far the warmth there is melts a snowman where it stands.
    private func warmed(_ piece: Standing) -> CGFloat {
        guard !heat.isEmpty, !piece.isCovered else { return 0 }
        // About the middle of it: a third of the way up.
        let middle = CGPoint(x: piece.spot.x, y: piece.spot.y + 34 * piece.scale)
        return Heat.snowmanMelt(at: middle, from: heat)
    }

    /// Sets each snowman melting or growing back as the warmth near it now has it. While the
    /// weather is melting them all, it makes no difference.
    private func applyHeat(at now: CFTimeInterval) {
        heatLookedAt = now
        guard thawTime == nil else { return }
        let time = CGFloat(now)
        for id in Array(standing.keys) {
            guard var piece = standing[id], piece.parts != nil, !piece.isCarried else { continue }
            let wanted = warmed(piece)
            let current = piece.melt.value(at: time)
            // Already on its way there, or as near as makes no difference.
            if abs(piece.melt.target - wanted) < 0.03 { continue }
            if wanted > current {
                piece.melt.head(to: wanted, fullTime: Heat.snowmanMeltTime, at: time)
                piece.cap.head(to: 0, fullTime: SnowmanMelt.capMeltTime, at: time)
            } else {
                piece.melt.head(to: wanted, fullTime: SnowmanMelt.regrowTime, at: time)
                if wanted < 0.02 { growCap(&piece, at: time) }
            }
            piece.isAway = false
            standing[id] = piece
            show(id)
            showThaw(piece, at: now)
        }
        // A snowball left lying in the warmth melts: one at a time.
        guard !heat.isEmpty else { return }
        for id in looseOrder where id != pushing {
            guard let piece = standing[id], isSingleBall(piece), !piece.isCarried, !piece.isCovered,
                  field.balls[id]?.isAirborne != true else { continue }
            let middle = CGPoint(x: piece.spot.x, y: piece.spot.y + piece.roll.radius)
            if Heat.warmth(at: middle, from: heat) >= Heat.snowballMelts {
                melt(id)
                break
            }
        }
    }

    /// How hard it is snowing, for the snow that settles on hats. Nothing when it is not snowing.
    func setSnowfall(_ intensity: CGFloat) {
        guard intensity != snowfall else { return }
        snowfall = intensity
        guard isVisible else { return }
        let now = CACurrentMediaTime()
        for id in Array(standing.keys) {
            guard var piece = standing[id], piece.parts != nil else { continue }
            growCap(&piece, at: CGFloat(now))
            standing[id] = piece
            showCap(piece, at: now)
        }
    }

    /// Whether a snowman has melted too far to be picked up, or to be in anything's way.
    private func isSlush(_ piece: Standing) -> Bool {
        piece.parts != nil && piece.melt.value(at: CGFloat(CACurrentMediaTime())) >= SnowmanMelt.slushFrom
    }

    /// Sets every snowman melting or growing back, as the weather now has it.
    private func applyThaw() {
        let now = CACurrentMediaTime()
        let time = CGFloat(now)
        for id in Array(standing.keys) {
            guard var piece = standing[id], piece.parts != nil else { continue }
            if let thawTime {
                piece.melt.head(to: 1, fullTime: thawTime, at: time)
                // The snow on its hat is the first of it to go.
                piece.cap.head(to: 0, fullTime: SnowmanMelt.capMeltTime, at: time)
                // A puddle that was drying up stops when the rain comes back.
                if dryTime == nil { piece.dry.hold(at: time) }
            } else {
                // Back to whole, or as nearly as the warmth beside it lets it be.
                piece.melt.head(to: warmed(piece), fullTime: SnowmanMelt.regrowTime, at: time)
                // Its hat is back first, and it grows up under it.
                piece.dry.head(to: 0, fullTime: 1.2, at: time)
                piece.isAway = false
                growCap(&piece, at: time)
            }
            standing[id] = piece
            show(id)
            showThaw(piece, at: now)
        }
        if thawTime != nil { meltOneLoose() }
        wakeThaw()
    }

    private func wakeThaw() {
        guard isVisible, thawTimer == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.thawTick() }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        thawTimer = timer
    }

    /// Once a second, while anything is melting, drying up or growing back: takes what has gone
    /// to slush out of the way and puts what has grown back in it, starts the puddles drying, and
    /// puts away what has dried up. The melting itself is drawn by the system.
    private func thawTick() {
        let now = CACurrentMediaTime()
        let time = CGFloat(now)
        var busy = false
        if !heat.isEmpty {
            // A snowman may have been built by the fire, or carried to it or away from it,
            // since last time: while anything is warm, this goes on being looked into.
            applyHeat(at: now)
            busy = true
        }
        for id in Array(standing.keys) {
            guard var piece = standing[id], piece.parts != nil else { continue }
            let melted = piece.melt.value(at: time)
            if melted >= SnowmanMelt.slushFrom {
                if field.standers[id] != nil { withdraw(id) }
            } else if thawTime == nil, field.standers[id] == nil {
                enroll(id)
            }
            if thawTime != nil, melted >= 1, !piece.isAway, let dryTime {
                if piece.dry.value(at: time) >= 1 {
                    // Nothing left to see: its window is put away until the snow comes back.
                    piece.isAway = true
                    standing[id] = piece
                    show(id)
                } else {
                    if !piece.dry.isMoving(at: time) {
                        piece.dry.head(to: 1, fullTime: dryTime, at: time)
                        standing[id] = piece
                        showThaw(piece, at: now)
                    }
                    busy = true
                }
            }
            if piece.melt.isMoving(at: time) || piece.dry.isMoving(at: time) { busy = true }
        }
        if thawTime != nil, !looseOrder.isEmpty {
            meltOneLoose()
            busy = true
        }
        if !busy {
            thawTimer?.invalidate()
            thawTimer = nil
        }
    }

    /// Snowballs do not last in a thaw: one more of them melts away.
    private func meltOneLoose() {
        for id in looseOrder where id != pushing {
            guard let piece = standing[id], !piece.isCarried, field.balls[id]?.isAirborne != true else { continue }
            melt(id)
            return
        }
    }

    /// Draws a snowman as far melted as it is, and hands the rest of the change to the system.
    private func showThaw(_ piece: Standing, at now: CFTimeInterval) {
        guard let parts = piece.parts else { return }
        let head = parts.headHeight
        parts.trunk.track(piece.melt, at: now, "transform.scale.y") { SnowmanMelt.height($0) }
        parts.trunk.track(piece.melt, at: now, "transform.scale.x") { SnowmanMelt.width($0) }
        parts.trunk.track(piece.melt, at: now, "opacity") { SnowmanMelt.bodyOpacity($0) }
        parts.slush.track(piece.melt, at: now, "opacity") { SnowmanMelt.slushOpacity($0) }
        parts.hatCarrier.track(piece.melt, at: now, "transform.translation.y") {
            -SnowmanMelt.hatDrop($0, headHeight: head)
        }
        parts.hat.track(piece.melt, at: now, "transform.rotation.z") { -SnowmanMelt.hatTilt($0) }
        // What it left dries up: the puddle and the hat go together.
        parts.slushHolder.track(piece.dry, at: now, "opacity") { SnowmanMelt.remainsOpacity(dried: $0) }
        parts.hatCarrier.track(piece.dry, at: now, "opacity") { SnowmanMelt.remainsOpacity(dried: $0) }
        showCap(piece, at: now)
    }

    private func showCap(_ piece: Standing, at now: CFTimeInterval) {
        guard let cap = piece.parts?.cap else { return }
        SnowCapLayer.show(cap, piece.cap, at: now)
    }

    /// Has snow gather on a snowman's hat for as long as it is snowing, and no more while it is not.
    private func growCap(_ piece: inout Standing, at time: CGFloat, after delay: CGFloat = 0) {
        guard piece.parts != nil, thawTime == nil else { return }
        // With no hat on there is nothing for it to settle on.
        guard piece.outfit.hat != nil else {
            piece.cap.set(0, at: time)
            return
        }
        if let full = SnowCap.fullTime(atIntensity: snowfall, base: SnowCap.snowmanTime) {
            piece.cap.head(to: 1, fullTime: full, at: time + delay)
        } else {
            piece.cap.hold(at: time)
        }
    }

    /// The snow on a snowman's hat comes off: it was picked up, poked, jolted, knocked or rocked.
    /// A moment later more begins to gather.
    private func dropCap(_ id: String) {
        guard var piece = standing[id], let parts = piece.parts else { return }
        let now = CACurrentMediaTime()
        let share = piece.cap.value(at: CGFloat(now))
        // A dusting is left where it is.
        guard share >= SnowCap.leastToFall else { return }
        piece.cap.set(0, at: CGFloat(now))
        growCap(&piece, at: CGFloat(now), after: 0.6)
        standing[id] = piece
        showCap(piece, at: now)
        guard !piece.isCovered, !piece.isAway else { return }

        // It slides off one side of the hat in a lump.
        SnowCapLayer.shed(share, of: parts.cap, into: parts.hat, at: parts.cap.position, drop: 30)
        // A good heap of it goes in a puff of powder.
        if share >= SnowCap.puffFrom { onPuff?(hatTop(of: piece)) }
    }

    /// Where the top of a snowman's hat is seen to be, in AppKit screen coordinates.
    private func hatTop(of piece: Standing) -> CGPoint {
        let feet = shownSpot(of: piece)
        let top = piece.parts?.hatTop ?? CGPoint(x: Self.snowmanFeet.x, y: Artwork.snowmanSize.height)
        return CGPoint(
            x: feet.x + (top.x - Self.snowmanFeet.x) * piece.scale, y: feet.y + (top.y - Self.snowmanFeet.y) * piece.scale
        )
    }

    /// Developer aid: shows every snowman as far melted as `share`, from 0 to 1, and holds it
    /// there. Nil hands them back to the weather.
    func debugMelt(to share: CGFloat?) {
        let now = CACurrentMediaTime()
        guard let share else {
            applyThaw()
            return
        }
        for id in Array(standing.keys) {
            guard var piece = standing[id], piece.parts != nil else { continue }
            piece.melt.set(share, at: CGFloat(now))
            piece.dry.set(0, at: CGFloat(now))
            piece.isAway = false
            standing[id] = piece
            show(id)
            showThaw(piece, at: now)
        }
    }

    /// Developer aid: puts this share of a full cap of snow on every snowman's hat. It then goes on
    /// gathering, if it is snowing.
    func debugCap(to share: CGFloat) {
        let now = CACurrentMediaTime()
        for id in Array(standing.keys) {
            guard var piece = standing[id], piece.parts != nil else { continue }
            piece.cap.set(share, at: CGFloat(now))
            growCap(&piece, at: CGFloat(now))
            standing[id] = piece
            showCap(piece, at: now)
        }
    }

    /// Developer aid: knocks the snow off every snowman's hat.
    func debugDropCaps() {
        for id in Array(standing.keys) { dropCap(id) }
    }

    // MARK: - Snowballs from the weather

    /// One of the weather's own snowballs has landed at `point`, in AppKit screen coordinates. A
    /// snowman it hits is rocked by it, and a snowball lying there is shoved.
    func strike(at point: CGPoint, radius: CGFloat, velocity: CGVector) {
        guard isVisible else { return }
        let now = CACurrentMediaTime()
        // Things are hit where they are seen to be.
        var spot = point
        if let hit = standing.first(where: {
            $0.value.drawn != .zero && $0.value.panel.frame.insetBy(dx: $0.value.room, dy: 0).contains(point)
        }) {
            spot.x -= hit.value.drawn.dx
            spot.y -= hit.value.drawn.dy
        }
        for event in field.strike(at: spot, radius: radius, velocity: velocity) { handle(event, at: now) }
        wakeIfBusy()
    }

    // MARK: - Remembering where they stand

    /// A snowman riding a window is moved many times a second. Its place is written down once it rests.
    private func scheduleSave() {
        saveTimer?.invalidate()
        let timer = Timer(timeInterval: 0.6, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveNow() }
        }
        RunLoop.main.add(timer, forMode: .common)
        saveTimer = timer
    }

    private func saveNow() {
        saveTimer?.invalidate()
        saveTimer = nil
        var all = settings.snowmen
        var changed = false
        for index in all.indices {
            guard let piece = standing[all[index].id] else { continue }
            // What is remembered is where the corner of its picture is, whatever room its window has round it.
            let x = Double(piece.spot.x - Self.snowmanFeet.x * piece.scale)
            let y = Double(piece.spot.y - Self.snowmanFeet.y * piece.scale)
            guard all[index].x != x || all[index].y != y else { continue }
            all[index].x = x
            all[index].y = y
            changed = true
        }
        if changed { settings.snowmen = all }
    }

    // MARK: - Debugging

    /// Developer aid: carries the first snowman so its feet are at `point` (AppKit screen coordinates)
    /// and lets go, exactly as dragging it there with the mouse and releasing would.
    func debugCarryFirst(to point: CGPoint) {
        guard let id = settings.snowmen.first?.id, standing[id] != nil else { return }
        grab(id)
        guard let piece = standing[id] else { return }
        carry(id, pointer: point, origin: CGPoint(x: point.x - piece.feet.x, y: point.y - piece.feet.y))
        drop(id)
    }

    /// Developer aid: drags the newest single snowball along the edge it is on to `x`, a few points
    /// at a time as a mouse would, and lets go with the hand still.
    func debugRollNewest(to x: CGFloat) {
        guard let id = singleBalls().last, let piece = standing[id] else { return }
        let start = piece.spot
        grab(id)
        let steps = max(1, Int(abs(x - start.x) / 6))
        for step in 0...steps {
            guard let now = standing[id] else { return }
            // Held by its middle, level with where it sits.
            let pointer = CGPoint(
                x: start.x + (x - start.x) * CGFloat(step) / CGFloat(steps), y: start.y + now.roll.radius
            )
            carry(id, pointer: pointer, origin: .zero)
        }
        carrySamples.removeAll()
        drop(id)
    }

    /// Developer aid: carries the newest snowball piece to just above the first one and lets go.
    func debugStackNewest() {
        guard looseOrder.count >= 2, let id = looseOrder.last, let first = looseOrder.first,
              let below = standing[first], case .snowballs(let lower) = below.kind else { return }
        let foot = shownSpot(of: below)
        let top = CGPoint(x: foot.x, y: foot.y + SnowballStack.height(of: lower))
        grab(id)
        guard let upper = standing[id] else { return }
        // High enough above the stack to be clear of its edge, so it is carried, not rolled.
        let pointer = CGPoint(x: top.x, y: top.y + upper.roll.radius + 70)
        carry(id, pointer: pointer, origin: CGPoint(x: pointer.x - upper.feet.x, y: pointer.y - upper.feet.y))
        carrySamples.removeAll()
        drop(id)
    }

    /// Developer aid: lifts the newest snowball piece `height` points straight up and lets go,
    /// with the hand still, as picking it up with the mouse and releasing would.
    func debugDropNewest(from height: CGFloat) {
        guard let id = looseOrder.last, let before = standing[id], case .snowballs(let radii) = before.kind else { return }
        let foot = before.spot
        grab(id)
        guard let piece = standing[id] else { return }
        // A single ball is held by its middle; a stack goes wherever its window is put.
        let pointer = CGPoint(x: foot.x, y: foot.y + height + radii[0])
        carry(id, pointer: pointer, origin: CGPoint(x: foot.x - piece.feet.x, y: foot.y + height - piece.feet.y))
        carrySamples.removeAll()
        drop(id)
    }

    /// Developer aid: moves a stand-in pointer along a line from `from` to `to` at a brisk sweeping
    /// pace, with no button down, through the same code the real pointer goes through.
    func debugSweep(from: CGPoint, to: CGPoint) {
        // Nothing is watching the pointer unless it is snowing and the option is on.
        guard isVisible, sweepsSnow else { return }
        let steps = max(2, Int(hypot(to.x - from.x, to.y - from.y) / 10))
        var time = CACurrentMediaTime()
        for step in 0...steps {
            let along = CGFloat(step) / CGFloat(steps)
            sweepStep(
                pointer: CGPoint(x: from.x + (to.x - from.x) * along, y: from.y + (to.y - from.y) * along),
                time: time, buttonDown: false
            )
            time += 1.0 / 60.0
        }
        // What the snow was like along the way, to make sense of the result.
        let depths = stride(from: 0.0, through: 1.0, by: 0.125).map { along -> String in
            let x = from.x + (to.x - from.x) * CGFloat(along)
            let edge = surfaces.first { Perching.isExposed(x, on: $0) && abs($0.y - from.y) < 40 }
            let depth = edge.map { onSnowDepth?($0.owner, CGPoint(x: x, y: $0.y)) ?? 0 } ?? -1
            return String(format: "%.1f", Double(depth))
        }
        FileHandle.standardError.write(Data(
            "sweep \(Int(from.x))→\(Int(to.x)): snow depth along it \(depths.joined(separator: " ")); balls now \(singleBalls().count)\n".utf8
        ))
    }

    /// Draws the snowmen, snowballs and loose garments on one screen as they look at this moment.
    /// - Parameters:
    ///   - context: In points, with its origin at the bottom-left corner of that screen.
    ///   - screenFrame: The screen, in AppKit screen coordinates.
    func draw(in context: CGContext, screenFrame: CGRect) {
        guard isVisible else { return }
        CATransaction.flush()
        for id in standing.keys.sorted() {
            guard let piece = standing[id], piece.panel.isVisible, piece.panel.frame.intersects(screenFrame),
                  let layer = piece.panel.contentView?.layer else { continue }
            context.saveGState()
            context.translateBy(x: piece.panel.frame.minX - screenFrame.minX, y: piece.panel.frame.minY - screenFrame.minY)
            for child in layer.sublayers ?? [] { LayerPainter.draw(child, in: context) }
            context.restoreGState()
        }
    }

    /// Developer aid: draws the pointer gently from one spot to another, no button down, and
    /// says how deep the snow was along the way before and after.
    func debugDraw(from: CGPoint, to: CGPoint) {
        guard isVisible, drawsInSnow else { return }
        func depths() -> String {
            stride(from: -0.125, through: 1.126, by: 0.125).map { along -> String in
                let x = from.x + (to.x - from.x) * CGFloat(along)
                let edge = surfaces.first { Perching.isExposed(x, on: $0) && abs($0.y - min(from.y, to.y)) < 40 }
                let depth = edge.map { onSnowDepth?($0.owner, CGPoint(x: x, y: $0.y)) ?? 0 } ?? -1
                return String(format: "%.1f", Double(depth))
            }.joined(separator: " ")
        }
        let before = depths()
        // Slower than a sweep: forty points a second. It starts from where it is put, not from
        // wherever the real pointer was.
        lastSweepLook = 0
        defer { lastSweepLook = 0 }
        let steps = max(2, Int(hypot(to.x - from.x, to.y - from.y) / 2))
        var time = CACurrentMediaTime()
        for step in 0...steps {
            let along = CGFloat(step) / CGFloat(steps)
            sweepStep(
                pointer: CGPoint(x: from.x + (to.x - from.x) * along, y: from.y + (to.y - from.y) * along),
                time: time, buttonDown: false
            )
            time += 1.0 / 20.0
        }
        FileHandle.standardError.write(Data(
            "draw \(Int(from.x))x\(Int(from.y))→\(Int(to.x))x\(Int(to.y)): snow depth before \(before); after \(depths()); balls now \(singleBalls().count)\n".utf8
        ))
    }

    /// Developer aid: throws the newest single snowball at `velocity`, as letting go mid-swing would.
    func debugThrowNewest(velocity: CGVector) {
        guard let id = singleBalls().last else { return }
        grab(id)
        standing[id]?.isCarried = false
        let pace = max(hypot(velocity.dx, velocity.dy), 1)
        let scale = min(Self.fastestThrow / pace, 1)
        launch(id, velocity: CGVector(dx: velocity.dx * scale, dy: velocity.dy * scale), fragile: true, thrown: true)
    }

    /// Developer aid: sets the newest single snowball rolling along its edge at `speed`, as
    /// letting go of it while rolling it along would.
    func debugBowlNewest(at speed: CGFloat) {
        guard let id = singleBalls().last, field.balls[id]?.owner != nil else { return }
        field.change(ball: id) { $0.shove(at: min(max(speed, -Self.fastestRoll), Self.fastestRoll)) }
        wake()
    }

    /// Developer aid: sets the first snowman leaning at `rate` radians a second, as a blow would.
    func debugKnockFirst(by rate: CGFloat) {
        guard let id = settings.snowmen.first?.id, field.standers[id] != nil else { return }
        field.nudge(id, by: rate)
        wake()
    }

    /// Developer aid: makes the newest single snowball `radius` points across, to save rolling it up.
    func debugSizeNewest(to radius: CGFloat) {
        guard let id = singleBalls().last, var piece = standing[id] else { return }
        piece.roll = RolledSnowball(radius: radius)
        piece.kind = .snowballs([piece.roll.radius])
        if let body = field.balls[id] {
            piece.spot = CGPoint(x: body.center.x, y: body.center.y - body.radius)
        }
        layoutBalls(&piece)
        standing[id] = piece
        let isLying = field.balls[id]?.owner != nil
        if isLying { enroll(id) } else { launch(id, velocity: .zero, fragile: false) }
    }

    /// Developer aid: takes a garment off a snowman as the mouse would, by taking hold of the
    /// snowman where the garment is, and then either lets it go with a still hand a little to
    /// one side, or tosses it.
    /// - Parameters:
    ///   - index: Which snowman, counted from 0 in the order they were made.
    ///   - velocity: What to toss it at. Nil lets it drop.
    /// - Returns: What happened, to print.
    func debugPluck(_ garment: SnowmanGarment, from index: Int, tossedAt velocity: CGVector?) -> String {
        guard settings.snowmen.indices.contains(index) else { return "no such snowman" }
        let id = settings.snowmen[index].id
        guard let piece = standing[id] else { return "that snowman is not on screen" }
        let handle = SnowmanDressing.handle(of: garment, hatBase: hatBase(of: piece))
        let hold = CGPoint(x: handle.x * piece.scale + piece.room, y: handle.y * piece.scale)
        grab(id, hold: hold)
        guard let loose = redirect[id] else {
            // The whole snowman came up in the hand: put it back where it was.
            drop(id)
            return "there was no \(garment.rawValue) to take hold of; the snowman itself was picked up and put back"
        }
        // Carried well clear of the snowman: let go over it, the garment would go straight back on.
        let corner = piece.panel.frame.origin
        let pointer = CGPoint(x: corner.x + hold.x + 130 * piece.scale, y: corner.y + hold.y + 18)
        carryHeld(id, pointer: pointer, origin: .zero)
        if let velocity {
            redirect[id] = nil
            standing[loose]?.isCarried = false
            toss(loose, velocity: velocity)
            return "took the \(garment.rawValue) off and tossed it"
        }
        carrySamples.removeAll()
        dropHeld(id, pointer: nil)
        return "took the \(garment.rawValue) off and let it go"
    }

    /// Developer aid: carries the newest loose garment over a snowman and lets go, as the mouse would.
    func debugWearNewest(on index: Int) -> String {
        guard let loose = looseGarments.last, let garment = standing[loose] else { return "nothing is lying about" }
        guard settings.snowmen.indices.contains(index), let piece = standing[settings.snowmen[index].id] else {
            return "no such snowman"
        }
        grab(loose)
        let feet = shownSpot(of: piece)
        let pointer = CGPoint(x: feet.x + 4 * piece.scale, y: feet.y + 70 * piece.scale)
        carryHeld(loose, pointer: pointer, origin: CGPoint(
            x: pointer.x - garment.panel.frame.width / 2, y: pointer.y - garment.panel.frame.height / 2
        ))
        carrySamples.removeAll()
        dropHeld(loose, pointer: nil)
        return standing[loose] == nil ? "it went on" : "it did not go on, and dropped"
    }

    /// Developer aid: throws away the newest thing lying about, as "Remove" in its menu would.
    func debugRemoveNewestGarment() -> String {
        guard let loose = looseGarments.last else { return "nothing is lying about" }
        remove(loose)
        return "thrown away"
    }

    /// Developer aid: what is written down about each snowman's clothes.
    func debugSavedOutfits() -> [String] {
        settings.snowmen.map { saved in
            "saved \(saved.id.prefix(6)): " + (saved.outfit.map { outfit in
                "hat \(outfit.hat.map(String.init) ?? "none") scarf \(outfit.scarf.map(String.init) ?? "none")"
                    + " nose \(outfit.nose) arms \(outfit.leftArm)/\(outfit.rightArm)"
            } ?? "everything it was made with")
        }
    }

    /// Developer aid: one of the weather's snowballs arrives on a snowman's head at `speed`.
    func debugHeadShot(at index: Int, speed: CGFloat) -> String {
        guard settings.snowmen.indices.contains(index), let piece = standing[settings.snowmen[index].id] else {
            return "no such snowman"
        }
        let feet = shownSpot(of: piece)
        strike(
            at: CGPoint(x: feet.x - 6 * piece.scale, y: feet.y + 82 * piece.scale), radius: 13,
            velocity: CGVector(dx: speed, dy: -speed * 0.15)
        )
        return "a snowball at \(Int(speed)) on the head"
    }

    /// Developer aid: a picture of each piece as its window draws it. These are a handful of layers
    /// each, so drawing them directly is quick; it is the weather overlay that must never be drawn this way.
    func debugPictures() -> [(name: String, image: CGImage)] {
        var pictures: [(String, CGImage)] = []
        let ids = settings.snowmen.map(\.id) + looseOrder + looseGarments
        for (index, id) in ids.enumerated() {
            guard let piece = standing[id], let layer = piece.panel.contentView?.layer else { continue }
            let size = piece.panel.frame.size
            let scale: CGFloat = 3
            guard let context = CGContext(
                data: nil, width: Int(size.width * scale), height: Int(size.height * scale),
                bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { continue }
            context.scaleBy(x: scale, y: scale)
            // As it looks at this moment, part of the way through whatever change it is making.
            (layer.presentation() ?? layer).render(in: context)
            let kind = looseOrder.contains(id) ? "snowballs" : (looseGarments.contains(id) ? "garment" : "snowman")
            if let image = context.makeImage() { pictures.append(("piece\(index)-\(kind)", image)) }
        }
        return pictures
    }

    /// Developer aid: for each piece, which window a click would land on at its middle and at
    /// clear spots inside its window. This asks the system which window is frontmost at a spot;
    /// nothing is clicked.
    func debugHitLines() -> [String] {
        let ids = settings.snowmen.map(\.id) + looseOrder
        return ids.compactMap { id -> String? in
            guard let piece = standing[id] else { return nil }
            let frame = piece.panel.frame
            let own = piece.panel.windowNumber
            // Every window a click at that spot could land on, from the front back. Something in
            // front of them all, such as the lock screen, does not hide the answer this way.
            func answer(_ point: CGPoint) -> String {
                var column: [Int] = []
                var below = 0
                for _ in 0..<12 {
                    let hit = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: below)
                    guard hit != 0, !column.contains(hit) else { break }
                    column.append(hit)
                    below = hit
                }
                let names = column.map { $0 == own ? "this piece" : "window \($0)" }.joined(separator: ", then ")
                return column.contains(own) ? names : "passes through (to \(names))"
            }
            let foot = shownSpot(of: piece)
            let body = CGPoint(x: foot.x, y: foot.y + min(frame.height * 0.25, 20))
            // The corner of the picture itself, where nothing is painted, and the room beside the picture.
            let corner = CGPoint(x: frame.minX + piece.room + 3, y: frame.maxY - 3)
            var line = "piece \(id.prefix(6)) window \(Int(frame.width))x\(Int(frame.height)): a click on its body lands on "
                + answer(body) + "; in the clear corner of its picture " + answer(corner)
            if piece.room > 0 {
                line += "; in the room to its left " + answer(CGPoint(x: frame.minX + 3, y: frame.midY))
                    + "; in the room to its right " + answer(CGPoint(x: frame.maxX - 3, y: frame.minY + 3))
            }
            return line
        }
    }

    /// Developer aid: a small map of each piece's window, row by row from the top, marking where a
    /// click would land on the piece (#) and where it would go to whatever is behind (.).
    func debugHitMaps() -> [String] {
        let ids = settings.snowmen.map(\.id) + looseOrder
        return ids.flatMap { id -> [String] in
            guard let piece = standing[id] else { return [] }
            let frame = piece.panel.frame
            let own = piece.panel.windowNumber
            func lands(_ point: CGPoint) -> Bool {
                var below = 0
                for _ in 0..<12 {
                    let hit = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: below)
                    if hit == own { return true }
                    if hit == 0 { return false }
                    below = hit
                }
                return false
            }
            let step = max(3, (max(frame.width, frame.height) / 28).rounded(.up))
            var lines = ["piece \(id.prefix(6)) window \(Int(frame.width))x\(Int(frame.height)), one mark every \(Int(step)) points:"]
            var y = frame.maxY - step / 2
            while y > frame.minY {
                var row = "  "
                var x = frame.minX + step / 2
                while x < frame.maxX {
                    row += lands(CGPoint(x: x, y: y)) ? "#" : "."
                    x += step
                }
                lines.append(row)
                y -= step
            }
            return lines
        }
    }

    /// Developer aid: one line per piece saying where it is, what it stands on and what it is doing.
    func debugLines() -> [String] {
        func line(_ name: String, _ id: String) -> String {
            guard let piece = standing[id] else { return "\(name): not on screen" }
            let feet = piece.spot
            let perch = piece.perch.map { "\($0)" } ?? "nothing"
            var doing = ""
            if let body = field.balls[id] {
                switch body.phase {
                case .airborne:
                    doing = String(format: " flying at %.0f,%.0f", Double(body.velocity.dx), Double(body.velocity.dy))
                        + (body.isFragile ? " (will break)" : "")
                case .rolling:
                    doing = String(format: " rolling at %.0f", Double(body.velocity.dx))
                case .resting:
                    doing = " lying still"
                }
            } else if let stander = field.standers[id] {
                doing = stander.balance.isStill
                    ? " standing still"
                    : String(format: " leaning %.3f", Double(stander.balance.tilt))
            }
            let drawn = piece.drawn == .zero
                ? "" : String(format: " drawn %+.0f,%+.0f", Double(piece.drawn.dx), Double(piece.drawn.dy))
            if piece.parts != nil {
                let time = CGFloat(CACurrentMediaTime())
                let melted = piece.melt.value(at: time)
                if melted > 0.005 { doing += String(format: " melted %.0f%%", Double(melted * 100)) }
                let dried = piece.dry.value(at: time)
                if dried > 0.005 { doing += String(format: " dried %.0f%%", Double(dried * 100)) }
                let cap = piece.cap.value(at: time)
                if cap > 0.005 { doing += String(format: " cap %.0f%%", Double(cap * 100)) }
                if piece.isAway { doing += " (put away)" }
                if !piece.outfit.isComplete {
                    let worn = piece.outfit.worn.map { garment -> String in
                        switch garment {
                        case .hat: return "hat\(piece.outfit.hat ?? 0)"
                        case .scarf: return "scarf\(piece.outfit.scarf ?? 0)"
                        default: return garment.rawValue
                        }
                    }
                    doing += " wearing only [" + worn.joined(separator: " ") + "]"
                }
            }
            return "\(name): feet at \(Int(feet.x.rounded())),\(Int(feet.y.rounded())) on \(perch)" + doing + drawn
                + (piece.isCovered ? " (covered)" : "") + (piece.fall != nil ? " (falling)" : "")
                + (piece.panel.isVisible ? "" : " (hidden)") + (piece.isCarried ? " (in hand)" : "")
                + " window \(Int(piece.panel.frame.width))x\(Int(piece.panel.frame.height))"
        }
        let snowmen = settings.snowmen.map { saved in
            line("snowman \(saved.id.prefix(6)) size \(String(format: "%.2f", Double(saved.relativeSize)))", saved.id)
        }
        let balls = looseOrder.map { id -> String in
            var sizes = "?"
            if case .snowballs(let radii)? = standing[id]?.kind {
                sizes = radii.map { String(format: "%.1f", Double($0)) }.joined(separator: "+")
            }
            return line("snowballs \(sizes)", id)
        }
        let garments = looseGarments.map { id -> String in
            var name = "garment ?"
            if case .garment(let garment, let look, let owner)? = standing[id]?.kind {
                name = "garment \(garment.rawValue) look \(look) of " + (owner.map { "snowman \($0.prefix(6))" } ?? "nobody")
                    + (strays.contains(id) ? " (a stray)" : "")
            }
            return line(name, id)
        }
        var weather = thawTime.map { String(format: ", thawing over %.0fs", Double($0)) } ?? ""
        if thawTime != nil { weather += dryTime.map { String(format: ", puddles dry in %.0fs", Double($0)) } ?? ", puddles stay" }
        if snowfall > 0 { weather += String(format: ", snowing at %.2f", Double(snowfall)) }
        if thawTimer != nil { weather += ", thaw looked in on" }
        return snowmen + balls + garments + ["field: \(field.balls.count) snowballs, \(field.standers.count) standing, "
            + (field.isBusy ? "busy" : "at rest") + (physicsTimer == nil ? "" : ", clock running") + weather]
    }
}
