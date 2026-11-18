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

    /// One line of numbers for debug logging.
    var debugSummary: String { get }

    /// Debugging: the furthest any moving thing on screen is from where the effect believes it is, in points.
    var debugDeviation: CGFloat { get }

    /// Debugging: draws what the effect's layers are showing at this instant into `context`.
    func debugDraw(in context: CGContext)
}
