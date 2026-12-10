import CoreGraphics
import Foundation

/// Follows where the pointer is and works out two things the weather reacts to: how fast it is
/// moving, and how long it has been resting in one place.
///
/// It is told the pointer's position now and then; it observes nothing itself.
public struct PointerWatch: Equatable, Sendable {
    /// The pointer counts as resting while it stays within this many points of where it stopped.
    public var stillRadius: CGFloat = 14
    public private(set) var position: CGPoint?
    /// Points per second, measured between the last two readings.
    public private(set) var velocity: CGVector = .zero
    private var lastTime: CGFloat = 0
    private var restingAt: CGPoint?
    private var restingSince: CGFloat = 0

    public init() {}

    /// Records where the pointer is at `time`. `nil` means it is not on this screen.
    public mutating func update(position newPosition: CGPoint?, at time: CGFloat) {
        defer {
            position = newPosition
            lastTime = time
        }
        guard let newPosition else {
            velocity = .zero
            restingAt = nil
            return
        }
        if let old = position, time > lastTime {
            let elapsed = time - lastTime
            velocity = CGVector(dx: (newPosition.x - old.x) / elapsed, dy: (newPosition.y - old.y) / elapsed)
        } else {
            velocity = .zero
        }
        if let anchor = restingAt, hypot(newPosition.x - anchor.x, newPosition.y - anchor.y) <= stillRadius {
            return
        }
        restingAt = newPosition
        restingSince = time
    }

    public var speed: CGFloat { hypot(velocity.dx, velocity.dy) }

    /// How long the pointer has been resting where it is, as of the last reading.
    public var stillFor: CGFloat {
        restingAt == nil ? 0 : max(lastTime - restingSince, 0)
    }

    /// Where the pointer came to rest, once it has rested there for at least `duration` seconds.
    public func restingPlace(after duration: CGFloat) -> CGPoint? {
        stillFor >= duration ? restingAt : nil
    }
}

extension FireflySwarm {
    /// The fireflies closest to `point` at `time` seconds into their loops: the ones that come to a resting pointer.
    ///
    /// - Parameter elapsed: How far each firefly is into its loop, by index.
    /// - Returns: Their indices, nearest first.
    public func nearest(to point: CGPoint, count: Int, within reach: CGFloat, elapsed: (Int) -> CGFloat) -> [Int] {
        fireflies.indices
            .map { index -> (index: Int, distance: CGFloat) in
                let position = fireflies[index].position(at: elapsed(index))
                return (index, hypot(position.x - point.x, position.y - point.y))
            }
            .filter { $0.distance <= reach }
            .sorted { $0.distance < $1.distance }
            .prefix(max(count, 0))
            .map(\.index)
    }
}
