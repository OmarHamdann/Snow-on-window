import QuartzCore

/// Ties a simulation's time to a layer's own clock.
///
/// Animations run on the layer's clock. Keeping the simulation on the same clock means a
/// particle's layer and the simulation's idea of where it is never drift apart, and that freezing
/// the layer freezes both at the same instant.
@MainActor
final class LayerClock {
    private let layer: CALayer
    /// The layer-clock reading at which the simulation's time was zero.
    private var origin: CFTimeInterval?
    private(set) var isPaused = false

    init(layer: CALayer) {
        self.layer = layer
    }

    /// The layer's clock right now.
    var now: CFTimeInterval {
        layer.convertTime(CACurrentMediaTime(), from: nil)
    }

    /// The layer-clock moment that corresponds to `time` in the simulation.
    func layerTime(for time: CGFloat) -> CFTimeInterval {
        (origin ?? now) + Double(time)
    }

    /// How many seconds the simulation, currently at `time`, is behind the layer's clock.
    /// The first call lines the two up.
    func lag(behind time: CGFloat) -> Double {
        guard let origin else {
            self.origin = now - Double(time)
            return 0
        }
        return now - origin - Double(time)
    }

    /// Lines the two clocks up again, after the app was held up for a long moment.
    func realign(to time: CGFloat) {
        origin = now - Double(time)
    }

    /// Freezes or resumes the layer and everything in it, exactly where it is.
    func setPaused(_ paused: Bool) {
        guard paused != isPaused else { return }
        isPaused = paused
        if paused {
            let frozenAt = now
            layer.speed = 0
            layer.timeOffset = frozenAt
        } else {
            let frozenAt = layer.timeOffset
            layer.speed = 1
            layer.timeOffset = 0
            layer.beginTime = 0
            layer.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) - frozenAt
        }
    }
}

extension CALayer {
    /// Turning these off stops the system from cross-fading or sliding a layer when it is changed.
    static let noImplicitAnimations: [String: CAAction] = [
        "position": NSNull(), "bounds": NSNull(), "hidden": NSNull(), "opacity": NSNull(),
        "contents": NSNull(), "path": NSNull(), "sublayers": NSNull(), "transform": NSNull(),
    ]

    /// Makes changes to layers take effect at once, with no implicit animation.
    static func withoutAnimation(_ changes: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        changes()
        CATransaction.commit()
    }
}
