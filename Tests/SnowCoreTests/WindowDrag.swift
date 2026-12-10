import CoreGraphics
import Foundation
@testable import SnowCore

/// Something a window can be dragged about under.
protocol DraggedUnder {
    mutating func setSurfaces(_ newSurfaces: [Surface], velocities: [Surface.Owner: CGVector])
    mutating func step(deltaTime: CGFloat)
}

extension SnowSimulation: DraggedUnder {}
extension DriftSimulation: DraggedUnder {}

/// Moves a window about under a simulation the way the app sees a real drag.
///
/// The app never sees a window glide. It sees where the window was last drawn (sixty times a
/// second, in whole points) each time it reads the window list (every 35 to 40 milliseconds while
/// something is moving, every 83 otherwise), and works the speed out from two readings. Between
/// readings the simulation is stepped thirty times a second, and it is brought up to the moment of
/// each reading before it is told of it. All of that is reproduced here, so a test of a drag is a
/// test of what the snow would do on a real screen.
struct WindowDrag {
    /// Where the window is, as a distance from where it started, `seconds` into the drag.
    /// Scene coordinates: x to the right, y up.
    typealias Path = (_ seconds: Double) -> CGVector

    var path: Path
    /// How long the drag lasts. After it the window stays where it ended.
    var duration: Double
    /// How long to keep stepping after the drag, for whatever is in the air to come down.
    var settling: Double = 3
    var seed: UInt64 = 7

    // MARK: Ways of moving a window

    /// From rest to rest the way a hand moves: speeding up smoothly, then slowing down smoothly.
    static func move(by distance: CGVector, in duration: Double) -> WindowDrag {
        WindowDrag(path: { seconds in
            let t = min(max(seconds / duration, 0), 1)
            let share = CGFloat(t * t * t * (10 - 15 * t + 6 * t * t))
            return CGVector(dx: distance.dx * share, dy: distance.dy * share)
        }, duration: duration)
    }

    /// Back and forth about the starting point.
    static func shake(by reach: CGVector, timesPerSecond: Double, for duration: Double) -> WindowDrag {
        WindowDrag(path: { seconds in
            let t = min(max(seconds, 0), duration)
            let swing = CGFloat(sin(2 * .pi * timesPerSecond * t))
            return CGVector(dx: reach.dx * swing, dy: reach.dy * swing)
        }, duration: duration)
    }

    /// At a steady speed from the first instant, then stopped dead.
    static func shove(at velocity: CGVector, for duration: Double) -> WindowDrag {
        WindowDrag(path: { seconds in
            let t = CGFloat(min(max(seconds, 0), duration))
            return CGVector(dx: velocity.dx * t, dy: velocity.dy * t)
        }, duration: duration)
    }

    // MARK: Running one

    /// Carries out the drag on `ledge`, with `others` staying where they are.
    /// - Returns: The ledge where it ended up.
    /// - Parameter afterEachStep: Called with the simulation and the time into the drag, after every step.
    @discardableResult
    func run<Simulation: DraggedUnder>(
        on simulation: inout Simulation,
        ledge: Surface,
        others: [Surface],
        afterEachStep: (Simulation, Double) -> Void = { _, _ in }
    ) -> Surface {
        var generator = SeededGenerator(seed: seed)
        let frame = 1.0 / 60.0
        let stepInterval = 1.0 / 30.0
        let end = duration + settling

        var current = ledge
        var seen = CGVector.zero
        var lastRead = -Double.random(in: 0...(1.0 / 12.0), using: &generator)
        var nextRead = lastRead + 1.0 / 12.0
        var lastChange = -Double.infinity
        var nextStep = stepInterval
        var simulated = 0.0

        while min(nextRead, nextStep) <= end {
            if nextRead <= nextStep {
                let now = nextRead
                // What is on screen is what was drawn at the last frame, in whole points.
                let drawn = path(min((now / frame).rounded(.down) * frame, duration))
                let shown = CGVector(dx: drawn.dx.rounded(), dy: drawn.dy.rounded())
                if shown != seen {
                    if now - simulated > 0.0005 {
                        simulation.step(deltaTime: CGFloat(now - simulated))
                        simulated = now
                    }
                    let elapsed = CGFloat(min(max(now - lastRead, 1.0 / 60.0), 0.25))
                    let velocity = CGVector(dx: (shown.dx - seen.dx) / elapsed, dy: (shown.dy - seen.dy) / elapsed)
                    current = Self.moved(ledge, by: shown)
                    simulation.setSurfaces([current] + others, velocities: [ledge.owner: velocity])
                    seen = shown
                    lastChange = now
                }
                lastRead = now
                nextRead = now + (now - lastChange < 0.6 ? Double.random(in: 0.035...0.040, using: &generator) : 1.0 / 12.0)
            } else {
                simulation.step(deltaTime: CGFloat(nextStep - simulated))
                simulated = nextStep
                afterEachStep(simulation, nextStep)
                nextStep += stepInterval
            }
        }
        return current
    }

    static func moved(_ surface: Surface, by offset: CGVector) -> Surface {
        Surface(
            owner: surface.owner,
            y: surface.y + offset.dy,
            originX: surface.originX + offset.dx,
            width: surface.width,
            exposed: surface.exposed.map { ($0.lowerBound + offset.dx)...($0.upperBound + offset.dx) },
            ledge: surface.ledge.map { ($0.lowerBound + offset.dx)...($0.upperBound + offset.dx) }
        )
    }
}
