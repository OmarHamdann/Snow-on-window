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
    var removeTitle: (String) -> String = { _ in "" }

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
        let item = NSMenuItem(title: removeTitle(id), action: #selector(remove), keyEquivalent: "")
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
        /// Asleep on its feet, until morning or until something wakes it.
        case sleeping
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
        /// A chick: small, and it keeps close to a grown penguin.
        let isChick: Bool
        /// The grown penguin a chick follows.
        var parent: String?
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
        /// Woken in the night, it stays up until this time before it nods off again.
        var awakeUntil: CFTimeInterval = 0
        /// The jump it is walking to the end of its edge to make.
        var pendingHop: PenguinHop?
        /// Standing in a huddle, out of the blizzard.
        var isHuddling = false
        /// Since when a chick has been somewhere its grown penguin is not.
        var apartSince: CFTimeInterval?
        /// When a chick that could not get back to its grown penguin turns up beside it.
        var rejoinAt: CFTimeInterval?
        /// How far along its walk the marks of its feet have been left.
        var printedTo: CGFloat = 0
        /// When it came to stand on what it stands on.
        var perchedAt: CFTimeInterval = 0
        /// In the igloo, out of sight. Its spot is at the door.
        var isIndoors = false
        /// Gliding across a rink on its feet. It is `sliding` while it does.
        var isSkating = false

        /// How big it is next to a grown penguin.
        var size: CGFloat { isChick ? PenguinColony.chickScale : 1 }
    }

    /// The marks a penguin's feet leave where it has walked.
    struct Tracks {
        var owner: Surface.Owner
        /// Where each foot came down along the edge, and how high the edge is, in AppKit screen coordinates.
        var spots: [CGFloat]
        var y: CGFloat
        /// A chick's, which are smaller.
        var small: Bool
    }

    private struct Board {
        let panel: PenguinPanel
        let view: PenguinBoardView
        let frame: CGRect
    }

    /// The igloo, while there is one and the penguins are out.
    private struct Home {
        let figure: IglooFigure
        /// The middle of its foot, in AppKit screen coordinates: where its door is.
        var spot: CGPoint
        /// What it stands on: the Dock, or the bottom of the screen.
        var owner: Surface.Owner?
        var screen: String?
        /// What it stands on cannot be seen where it stands.
        var isCovered = false
    }

    /// What a click on the igloo is told apart from a click on a penguin by.
    private static let iglooID = "igloo"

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
    /// How often, when it has nothing else to do, it takes a slide on its belly for the fun of
    /// it, and how often it makes for the end of its edge to jump to the next.
    private static let slideChance = 0.045
    private static let hopChance = 0.06
    /// How quickly a glide on ice slows, in points per second per second: hardly at all.
    private static let iceFriction: CGFloat = 55
    /// How often one that is standing on a rink with nothing else to do pushes off across it,
    /// and how often one that could walk to a rink does.
    private static let skateChance = 0.7
    private static let rinkChance = 0.4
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
    /// Night by the clock, when penguins sleep.
    private var isNight = false
    /// Where the middle of the huddle on each edge is, from the left end of the edge, so that
    /// it stays where it formed.
    private var huddleMiddles: [Surface.Owner: CGFloat] = [:]
    private var hidesFromScreenCapture: Bool
    private var home: Home?
    private var mindTimer: Timer?
    private var ledgeTimer: Timer?
    private var lastLedgeTick: CFTimeInterval = 0
    private var saveTimer: Timer?
    private var screenObserver: NSObjectProtocol?
    private var carrySamples: [(time: CFTimeInterval, point: CGPoint)] = []
    private var generator = SystemRandomNumberGenerator()
    /// Developer aid: until this time, act as though the pointer were beside every penguin.
    private var debugNearUntil: CFTimeInterval = 0

    /// A frozen puddle that will carry a penguin: a stretch of the bottom of a screen, in
    /// AppKit screen coordinates.
    struct Rink: Equatable {
        let stretch: ClosedRange<CGFloat>
        let y: CGFloat
    }

    private var rinks: [Rink] = []

    /// Where a campfire is burning: its edge, and where along the screen, in AppKit screen coordinates.
    private var fire: (owner: Surface.Owner, x: CGFloat)?

    /// Says where the campfire is burning, or that there is none. Penguins on its edge come and stand by it.
    func setFire(_ new: (owner: Surface.Owner, x: CGFloat)?) {
        fire = new
    }

    /// Says where the ice that will carry a penguin now is.
    func setRinks(_ new: [Rink]) {
        rinks = new
    }

    /// Told that a penguin landed in, or ploughed through, the snow lying on an edge.
    var onKick: ((SnowmanStage.Kick) -> Void)?
    /// Asked for the stretch of its edge that each snowman and snowball takes up, to walk round them.
    var obstacles: (() -> [(owner: Surface.Owner, stretch: ClosedRange<CGFloat>)])?
    /// Told where a penguin's feet have just come down as it walks, for the marks they leave in the snow.
    var onTracks: ((Tracks) -> Void)?
    /// Asked to take the snow off a stretch of an edge, for building with. Given the edge, the
    /// stretch and a point on it, all in AppKit screen coordinates.
    var onGather: ((Surface.Owner, ClosedRange<CGFloat>, CGPoint) -> Void)?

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
    /// How many of them are grown, and how many are chicks.
    var adultCount: Int { settings.penguins.filter { !Self.isChick($0) }.count }
    var chickCount: Int { settings.penguins.filter(Self.isChick).count }

    /// A chick is saved as a penguin of a chick's size.
    private static func isChick(_ penguin: PlacedCharacter) -> Bool {
        penguin.relativeSize < 0.8
    }

    /// Says whether it is night by the clock. At night they sleep where they stand, and wake if
    /// the pointer comes close, if they are touched, or if what they stand on is jolted.
    func setNight(_ night: Bool) {
        isNight = night
        updateLamp()
    }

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
            // Whoever is indoors comes out, for the igloo is about to melt.
            sendEveryoneOut(at: CACurrentMediaTime(), stayingUp: 0)
            home?.figure.setMelted(true, animated: true)
            // Each carries on with what it was doing until its moment comes.
            var delay: CFTimeInterval = 0.4
            for id in order.shuffled(using: &generator) {
                birds[id]?.figure.leave(after: delay)
                delay += .random(in: 0.3...0.75, using: &generator)
            }
            // An igloo takes a little longer to melt than a penguin does to hop off.
            let timer = Timer(timeInterval: max(delay + 0.3, home == nil ? 0 : 5.2), repeats: false) { [weak self] _ in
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
            home?.figure.setMelted(false, animated: true)
            sync()
        } else {
            // Back one by one, where they were, and their igloo grows back with them.
            sync()
            home?.figure.setMelted(true, animated: false)
            home?.figure.setMelted(false, animated: true)
            var delay: CFTimeInterval = 0.5
            for id in order.shuffled(using: &generator) {
                birds[id]?.figure.comeBack(after: delay)
                delay += .random(in: 0.3...0.75, using: &generator)
            }
        }
    }

    /// Whether there are penguins on the screen: it is cold enough for them, or the last of them
    /// has not yet gone.
    var areOut: Bool {
        isVisible && (!isAway || leaveTimer != nil)
    }

    /// How hard it is snowing, for the snow that settles on their heads. Nothing when it is not snowing.
    func setSnowfall(_ intensity: CGFloat) {
        guard intensity != snowfall else { return }
        snowfall = intensity
        let now = CACurrentMediaTime()
        for id in order {
            guard var bird = birds[id] else { continue }
            // Only on one that is on its feet and out of doors: the others get theirs later.
            if bird.isFlat || bird.isIndoors { continue }
            switch bird.doing {
            case .standing, .walking, .flapping, .gettingUp, .sleeping: break
            case .sliding, .lying, .falling, .carried: continue
            }
            growCap(&bird, at: now)
            birds[id] = bird
        }
    }

    /// Has snow gather on a penguin's head for as long as it is snowing, and no more while it is not.
    /// - Parameter delay: Seconds from now until it starts to gather.
    private func growCap(_ bird: inout Bird, at now: CFTimeInterval, after delay: CFTimeInterval = 0) {
        // A chick is too small and too busy for any to lie on it.
        guard !bird.isChick else { return }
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
        guard !bird.isChick else { return }
        let share = bird.cap.value(at: CGFloat(now))
        bird.cap.set(0, at: CGFloat(now))
        if regrow {
            growCap(&bird, at: now, after: 1.5)
        } else {
            bird.figure.showCap(bird.cap, at: now)
        }
        if share >= SnowCap.leastToFall, !bird.isCovered, !bird.isIndoors { bird.figure.shedCap(share) }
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
        let grown = all.filter { !Self.isChick($0) }
        guard grown.count < Self.limit, let start = spot ?? startingSpot() else { return false }
        // Dressed in whatever the fewest of the others are wearing.
        let looks = Artwork.penguinVariants
        let worn = (0..<looks).map { look in grown.filter { abs($0.variant) % looks == look }.count }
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

    /// A chick drops in beside a grown penguin, and keeps close to it from then on.
    /// - Returns: False if there is no grown penguin out for it to follow, or there are chicks enough.
    @discardableResult
    func addChick() -> Bool {
        guard chickCount < PenguinColony.chickLimit, areOut else { return false }
        // Beside whichever grown penguin has the fewest chicks already.
        let grown = order.filter { birds[$0]?.isChick == false }
        func brood(_ id: String) -> Int { birds.values.filter { $0.isChick && $0.parent == id }.count }
        guard let followed = grown.min(by: { brood($0) < brood($1) }), let parent = birds[followed] else { return false }
        let beside = shownSpot(parent, at: CACurrentMediaTime())
        let chick = PlacedCharacter(
            x: Double(beside.x - parent.facing * 30 - Artwork.penguinFeet.x),
            y: Double(beside.y + 60 - Artwork.penguinFeet.y),
            variant: 0, scale: Double(PenguinColony.chickScale)
        )
        settings.penguins = settings.penguins + [chick]
        sync()
        birds[chick.id]?.parent = followed
        birds[chick.id]?.figure.appear()
        return true
    }

    /// Gives every chick a grown penguin to follow: the one it had, or failing that the nearest.
    private func adoptChicks() {
        let grown = order.filter { birds[$0]?.isChick == false }
        for id in order {
            guard let chick = birds[id], chick.isChick else { continue }
            if let parent = chick.parent, grown.contains(parent) { continue }
            // Worked out first and set afterwards: the two may not touch the list at once.
            let all = birds
            let nearest = grown.min { first, second in
                guard let one = all[first], let other = all[second] else { return false }
                return hypot(one.spot.x - chick.spot.x, one.spot.y - chick.spot.y)
                    < hypot(other.spot.x - chick.spot.x, other.spot.y - chick.spot.y)
            }
            birds[id]?.parent = nearest
        }
    }

    /// Over the middle of the main screen, well above anything it might land on.
    private func startingSpot() -> CGPoint? {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return nil }
        let area = screen.frame
        let reach = min(300, area.width / 3)
        return CGPoint(x: area.midX + .random(in: -reach...reach), y: area.minY + area.height * 0.62)
    }

    func removeAll() {
        // Their igloo goes with them.
        removeIgloo()
        settings.penguins = []
        sync()
    }

    private func remove(_ id: String) {
        guard id != Self.iglooID else {
            removeIgloo()
            return
        }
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
            let chick = Self.isChick(penguin)
            let figure = PenguinFigure(variant: penguin.variant, isChick: chick)
            var bird = Bird(
                id: penguin.id, variant: penguin.variant, figure: figure, isChick: chick,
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
        syncHome()
        for id in order { place(id) }
        adoptChicks()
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
        seatHome()
        for id in order { place(id) }
        follow()
    }

    /// One window for each screen, while there is a penguin to show.
    private func syncBoards() {
        let screens = isVisible && (!birds.isEmpty || wantsHome)
            ? NSScreen.screens.map { ScreenGeometry(screen: $0) }
            : []
        for (identifier, board) in boards
        where !screens.contains(where: { $0.identifier == identifier && $0.frame == board.frame }) {
            for (id, bird) in birds where bird.screen == identifier {
                bird.figure.carrier.removeFromSuperlayer()
                birds[id]?.screen = nil
            }
            if home?.screen == identifier {
                home?.figure.carrier.removeFromSuperlayer()
                home?.screen = nil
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
        view.removeTitle = { id in
            id == Self.iglooID
                ? L10n.text("igloo.remove", "Take Down the Igloo")
                : L10n.text("penguin.remove", "Remove This Penguin")
        }
        // A penguin in front of the igloo is what a click there lands on.
        view.penguinAt = { [weak self] point in self?.penguin(at: point) ?? self?.iglooHit(at: point) }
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
        seatHome()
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
            // One that is indoors is wherever the igloo is.
            if bird.isIndoors { continue }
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
        bird.perchedAt = CACurrentMediaTime()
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
                guard var bird = birds[id], bird.perch == owner, !bird.isIndoors else { continue }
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
    /// - Parameter keepingHop: The walk has brought it to where it meant to jump from, and the
    ///   jump is still to be made. Anything else that ends a walk ends that plan too.
    private func fold(_ bird: inout Bird, at now: CFTimeInterval, keepingHop: Bool = false) {
        leaveTracks(&bird, at: now)
        if !keepingHop { bird.pendingHop = nil }
        let gone = travelled(bird, at: now)
        switch bird.doing {
        case .walking, .sliding:
            bird.figure.stopTravel()
            bird.figure.stopWaddle()
            bird.spot.x += gone
            if bird.isSkating {
                bird.isSkating = false
                bird.figure.stopSkating()
            }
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
        home?.figure.tidy(at: now)

        for id in order {
            guard var bird = birds[id], !bird.isCovered else { continue }
            if bird.isIndoors {
                // Indoors until the morning, or until the blizzard is over: then out they come,
                // each in its own time.
                if !isAway, !Igloo.isShelterTime(isNight: isNight, snowfall: snowfall),
                   Double.random(in: 0..<1, using: &generator) < 0.035 {
                    emerge(id, at: now, stayingUp: 0, beside: 0)
                }
                continue
            }
            if case .carried = bird.doing { continue }
            // A click finds it where its layer is set to be, so that keeps up with a walk or a slide.
            if let due = bird.rejoinAt {
                // Not while they are all on their way out: it goes with the rest.
                if now >= due, !isAway { rejoin(id, at: now) }
                continue
            }
            bird.figure.noteTravel(travelled(bird, at: now))
            let shown = shownSpot(bird, at: now)
            let middle = CGPoint(x: shown.x, y: shown.y + (bird.isFlat ? 14 : 28) * bird.size)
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
                    let hop = bird.pendingHop
                    fold(&bird, at: now)
                    birds[id] = bird
                    place(id)
                    if let hop { jump(id, hop, at: now) } else { decide(id, at: now) }
                } else {
                    leaveTracks(&bird, at: now)
                    birds[id] = bird
                }
            case .flapping(let until):
                if now >= until { decide(id, at: now) }
            case .sleeping:
                // The pointer coming close wakes it, and so does the morning, each in its own time.
                if isNear || (!isNight && Double.random(in: 0..<1, using: &generator) < 0.08) {
                    rouse(&bird, at: now)
                    if isNear, !pretending { face(&bird, towards: pointer.x - shown.x) }
                    birds[id] = bird
                }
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
        let blizzard = PenguinColony.isBlizzard(snowfall: snowfall)
        if !blizzard { huddleMiddles.removeAll() }
        if bird.isHuddling, !blizzard {
            bird.isHuddling = false
            bird.figure.setShivering(false)
            birds[id] = bird
        }
        // At night and in a blizzard, one that can walk to the igloo goes indoors.
        if goesHome(id, at: now) { return }
        // A chick's first thought is for the grown penguin it follows.
        if bird.isChick, keepUp(id, at: now) { return }
        // In a blizzard they stand together, and at night they sleep: together, if it is both.
        if blizzard, huddle(id, at: now) { return }
        if isNight, now >= bird.awakeUntil, !bird.isFlat, bird.perch != nil {
            fallAsleep(id, at: now)
            return
        }
        if warmsItself(id, at: now) { return }
        if amuse(id, at: now) { return }

        guard var bird = birds[id] else { return }
        var range = walkingRange(for: bird)
        if bird.isChick, let whole = range, let parent = bird.parent.flatMap({ birds[$0] }), parent.perch == bird.perch {
            // A chick does not wander far from its grown penguin.
            let near = (parent.spot.x - 70)...(parent.spot.x + 70)
            if near.overlaps(whole) { range = whole.clamped(to: near) }
        }
        let act = PenguinMind.next(at: bird.spot.x, within: range, after: bird.last, using: &generator)
        bird.last = act
        switch act {
        case .stand(let seconds):
            bird.doing = .standing(until: now + CFTimeInterval(seconds))
        case .walk(let goal, let pace):
            startWalk(&bird, to: goal, pace: pace, at: now)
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
        for (id, other) in birds where id != bird.id && other.perch == owner && !other.isCovered && !other.isIndoors {
            // Another penguin takes up where it is, and where it is going.
            let from = other.spot.x
            var to = from + travelled(other, at: now)
            if case .walking(let distance, _, _) = other.doing { to = from + distance }
            inTheWay.append((min(from, to) - Self.halfWidth)...(max(from, to) + Self.halfWidth))
        }
        return PenguinGround.range(at: bird.spot.x, on: surface, halfWidth: Self.halfWidth, obstacles: inTheWay)
    }

    /// Sets a penguin walking to `goal` along its edge.
    private func startWalk(_ bird: inout Bird, to goal: CGFloat, pace: CGFloat, at now: CFTimeInterval) {
        let distance = goal - bird.spot.x
        let duration = CFTimeInterval(abs(distance) / max(pace, 1))
        bird.facing = distance < 0 ? -1 : 1
        bird.figure.setFacing(bird.facing, animated: true)
        bird.figure.travel(by: distance, over: duration)
        bird.figure.startWaddle(for: duration)
        bird.printedTo = 0
        bird.doing = .walking(distance: distance, pace: pace, began: now)
    }

    /// Leaves the marks of its feet along as much of its walk as it has done since the last were left.
    private func leaveTracks(_ bird: inout Bird, at now: CFTimeInterval) {
        guard case .walking = bird.doing, let owner = bird.perch, snowfall > 0, !bird.isCovered,
              onTracks != nil else { return }
        let gone = travelled(bird, at: now)
        let marks = PenguinColony.footprints(
            from: bird.spot.x + bird.printedTo, to: bird.spot.x + gone, stride: 9 * bird.size
        )
        guard let furthest = gone < 0 ? marks.min() : marks.max() else { return }
        // A hair past the last one, so that it is not left again.
        bird.printedTo = furthest - bird.spot.x + (gone < 0 ? -0.01 : 0.01)
        onTracks?(Tracks(owner: owner, spots: marks, y: bird.spot.y, small: bird.isChick))
    }

    // MARK: - The colony

    /// Developer aid (SNOWDRIFT_DEBUG=1): says what the colony gets up to as it happens.
    private static let narrates = ProcessInfo.processInfo.environment["SNOWDRIFT_DEBUG"] == "1"

    private func narrate(_ id: String, _ what: @autoclosure () -> String) {
        guard Self.narrates else { return }
        let name = birds[id]?.isChick == true ? "chick" : "penguin"
        FileHandle.standardError.write(Data("\(name) \(id.prefix(6)): \(what())\n".utf8))
    }

    /// Whatever has just happened to it, it is not asleep or huddled any more, and it stays up for a while.
    private func endSleep(_ bird: inout Bird, at now: CFTimeInterval) {
        if bird.isHuddling {
            bird.isHuddling = false
            bird.figure.setShivering(false)
        }
        guard case .sleeping = bird.doing else { return }
        bird.figure.wakeUp()
        bird.awakeUntil = now + .random(in: 20...45, using: &generator)
        bird.doing = .standing(until: now)
    }

    /// Wakes a sleeping penguin, which blinks about for a moment before it does anything else.
    private func rouse(_ bird: inout Bird, at now: CFTimeInterval) {
        endSleep(&bird, at: now)
        bird.doing = .standing(until: now + .random(in: 0.8...1.6, using: &generator))
    }

    private func fallAsleep(_ id: String, at now: CFTimeInterval) {
        guard var bird = birds[id] else { return }
        bird.figure.setShivering(false)
        bird.figure.sleep(facing: bird.facing)
        bird.doing = .sleeping
        birds[id] = bird
        narrate(id, "falls asleep at \(Int(bird.spot.x))")
    }

    /// What stands in a penguin's way on an edge apart from other penguins.
    private func fences(on owner: Surface.Owner) -> [ClosedRange<CGFloat>] {
        (obstacles?() ?? []).filter { $0.owner == owner }.map(\.stretch)
    }

    /// In a blizzard the penguins on an edge stand together in a row, shoulder to shoulder.
    /// - Returns: Whether that settled what this one does next.
    private func huddle(_ id: String, at now: CFTimeInterval) -> Bool {
        guard var bird = birds[id], let owner = bird.perch, !bird.isFlat, !bird.isCovered,
              ledges[owner] == nil, followed[owner] == nil,
              let surface = edge(of: owner, under: bird.spot) else { return false }
        // Those on the same edge that are on their feet.
        let mates = order.filter { other in
            guard let mate = birds[other], mate.perch == owner, !mate.isCovered, !mate.isFlat, !mate.isIndoors else {
                return false
            }
            switch mate.doing {
            case .carried, .falling, .sliding, .lying: return false
            default: return true
            }
        }
        guard mates.count > 1, let mine = mates.firstIndex(of: id) else {
            huddleMiddles[owner] = nil
            return false
        }
        let range = PenguinGround.range(
            at: bird.spot.x, on: surface, halfWidth: Self.halfWidth, obstacles: fences(on: owner)
        )
        let spots = mates.map { other -> CGFloat in
            guard let mate = birds[other] else { return 0 }
            if case .walking(let distance, _, _) = mate.doing { return mate.spot.x + distance }
            return mate.spot.x
        }
        // The huddle forms about the middle of where they were, and stays there.
        let middle: CGFloat
        if let kept = huddleMiddles[owner] {
            middle = surface.originX + kept
        } else {
            middle = spots.reduce(0, +) / CGFloat(spots.count)
            huddleMiddles[owner] = middle - surface.originX
        }
        let places = PenguinColony.huddle(spots, about: middle, within: range)
        if abs(places[mine] - bird.spot.x) > 6 {
            startWalk(&bird, to: places[mine], pace: .random(in: 30...40, using: &generator), at: now)
            bird.last = .walk(to: places[mine], pace: 34)
            birds[id] = bird
            narrate(id, "walks from \(Int(bird.spot.x)) to its place in the huddle at \(Int(places[mine])) of \(places.map { Int($0) })")
            return true
        }
        // In its place: it turns its back to the outside and shivers.
        face(&bird, towards: places.reduce(0, +) / CGFloat(places.count) - bird.spot.x)
        if !bird.isHuddling {
            bird.isHuddling = true
            bird.figure.setShivering(true)
        }
        birds[id] = bird
        // At night it sleeps there, which is for whoever called this to see to.
        if isNight, now >= bird.awakeUntil { return false }
        bird.doing = .standing(until: now + .random(in: 2.5...5, using: &generator))
        bird.last = .stand(seconds: 3)
        birds[id] = bird
        return true
    }

    /// A penguin on the edge a fire is burning on goes and stands by it, on its own side of it,
    /// clear of the others that are there already. Not every time it is asked: it still goes
    /// off about its own business now and then.
    /// - Returns: Whether that settled what it does next.
    private func warmsItself(_ id: String, at now: CFTimeInterval) -> Bool {
        guard let fire, var bird = birds[id], bird.perch == fire.owner, !bird.isFlat, !bird.isCovered, !bird.isChick,
              let range = walkingRange(for: bird) else { return false }
        guard Double.random(in: 0..<1, using: &generator) < 0.7 else { return false }
        let side: CGFloat = bird.spot.x < fire.x ? -1 : 1
        let others = birds.values.filter { $0.id != id && $0.perch == fire.owner && !$0.isIndoors }.map { other -> CGFloat in
            if case .walking(let distance, _, _) = other.doing { return other.spot.x + distance }
            return other.spot.x
        }
        for row in 0..<4 {
            let seat = fire.x + side * abs(Heat.seat(row * 2))
            // Somewhere it can walk to: not where the fox is lying, nor past the end of the edge.
            guard range.contains(seat) else { continue }
            if others.contains(where: { abs($0 - seat) < 24 }) { continue }
            if abs(bird.spot.x - seat) > 5 {
                narrate(id, "goes to the fire, to \(Int(seat))")
                bird.last = .walk(to: seat, pace: 34)
                startWalk(&bird, to: seat, pace: 34, at: now)
            } else {
                // There already: it faces the fire and warms itself, with a flap now and then.
                let facing: CGFloat = -side
                if bird.facing != facing {
                    bird.facing = facing
                    bird.figure.setFacing(facing, animated: true)
                }
                if Double.random(in: 0..<1, using: &generator) < 0.25 {
                    bird.figure.flap(for: 1.2)
                    bird.last = .flap(seconds: 1.2)
                    bird.doing = .flapping(until: now + 1.4)
                } else {
                    bird.last = .stand(seconds: 6)
                    bird.doing = .standing(until: now + .random(in: 5...11, using: &generator))
                }
            }
            birds[id] = bird
            return true
        }
        return false
    }

    /// Now and then a penguin does something for the fun of it: a slide on its belly through
    /// the snow, or a jump across to the next window.
    /// - Returns: Whether it did.
    private func amuse(_ id: String, at now: CFTimeInterval) -> Bool {
        guard let bird = birds[id], let owner = bird.perch, !bird.isFlat, !bird.isCovered,
              !PenguinColony.isBlizzard(snowfall: snowfall) else { return false }
        // Not straight after a walk or a slide: it gets its breath back first.
        if case .walk = bird.last { return false }
        if owner == .ground, !rinks.isEmpty, let range = walkingRange(for: bird), skate(id, within: range, at: now) {
            return true
        }
        let roll = Double.random(in: 0..<1, using: &generator)
        guard roll < Self.slideChance + Self.hopChance, let range = walkingRange(for: bird),
              let surface = edge(of: owner, under: bird.spot) else { return false }

        if roll < Self.slideChance {
            guard snowfall > 0 else { return false }
            let left = bird.spot.x - range.lowerBound
            let right = range.upperBound - bird.spot.x
            guard let speed = PenguinColony.slideSpeed(room: max(left, right), friction: Self.slideFriction) else {
                return false
            }
            birds[id]?.last = .walk(to: bird.spot.x, pace: speed)
            narrate(id, "slides for fun from \(Int(bird.spot.x)) at \(Int(right >= left ? speed : -speed))")
            toboggan(id, at: right >= left ? speed : -speed)
            return true
        }

        // A chick jumps only to go after its grown penguin.
        guard !bird.isChick else { return false }
        let hops = jumps(for: bird, from: surface, within: range)
        // A long way down is a rare treat, and only for one that has been where it is a good
        // while: there is no jumping back up.
        let easy = hops.filter { $0.impactSpeed <= Self.floppingSpeed }
        let steep = hops.filter { $0.impactSpeed > Self.floppingSpeed }
        let restless = now - bird.perchedAt > 240 && Double.random(in: 0..<1, using: &generator) < 0.25
        guard let hop = (restless && !steep.isEmpty ? steep : easy).randomElement(using: &generator) else {
            return false
        }
        setOff(id, for: hop, at: now)
        return true
    }

    /// A penguin on the ground with a rink in reach makes for the ice, and once on it pushes
    /// off and glides across on its feet, leaning into it, to turn about at the far side.
    /// - Parameter certain: Developer aid: it does so now, whatever its mood.
    /// - Returns: Whether it set off, for the ice or across it.
    private func skate(_ id: String, within range: ClosedRange<CGFloat>, at now: CFTimeInterval, certain: Bool = false) -> Bool {
        guard var bird = birds[id], bird.perch == .ground, !bird.isFlat else { return false }
        let x = bird.spot.x
        let inset = Self.halfWidth * 0.6
        // The nearest ice it can get to and have room on.
        let reachable = rinks.compactMap { rink -> ClosedRange<CGFloat>? in
            guard abs(rink.y - bird.spot.y) < 3 else { return nil }
            let lower = max(rink.stretch.lowerBound + inset, range.lowerBound)
            let upper = min(rink.stretch.upperBound - inset, range.upperBound)
            return upper - lower >= 24 ? lower...upper : nil
        }
        guard let ice = reachable.min(by: { distance(from: x, to: $0) < distance(from: x, to: $1) }) else { return false }

        if x < ice.lowerBound - 2 || x > ice.upperBound + 2 {
            // Not on it yet: it walks to the near side, and gets its breath before it pushes off.
            guard certain || Double.random(in: 0..<1, using: &generator) < Self.rinkChance else { return false }
            let goal = x < ice.lowerBound ? ice.lowerBound + 3 : ice.upperBound - 3
            bird.last = .walk(to: goal, pace: 34)
            startWalk(&bird, to: goal, pace: 34, at: now)
            birds[id] = bird
            narrate(id, "makes for the ice at \(Int(goal))")
            return true
        }
        guard certain || Double.random(in: 0..<1, using: &generator) < Self.skateChance else { return false }
        // Across to whichever side is further off.
        let goal = x - ice.lowerBound > ice.upperBound - x ? ice.lowerBound : ice.upperBound
        let run = goal - x
        guard abs(run) >= 18 else { return false }
        bird.facing = run < 0 ? -1 : 1
        bird.figure.setFacing(bird.facing, animated: true)
        // Pushed off just hard enough to come to a stop at the far side.
        let speed = (2 * Self.iceFriction * abs(run)).squareRoot()
        let slide = PenguinSlide(
            from: 0, velocity: run < 0 ? -speed : speed, friction: Self.iceFriction,
            within: min(run, 0)...max(run, 0)
        )
        bird.isSkating = true
        bird.last = .stand(seconds: 0)
        bird.doing = .sliding(slide, began: now)
        bird.figure.startSkating()
        if slide.duration > 0.02 {
            bird.figure.travel(by: slide.to, over: CFTimeInterval(slide.duration), startSlope: slide.startRatio)
        }
        birds[id] = bird
        setAlarm(id, after: CFTimeInterval(slide.duration)) { [weak self] in self?.slideEnded(id) }
        narrate(id, "skates from \(Int(x)) to \(Int(goal)) at \(Int(speed))")
        return true
    }

    private func distance(from x: CGFloat, to stretch: ClosedRange<CGFloat>) -> CGFloat {
        x < stretch.lowerBound ? stretch.lowerBound - x : max(x - stretch.upperBound, 0)
    }

    /// Developer aid: the first grown penguin on the ground makes for the ice, or pushes off across it.
    func debugSkateFirst() -> String {
        let now = CACurrentMediaTime()
        guard !rinks.isEmpty else { return "no ice that will carry a penguin" }
        for id in order {
            guard let bird = birds[id], !bird.isChick, bird.perch == .ground, let range = walkingRange(for: bird) else { continue }
            if case .sliding = bird.doing { return "already on its way" }
            return skate(id, within: range, at: now, certain: true)
                ? "off it goes, from \(Int(bird.spot.x))" : "no ice it can get to from \(Int(bird.spot.x))"
        }
        return "no grown penguin standing on the ground"
    }

    /// The jumps a penguin could make from where it is to somewhere on the screen that nobody
    /// is standing.
    private func jumps(for bird: Bird, from surface: Surface, within range: ClosedRange<CGFloat>) -> [PenguinHop] {
        let area = screenFrame(for: bird.spot)
        let walls = (area.minX + Self.halfWidth + 4)...max(area.maxX - Self.halfWidth - 4, area.minX + Self.halfWidth + 4)
        return PenguinHopPlanner.hops(
            from: surface, within: range, surfaces: surfaces, floor: area.minY, gravity: Self.gravity
        ).filter { hop in
            guard walls.contains(hop.landing.x) else { return false }
            // A chick may land right beside the grown penguin it is going after.
            return !birds.values.contains {
                $0.id != bird.id && $0.id != bird.parent && $0.perch == hop.onto
                    && abs($0.spot.x - hop.landing.x) < 34
            }
        }
    }

    /// Sends a penguin to the end of its edge to make a jump, or straight into it if it is there already.
    private func setOff(_ id: String, for hop: PenguinHop, at now: CFTimeInterval) {
        guard var bird = birds[id] else { return }
        if abs(hop.takeoff.x - bird.spot.x) < 3 {
            jump(id, hop, at: now)
            return
        }
        narrate(id, "sets off from \(Int(bird.spot.x)) to jump from \(Int(hop.takeoff.x)) to \(Int(hop.landing.x)),\(Int(hop.landing.y))")
        startWalk(&bird, to: hop.takeoff.x, pace: .random(in: 34...44, using: &generator), at: now)
        bird.pendingHop = hop
        bird.last = .walk(to: hop.takeoff.x, pace: 38)
        birds[id] = bird
    }

    /// Jumps, if the jump it set out to make is still there to be made.
    private func jump(_ id: String, _ hop: PenguinHop, at now: CFTimeInterval) {
        guard var bird = birds[id] else { return }
        let area = screenFrame(for: bird.spot)
        guard let owner = bird.perch, ledges[owner] == nil, followed[owner] == nil,
              let target = surfaces.first(where: { $0.owner == hop.onto && Perching.isExposed(hop.landing.x, on: $0) }),
              let fresh = PenguinHopPlanner.hop(
                  from: bird.spot, to: hop.landing.x, on: target, surfaces: surfaces,
                  floor: area.minY, gravity: Self.gravity
              ) else {
            // The windows have moved since it made up its mind.
            bird.doing = .standing(until: now + 1)
            birds[id] = bird
            narrate(id, "thinks better of jumping to \(Int(hop.landing.x)),\(Int(hop.landing.y))")
            return
        }
        narrate(id, "jumps from \(Int(bird.spot.x)),\(Int(bird.spot.y)) to \(Int(fresh.landing.x)),\(Int(fresh.landing.y)), landing at \(Int(fresh.impactSpeed))")
        let heading: CGFloat = fresh.velocity.dx < 0 ? -1 : 1
        if bird.facing != heading {
            bird.facing = heading
            bird.figure.setFacing(heading, animated: false)
        }
        birds[id] = bird
        fall(id, velocity: fresh.velocity, aimed: true)
    }

    /// A chick keeps close to the grown penguin it follows: after it along an edge, across to
    /// another by a jump if there is one to make, and if there is not, it turns up beside it
    /// all the same a few seconds later.
    /// - Returns: Whether that settled what it does next.
    private func keepUp(_ id: String, at now: CFTimeInterval) -> Bool {
        guard var chick = birds[id], let parent = chick.parent.flatMap({ birds[$0] }),
              let own = chick.perch, !chick.isFlat, !chick.isCovered else { return false }
        // Its grown penguin has gone indoors where it could not follow: it looks after itself.
        if parent.isIndoors { return false }
        var settled = parent.perch != nil && !parent.isCovered
        switch parent.doing {
        case .carried, .falling, .sliding: settled = false
        default: break
        }

        if settled, parent.perch == own, let surface = edge(of: own, under: chick.spot) {
            chick.apartSince = nil
            birds[id] = chick
            // In a blizzard its place is in the huddle with the rest of them.
            if PenguinColony.isBlizzard(snowfall: snowfall) { return false }
            // Where the grown one is, or is going.
            var parentX = parent.spot.x
            if case .walking(let distance, _, _) = parent.doing { parentX += distance }
            let range = PenguinGround.range(
                at: chick.spot.x, on: surface, halfWidth: Self.halfWidth * chick.size, obstacles: fences(on: own)
            )
            if ledges[own] == nil, followed[own] == nil,
               let goal = PenguinColony.chickGoal(
                   chick: chick.spot.x, parent: parentX, facing: parent.facing, within: range
               ), abs(goal - chick.spot.x) > 4 {
                startWalk(&chick, to: goal, pace: .random(in: 40...54, using: &generator), at: now)
                chick.last = .stand(seconds: 0)
                birds[id] = chick
                return true
            }
            // Close by. It sleeps when the grown one does, and otherwise does as it pleases.
            if case .sleeping = parent.doing, now >= chick.awakeUntil {
                fallAsleep(id, at: now)
                return true
            }
            return false
        }

        if chick.apartSince == nil { chick.apartSince = now }
        let apart = now - (chick.apartSince ?? now)
        if settled, let target = parent.perch, apart > 1.2 {
            if let surface = edge(of: own, under: chick.spot), let range = walkingRange(for: chick) {
                let across = jumps(for: chick, from: surface, within: range).filter { $0.onto == target }
                if let hop = across.min(by: { abs($0.landing.x - parent.spot.x) < abs($1.landing.x - parent.spot.x) }) {
                    birds[id] = chick
                    setOff(id, for: hop, at: now)
                    return true
                }
            }
            if apart > 5 {
                // No way across. Off it goes, and it turns up beside the grown one a moment later.
                narrate(id, "cannot reach its grown penguin, and goes round")
                chick.figure.leave(after: 0)
                chick.rejoinAt = now + 0.5
                chick.doing = .standing(until: now + 5)
                birds[id] = chick
                return true
            }
        }
        // Left behind, it hops about and calls, and looks again in a moment.
        chick.figure.hop(height: 7)
        chick.figure.flap(for: 0.5)
        chick.doing = .flapping(until: now + .random(in: 0.7...1.3, using: &generator))
        birds[id] = chick
        return true
    }

    /// A chick that could not reach its grown penguin turns up beside it.
    private func rejoin(_ id: String, at now: CFTimeInterval) {
        guard var chick = birds[id] else { return }
        chick.rejoinAt = nil
        chick.figure.cancelLeaving()
        chick.figure.appear()
        chick.doing = .standing(until: now + .random(in: 0.6...1.4, using: &generator))
        guard let parent = chick.parent.flatMap({ birds[$0] }), let owner = parent.perch, !parent.isCovered,
              !parent.isIndoors, let surface = edge(of: owner, under: parent.spot) else {
            // The grown one has gone off again meanwhile. It is back where it was, and tries again.
            birds[id] = chick
            return
        }
        let parentX = parent.spot.x + travelled(parent, at: now)
        var x = parentX - parent.facing * 30
        if let range = PenguinGround.range(at: parentX, on: surface, halfWidth: Self.halfWidth * chick.size) {
            x = min(max(x, range.lowerBound), range.upperBound)
        }
        chick.spot = CGPoint(x: x, y: surface.y)
        chick.apartSince = nil
        perch(&chick, on: surface)
        birds[id] = chick
        place(id)
        scheduleSave()
    }

    /// Developer aid: the first grown penguin makes for the nearest jump it could make from where it is.
    func debugHopFirst() -> String {
        let now = CACurrentMediaTime()
        guard let id = order.first(where: { birds[$0]?.isChick == false }), let bird = birds[id],
              let owner = bird.perch, let surface = edge(of: owner, under: bird.spot),
              let range = walkingRange(for: bird) else { return "no penguin standing anywhere" }
        let hops = jumps(for: bird, from: surface, within: range)
        guard let hop = hops.min(by: { abs($0.takeoff.x - bird.spot.x) < abs($1.takeoff.x - bird.spot.x) }) else {
            return "nowhere to jump to from \(Int(range.lowerBound))...\(Int(range.upperBound))"
        }
        setOff(id, for: hop, at: now)
        return "from \(Int(hop.takeoff.x)) to \(Int(hop.landing.x)),\(Int(hop.landing.y)), "
            + "landing at \(Int(hop.impactSpeed)) points a second, \(hops.count) to choose from"
    }

    /// Developer aid: the first grown penguin slides on its belly for the fun of it.
    func debugSlideFirst() -> String {
        guard let id = order.first(where: { birds[$0]?.isChick == false }), let bird = birds[id],
              bird.perch != nil, !bird.isFlat, let range = walkingRange(for: bird) else {
            return "no penguin standing anywhere"
        }
        let left = bird.spot.x - range.lowerBound
        let right = range.upperBound - bird.spot.x
        guard let speed = PenguinColony.slideSpeed(room: max(left, right), friction: Self.slideFriction) else {
            return "not room enough: \(Int(max(left, right))) points"
        }
        toboggan(id, at: right >= left ? speed : -speed)
        return "at \(Int(speed)) points a second with \(Int(max(left, right))) points of room"
    }

    /// A jump and a flap, at something that gave it a start.
    private func startle(_ id: String, at now: CFTimeInterval) {
        guard var bird = birds[id], now - bird.startledAt > 0.55, !bird.isCovered, !bird.isIndoors else { return }
        switch bird.doing {
        case .standing, .flapping, .walking, .sleeping:
            endSleep(&bird, at: now)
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
        endSleep(&bird, at: now)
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
        if bird.isSkating {
            // The far side of the rink: it straightens up and turns about, ready to go back.
            bird.isSkating = false
            bird.figure.stopSkating()
            bird.facing = -bird.facing
            bird.figure.setFacing(bird.facing, animated: true)
            bird.doing = .standing(until: now + .random(in: 0.5...1.6))
            steady(&bird)
            birds[id] = bird
            place(id)
            scheduleSave()
            return
        }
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
    /// - Parameters:
    ///   - velocity: What it is doing as it is let go, in points per second with y pointing up.
    ///   - aimed: A jump worked out to land on a particular spot. It is left exactly as it is;
    ///     anything else is slowed as much as it takes to keep it on the screen.
    private func fall(_ id: String, velocity: CGVector, aimed: Bool = false) {
        guard var bird = birds[id] else { return }
        let now = CACurrentMediaTime()
        endSleep(&bird, at: now)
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
        let thrown = aimed
            ? velocity
            : PenguinFall.confined(velocity, from: start, within: walls, floor: area.minY, gravity: Self.gravity)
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
            guard let bird = birds[id], !bird.isCovered, !bird.isIndoors else { return false }
            return bodyFrame(of: bird, at: now).contains(point)
        }
    }

    private func bodyFrame(of bird: Bird, at now: CFTimeInterval) -> CGRect {
        let feet = shownSpot(bird, at: now)
        let size = bird.size
        if bird.isFlat { return CGRect(x: feet.x - 36 * size, y: feet.y - 2, width: 72 * size, height: 36 * size) }
        return CGRect(x: feet.x - 22 * size, y: feet.y - 2, width: 44 * size, height: 62 * size)
    }

    private func grab(_ id: String, pointer: CGPoint) {
        guard var bird = birds[id] else { return }
        let now = CACurrentMediaTime()
        let shown = shownSpot(bird, at: now)
        bird.alarm?.invalidate()
        bird.alarm = nil
        endSleep(&bird, at: now)
        bird.pendingHop = nil
        bird.rejoinAt = nil
        bird.figure.cancelLeaving()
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
        guard id != Self.iglooID else {
            knockOnIgloo()
            return
        }
        guard var bird = birds[id] else { return }
        let now = CACurrentMediaTime()
        switch bird.doing {
        case .lying:
            getUp(id, at: now)
        case .standing, .flapping, .walking, .sleeping:
            endSleep(&bird, at: now)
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

    // MARK: - The igloo

    /// Whether there is an igloo, standing or melted away for the time being.
    var hasIgloo: Bool { settings.igloo != nil }

    /// Whether one can be built just now: there is none, and there are penguins out to build it for.
    var canBuildIgloo: Bool { areOut && !isAway && !birds.isEmpty && settings.igloo == nil }

    /// Whether the igloo should be on screen: there is one, and it is cold enough for it.
    private var wantsHome: Bool { areOut && settings.igloo != nil }

    /// The stretch of the bottom of the screen the igloo stands on, for whatever else might be
    /// put there. In AppKit screen coordinates.
    var iglooFootprint: (owner: Surface.Owner, stretch: ClosedRange<CGFloat>)? {
        guard let home, let owner = home.owner else { return nil }
        return (owner, (home.spot.x - Igloo.width / 2)...(home.spot.x + Igloo.width / 2))
    }

    /// An igloo goes up at the bottom of the screen, block by block, out of the snow lying there.
    /// - Parameter wanted: Near where, in AppKit screen coordinates; `nil` for near the penguins.
    /// - Returns: False if there is one already, no penguin is out, or there is no room for it.
    @discardableResult
    func buildIgloo(near wanted: CGPoint? = nil) -> Bool {
        guard canBuildIgloo else { return false }
        let now = CACurrentMediaTime()
        let grown = order.compactMap { birds[$0] }.first { !$0.isChick } ?? order.compactMap { birds[$0] }.first
        guard let start = wanted ?? grown.map({ shownSpot($0, at: now) }) ?? startingSpot() else { return false }
        let frame = screenFrame(for: start)
        // On the Dock or on the ground, whichever has room nearest to where it is wanted.
        let fences = obstacles?() ?? []
        var best: (x: CGFloat, surface: Surface)?
        for surface in surfaces where surface.owner == .dock || surface.owner == .ground {
            guard surface.y >= frame.minY - 1, surface.y < frame.maxY,
                  surface.originX < frame.maxX, surface.originX + surface.width > frame.minX else { continue }
            let taken = fences.filter { $0.owner == surface.owner }.map(\.stretch)
            guard let x = Igloo.site(near: start.x, on: surface, avoiding: taken) else { continue }
            if best.map({ abs(x - start.x) < abs($0.x - start.x) }) ?? true { best = (x, surface) }
        }
        guard let best else { return false }
        settings.igloo = CGPoint(x: best.x, y: best.surface.y)
        sync()
        guard let home else { return false }
        home.figure.build(at: now)
        // The snow lying there is what it is made of.
        onGather?(
            best.surface.owner, (best.x - Igloo.room / 2 - 12)...(best.x + Igloo.room / 2 + 12),
            CGPoint(x: best.x, y: best.surface.y)
        )
        let figure = home.figure
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(Igloo.buildTime) + 0.3) {
            figure.tidy(at: CACurrentMediaTime())
        }
        if Self.narrates {
            FileHandle.standardError.write(Data("igloo: going up at \(Int(best.x)) on \(best.surface.owner)\n".utf8))
        }
        return true
    }

    /// The igloo is taken down. Whoever was in it is out in the open again.
    func removeIgloo() {
        guard settings.igloo != nil else { return }
        sendEveryoneOut(at: CACurrentMediaTime(), stayingUp: 0)
        home?.figure.takeDown()
        home = nil
        settings.igloo = nil
        sync()
    }

    /// Somebody knocked on the igloo: it shakes, and everybody in it comes out to see who it was.
    func knockOnIgloo() {
        guard let home, !home.figure.isMelted else { return }
        let now = CACurrentMediaTime()
        home.figure.knock()
        onKick?(SnowmanStage.Kick(
            owner: home.owner ?? .ground,
            stretch: (home.spot.x - Igloo.width / 2 - 8)...(home.spot.x + Igloo.width / 2 + 8),
            point: home.spot, share: 0.2, speed: 90
        ))
        // They stay up a while before they think of going back in.
        sendEveryoneOut(at: now, stayingUp: .random(in: 22...36, using: &generator))
    }

    /// Makes the igloo on screen match the settings: there while one is wanted, gone when not.
    private func syncHome() {
        guard wantsHome, let saved = settings.igloo else {
            if let home {
                for id in order where birds[id]?.isIndoors == true {
                    birds[id]?.isIndoors = false
                    birds[id]?.figure.comeOutdoors()
                }
                home.figure.carrier.removeFromSuperlayer()
                self.home = nil
            }
            return
        }
        if home == nil {
            home = Home(figure: IglooFigure(), spot: saved)
            if isAway { home?.figure.setMelted(true, animated: false) }
        }
        seatHome()
    }

    /// Stands the igloo on whatever is at the bottom of its screen where it is: the Dock if the
    /// Dock is under it, and the ground if not. With neither to be seen there, it is out of sight.
    private func seatHome() {
        guard var home else { return }
        let frame = screenFrame(for: home.spot)
        let half = Igloo.width / 2 - 6
        let under = surfaces
            .filter { surface in
                (surface.owner == .dock || surface.owner == .ground)
                    && surface.y >= frame.minY - 1 && surface.y < frame.maxY
                    && Perching.isExposed(home.spot.x - half, on: surface) && Perching.isExposed(home.spot.x + half, on: surface)
            }
            .max { $0.y < $1.y }
        let moved = under.map { abs($0.y - home.spot.y) > 0.5 || $0.owner != home.owner } ?? false
        if let under {
            home.spot.y = under.y
            home.owner = under.owner
        }
        // With no edges read yet there is nothing to go by: it stays as it was.
        home.isCovered = under == nil && !surfaces.isEmpty
        self.home = home
        placeHome()
        guard moved, let under else { return }
        // Whoever is indoors goes where the igloo goes.
        for id in order {
            guard var bird = birds[id], bird.isIndoors else { continue }
            bird.spot = home.spot
            perch(&bird, on: under)
            birds[id] = bird
            place(id)
        }
        if settings.igloo != home.spot { settings.igloo = home.spot }
    }

    /// Puts the igloo's layers where it is: in the window of its screen, behind the penguins.
    private func placeHome() {
        guard var home else { return }
        let screen = screenID(for: home.spot)
        CALayer.withoutAnimation {
            if home.screen != screen || home.figure.carrier.superlayer == nil {
                home.figure.carrier.removeFromSuperlayer()
                if let screen, let board = boards[screen] { board.view.layer?.insertSublayer(home.figure.carrier, at: 0) }
                home.screen = screen
            }
            if let screen, let board = boards[screen] {
                home.figure.carrier.position = CGPoint(
                    x: (home.spot.x - board.frame.minX).rounded(), y: (home.spot.y - board.frame.minY).rounded()
                )
            }
            home.figure.carrier.isHidden = home.isCovered
        }
        self.home = home
    }

    /// Whether a spot on the screen is on the igloo.
    private func iglooHit(at point: CGPoint) -> String? {
        guard let home, !home.isCovered, !home.figure.isMelted, !isAway else { return nil }
        let height = point.y - home.spot.y
        guard height >= -2, height <= Igloo.height,
              abs(point.x - home.spot.x) <= Igloo.halfWidth(at: max(height, 0)) + 2 else { return nil }
        return Self.iglooID
    }

    /// The lamp in the igloo is lit after dark while somebody is at home.
    private func updateLamp() {
        home?.figure.setLit(isNight && birds.values.contains { $0.isIndoors })
    }

    /// At night and in a blizzard a penguin that can walk to the igloo goes indoors: it makes for
    /// the door, and in it goes.
    /// - Returns: Whether that settled what it does next.
    private func goesHome(_ id: String, at now: CFTimeInterval) -> Bool {
        guard let home, let owner = home.owner, !home.isCovered, !home.figure.isMelted, !isAway,
              !home.figure.isBuilding(at: now), Igloo.isShelterTime(isNight: isNight, snowfall: snowfall),
              var bird = birds[id], !bird.isFlat, bird.perch == owner, now >= bird.awakeUntil,
              abs(bird.spot.y - home.spot.y) < 1.5, ledges[owner] == nil, followed[owner] == nil,
              let surface = edge(of: owner, under: bird.spot) else { return false }
        // Nothing but other penguins between it and the door: they are all going the same way.
        let door = home.spot.x
        guard let range = PenguinGround.range(
            at: bird.spot.x, on: surface, halfWidth: Self.halfWidth * bird.size, obstacles: fences(on: owner)
        ), door >= range.lowerBound - 2, door <= range.upperBound + 2 else { return false }

        if abs(bird.spot.x - door) <= 5 {
            enter(id, at: now)
            return true
        }
        if bird.isHuddling {
            bird.isHuddling = false
            bird.figure.setShivering(false)
        }
        startWalk(&bird, to: door, pace: .random(in: 44...58, using: &generator), at: now)
        bird.last = nil
        birds[id] = bird
        narrate(id, "makes for the igloo from \(Int(bird.spot.x))")
        return true
    }

    /// In at the door.
    private func enter(_ id: String, at now: CFTimeInterval) {
        guard var bird = birds[id], let home else { return }
        if bird.isHuddling {
            bird.isHuddling = false
            bird.figure.setShivering(false)
        }
        // What lay on its head is knocked off on the way in.
        shedCap(&bird, at: now, regrow: false)
        bird.figure.setFacing(bird.facing, animated: false)
        bird.figure.goIndoors()
        bird.spot.x = home.spot.x
        bird.isIndoors = true
        bird.doing = .standing(until: .greatestFiniteMagnitude)
        birds[id] = bird
        place(id)
        updateLamp()
        scheduleSave()
        narrate(id, "goes into the igloo")
    }

    /// Out at the door again.
    /// - Parameters:
    ///   - seconds: How long it stays up before it thinks of going back in.
    ///   - beside: How far to one side of the door it comes out, so that several at once do not
    ///     stand on top of one another.
    private func emerge(_ id: String, at now: CFTimeInterval, stayingUp seconds: CFTimeInterval, beside: CGFloat) {
        guard var bird = birds[id], bird.isIndoors else { return }
        bird.isIndoors = false
        if let home, let owner = home.owner, let surface = edge(of: owner, under: home.spot) {
            var x = home.spot.x + beside
            if let range = PenguinGround.range(at: home.spot.x, on: surface, halfWidth: Self.halfWidth * bird.size) {
                x = min(max(x, range.lowerBound), range.upperBound)
            }
            bird.spot = CGPoint(x: x, y: surface.y)
            perch(&bird, on: surface)
        }
        bird.figure.comeOutdoors()
        bird.awakeUntil = max(bird.awakeUntil, now + seconds)
        bird.doing = .standing(until: now + .random(in: 0.5...1.4, using: &generator))
        growCap(&bird, at: now, after: 1)
        birds[id] = bird
        place(id)
        updateLamp()
        narrate(id, "comes out of the igloo")
    }

    /// Everybody who is indoors comes out at once, side by side in front of the door.
    private func sendEveryoneOut(at now: CFTimeInterval, stayingUp seconds: CFTimeInterval) {
        let indoors = order.filter { birds[$0]?.isIndoors == true }
        for (index, id) in indoors.enumerated() {
            let place = CGFloat(index) - CGFloat(indoors.count - 1) / 2
            emerge(id, at: now, stayingUp: seconds, beside: place * 26)
        }
    }

    /// Developer aid: "build", "knock" or "remove", and a word about what came of it.
    func debugIgloo(_ what: String) -> String {
        switch what {
        case "build": return buildIgloo() ? "going up" : "cannot be built just now"
        case "knock":
            knockOnIgloo()
            return "knocked on"
        case "remove":
            removeIgloo()
            return "taken down"
        default: return "?"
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
            guard let bird = birds[id], !bird.isCovered, !bird.isIndoors, now - bird.bowledAt > 0.6 else { continue }
            switch bird.doing {
            case .carried, .falling: continue
            default: break
            }
            let feet = shownSpot(bird, at: now)
            guard PenguinKnock.touches(feet: feet, ball: center, radius: radius, scale: bird.size) else { continue }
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

    // MARK: - A picture of them

    /// Draws the penguins on one screen, and their igloo, as they look at this moment.
    /// - Parameters:
    ///   - context: In points, with its origin at the bottom-left corner of that screen.
    ///   - screenFrame: The screen, in AppKit screen coordinates.
    func draw(in context: CGContext, screenFrame: CGRect) {
        guard let board = boards.values.first(where: { $0.frame == screenFrame }), let layer = board.view.layer else { return }
        CATransaction.flush()
        for child in layer.sublayers ?? [] { LayerPainter.draw(child, in: context) }
    }

    // MARK: - Developer aids

    private func debugIglooLines() -> [String] {
        guard let home else { return settings.igloo == nil ? [] : ["igloo: put away until the penguins are out"] }
        let indoors = birds.values.filter(\.isIndoors).count
        let owner = home.owner.map { "\($0)" } ?? "nothing"
        return [
            "igloo at \(Int(home.spot.x))x\(Int(home.spot.y)) on \(owner), \(indoors) indoors"
                + (home.figure.isLit ? ", lamp lit" : "") + (home.figure.isMelted ? ", melted" : "")
                + (home.isCovered ? ", covered" : "") + (home.figure.isBuilding(at: CACurrentMediaTime()) ? ", going up" : "")
        ]
    }

    /// One line for each penguin: what it is doing, and where.
    func debugLines() -> [String] {
        let now = CACurrentMediaTime()
        var lines = debugIglooLines() + order.compactMap { id -> String? in
            guard let bird = birds[id] else { return nil }
            let spot = shownSpot(bird, at: now)
            let doing: String
            switch bird.doing {
            case .standing: doing = "standing"
            case .walking(let distance, let pace, _): doing = "walking \(Int(distance)) at \(Int(pace))"
            case .flapping: doing = "flapping"
            case .sleeping: doing = "asleep"
            case .sliding(let slide, _):
                doing = (bird.isSkating ? "skating " : "sliding ") + "\(Int(slide.to)) from \(Int(slide.velocity))"
                    + (slide.goesOver && !bird.isSkating ? " over the end" : "")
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
            return "\(bird.isChick ? "chick" : "penguin") \(id.prefix(6)) look \(bird.variant) at \(Int(spot.x.rounded())),\(Int(spot.y.rounded())) "
                + "on \(perch): \(doing), facing \(bird.facing < 0 ? "left" : "right")"
                + (bird.isFlat ? ", on its belly" : "") + (bird.isCovered ? ", covered" : "")
                + (bird.isIndoors ? ", in the igloo" : "")
                + (bird.isHuddling ? ", huddling" : "") + (bird.pendingHop != nil ? ", off to jump" : "")
                + (bird.isChick ? ", follows \(bird.parent?.prefix(6) ?? "nobody")" : "")
                + (snow > 0.005 ? String(format: ", snow on its head %.0f%%", Double(snow * 100)) : "")
        }
        if isAway { lines.append(leaveTimer == nil ? "penguins: away until it is cold again" : "penguins: leaving") }
        if isNight { lines.append("penguins: it is night") }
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
            case .sleeping: doing = "asleep"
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
        let pace: CGFloat = 34
        startWalk(&bird, to: goal, pace: pace, at: now)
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
