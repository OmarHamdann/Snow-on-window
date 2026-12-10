import CoreGraphics
import Foundation

/// Sees through the moments when the system shrinks windows for show.
///
/// Mission Control and its like scale every window towards a point for a fraction of a second and
/// then put it back exactly where it was. Read off the window list, each step of that is a window
/// that moved and changed size, and whatever lay on it would be shed for having no edge left
/// under it. So a window that is being scaled (its size changed, its shape kept, and its edges
/// moved) is reported here as still being where it last rested, until it is back there, or it has
/// plainly settled at another size, or it does something that is not scaling.
public struct ScalingHold: Sendable {
    /// The longest a window is held in all, in seconds, however it goes on changing.
    public var patience: TimeInterval
    /// A held window that has stayed as it is for this long has settled at its new size, and is let go.
    public var settlesAfter: TimeInterval
    /// A window that has not changed for this long is at rest. Where it rested is where it is
    /// held, and only a window that has been at rest is held at all: one that arrives growing,
    /// as out of the Dock, has nowhere to be put back to.
    public var restsAfter: TimeInterval
    /// How far off, in points, a height may be from keeping the window's shape, or a window from
    /// where it was, and still count. Window sizes come in whole points.
    public var tolerance: CGFloat

    private struct Track: Sendable {
        /// Where the window was last read to be, and when that last changed.
        var read: CGRect
        var changed: TimeInterval
        /// Where it was when it was last at rest.
        var rest: CGRect
        /// Where it was last reported to be.
        var reported: CGRect
        /// Since when it has been held where `reported` has it.
        var heldSince: TimeInterval?
        /// Whether it was at rest before its present run of changes, and has not been given up on since.
        var mayBeHeld = false
    }

    private var tracks: [WindowID: Track] = [:]

    public init(
        patience: TimeInterval = 3, settlesAfter: TimeInterval = 1, restsAfter: TimeInterval = 0.3,
        tolerance: CGFloat = 1.5
    ) {
        self.patience = patience
        self.settlesAfter = settlesAfter
        self.restsAfter = restsAfter
        self.tolerance = tolerance
    }

    /// Whether any window is being reported somewhere other than where it was just read to be.
    public var isHolding: Bool {
        tracks.values.contains { $0.heldSince != nil }
    }

    /// When the first held window is due to be let go whether or not anything changes. The
    /// windows should be passed through `steady` again then.
    public var nextDeadline: TimeInterval? {
        tracks.values.compactMap { track in
            track.heldSince.map { min($0 + patience, track.changed + settlesAfter) }
        }.min()
    }

    /// - Parameters:
    ///   - windows: The windows as just read.
    ///   - time: Now, on any clock that only runs forwards. One that stands still while the
    ///     windows are not being watched keeps a hold through that time.
    ///   - userIsResizing: A mouse button is down or was a moment ago, so a window changing size
    ///     is the user's doing and is taken at face value.
    /// - Returns: The same windows in the same order, with those being scaled left where they were.
    public mutating func steady(_ windows: [WindowInfo], at time: TimeInterval, userIsResizing: Bool) -> [WindowInfo] {
        var result = windows
        var present: Set<WindowID> = []

        for index in result.indices {
            let window = result[index]
            let bounds = window.bounds
            present.insert(window.id)
            guard var track = tracks[window.id] else {
                tracks[window.id] = Track(read: bounds, changed: time, rest: bounds, reported: bounds)
                continue
            }

            if bounds != track.read {
                if time - track.changed >= restsAfter {
                    // A new run of changes, starting from where it had come to rest.
                    if track.heldSince == nil { track.rest = track.read }
                    track.mayBeHeld = true
                }
                track.read = bounds
                track.changed = time
            }

            let scaled = isScaled(from: track.reported, to: bounds) || isScaled(from: track.rest, to: bounds)
            var holds = false
            if userIsResizing {
                track.mayBeHeld = false
            } else if let since = track.heldSince {
                if time - since >= patience || time - track.changed >= settlesAfter {
                    // It is what it is now. Not to be held again until it has rested.
                    track.mayBeHeld = false
                } else {
                    holds = scaled && !isSame(track.reported, bounds)
                }
            } else if track.mayBeHeld, scaled {
                track.heldSince = time
                holds = true
            }

            if holds {
                // The first step of a scaling can be too small to tell from an edge being
                // dragged. Once it is plain where the window was scaled from, it is held there.
                if track.reported != track.rest, isScaled(from: track.rest, to: bounds) {
                    track.reported = track.rest
                }
                result[index] = WindowInfo(
                    id: window.id, ownerPID: window.ownerPID, layer: window.layer,
                    bounds: track.reported, alpha: window.alpha, kind: window.kind
                )
            } else {
                track.heldSince = nil
                track.reported = bounds
            }
            tracks[window.id] = track
        }

        tracks = tracks.filter { present.contains($0.key) }
        return result
    }

    private func isSame(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= tolerance && abs(a.maxX - b.maxX) <= tolerance
            && abs(a.minY - b.minY) <= tolerance && abs(a.maxY - b.maxY) <= tolerance
    }

    /// Whether `b` is `a` made bigger or smaller with its shape kept, about some point.
    ///
    /// Dragging one edge or one corner of a window moves two of its edges at most, and dragging
    /// a window moves all four without changing its size. Scaling changes both its width and its
    /// height, in the same proportion, and moves at least three edges (all four unless one of
    /// them runs through the point the scaling is about).
    private func isScaled(from a: CGRect, to b: CGRect) -> Bool {
        guard a.width > 1, a.height > 1, abs(b.width - a.width) > 0.5, abs(b.height - a.height) > 0.5 else {
            return false
        }
        let edgesMoved = [a.minX - b.minX, a.maxX - b.maxX, a.minY - b.minY, a.maxY - b.maxY]
            .filter { abs($0) > 0.5 }.count
        guard edgesMoved >= 3 else { return false }
        let scale = b.width / a.width
        return abs(b.height - a.height * scale) <= tolerance
    }
}
