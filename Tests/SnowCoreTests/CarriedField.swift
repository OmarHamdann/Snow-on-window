import CoreGraphics
import Foundation
@testable import SnowCore

/// A `SnowballField` with ledges under it, carried the way the app carries one: whatever is on a
/// window goes where the window is read to be, and the field is told how fast the window moved.
struct CarriedField: DraggedUnder {
    var field = SnowballField()
    var surfaces: [Surface] = []
    var time: CGFloat = 0
    var events: [SnowballField.Event] = []
    private var origins: [Surface.Owner: CGPoint] = [:]

    init(surfaces: [Surface] = []) {
        setSurfaces(surfaces, velocities: [:])
    }

    mutating func setSurfaces(_ newSurfaces: [Surface], velocities: [Surface.Owner: CGVector]) {
        for surface in newSurfaces {
            if case .window = surface.owner, let old = origins[surface.owner] {
                let shift = CGVector(dx: surface.originX - old.x, dy: surface.y - old.y)
                if shift != .zero {
                    for (id, ball) in field.balls where ball.owner == surface.owner { field.shift(id, by: shift) }
                    for (id, stander) in field.standers where stander.owner == surface.owner { field.shift(id, by: shift) }
                }
            }
            origins[surface.owner] = CGPoint(x: surface.originX, y: surface.y)
        }
        surfaces = newSurfaces
        for (owner, velocity) in velocities { field.ledgeMoved(owner, at: velocity, time: time) }
    }

    mutating func step(deltaTime: CGFloat) {
        time += deltaTime
        events += field.step(deltaTime, at: time, surfaces: surfaces)
    }

    /// Steps sixty times a second for `seconds`.
    mutating func run(for seconds: CGFloat) {
        for _ in 0..<Int((seconds * 60).rounded()) { step(deltaTime: 1.0 / 60.0) }
    }

    /// A ball lying still on `surface` with its middle at `x`.
    static func ball(radius: CGFloat, at x: CGFloat, on surface: Surface) -> SnowballBody {
        SnowballBody(
            center: CGPoint(x: x, y: surface.y + radius), roll: RolledSnowball(radius: radius),
            phase: .resting(on: surface.owner)
        )
    }
}
