import AppKit
import SnowCore

/// A see-through window the size of one screen, for the penguins on it. It never takes focus.
private final class PenguinPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

/// What the mouse does to the penguins on one screen.
private final class PenguinBoardView: NSView {
    /// The penguin at a spot on the screen, if there is one there.
    var penguinAt: ((CGPoint) -> String?)?
    var onGrab: ((String, CGPoint) -> Void)?
    var onCarry: ((String, CGPoint) -> Void)?
    var onDrop: ((String) -> Void)?
    var onClick: ((String) -> Void)?
    var onRemove: ((String) -> Void)?
    var removeTitle: () -> String = { "" }

    private var held: String?
    private var pressedAt = CGPoint.zero
    private var wasCarried = false
    private var menuTarget: String?

    override func mouseDown(with event: NSEvent) {
        pressedAt = NSEvent.mouseLocation
        held = penguinAt?(pressedAt)
        wasCarried = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let held else { return }
        let pointer = NSEvent.mouseLocation
        if !wasCarried {
            // A few points of slack, so a click with an unsteady hand is still a click.
            guard hypot(pointer.x - pressedAt.x, pointer.y - pressedAt.y) > 3 else { return }
            wasCarried = true
            onGrab?(held, pressedAt)
        }
        onCarry?(held, pointer)
    }

    override func mouseUp(with event: NSEvent) {
        guard let held else { return }
        if wasCarried { onDrop?(held) } else { onClick?(held) }
        self.held = nil
        wasCarried = false
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let id = penguinAt?(NSEvent.mouseLocation) else { return }
        menuTarget = id
        let menu = NSMenu()
        menu.userInterfaceLayoutDirection = Localizer.shared.layoutDirection
        let item = NSMenuItem(title: removeTitle(), action: #selector(remove), keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    @objc private func remove() {
        if let menuTarget { onRemove?(menuTarget) }
        menuTarget = nil
    }

    // A click on a penguin acts on the penguin; it does not first have to "activate" anything.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The penguins that live on the desktop while it snows.
///
/// A penguin stands on something, as a snowman does: the top of a window, the Dock, or the bottom
/// of the screen. Left alone it stands about, flaps, and waddles along its edge and back. It rides
/// along when its window is moved. Jerk the window and it loses its footing, goes down on its belly
/// and slides, off the end if it has far enough to go. It can be picked up and put down somewhere
/// else, or let go in the air, and a snowball that hits it bowls it over.
///
/// All the penguins on a screen are drawn in one see-through window the size of that screen, and
/// everything they do is a Core Animation animation of a layer in it: no window is moved, however
/// much they walk about. A click lands on that window only where a penguin is drawn. Everywhere
/// else it is empty, and macOS lets a click on an empty part of a see-through window go through
/// to whatever is below.
///
/// Where each penguin stands is saved in the app's settings.
@MainActor
final class PenguinStage {
    /// Most penguins at once.
    static let limit = 6

    private enum Doing {
        case standing(until: CFTimeInterval)
        /// Waddling `distance` points along its edge from where it stood. Negative is to the left.
        case walking(distance: CGFloat, pace: CGFloat, began: CFTimeInterval)
        case flapping(until: CFTimeInterval)
        /// On its belly and sliding. The slide is measured from where it went down.
        case sliding(PenguinSlide, began: CFTimeInterval)
        /// On its belly where it stopped.
        case lying(until: CFTimeInterval)
        case gettingUp(until: CFTimeInterval)
        case falling(PenguinFall, began: CFTimeInterval)
        case carried
    }

    private struct Bird {
        let id: String
        let variant: Int
        let figure: PenguinFigure
        /// Where its feet are, in AppKit screen coordinates. On a walk or a slide, where that began.
        var spot: CGPoint
        var doing: Doing
        var perch: Surface.Owner?
        /// Where the edge it stands on was, and how wide, when last looked at.
        var perchOrigin = CGPoint.zero
        var perchWidth: CGFloat = 0
        /// How far from `spot` it is drawn: its window is being dragged, and is ahead of where it
        /// was last read to be.
        var drawn = CGVector.zero
        var facing: CGFloat = 1
        /// The last thing it chose to do, so that it does not do the same again straight away.
        var last: PenguinMind.Act?
        var isFlat = false
        var isCovered = false
        /// How it holds on to a window that moves under it: as well as settled snow does.
        var load = RestingLoad()
        /// Rings when a slide or a fall is over.
        var alarm: Timer?
        /// Which screen's window its layers are in.
        var screen: String?
        /// From the pointer to its feet, while it is carried.
        var hold = CGVector.zero
        var bowledAt: CFTimeInterval = 0
        var startledAt: CFTimeInterval = 0
        /// How much snow has settled on its head, as a share of all that will lie there.
        var cap = Ramp()
    }

    private struct Board {
        let panel: PenguinPanel
        let view: PenguinBoardView
        let frame: CGRect
    }

    /// Half the width of a penguin, as far as walking round things goes.
    private static let halfWidth: CGFloat = 17
    private static let gravity: CGFloat = 2600
    /// Let go mid-swing it is thrown, but never faster than this.
    private static let fastestThrow: CGFloat = 1500
    /// Coming down faster than this, in points per second, it lands flat on its belly: a fall of
    /// about the height of a title bar and a half.
    private static let floppingSpeed: CGFloat = 560
    /// Slipping faster than this on a jerked window, it loses its footing.
    private static let slippingSpeed: CGFloat = 140
    private static let fastestSlide: CGFloat = 700
    /// How quickly a belly slide slows, in points per second per second.
    private static let slideFriction: CGFloat = 420
    /// A sliding penguin's middle goes this far past the end of its edge before it tips off.
    private static let overhang: CGFloat = 8
    /// A window going up or down faster than this jolts what stands on it into a hop.
    private static let joltingSpeed: CGFloat = 700
    /// The pointer this near a penguin has its attention: it stops and looks.
    private static let noticeDistance: CGFloat = 70
    private static let thinkingRate: TimeInterval = 10

    private let settings: Settings
    private var birds: [String: Bird] = [:]
    /// In the order they were added, which is also back to front.
    private var order: [String] = []
    private var boards: [String: Board] = [:]
    private var surfaces: [Surface] = []
    private var followed: [Surface.Owner: [String: CGPoint]] = [:]
    /// The windows that are moving and have a penguin on them.
    private var ledges: [Surface.Owner: LedgeMotion] = [:]
    private var isVisible = false
    /// Too mild for them. They have gone, or are going, and are back when it is cold again.
    private var isAway = false
    /// Running while they are hopping off one by one, until the last has gone.
    private var leaveTimer: Timer?
    /// How hard it is snowing, for the snow that settles on their heads. Nothing when it is not.
    private var snowfall: CGFloat = 0
    /// False while the weather is paused: the screen is locked or asleep, and nobody is watching.
    private var isAwake = true
    private var hidesFromScreenCapture: Bool
    private var mindTimer: Timer?
    private var ledgeTimer: Timer?
    private var lastLedgeTick: CFTimeInterval = 0
    private var saveTimer: Timer?
    private var screenObserver: NSObjectProtocol?
    private var carrySamples: [(time: CFTimeInterval, point: CGPoint)] = []
    private var generator = SystemRandomNumberGenerator()
    /// Developer aid: until this time, act as though the pointer were beside every penguin.
    private var debugNearUntil: CFTimeInterval = 0

    /// Told that a penguin landed in, or ploughed through, the snow lying on an edge.
    var onKick: ((SnowmanStage.Kick) -> Void)?
    /// Asked for the stretch of its edge that each snowman and snowball takes up, to walk round them.
    var obstacles: (() -> [(owner: Surface.Owner, stretch: ClosedRange<CGFloat>)])?

    init(settings: Settings) {
        self.settings = settings
        hidesFromScreenCapture = settings.hidesFromScreenCapture
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensDidChange() }
        }
    }

    var count: Int { settings.penguins.count }

    /// Shows or hides them all, at once. Whether they are out at all is also a matter of the
    /// weather: see `setAway`.
    func setVisible(_ visible: Bool) {
        if !visible, isVisible { saveNow() }
        isVisible = visible
        if !visible {
            leaveTimer?.invalidate()
            leaveTimer = nil
        }
        sync()
    }

    /// Says whether it is too mild for penguins. They are winter creatures: when it stops being
    /// cold they hop off one by one, and when it is cold again they are back where they were.
    func setAway(_ away: Bool) {
        guard away != isAway else { return }
        isAway = away
        let wereLeaving = leaveTimer != nil
        leaveTimer?.invalidate()
        leaveTimer = nil
        guard isVisible else { return }

        if away {
            guard !birds.isEmpty else {
                sync()
                return
            }
            saveNow()
            // Each carries on with what it was doing until its moment comes.
            var delay: CFTimeInterval = 0.4
            for id in order.shuffled(using: &generator) {
                birds[id]?.figure.leave(after: delay)
                delay += .random(in: 0.3...0.75, using: &generator)
            }
            let timer = Timer(timeInterval: delay + 0.3, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.leaveTimer = nil
                    self?.sync()
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            leaveTimer = timer
        } else if wereLeaving {
            // Called back before the last had gone: those that went pop back, and the rest stay.
            for id in order {
                birds[id]?.figure.cancelLeaving()
                birds[id]?.figure.appear()
            }
            sync()
        } else {
            // Back one by one, where they were.
            sync()
            var delay: CFTimeInterval = 0.5
            for id in order.shuffled(using: &generator) {
                birds[id]?.figure.comeBack(after: delay)
                delay += .random(in: 0.3...0.75, using: &generator)
            }
        }
    }

    /// Whether there are penguins on the screen: it is cold enough for them, or the last of them
    /// has not yet gone.
    private var areOut: Bool {
        isVisible && (!isAway || leaveTimer != nil)
    }

    /// How hard it is snowing, for the snow that settles on their heads. Nothing when it is not snowing.
    func setSnowfall(_ intensity: CGFloat) {
        guard intensity != snowfall else { return }
        snowfall = intensity
        let now = CACurrentMediaTime()
        for id in order {
            guard var bird = birds[id] else { continue }
            // Only on one that is on its feet: the others get theirs when they are up again.
            if bird.isFlat { continue }
            switch bird.doing {
            case .standing, .walking, .flapping, .gettingUp: break
            case .sliding, .lying, .falling, .carried: continue
            }
            growCap(&bird, at: now)
            birds[id] = bird
        }
    }

    /// Has snow gather on a penguin's head for as long as it is snowing, and no more while it is not.
    /// - Parameter delay: Seconds from now until it starts to gather.
    private func growCap(_ bird: inout Bird, at now: CFTimeInterval, after delay: CFTimeInterval = 0) {
        if let full = SnowCap.fullTime(atIntensity: snowfall, base: SnowCap.penguinTime) {
            bird.cap.head(to: 1, fullTime: full, at: CGFloat(now + delay))
        } else {
            bird.cap.hold(at: CGFloat(now))
        }
        bird.figure.showCap(bird.cap, at: now)
    }

    /// The snow comes off a penguin's head: it flapped, jumped, went over or was picked up.
    /// - Parameter regrow: Whether it is still on its feet, so that more begins to gather in a moment.
    private func shedCap(_ bird: inout Bird, at now: CFTimeInterval, regrow: Bool) {
        let share = bird.cap.value(at: CGFloat(now))
        bird.cap.set(0, at: CGFloat(now))
        if regrow {
            growCap(&bird, at: now, after: 1.5)
        } else {
            bird.figure.showCap(bird.cap, at: now)
        }
        if share >= SnowCap.leastToFall, !bird.isCovered { bird.figure.shedCap(share) }
    }

    /// Says whether the weather is running. While it is paused, with the screen locked or asleep,
    /// nobody is watching: a penguin on a walk stops where it is, and nothing looks in on any of
    /// them until the weather carries on.
    func setAwake(_ awake: Bool) {
        guard awake != isAwake else { return }
        isAwake = awake
        if !awake {
            let now = CACurrentMediaTime()
            for id in order { halt(id, at: now, standingFor: 1) }
        }
        sync()
    }

    func close() {
        saveNow()
        isVisible = false
        leaveTimer?.invalidate()
        leaveTimer = nil
        sync()
    }

    // MARK: - Adding and removing

    /// A new penguin drops in.
    /// - Parameter spot: Where its feet are to begin with, in AppKit screen coordinates: it comes
    ///   down on whatever is below. `nil` for somewhere over the middle of the main screen.
    /// - Returns: False if there are as many as there may be.
    @discardableResult
    func addPenguin(near spot: CGPoint? = nil) -> Bool {
        var all = settings.penguins
        guard all.count < Self.limit, let start = spot ?? startingSpot() else { return false }
        // Dressed in whatever the fewest of the others are wearing.
        let looks = Artwork.penguinVariants
        let worn = (0..<looks).map { look in all.filter { abs($0.variant) % looks == look }.count }
        let fewest = worn.min() ?? 0
        let variant = (0..<looks).filter { worn[$0] == fewest }.randomElement(using: &generator) ?? 0
        let penguin = PlacedCharacter(
            x: Double(start.x - Artwork.penguinFeet.x), y: Double(start.y - Artwork.penguinFeet.y), variant: variant
        )
        all.append(penguin)
        settings.penguins = all
        sync()
        birds[penguin.id]?.figure.appear()
        return true
    }

    /// Over the middle of the main screen, well above anything it might land on.
    private func startingSpot() -> CGPoint? {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return nil }
        let area = screen.frame
        let reach = min(300, area.width / 3)
        return CGPoint(x: area.midX + .random(in: -reach...reach), y: area.minY + area.height * 0.62)
    }

    func removeAll() {
        settings.penguins = []
        sync()
    }

    private func remove(_ id: String) {
        settings.penguins = settings.penguins.filter { $0.id != id }
        sync()
    }

    /// Makes what is on screen match the settings: a bird for every penguin saved, while they are out.
    func sync() {
        let wanted = areOut ? settings.penguins : []
        let ids = Set(wanted.map(\.id))
        for id in Array(birds.keys) where !ids.contains(id) { discard(id) }
        order = wanted.map(\.id)

        let now = CACurrentMediaTime()
        var added = false
        for penguin in wanted where birds[penguin.id] == nil {
            let origin = PlacedCharacter.visibleOrigin(
                for: penguin.origin, size: Artwork.penguinSize, screens: NSScreen.screens.map(\.frame)
            )
            let figure = PenguinFigure(variant: penguin.variant)
            var bird = Bird(
                id: penguin.id, variant: penguin.variant, figure: figure,
                spot: CGPoint(x: origin.x + Artwork.penguinFeet.x, y: origin.y + Artwork.penguinFeet.y),
                doing: .standing(until: now + .random(in: 0.6...3))
            )
            bird.facing = Bool.random() ? 1 : -1
            figure.setFacing(bird.facing, animated: false)
            growCap(&bird, at: now)
            birds[penguin.id] = bird
            added = true
        }

        if hidesFromScreenCapture != settings.hidesFromScreenCapture {
            hidesFromScreenCapture = settings.hidesFromScreenCapture
            boards.values.forEach { $0.panel.sharingType = hidesFromScreenCapture ? .none : .readOnly }
        }
        syncBoards()
        for id in order { place(id) }
        if added { follow() }

        let wantsMind = isVisible && isAwake && !birds.isEmpty
        if wantsMind, mindTimer == nil {
            let timer = Timer(timeInterval: 1 / Self.thinkingRate, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.think() }
            }
            timer.tolerance = 0.02
            // .common keeps them going while a window is being dragged.
            RunLoop.main.add(timer, forMode: .common)
            mindTimer = timer
        } else if !wantsMind {
            mindTimer?.invalidate()
            mindTimer = nil
            ledgeTimer?.invalidate()
            ledgeTimer = nil
            ledges.removeAll()
            followed.removeAll()
        }
    }

    private func discard(_ id: String) {
        guard let bird = birds.removeValue(forKey: id) else { return }
        bird.alarm?.invalidate()
        bird.figure.carrier.removeFromSuperlayer()
    }

    // MARK: - The windows they are drawn in

    private func screensDidChange() {
        guard isVisible else { return }
        syncBoards()
        for id in order { place(id) }
        follow()
    }

    /// One window for each screen, while there is a penguin to show.
    private func syncBoards() {
        let screens = isVisible && !birds.isEmpty
            ? NSScreen.screens.map { ScreenGeometry(screen: $0) }
            : []
        for (identifier, board) in boards
        where !screens.contains(where: { $0.identifier == identifier && $0.frame == board.frame }) {
            for (id, bird) in birds where bird.screen == identifier {
                bird.figure.carrier.removeFromSuperlayer()
                birds[id]?.screen = nil
            }
            board.panel.orderOut(nil)
            board.panel.close()
            boards[identifier] = nil
        }
        for geometry in screens where boards[geometry.identifier] == nil {
            boards[geometry.identifier] = makeBoard(frame: geometry.frame)
        }
    }

    private func makeBoard(frame: CGRect) -> Board {
        let panel = PenguinPanel(
            contentRect: frame,
            // Non-activating: picking a penguin up never pulls focus away from the app in use.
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
        panel.isMovableByWindowBackground = false
        panel.animationBehavior = .none
        panel.isExcludedFromWindowsMenu = true
        // `ignoresMouseEvents` is deliberately never set, either way. Left alone, macOS sends a
        // click to this window only where one of its layers has a picture, which is where a
        // penguin is, and lets every other click through. Set to false, the whole screen would
        // take clicks (tried: every click landed on this window); set to true, none would.
        // In front of windows, the Dock and the snow, as the snowmen are.
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        panel.sharingType = hidesFromScreenCapture ? .none : .readOnly

        let view = PenguinBoardView(frame: NSRect(origin: .zero, size: frame.size))
        view.autoresizingMask = [.width, .height]
        view.removeTitle = { L10n.text("penguin.remove", "Remove This Penguin") }
        view.penguinAt = { [weak self] point in self?.penguin(at: point) }
        view.onGrab = { [weak self] id, pointer in self?.grab(id, pointer: pointer) }
        view.onCarry = { [weak self] id, pointer in self?.carry(id, pointer: pointer) }
        view.onDrop = { [weak self] id in self?.letGo(id) }
        view.onClick = { [weak self] id in self?.poke(id) }
        view.onRemove = { [weak self] id in self?.remove(id) }
        view.layer = CALayer()
        view.wantsLayer = true
        panel.contentView = view
        panel.setFrame(frame, display: false)
        panel.orderFrontRegardless()
        return Board(panel: panel, view: view, frame: frame)
    }

    /// The screen a spot is on, or the nearest one.
    private func screenID(for point: CGPoint) -> String? {
        if let on = boards.first(where: { $0.value.frame.insetBy(dx: -1, dy: -1).contains(point) }) { return on.key }
        func distance(_ frame: CGRect) -> CGFloat {
            hypot(max(frame.minX - point.x, 0, point.x - frame.maxX), max(frame.minY - point.y, 0, point.y - frame.maxY))
        }
        return boards.min { distance($0.value.frame) < distance($1.value.frame) }?.key
    }

    private func screenFrame(for point: CGPoint) -> CGRect {
        if let screen = screenID(for: point), let board = boards[screen] { return board.frame }
        return NSScreen.screens.first { $0.frame.contains(point) }?.frame ?? NSScreen.main?.frame ?? .zero
    }

    /// Puts a penguin's layers where it is: in the window of the screen it is on, at its spot.
    /// One that is falling is left to its fall.
    private func place(_ id: String) {
        guard var bird = birds[id] else { return }
        if case .falling = bird.doing { return }
        let shown = CGPoint(x: bird.spot.x + bird.drawn.dx, y: bird.spot.y + bird.drawn.dy)
        let screen = screenID(for: shown)
        CALayer.withoutAnimation {
            if bird.screen != screen || bird.figure.carrier.superlayer == nil {
                bird.figure.carrier.removeFromSuperlayer()
                if let screen, let board = boards[screen] { board.view.layer?.addSublayer(bird.figure.carrier) }
                bird.screen = screen
            }
            if let screen, let board = boards[screen] {
                bird.figure.carrier.position = CGPoint(
                    x: ((shown.x - board.frame.minX) * 2).rounded() / 2,
                    y: ((shown.y - board.frame.minY) * 2).rounded() / 2
                )
            }
            bird.figure.carrier.isHidden = bird.isCovered
        }
        birds[id] = bird
    }

    // MARK: - What a penguin stands on

    /// Tells the stage where the window tops, the Dock and the bottom of each screen are now.
    /// - Parameters:
    ///   - edges: In AppKit screen coordinates, with the Dock a solid block.
    ///   - velocities: How fast each window that moved is going, in points per second with y pointing up.
    func setSurfaces(_ edges: [Surface], velocities: [Surface.Owner: CGVector] = [:]) {
        surfaces = edges
        guard isVisible, !birds.isEmpty else { return }
        follow()

        guard !velocities.isEmpty else { return }
        let now = CACurrentMediaTime()
        for (owner, velocity) in velocities where birds.values.contains(where: { $0.perch == owner }) {
            ledges[owner, default: LedgeMotion(at: CGFloat(now))].read(velocity, at: CGFloat(now))
            // Jolted by a window that is thrown up or yanked down, it jumps.
            guard abs(velocity.dy) >= Self.joltingSpeed else { continue }
            for id in order where birds[id]?.perch == owner { startle(id, at: now) }
        }
        wakeLedges()
    }

    /// A window is being dragged right now, and this is where the left end of its top edge is in
    /// this frame, in AppKit screen coordinates; `nil` once it has stopped. A penguin on the window
    /// is drawn there, and not where the window was last read to be.
    func follow(_ owner: Surface.Owner, to origin: CGPoint?, screen: String) {
        if let origin {
            followed[owner, default: [:]][screen] = origin
        } else {
            followed[owner]?[screen] = nil
            if followed[owner]?.isEmpty == true { followed[owner] = nil }
        }
        guard !birds.isEmpty else { return }
        let offset = drawOffset(for: owner)
        for id in order {
            guard var bird = birds[id], bird.perch == owner, bird.drawn != offset else { continue }
            if case .carried = bird.doing { continue }
            bird.drawn = offset
            birds[id] = bird
            place(id)
        }
    }

    /// How far from where a window was last read to be its top edge really is in this frame.
    private func drawOffset(for owner: Surface.Owner) -> CGVector {
        guard let origin = followed[owner]?.values.first, let edge = surfaces.first(where: { $0.owner == owner }) else {
            return .zero
        }
        return CGVector(dx: origin.x - edge.originX, dy: origin.y - edge.y)
    }

    /// The edge with this owner that is under a spot. Every screen has a bottom of its own, and a
    /// window that straddles two screens has an edge on each.
    private func edge(of owner: Surface.Owner, under spot: CGPoint) -> Surface? {
        let edges = surfaces.filter { $0.owner == owner }
        if case .window = owner { return edges.first }
        return edges
            .filter { spot.x >= $0.originX && spot.x <= $0.originX + $0.width }
            .min { abs($0.y - spot.y) < abs($1.y - spot.y) }
    }

    /// Brings every penguin in line with what it stands on: moved along with it, out of sight
    /// while its spot is covered, and dropped if it has gone.
    private func follow() {
        guard isVisible, !surfaces.isEmpty else { return }
        let now = CACurrentMediaTime()
        for id in order {
            guard var bird = birds[id] else { continue }
            switch bird.doing {
            case .carried, .falling: continue
            default: break
            }
            guard let owner = bird.perch else {
                // Not standing on anything yet: just added, or just read from the saved places.
                settle(id)
                continue
            }

            if let surface = edge(of: owner, under: bird.spot) {
                // A window carries what stands on it wherever it goes. The Dock only lifts or lowers it.
                var shift = CGVector(dx: surface.originX - bird.perchOrigin.x, dy: surface.y - bird.perchOrigin.y)
                var resized = false
                if case .window = owner {
                    // And a window that is being resized leaves it where it is on the screen.
                    if abs(surface.width - bird.perchWidth) > 0.5 {
                        shift.dx = 0
                        resized = true
                    }
                } else {
                    shift.dx = 0
                }
                bird.spot.x += shift.dx
                bird.spot.y += shift.dy
                bird.perchOrigin = CGPoint(x: surface.originX, y: surface.y)
                bird.perchWidth = surface.width
                bird.drawn = drawOffset(for: owner)
                birds[id] = bird
                place(id)
                if shift != .zero { scheduleSave() }

                // One that is sliding finds the end of its edge by itself.
                if case .sliding = bird.doing { continue }

                let x = bird.spot.x + travelled(bird, at: now)
                let support = surface.support
                let onLedge = x >= support.lowerBound - 2 && x <= support.upperBound + 2
                let showing = surfaces.contains {
                    $0.owner == owner && abs($0.y - surface.y) < 1 && Perching.isExposed(x, on: $0, margin: 4)
                }
                var hasWindow = false
                if case .window = owner { hasWindow = true }
                if !showing, !hasWindow || !onLedge {
                    // The window has shrunk from under it, or the Dock has gone: it drops.
                    drop(id)
                    continue
                }
                setCovered(!showing, id)

                // On its way somewhere, it stops if the ground moves or the way ahead is no longer clear.
                if case .walking(let distance, _, _) = bird.doing {
                    let goal = bird.spot.x + distance
                    let clear = PenguinGround.range(at: x, on: surface, halfWidth: Self.halfWidth - 1)
                        .map { goal >= $0.lowerBound - 1 && goal <= $0.upperBound + 1 } ?? false
                    if shift != .zero || resized || !clear {
                        halt(id, at: now, standingFor: .random(in: 1...2))
                    }
                }
            } else if case .window(let windowID) = owner, Self.windowExists(windowID) {
                // Its window is still open, only covered, minimised or on another Space. It waits there.
                setCovered(true, id)
            } else {
                // What it stood on has gone.
                drop(id)
            }
        }
    }

    /// Whether a window is still open anywhere, on screen or not. Asks for nothing but its existence.
    private static func windowExists(_ id: WindowID) -> Bool {
        let found = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(id)) as? [[String: Any]]
        return !(found ?? []).isEmpty
    }

    /// Hides a penguin whose spot is covered and brings it back when it shows again.
    private func setCovered(_ covered: Bool, _ id: String) {
        guard var bird = birds[id], bird.isCovered != covered else { return }
        bird.isCovered = covered
        birds[id] = bird
        if covered {
            // Whatever it was doing, it waits.
            halt(id, at: CACurrentMediaTime(), standingFor: 1)
        }
        place(id)
    }

    /// Finds what is under a penguin and stands it there, or lets it fall if that is some way down.
    private func settle(_ id: String) {
        guard var bird = birds[id], let below = Perching.landing(below: bird.spot, in: surfaces) else { return }
        if bird.spot.y - below.y > 1.5 {
            fall(id, velocity: .zero)
            return
        }
        bird.spot.y = below.y
        perch(&bird, on: below)
        birds[id] = bird
        place(id)
        scheduleSave()
    }

    private func perch(_ bird: inout Bird, on surface: Surface) {
        bird.perch = surface.owner
        bird.perchOrigin = CGPoint(x: surface.originX, y: surface.y)
        bird.perchWidth = surface.width
        bird.drawn = drawOffset(for: surface.owner)
        bird.isCovered = false
        steady(&bird)
    }

    /// Gives it the speed of what it stands on, as something that has been riding along has.
    private func steady(_ bird: inout Bird) {
        bird.load = RestingLoad()
        _ = bird.load.advance(by: 1, ledge: bird.perch.flatMap { ledges[$0]?.velocity } ?? .zero)
    }

    /// What a penguin stood on is no longer under it.
    private func drop(_ id: String) {
        guard let bird = birds[id] else { return }
        let ledge = bird.perch.flatMap { ledges[$0]?.velocity } ?? .zero
        fall(id, velocity: ledge)
    }

    // MARK: - Windows that move under them

    private func wakeLedges() {
        guard !ledges.isEmpty, ledgeTimer == nil else { return }
        lastLedgeTick = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.ledgeTick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        ledgeTimer = timer
    }

    /// Works out whether each penguin on a moving window keeps its feet.
    private func ledgeTick() {
        let now = CACurrentMediaTime()
        let interval = min(CGFloat(now - lastLedgeTick), 0.05)
        lastLedgeTick = now
        guard interval > 0 else { return }

        for owner in Array(ledges.keys) {
            guard var motion = ledges[owner] else { continue }
            motion.advance(by: interval, to: CGFloat(now))
            ledges[owner] = motion

            var riders = 0
            for id in order {
                guard var bird = birds[id], bird.perch == owner else { continue }
                riders += 1
                switch bird.doing {
                case .carried, .falling, .sliding: continue
                default: break
                }
                let step = bird.load.advance(by: interval, ledge: motion.velocity)
                let slip = bird.load.velocity.dx - motion.velocity.dx
                birds[id] = bird
                // Left behind by a window that was jerked from under it, or thrown forward by one
                // that stopped dead: down it goes.
                if step.slipSpeed >= Self.slippingSpeed, !bird.isCovered {
                    toboggan(id, at: min(max(slip, -Self.fastestSlide), Self.fastestSlide))
                }
            }
            if riders == 0 || motion.isAtRest { ledges[owner] = nil }
        }
        if ledges.isEmpty {
            ledgeTimer?.invalidate()
            ledgeTimer = nil
        }
    }

    // MARK: - What they do by themselves

    /// Where a penguin is seen to be at this moment: its feet, in AppKit screen coordinates.
    private func shownSpot(_ bird: Bird, at now: CFTimeInterval) -> CGPoint {
        if case .falling(let flight, let began) = bird.doing {
            return flight.position(at: CGFloat(now - began))
        }
        return CGPoint(x: bird.spot.x + travelled(bird, at: now) + bird.drawn.dx, y: bird.spot.y + bird.drawn.dy)
    }

    /// How far along its edge a walk or a slide has taken it so far.
    private func travelled(_ bird: Bird, at now: CFTimeInterval) -> CGFloat {
        switch bird.doing {
        case .walking(let distance, let pace, let began):
            let gone = min(pace * CGFloat(max(now - began, 0)), abs(distance))
            return distance < 0 ? -gone : gone
        case .sliding(let slide, let began):
            return slide.position(at: CGFloat(now - began))
        default:
            return 0
        }
    }

    /// Makes however far a walk or a slide has got so far the place it is, and ends the walk or slide.
    private func fold(_ bird: inout Bird, at now: CFTimeInterval) {
        let gone = travelled(bird, at: now)
        switch bird.doing {
        case .walking, .sliding:
            bird.figure.stopTravel()
            bird.figure.stopWaddle()
            bird.spot.x += gone
        default:
            break
        }
        bird.alarm?.invalidate()
        bird.alarm = nil
    }

    /// Stops a penguin where it is and has it stand there a while.
    private func halt(_ id: String, at now: CFTimeInterval, standingFor seconds: CFTimeInterval) {
        guard var bird = birds[id] else { return }
        guard case .walking = bird.doing else { return }
        fold(&bird, at: now)
        bird.doing = .standing(until: now + seconds)
        birds[id] = bird
        place(id)
    }

    /// Ten times a second: has the pointer come near, and is it time to do something else?
    private func think() {
        let now = CACurrentMediaTime()
        let pointer = NSEvent.mouseLocation
        let pretending = now < debugNearUntil

        for id in order {
            guard var bird = birds[id], !bird.isCovered else { continue }
            if case .carried = bird.doing { continue }
            // A click finds it where its layer is set to be, so that keeps up with a walk or a slide.
            bird.figure.noteTravel(travelled(bird, at: now))
            let shown = shownSpot(bird, at: now)
            let middle = CGPoint(x: shown.x, y: shown.y + (bird.isFlat ? 14 : 28))
            let isNear = pretending || hypot(pointer.x - middle.x, pointer.y - middle.y) <= Self.noticeDistance

            switch bird.doing {
            case .standing(let until):
                if bird.cap.target >= 1, bird.cap.value(at: CGFloat(now)) >= 1 {
                    // As much snow as will lie on its head: it shakes it off.
                    shedCap(&bird, at: now, regrow: true)
                    bird.figure.shake()
                    bird.figure.flap(for: 0.6)
                    bird.doing = .flapping(until: now + 0.8)
                    birds[id] = bird
                } else if isNear {
                    // It watches the pointer, and stays put while it is watched.
                    if !pretending { face(&bird, towards: pointer.x - shown.x) }
                    if until < now + 0.8 { bird.doing = .standing(until: now + 0.8) }
                    birds[id] = bird
                } else if now >= until {
                    decide(id, at: now)
                }
            case .walking(let distance, let pace, let began):
                if isNear {
                    halt(id, at: now, standingFor: 1.2)
                } else if now >= began + CFTimeInterval(abs(distance) / pace) {
                    fold(&bird, at: now)
                    birds[id] = bird
                    place(id)
                    decide(id, at: now)
                }
            case .flapping(let until):
                if now >= until { decide(id, at: now) }
            case .lying(let until):
                if now >= until { getUp(id, at: now) }
            case .gettingUp(let until):
                if now >= until {
                    bird.doing = .standing(until: now + .random(in: 0.6...1.6))
                    birds[id] = bird
                }
            case .sliding, .falling, .carried:
                break
            }
        }
    }

    private func face(_ bird: inout Bird, towards offset: CGFloat) {
        guard abs(offset) > 6, !bird.isFlat else { return }
        let facing: CGFloat = offset < 0 ? -1 : 1
        guard facing != bird.facing else { return }
        bird.facing = facing
        bird.figure.setFacing(facing, animated: true)
    }

    /// Chooses what a penguin does next, and starts it.
    private func decide(_ id: String, at now: CFTimeInterval) {
        guard var bird = birds[id] else { return }
        let act = PenguinMind.next(at: bird.spot.x, within: walkingRange(for: bird), after: bird.last, using: &generator)
        bird.last = act
        switch act {
        case .stand(let seconds):
            bird.doing = .standing(until: now + CFTimeInterval(seconds))
        case .walk(let goal, let pace):
            let distance = goal - bird.spot.x
            let duration = CFTimeInterval(abs(distance) / pace)
            bird.facing = distance < 0 ? -1 : 1
            bird.figure.setFacing(bird.facing, animated: true)
            bird.figure.travel(by: distance, over: duration)
            bird.figure.startWaddle(for: duration)
            bird.doing = .walking(distance: distance, pace: pace, began: now)
        case .flap(let seconds):
            bird.figure.flap(for: CFTimeInterval(seconds))
            shedCap(&bird, at: now, regrow: true)
            bird.doing = .flapping(until: now + CFTimeInterval(seconds) + 0.2)
        case .turn:
            bird.facing = -bird.facing
            bird.figure.setFacing(bird.facing, animated: true)
            bird.doing = .standing(until: now + .random(in: 0.8...2.2))
        }
        birds[id] = bird
    }

    /// The stretch of its edge a penguin can walk: what shows of it, between whatever else stands there.
    private func walkingRange(for bird: Bird) -> ClosedRange<CGFloat>? {
        guard let owner = bird.perch, let surface = edge(of: owner, under: bird.spot) else { return nil }
        // Not while the ground is moving.
        guard ledges[owner] == nil, followed[owner] == nil else { return nil }
        var inTheWay = (obstacles?() ?? []).filter { $0.owner == owner }.map(\.stretch)
        let now = CACurrentMediaTime()
        for (id, other) in birds where id != bird.id && other.perch == owner && !other.isCovered {
            // Another penguin takes up where it is, and where it is going.
            let from = other.spot.x
            var to = from + travelled(other, at: now)
            if case .walking(let distance, _, _) = other.doing { to = from + distance }
            inTheWay.append((min(from, to) - Self.halfWidth)...(max(from, to) + Self.halfWidth))
        }
        return PenguinGround.range(at: bird.spot.x, on: surface, halfWidth: Self.halfWidth, obstacles: inTheWay)
    }

    /// A jump and a flap, at something that gave it a start.
    private func startle(_ id: String, at now: CFTimeInterval) {
        guard var bird = birds[id], now - bird.startledAt > 0.55, !bird.isCovered else { return }
        switch bird.doing {
        case .standing, .flapping, .walking:
            fold(&bird, at: now)
            bird.startledAt = now
            bird.figure.hop()
            bird.figure.flap(for: 0.7)
            shedCap(&bird, at: now, regrow: true)
            bird.doing = .flapping(until: now + 0.9)
            birds[id] = bird
            place(id)
        default:
            break
        }
    }

    // MARK: - On its belly

    /// The stretch a penguin sliding from `x` has before its middle is over the end of its edge.
    private func slideLimits(at x: CGFloat, on surface: Surface) -> ClosedRange<CGFloat> {
        let support = surface.support
        guard let stretch = surface.exposed.first(where: { x >= $0.lowerBound - 1 && x <= $0.upperBound + 1 }) else {
            return x...x
        }
        // Nothing slides off the side of the screen: it fetches up against it.
        let area = screenFrame(for: CGPoint(x: x, y: surface.y))
        let lower = max(max(stretch.lowerBound, support.lowerBound) - Self.overhang, area.minX + Self.halfWidth)
        let upper = min(min(stretch.upperBound, support.upperBound) + Self.overhang, area.maxX - Self.halfWidth)
        return min(lower, x)...max(upper, x)
    }

    /// Whether a spot is hard up against the side of its screen.
    private func isAtWall(_ spot: CGPoint) -> Bool {
        let area = screenFrame(for: spot)
        return spot.x <= area.minX + Self.halfWidth + 0.5 || spot.x >= area.maxX - Self.halfWidth - 0.5
    }

    /// Goes down on its belly, if it is not there already, and slides along its edge.
    /// - Parameter velocity: How fast it sets off, in points per second; negative is to the left.
    private func toboggan(_ id: String, at velocity: CGFloat) {
        guard var bird = birds[id] else { return }
        let now = CACurrentMediaTime()
        fold(&bird, at: now)
        if !bird.isFlat { shedCap(&bird, at: now, regrow: false) }
        guard let owner = bird.perch, let surface = edge(of: owner, under: bird.spot) else {
            // Nothing under it to slide on: it simply goes flying.
            birds[id] = bird
            fall(id, velocity: CGVector(dx: velocity, dy: 0))
            return
        }
        let heading: CGFloat = velocity < 0 ? -1 : 1
        if abs(velocity) > 20, bird.facing != heading {
            // Head first, whichever way it is going.
            bird.facing = heading
            bird.figure.setFacing(heading, animated: !bird.isFlat)
        }
        if !bird.isFlat {
            bird.figure.stopFlapping()
            bird.figure.lieDown()
            bird.isFlat = true
        }

        let limits = slideLimits(at: bird.spot.x, on: surface)
        let slide = PenguinSlide(
            from: 0, velocity: velocity, friction: Self.slideFriction,
            within: (limits.lowerBound - bird.spot.x)...(limits.upperBound - bird.spot.x)
        )
        bird.doing = .sliding(slide, began: now)
        birds[id] = bird
        place(id)
        if slide.duration > 0.02 {
            bird.figure.travel(by: slide.to, over: CFTimeInterval(slide.duration), startSlope: slide.startRatio)
        }
        setAlarm(id, after: CFTimeInterval(slide.duration)) { [weak self] in self?.slideEnded(id) }

        // It ploughs through whatever snow is in its way.
        if abs(slide.to) > 10 {
            let from = bird.spot.x
            onKick?(SnowmanStage.Kick(
                owner: owner, stretch: min(from, from + slide.to)...max(from, from + slide.to),
                point: CGPoint(x: from + slide.to / 2, y: bird.spot.y),
                share: 0.3, speed: min(60 + abs(velocity) * 0.35, 220)
            ))
        }
    }

    private func slideEnded(_ id: String) {
        guard var bird = birds[id], case .sliding(let slide, _) = bird.doing else { return }
        let now = CACurrentMediaTime()
        bird.figure.stopTravel()
        bird.spot.x += slide.to
        bird.alarm = nil
        if slide.goesOver, !isAtWall(bird.spot) {
            // Off the end, with the speed it still has and the speed of what it was on.
            let ledge = bird.perch.flatMap { ledges[$0]?.velocity } ?? .zero
            bird.doing = .lying(until: now)
            birds[id] = bird
            place(id)
            fall(id, velocity: CGVector(dx: slide.leavingSpeed + ledge.dx, dy: ledge.dy))
        } else {
            bird.doing = .lying(until: now + .random(in: 1.1...2.3))
            steady(&bird)
            birds[id] = bird
            place(id)
            scheduleSave()
        }
    }

    private func getUp(_ id: String, at now: CFTimeInterval) {
        guard var bird = birds[id] else { return }
        bird.isFlat = false
        bird.figure.standUp()
        bird.doing = .gettingUp(until: now + 0.55)
        steady(&bird)
        // On its feet again, and the snow starts to settle on it again.
        growCap(&bird, at: now, after: 0.6)
        birds[id] = bird
    }

    // MARK: - Through the air

    /// Lets a penguin fall from where it is seen to be, to whatever is below.
    /// - Parameter velocity: What it is doing as it is let go, in points per second with y pointing up.
    private func fall(_ id: String, velocity: CGVector) {
        guard var bird = birds[id] else { return }
        let now = CACurrentMediaTime()
        fold(&bird, at: now)
        shedCap(&bird, at: now, regrow: false)
        bird.spot.x += bird.drawn.dx
        bird.spot.y += bird.drawn.dy
        bird.drawn = .zero
        bird.perch = nil
        bird.isCovered = false

        let area = screenFrame(for: bird.spot)
        let walls = (area.minX + Self.halfWidth)...max(area.maxX - Self.halfWidth, area.minX + Self.halfWidth)
        let start = CGPoint(x: min(max(bird.spot.x, walls.lowerBound), walls.upperBound), y: bird.spot.y)
        let thrown = PenguinFall.confined(velocity, from: start, within: walls, floor: area.minY, gravity: Self.gravity)
        let flight = PenguinFall(from: start, velocity: thrown, gravity: Self.gravity, surfaces: surfaces, floor: area.minY)

        bird.spot = start
        bird.doing = .standing(until: now)
        birds[id] = bird
        // Into the window of the screen it is on, before the fall is drawn there.
        place(id)
        guard let screen = birds[id]?.screen, let board = boards[screen], flight.duration > 0.02 else {
            birds[id]?.doing = .falling(flight, began: now - CFTimeInterval(flight.duration))
            arrive(id)
            return
        }
        bird.screen = screen
        bird.doing = .falling(flight, began: now)
        bird.figure.setAirborne(true)
        if !bird.isFlat { bird.figure.startFlapping() }
        bird.figure.fall(flight, in: board.frame.origin)
        birds[id] = bird
        setAlarm(id, after: CFTimeInterval(flight.duration)) { [weak self] in self?.arrive(id) }
    }

    /// A penguin has come down.
    private func arrive(_ id: String) {
        guard var bird = birds[id], case .falling(let flight, _) = bird.doing else { return }
        let now = CACurrentMediaTime()
        bird.alarm = nil
        bird.figure.stopFalling()
        bird.figure.stopFlapping()
        bird.figure.setAirborne(false)
        bird.spot = flight.landing
        bird.doing = .standing(until: now + .random(in: 0.8...1.8))

        // What is there now: the windows may have moved while it was in the air.
        let landed = flight.onto.flatMap { owner in
            surfaces.first {
                $0.owner == owner && abs($0.y - flight.landing.y) < 3 && Perching.isExposed(flight.landing.x, on: $0)
            }
        }
        guard let surface = landed else {
            bird.perch = nil
            birds[id] = bird
            place(id)
            // Whatever it was coming down on has gone, and there may be further to fall.
            if let below = Perching.landing(below: bird.spot, in: surfaces, reach: 3), bird.spot.y - below.y > 1.5 {
                fall(id, velocity: CGVector(dx: flight.velocity.dx * 0.5, dy: 0))
            }
            return
        }
        bird.spot.y = surface.y
        perch(&bird, on: surface)
        birds[id] = bird
        place(id)
        scheduleSave()

        let fromHeight = flight.drop
        if fromHeight > 12 {
            // It thumps down into the snow, and some of it flies.
            onKick?(SnowmanStage.Kick(
                owner: surface.owner, stretch: (bird.spot.x - 15)...(bird.spot.x + 15), point: bird.spot,
                share: min(fromHeight / 400, 0.6), speed: min(60 + fromHeight * 0.5, 240)
            ))
        }
        if bird.isFlat || flight.impactSpeed > Self.floppingSpeed {
            // Flat on its belly, and on it slides with whatever way it had on.
            let wasFlat = bird.isFlat
            toboggan(id, at: min(max(flight.velocity.dx * 0.6, -Self.fastestSlide), Self.fastestSlide))
            if wasFlat { birds[id]?.figure.thump() }
        } else {
            bird.figure.squash(hard: flight.impactSpeed > 360)
            // On its feet, and the snow starts to settle on it again.
            if var landed = birds[id] {
                growCap(&landed, at: now, after: 0.6)
                birds[id] = landed
            }
        }
    }

    private func setAlarm(_ id: String, after seconds: CFTimeInterval, _ ring: @escaping @MainActor () -> Void) {
        birds[id]?.alarm?.invalidate()
        let timer = Timer(timeInterval: max(seconds, 0), repeats: false) { _ in
            MainActor.assumeIsolated { ring() }
        }
        RunLoop.main.add(timer, forMode: .common)
        birds[id]?.alarm = timer
    }

    // MARK: - Picking up, carrying, putting down

    /// The penguin at a spot on the screen, in AppKit screen coordinates. The one in front, if two overlap.
    private func penguin(at point: CGPoint) -> String? {
        // One that is on its way off is not to be caught.
        guard !isAway else { return nil }
        let now = CACurrentMediaTime()
        return order.reversed().first { id in
            guard let bird = birds[id], !bird.isCovered else { return false }
            return bodyFrame(of: bird, at: now).contains(point)
        }
    }

    private func bodyFrame(of bird: Bird, at now: CFTimeInterval) -> CGRect {
        let feet = shownSpot(bird, at: now)
        if bird.isFlat { return CGRect(x: feet.x - 36, y: feet.y - 2, width: 72, height: 36) }
        return CGRect(x: feet.x - 22, y: feet.y - 2, width: 44, height: 62)
    }

    private func grab(_ id: String, pointer: CGPoint) {
        guard var bird = birds[id] else { return }
        let now = CACurrentMediaTime()
        let shown = shownSpot(bird, at: now)
        bird.alarm?.invalidate()
        bird.alarm = nil
        shedCap(&bird, at: now, regrow: false)
        // Taken from where it is seen to be, and upright in the hand.
        bird.figure.straighten()
        bird.spot = shown
        bird.drawn = .zero
        bird.perch = nil
        bird.isFlat = false
        bird.isCovered = false
        bird.hold = CGVector(dx: shown.x - pointer.x, dy: shown.y - pointer.y)
        bird.doing = .carried
        bird.figure.setAirborne(true)
        bird.figure.startStruggling()
        birds[id] = bird
        carrySamples = [(now, pointer)]
        place(id)
    }

    private func carry(_ id: String, pointer: CGPoint) {
        guard var bird = birds[id], case .carried = bird.doing else { return }
        carrySamples.append((CACurrentMediaTime(), pointer))
        if carrySamples.count > 12 { carrySamples.removeFirst(carrySamples.count - 12) }
        bird.spot = CGPoint(x: pointer.x + bird.hold.dx, y: pointer.y + bird.hold.dy)
        birds[id] = bird
        place(id)
    }

    /// The mouse button came up. Set down on something, it stands there; let go in the air, it
    /// falls; let go mid-swing, it is thrown.
    /// - Parameter thrown: Developer aid: what to take the hand to have been doing.
    private func letGo(_ id: String, thrown: CGVector? = nil) {
        guard var bird = birds[id], case .carried = bird.doing else { return }
        let now = CACurrentMediaTime()
        bird.figure.stopStruggling()

        var velocity = thrown ?? CGVector.zero
        if thrown == nil, let last = carrySamples.last, now - last.time < 0.08,
           let first = carrySamples.first(where: { last.time - $0.time <= 0.1 }), last.time - first.time > 0.015 {
            let elapsed = CGFloat(last.time - first.time)
            velocity = CGVector(dx: (last.point.x - first.point.x) / elapsed, dy: (last.point.y - first.point.y) / elapsed)
        }
        let speed = hypot(velocity.dx, velocity.dy)
        if speed > Self.fastestThrow {
            velocity.dx *= Self.fastestThrow / speed
            velocity.dy *= Self.fastestThrow / speed
        }
        carrySamples.removeAll()

        // Set down on an edge, or with its feet just inside the top of a window, it stands there.
        if speed < 150, let below = Perching.landing(below: bird.spot, in: surfaces), bird.spot.y - below.y <= 6 {
            bird.spot.y = below.y
            perch(&bird, on: below)
            bird.figure.setAirborne(false)
            bird.figure.squash(hard: false)
            bird.doing = .standing(until: now + .random(in: 1...2.5))
            growCap(&bird, at: now, after: 0.6)
            birds[id] = bird
            place(id)
            scheduleSave()
            return
        }
        // In the air it is no longer in the hand; the fall takes it from here.
        bird.doing = .standing(until: now)
        birds[id] = bird
        fall(id, velocity: velocity)
    }

    /// Clicked: it jumps and flaps. One lying on its belly gets up.
    private func poke(_ id: String) {
        guard var bird = birds[id] else { return }
        let now = CACurrentMediaTime()
        switch bird.doing {
        case .lying:
            getUp(id, at: now)
        case .standing, .flapping, .walking:
            fold(&bird, at: now)
            bird.figure.hop(height: 14)
            bird.figure.flap(for: 0.8)
            shedCap(&bird, at: now, regrow: true)
            bird.doing = .flapping(until: now + 1)
            birds[id] = bird
            place(id)
        default:
            break
        }
    }

    // MARK: - Snowballs

    /// Snowballs that are on the move: any that runs into a penguin bowls it over.
    /// - Returns: The snowballs that did, which costs each of them some of its speed.
    func meet(_ balls: [SnowmanStage.MovingBall]) -> [String] {
        guard isVisible, !birds.isEmpty else { return [] }
        return balls.compactMap { ball in
            knock(at: ball.center, radius: ball.radius, velocity: ball.velocity) ? ball.id : nil
        }
    }

    /// One of the weather's own snowballs has landed at `point`, in AppKit screen coordinates.
    func strike(at point: CGPoint, radius: CGFloat, velocity: CGVector) {
        guard isVisible, !birds.isEmpty else { return }
        knock(at: point, radius: radius, velocity: velocity)
    }

    /// - Returns: Whether a penguin was bowled over.
    @discardableResult
    private func knock(at center: CGPoint, radius: CGFloat, velocity: CGVector) -> Bool {
        let now = CACurrentMediaTime()
        var bowled = false
        for id in order {
            guard let bird = birds[id], !bird.isCovered, now - bird.bowledAt > 0.6 else { continue }
            switch bird.doing {
            case .carried, .falling: continue
            default: break
            }
            let feet = shownSpot(bird, at: now)
            guard PenguinKnock.touches(feet: feet, ball: center, radius: radius) else { continue }
            birds[id]?.bowledAt = now
            if let speed = PenguinKnock.slideSpeed(feet: feet, ball: center, radius: radius, velocity: velocity) {
                toboggan(id, at: speed)
                bowled = true
            } else {
                startle(id, at: now)
            }
        }
        return bowled
    }

    // MARK: - Remembering where they are

    /// A penguin riding a window is moved many times a second. Its place is written down once it rests.
    private func scheduleSave() {
        saveTimer?.invalidate()
        let timer = Timer(timeInterval: 0.8, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveNow() }
        }
        RunLoop.main.add(timer, forMode: .common)
        saveTimer = timer
    }

    private func saveNow() {
        saveTimer?.invalidate()
        saveTimer = nil
        guard !birds.isEmpty else { return }
        let now = CACurrentMediaTime()
        var places: [String: CGPoint] = [:]
        for (id, bird) in birds {
            switch bird.doing {
            case .carried, .falling: continue
            default: break
            }
            // What is remembered is where the corner of its picture is.
            places[id] = CGPoint(
                x: bird.spot.x + travelled(bird, at: now) - Artwork.penguinFeet.x,
                y: bird.spot.y - Artwork.penguinFeet.y
            )
        }
        settings.movePenguins(to: places)
    }

    // MARK: - Developer aids

    /// One line for each penguin: what it is doing, and where.
    func debugLines() -> [String] {
        let now = CACurrentMediaTime()
        var lines = order.compactMap { id -> String? in
            guard let bird = birds[id] else { return nil }
            let spot = shownSpot(bird, at: now)
            let doing: String
            switch bird.doing {
            case .standing: doing = "standing"
            case .walking(let distance, let pace, _): doing = "walking \(Int(distance)) at \(Int(pace))"
            case .flapping: doing = "flapping"
            case .sliding(let slide, _):
                doing = "sliding \(Int(slide.to)) from \(Int(slide.velocity))" + (slide.goesOver ? " over the end" : "")
            case .lying: doing = "lying"
            case .gettingUp: doing = "getting up"
            case .falling(let flight, _): doing = "falling to \(Int(flight.landing.x)),\(Int(flight.landing.y))"
            case .carried: doing = "carried"
            }
            let perch: String
            switch bird.perch {
            case .window(let window)?: perch = "window \(window)"
            case .dock?: perch = "dock"
            case .ground?: perch = "ground"
            case nil: perch = "nothing"
            }
            let snow = bird.cap.value(at: CGFloat(now))
            return "penguin \(id.prefix(6)) look \(bird.variant) at \(Int(spot.x.rounded())),\(Int(spot.y.rounded())) "
                + "on \(perch): \(doing), facing \(bird.facing < 0 ? "left" : "right")"
                + (bird.isFlat ? ", on its belly" : "") + (bird.isCovered ? ", covered" : "")
                + (snow > 0.005 ? String(format: ", snow on its head %.0f%%", Double(snow * 100)) : "")
        }
        if isAway { lines.append(leaveTimer == nil ? "penguins: away until it is cold again" : "penguins: leaving") }
        lines.append("penguins: \(birds.count) out, \(settings.penguins.count) saved, \(boards.count) screen windows, "
            + "\(ledges.count) moving windows watched, \(mindTimer == nil ? "not being looked in on" : "looked in on ten times a second")")
        return lines
    }

    /// Developer aid: for each penguin, which window a click on it, beside it and well away from it
    /// would land on. This asks the system which window is frontmost at a spot; nothing is clicked.
    func debugHitLines() -> [String] {
        let now = CACurrentMediaTime()
        return order.compactMap { id -> String? in
            guard let bird = birds[id], let screen = bird.screen, let board = boards[screen] else { return nil }
            let own = board.panel.windowNumber
            var inFront: [Int] = []
            /// Whether a click at a point reaches the penguins' window, going down through the
            /// windows there. A window above it that would take the click first is noted.
            func lands(_ point: CGPoint) -> Bool {
                var below = 0
                var seen: [Int] = []
                for _ in 0..<12 {
                    let hit = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: below)
                    guard hit != 0, !seen.contains(hit) else { return false }
                    if hit == own {
                        for window in seen where !inFront.contains(window) { inFront.append(window) }
                        return true
                    }
                    seen.append(hit)
                    below = hit
                }
                return false
            }
            let feet = shownSpot(bird, at: now)
            let height: CGFloat = bird.isFlat ? 12 : 24
            let set = bird.figure.setFeet
            let lag = hypot(set.x + board.frame.minX - feet.x, set.y + board.frame.minY - feet.y)
            // A row of spots across it at the height of its body, and a column up its middle.
            let across = stride(from: CGFloat(-120), through: 120, by: 10)
                .map { lands(CGPoint(x: feet.x + $0, y: feet.y + height)) ? "#" : "." }.joined()
            let up = stride(from: CGFloat(0), through: 120, by: 10)
                .map { lands(CGPoint(x: feet.x, y: feet.y + $0)) ? "#" : "." }.joined()
            let far = lands(CGPoint(x: feet.x + (feet.x > board.frame.midX ? -300 : 300), y: feet.y + 150))
            let doing: String
            switch bird.doing {
            case .standing: doing = "standing"
            case .walking: doing = "walking"
            case .flapping: doing = "flapping"
            case .sliding: doing = "sliding"
            case .lying: doing = "lying"
            case .gettingUp: doing = "getting up"
            case .falling: doing = "falling"
            case .carried: doing = "carried"
            }
            return "penguin \(id.prefix(6)) \(doing), layer set \(Int(lag.rounded())) pt from where it shows: "
                + "clicks land on it across, 120 pt left to 120 pt right [\(across)]; "
                + "up its middle, feet to 120 pt above [\(up)]; 300 pt away \(far ? "yes" : "no")"
                + (inFront.isEmpty ? "" : "; windows in front of it that take the click first: \(inFront.map(String.init).joined(separator: ", "))")
        }
    }

    /// Developer aid: puts this share of a full cap of snow on every penguin's head. It then goes
    /// on gathering, if it is snowing; at 1 the penguin shakes it off when it next stands still.
    func debugCap(to share: CGFloat) {
        let now = CACurrentMediaTime()
        for id in order {
            guard var bird = birds[id] else { continue }
            bird.cap.set(share, at: CGFloat(now))
            if share < 1 {
                growCap(&bird, at: now)
            } else {
                // Full, and known to be: `think` goes by where it is heading.
                bird.cap.head(to: 1, fullTime: 1, at: CGFloat(now))
                bird.figure.showCap(bird.cap, at: now)
            }
            birds[id] = bird
        }
    }

    /// Developer aid: a picture of each penguin as it stands.
    func debugPictures() -> [(name: String, image: CGImage)] {
        order.enumerated().compactMap { index, id in
            guard let bird = birds[id], let image = bird.figure.debugPicture() else { return nil }
            return ("penguin\(index)-look\(bird.variant)", image)
        }
    }

    /// Developer aid: for a few seconds, act as though the pointer were beside every penguin.
    func debugPretendPointerIsNear(for seconds: CFTimeInterval) {
        debugNearUntil = CACurrentMediaTime() + seconds
        think()
    }

    /// Developer aid: carries the first penguin to `point` and lets go, as the mouse would.
    func debugDropFirst(at point: CGPoint) {
        guard let id = order.first, let bird = birds[id] else { return }
        let from = shownSpot(bird, at: CACurrentMediaTime())
        grab(id, pointer: from)
        carry(id, pointer: point)
        letGo(id, thrown: .zero)
    }

    /// Developer aid: picks the first penguin up where it is and lets go mid-swing, at `velocity`.
    func debugThrowFirst(velocity: CGVector) {
        guard let id = order.first, let bird = birds[id] else { return }
        let from = shownSpot(bird, at: CACurrentMediaTime())
        grab(id, pointer: from)
        carry(id, pointer: CGPoint(x: from.x, y: from.y + 8))
        letGo(id, thrown: velocity)
    }

    /// Developer aid: sends the first penguin walking to `x`, if it can get there.
    func debugWalkFirst(to x: CGFloat) -> String {
        guard let id = order.first, var bird = birds[id] else { return "no penguin" }
        let now = CACurrentMediaTime()
        guard let range = walkingRange(for: bird) else { return "nowhere to walk" }
        // Whatever it was doing by itself, it now does this.
        switch bird.doing {
        case .standing, .flapping:
            break
        case .walking:
            fold(&bird, at: now)
        default:
            return "busy"
        }
        let goal = min(max(x, range.lowerBound), range.upperBound)
        let distance = goal - bird.spot.x
        let pace: CGFloat = 34
        bird.facing = distance < 0 ? -1 : 1
        bird.figure.setFacing(bird.facing, animated: true)
        bird.figure.travel(by: distance, over: CFTimeInterval(abs(distance) / pace))
        bird.figure.startWaddle(for: CFTimeInterval(abs(distance) / pace))
        bird.doing = .walking(distance: distance, pace: pace, began: now)
        bird.last = .walk(to: goal, pace: pace)
        birds[id] = bird
        place(id)
        return "walking to \(Int(goal)) of \(Int(range.lowerBound))...\(Int(range.upperBound))"
    }

    /// Developer aid: hits the first penguin with a snowball going at `velocity`.
    func debugKnockFirst(velocity: CGVector) {
        guard let id = order.first, let bird = birds[id] else { return }
        let feet = shownSpot(bird, at: CACurrentMediaTime())
        let side: CGFloat = velocity.dx < 0 ? 1 : -1
        knock(at: CGPoint(x: feet.x + side * 20, y: feet.y + 20), radius: PenguinKnock.usualRadius, velocity: velocity)
    }

    /// Developer aid: clicks the first penguin.
    func debugPokeFirst() {
        guard let id = order.first else { return }
        poke(id)
    }
}
