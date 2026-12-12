import CoreGraphics
import Foundation

/// How fast a ledge (the top of a window) is moving, pieced together from where the window list
/// says the window is.
///
/// While a window is being dragged the list is read about thirty times a second, and each reading
/// says where the window was last drawn, which can be most of a frame ago. So the speed worked out
/// from two readings jumps about even when the window is moving steadily. This smooths the
/// readings into a speed that changes the way a real window's does. It also notices when the
/// readings stop coming, which is the only sign there is that the window has come to rest.
public struct LedgeMotion: Equatable, Sendable {
    /// How quickly the smoothed speed follows the readings, in seconds.
    public static let smoothing: CGFloat = 0.06
    /// With no reading for this long, the ledge has stopped. Readings of a moving window come
    /// every 35 to 40 milliseconds, so this is two of them missing in a row.
    public static let stopsAfter: CGFloat = 0.09

    /// The ledge's speed now, in points per second.
    public private(set) var velocity: CGVector = .zero
    private var reading: CGVector = .zero
    private var lastReadingTime: CGFloat

    /// - Parameter time: Now, on whatever clock `advance(by:to:)` will be given.
    public init(at time: CGFloat) {
        lastReadingTime = time
    }

    /// A new reading: since the one before, the ledge moved at `measured` points per second.
    public mutating func read(_ measured: CGVector, at time: CGFloat) {
        reading = measured
        lastReadingTime = time
    }

    /// Moves the clock on by `dt` seconds, to `time`.
    public mutating func advance(by dt: CGFloat, to time: CGFloat) {
        if time - lastReadingTime > Self.stopsAfter { reading = .zero }
        let weight = 1 - exp(-max(dt, 0) / Self.smoothing)
        velocity.dx += (reading.dx - velocity.dx) * weight
        velocity.dy += (reading.dy - velocity.dy) * weight
        // The tail of a fading speed would otherwise never quite reach nothing.
        if reading == .zero, abs(velocity.dx) < 0.5, abs(velocity.dy) < 0.5 { velocity = .zero }
    }

    /// Whether the ledge has stopped and the smoothed speed has died away with it.
    public var isAtRest: Bool { reading == .zero && velocity == .zero }
}

/// Something that lies on a ledge and is carried along by it: settled snow, fallen leaves.
///
/// Friction is what carries it. A ledge that sets off, turns or stops gently takes its load with
/// it, however far and however fast it ends up going. Jerk the ledge harder than friction can pull
/// and the load is left behind: it slides along the ledge the other way, and off the end if it
/// slides far enough. Stop the ledge dead and the load carries on forwards. Drop the ledge away
/// faster than the load can fall after it and the load is left in the air.
///
/// Everything is in points and seconds, with y pointing up.
public struct RestingLoad: Equatable, Sendable {
    /// How well a load holds on to its ledge.
    public struct Grip: Equatable, Sendable {
        /// The hardest sideways pull the load follows without slipping, in points per second squared.
        public var holding: CGFloat
        /// The pull on a load that is already slipping. Less than `holding`, so once it has broken
        /// loose it slides some way before it catches again.
        public var sliding: CGFloat
        /// The hardest downward pull the load follows: gravity, and how well it clings.
        public var clinging: CGFloat

        /// The defaults are far more than gravity on this scale would give, on purpose. A window is
        /// thrown about much harder, for its size, than any real ledge: an everyday drag reaches
        /// ten times the pull of the gravity the snow falls under. With true-to-scale friction every
        /// drag would leave the snow behind. These let go at about the point where a drag turns
        /// into a flick, with enough in hand that the unevenness of the readings of a window
        /// crossing the screen at a steady pace does not shake anything loose.
        public init(holding: CGFloat = 17000, sliding: CGFloat = 12500, clinging: CGFloat = 13000) {
            self.holding = holding
            self.sliding = sliding
            self.clinging = clinging
        }

        /// The same grip, so many times as strong: wet snow clings where powder lets go.
        public func scaled(by factor: CGFloat) -> Grip {
            let factor = max(factor, 0)
            return Grip(holding: holding * factor, sliding: sliding * factor, clinging: clinging * factor)
        }
    }

    /// What the load did in one step.
    public struct Step: Equatable, Sendable {
        /// How far it slid along the ledge, in points. Positive is towards +x.
        public var slide: CGFloat = 0
        /// How fast it is slipping along the ledge as the step ends.
        public var slipSpeed: CGFloat = 0
        /// How fast the ledge is dropping away from it, beyond what it can follow. Nothing while it keeps up.
        public var separation: CGFloat = 0

        /// Whether the load simply rode along.
        public var isQuiet: Bool { slide == 0 && slipSpeed == 0 && separation == 0 }

        public init(slide: CGFloat = 0, slipSpeed: CGFloat = 0, separation: CGFloat = 0) {
            self.slide = slide
            self.slipSpeed = slipSpeed
            self.separation = separation
        }
    }

    public var grip: Grip
    /// The load's own velocity. While it is being carried this is the ledge's.
    public private(set) var velocity: CGVector = .zero
    public private(set) var isSlipping = false

    public init(grip: Grip = Grip()) {
        self.grip = grip
    }

    /// Whether the load is lying still on a ledge that is itself still.
    public var isAtRest: Bool { velocity == .zero && !isSlipping }

    /// Carries the load through `dt` seconds on a ledge now moving at `ledge`.
    public mutating func advance(by dt: CGFloat, ledge: CGVector) -> Step {
        var step = Step()
        guard dt > 0 else { return step }

        // Up and down first: a load the ledge has dropped away from is touching nothing, and
        // nothing is pulling it sideways.
        let rise = velocity.dy - ledge.dy
        if rise <= grip.clinging * dt {
            // Pushed up by the ledge, or keeping up with it on the way down.
            velocity.dy = ledge.dy
        } else {
            velocity.dy -= grip.clinging * dt
            step.separation = velocity.dy - ledge.dy
        }

        let slip = velocity.dx - ledge.dx
        guard slip != 0 else {
            isSlipping = false
            return step
        }
        let direction: CGFloat = slip > 0 ? 1 : -1

        if step.separation > 0 {
            // In the air: it keeps whatever sideways speed it had.
            step.slide = slip * dt
            isSlipping = true
        } else if !isSlipping, abs(slip) <= grip.holding * dt {
            // Friction is enough to keep it in step.
            velocity.dx = ledge.dx
        } else {
            let pull = grip.sliding * dt
            if abs(slip) <= pull {
                // It catches partway through the step.
                step.slide = slip * (abs(slip) / grip.sliding) / 2
                velocity.dx = ledge.dx
                isSlipping = false
            } else {
                step.slide = (slip - direction * pull / 2) * dt
                velocity.dx -= direction * pull
                isSlipping = true
            }
        }
        step.slipSpeed = abs(velocity.dx - ledge.dx)
        return step
    }
}

extension RestingLoad {
    /// The longest stretch of time the ledge and its load are taken forward in one go. Whether a
    /// load holds on is a matter of how hard it is pulled from one moment to the next, so the
    /// answer must not depend on how often the caller happens to step.
    public static let finestStep: CGFloat = 1.0 / 120.0

    /// Carries the load through `dt` seconds, ending at `time`, on a ledge moving as `motion` says.
    /// Both are taken forward together in steps no longer than `finestStep`.
    ///
    /// - Returns: The whole of what the load did: how far it slid in all, and how fast it was
    ///   slipping and separating on average over the `dt` seconds.
    public mutating func advance(by dt: CGFloat, to time: CGFloat, on motion: inout LedgeMotion) -> Step {
        var total = Step()
        guard dt > 0 else { return total }
        let count = max(1, Int((dt / Self.finestStep).rounded(.up)))
        let part = dt / CGFloat(count)
        for index in 1...count {
            motion.advance(by: part, to: time - dt + part * CGFloat(index))
            let step = advance(by: part, ledge: motion.velocity)
            total.slide += step.slide
            total.slipSpeed += step.slipSpeed / CGFloat(count)
            total.separation += step.separation / CGFloat(count)
        }
        return total
    }
}
