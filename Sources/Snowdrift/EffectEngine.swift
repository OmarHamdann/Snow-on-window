import QuartzCore
import SnowCore

/// One weather effect drawn on one screen. Snow is the first; rain, leaves and the rest plug in the same way.
///
/// An engine owns a layer and fills it with whatever it draws. It is told how big the screen is and
/// which surfaces things can land on, and it is woken a few times a second to move things along.
/// Everything is in scene coordinates (origin bottom-left, y up, points).
///
/// Engines do not redraw every frame. They hand the system a path for each moving thing and the
/// system animates it, which is why the app's own processor use stays low.
/// The extra things only winter weather can do. An engine that offers them adopts this as well.
@MainActor
protocol WinterExtras: AnyObject {
    /// Throws a snowball that lands at `point`, in scene coordinates.
    func throwSnowball(at point: CGPoint)

    /// Sends the snowplough along the Dock now. Returns false if there is no Dock to clear or one is already out.
    @discardableResult
    func sendSnowplough() -> Bool

    /// Whether the snowplough comes by itself when the snow on the Dock gets deep.
    var ploughsAutomatically: Bool { get set }

    /// Starts building a snowman on the ground: three snowballs roll in, gathering snow, and stack up.
    /// - Parameters:
    ///   - variant: Which hat and scarf it will wear, passed back when it is finished.
    ///   - x: Where along the bottom of the screen it is wanted, in scene coordinates; `nil` for anywhere.
    ///   - taken: Where snowmen already stand along the bottom, so it is not built on top of one.
    /// - Returns: False if there is no clear stretch of ground to build on.
    @discardableResult
    func buildSnowman(variant: Int, near x: CGFloat?, avoiding taken: [CGFloat]) -> Bool

    /// Takes the snow off a stretch of an edge, as a snowball rolled by hand passes over it.
    /// - Parameter stretch: In scene coordinates along the edge.
    /// - Returns: How much snow was there, in square points.
    func gatherSnow(from owner: Surface.Owner, stretch: ClosedRange<CGFloat>) -> CGFloat

    /// How deep the snow lies on an edge at `x`, in points. Scene coordinates.
    func snowDepth(on owner: Surface.Owner, at x: CGFloat) -> CGFloat

    /// Shows a puff of snow at `point`, where a snowball burst.
    func puff(at point: CGPoint)

    /// A snowball has broken at `point`, and what it was made of flies out as loose snow, which
    /// falls and settles like any other.
    /// - Parameters:
    ///   - velocity: What the ball was doing as it broke, in points per second.
    ///   - onAnEdge: It broke by coming down on something flat, not against something in its way.
    func scatterSnow(ofBallWithRadius radius: CGFloat, at point: CGPoint, velocity: CGVector, onAnEdge: Bool)

    /// The same, for a ball that crumbles where it comes down and leaves no mark: one that has
    /// fallen out of something built of snowballs, and is one of many.
    func crumbleSnow(ofBallWithRadius radius: CGFloat, at point: CGPoint, velocity: CGVector, onAnEdge: Bool)

    /// Something has landed in the snow lying on a stretch of an edge, and knocks a share of it into the air.
    /// - Parameter stretch: In scene coordinates along the edge.
    func kickUpSnow(from owner: Surface.Owner, stretch: ClosedRange<CGFloat>, share: CGFloat, speed: CGFloat)

    /// Melts away the snow that has settled on everything. Snow in the air keeps falling.
    /// - Returns: Whether there was any to clear.
    @discardableResult
    func clearSnow() -> Bool

    /// The pointer has gone from one spot to another, in scene coordinates. Where that took it
    /// through settled snow it leaves its mark: a furrow, with the snow heaped up beside it.
    /// - Returns: How much snow it pressed down, in square points.
    @discardableResult
    func pressSnow(from: CGPoint, to: CGPoint) -> CGFloat

    /// Called when a thrown snowball arrives, with where in scene coordinates, how fast it was
    /// going and how big it was, so that whatever stands there can be knocked by it.
    var onSnowballStrike: ((CGPoint, CGVector, CGFloat) -> Void)? { get set }

    /// Called when a snowman is finished, with where its feet stand in scene coordinates and its variant.
    /// From then on it is a thing of its own on the desktop, not part of the weather.
    var onSnowmanBuilt: ((CGPoint, Int) -> Void)? { get set }
    /// Called once as each squall reaches its height, with how hard it is blowing then, in
    /// points per second: towards +x when positive.
    var onSquall: ((CGFloat) -> Void)? { get set }
}

/// Choices from Settings that only some kinds of weather act on.
struct EffectOptions: Equatable {
    /// Rain: an occasional soft flash of lightning.
    var lightning = true
    /// Leaves and petals are swept aside by the pointer, and fireflies gather where it rests.
    var reactsToPointer = true
    /// The wind blows in squalls: every so often it rises for a few seconds and dies away again.
    /// Fireflies and shooting stars take no notice of wind.
    var gusts = false
    /// Snow: icicles grow under windows that have snow on top, and a heavy fall frosts the
    /// corners of the screen.
    var ice = true
    /// How heavy the weather was chosen to be, from the Intensity setting: 1 is ordinary. Unlike
    /// an effect's own `intensity` it is not turned down while the app is saving power, so what
    /// goes by it, frost, is the same on battery as on mains.
    var strength: Double = 1
    /// It is dark by the clock. Not a choice of the user's: a clear sky goes by it, showing
    /// stars at night and swallows by day.
    var isNight = false
    /// Rain: a paper boat floats on a puddle that is wide enough for one.
    var paperBoats = true
    /// Snow: what the snow is like. Powder blows about, wet snow sticks, and in sleet it is slush.
    var snow = SnowCondition.ordinary
    /// Rain: a duck brings her ducklings to a puddle that is wide enough for them.
    var ducks = true
}

@MainActor
protocol EffectEngine: AnyObject {
    /// Root of everything the effect draws. Its clock is the effect's clock: pausing it freezes the effect.
    var layer: CALayer { get }

    func resize(to size: CGSize)

    /// The surfaces on this screen changed.
    /// - Parameter velocities: Speed of each surface that moved, in points per second.
    func surfacesDidChange(_ surfaces: [Surface], velocities: [Surface.Owner: CGVector])

    /// Brings the effect up to the present: settles what has landed, starts what is new.
    func advance()

    /// A window is being moved right now, and this is where the left end of its top edge is at
    /// this instant, in scene coordinates. Told in every frame of the display while the window
    /// moves, so that what lies on it is drawn on it and not where it was last read to be; `nil`
    /// once it has stopped. Only where things are drawn changes: what happens to them is still
    /// worked out from the readings given to `surfacesDidChange`.
    func follow(_ owner: Surface.Owner, to origin: CGPoint?)

    /// Freezes or resumes everything, exactly where it is.
    func setPaused(_ paused: Bool)

    /// Clears the effect back to an empty sky.
    func reset()

    /// Fills the sky immediately, so the effect does not start from nothing.
    func prewarm()

    /// 1 is the full effect; lower values thin it out to save power.
    var intensity: Double { get set }

    /// The most particles this screen may show: its share of the app-wide allowance.
    var particleLimit: Int { get set }

    /// Which way and how hard the wind blows: -1 is hard to the left, 0 is calm, 1 is hard to the right.
    var wind: Double { get set }

    /// How often the effect needs waking to do its work. Effects whose motion repeats on its own need very little.
    var updatesPerSecond: Int { get }

    /// How smoothly the system is asked to animate, in frames per second.
    var framesPerSecond: Int { get set }

    /// Pixels per point of the screen the effect is on, so edges are drawn sharp.
    var contentsScale: CGFloat { get set }

    var options: EffectOptions { get set }

    /// Where the pointer is on this screen, in scene coordinates, or nil when it is elsewhere.
    /// Told just before each `advance()`. Only its position is passed on; nothing is clicked or read.
    func pointerMoved(to point: CGPoint?)

    /// The weather has changed to `kind`, and this effect is on its way out. From now on it makes
    /// nothing new. What it has already set down it leaves to the new weather, which may keep
    /// it, freeze it or see it off: `Handover` has the rules. Told again if the weather changes
    /// again while this effect is still going.
    func windDown(under kind: EffectKind)

    /// The weather has come back to this kind before the effect had gone, and it carries on.
    func revive()

    /// Whether an effect that is winding down has nothing left to show, and can be let go.
    var isSpent: Bool { get }

    /// The undersides of the windows on this screen changed: where icicles hang. Told just after
    /// `surfacesDidChange`, with the same speeds.
    func eavesDidChange(_ eaves: [Eave], velocities: [Surface.Owner: CGVector])

    /// The height of the strip along the top of the screen that the weather is hidden behind: the menu bar.
    var topInset: CGFloat { get set }

    /// Called when something happens in the weather that is worth remembering having seen.
    var onSighting: ((Sighting) -> Void)? { get set }

    /// What is warm on this screen just now, in scene coordinates: a fire, a lamp. What the
    /// weather has set down near one melts.
    var heat: [HeatSource] { get set }

    /// What the weather has left lying on every edge, for writing down. Nothing, for weather
    /// that leaves nothing lying.
    func keptPiles() -> [KeptPile]

    /// Puts back what was lying when the app was last open, as soon as the edges are known,
    /// with as much again on top as fell while it was closed: `fallen` points deep.
    func restore(_ kept: [KeptPile], fallen: CGFloat)

    /// It went on falling while nobody was looking: everything is this much deeper.
    func addFall(depth: CGFloat)

    /// How deep what lies is at its deepest, in points.
    var deepestSnow: CGFloat { get }

    /// A whirlwind is passing over a stretch of an edge, in scene coordinates, with its foot at
    /// `point` and going the way `direction` says (+1 right, -1 left). Whatever the weather
    /// has left lying there is lifted, and comes down again further on.
    func whirl(over owner: Surface.Owner, stretch: ClosedRange<CGFloat>, at point: CGPoint, toward direction: CGFloat)

    /// Developer aid: makes something that normally happens now and then happen at once.
    /// Returns whether the effect knew what was meant.
    func debugTrigger(_ name: String) -> Bool

    /// One line of numbers for debug logging.
    var debugSummary: String { get }

    /// Debugging: the furthest any moving thing on screen is from where the effect believes it is, in points.
    var debugDeviation: CGFloat { get }

    /// Debugging: draws what the effect's layers are showing at this instant into `context`.
    func debugDraw(in context: CGContext)

    /// Developer aid: puts a covering `depth` points deep on every window top at once, to save
    /// waiting for it to fall.
    func debugLayDown(depth: CGFloat)

    /// Developer aid: one line about each edge that has something lying on it.
    func debugLines() -> [String]

    /// Developer aid: what lies on one edge at this instant and where it is being drawn, as one
    /// line of `name=value` pairs. Nil if nothing lies there.
    func debugWatch(_ owner: Surface.Owner) -> String?
}

extension EffectEngine {
    func follow(_ owner: Surface.Owner, to origin: CGPoint?) {}
    func pointerMoved(to point: CGPoint?) {}
    // An effect that leaves nothing lying about has nothing to wind down: it simply goes.
    func windDown(under kind: EffectKind) {}
    func revive() {}
    var isSpent: Bool { true }
    func eavesDidChange(_ eaves: [Eave], velocities: [Surface.Owner: CGVector]) {}
    var topInset: CGFloat {
        get { 0 }
        set {}
    }
    var onSighting: ((Sighting) -> Void)? {
        get { nil }
        set {}
    }
    var heat: [HeatSource] {
        get { [] }
        set {}
    }
    func keptPiles() -> [KeptPile] { [] }
    func restore(_ kept: [KeptPile], fallen: CGFloat) {}
    func addFall(depth: CGFloat) {}
    var deepestSnow: CGFloat { 0 }
    func whirl(over owner: Surface.Owner, stretch: ClosedRange<CGFloat>, at point: CGPoint, toward direction: CGFloat) {}
    func debugTrigger(_ name: String) -> Bool { false }
    func debugLayDown(depth: CGFloat) {}
    func debugLines() -> [String] { [] }
    func debugWatch(_ owner: Surface.Owner) -> String? { nil }
}
