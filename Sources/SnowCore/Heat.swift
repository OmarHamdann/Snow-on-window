import CoreGraphics
import Foundation

/// Something warm on the desktop: the campfire, or the lamp under the pointer.
public struct HeatSource: Equatable, Sendable {
    public enum Kind: String, Sendable {
        case campfire
        case lamp
    }

    public var kind: Kind
    /// The middle of its warmth, in the coordinates of whoever is asking.
    public var centre: CGPoint
    /// How far its warmth reaches, in points.
    public var radius: CGFloat
    /// How fast snow right beside it melts, in points of depth a second.
    public var meltRate: CGFloat

    public init(kind: Kind, centre: CGPoint, radius: CGFloat, meltRate: CGFloat) {
        self.kind = kind
        self.centre = centre
        self.radius = radius
        self.meltRate = meltRate
    }

    /// A campfire whose foot is at a spot. The middle of its warmth is a little above the logs.
    /// - Parameter low: It is burning low, as it does in the wet.
    public static func campfire(at foot: CGPoint, low: Bool = false) -> HeatSource {
        HeatSource(
            kind: .campfire, centre: CGPoint(x: foot.x, y: foot.y + Heat.campfireHeight),
            radius: Heat.campfireRadius * (low ? 0.7 : 1), meltRate: Heat.campfireMelt * (low ? 0.6 : 1)
        )
    }

    /// The lamp, held at a spot.
    public static func lamp(at point: CGPoint) -> HeatSource {
        HeatSource(kind: .lamp, centre: point, radius: Heat.lampRadius, meltRate: Heat.lampMelt)
    }

    /// The same thing, somewhere else: for saying where it is in other coordinates.
    public func moved(by offset: CGVector) -> HeatSource {
        var copy = self
        copy.centre = CGPoint(x: centre.x + offset.dx, y: centre.y + offset.dy)
        return copy
    }

    /// How warm it is at a spot: 1 right at the middle of it, falling away gently at first and
    /// then faster, to nothing at the end of its reach.
    public func warmth(at point: CGPoint) -> CGFloat {
        Self.share(atDistance: hypot(point.x - centre.x, point.y - centre.y), reach: radius)
    }

    /// How much of something's warmth is felt a distance from it.
    public static func share(atDistance distance: CGFloat, reach: CGFloat) -> CGFloat {
        guard reach > 0, distance < reach else { return 0 }
        let near = 1 - max(distance, 0) / reach
        return near * near * (3 - 2 * near)
    }
}

/// What warmth does to what is near it.
public enum Heat {
    /// How far a campfire's warmth reaches, how high above its foot the middle of it is, and
    /// how fast snow right beside it melts, in points of depth a second.
    public static let campfireRadius: CGFloat = 120
    public static let campfireHeight: CGFloat = 14
    public static let campfireMelt: CGFloat = 4
    /// The same for the lamp, which is smaller and held closer.
    public static let lampRadius: CGFloat = 64
    public static let lampMelt: CGFloat = 10
    /// How far a snowman standing right by a fire sags: it never goes to slush there.
    public static let fireSag: CGFloat = 0.5
    /// Seconds a snowman takes to melt the whole way in the greatest warmth.
    public static let snowmanMeltTime: CGFloat = 30
    /// A snowball lying in more warmth than this melts away.
    public static let snowballMelts: CGFloat = 0.45
    /// How much clear edge a campfire needs to be laid on, and how wide it is itself.
    public static let campfireRoom: CGFloat = 76
    public static let campfireWidth: CGFloat = 48

    /// How warm it is at a spot, with everything that is warm about: as warm as the warmest of them makes it.
    public static func warmth(at point: CGPoint, from sources: [HeatSource]) -> CGFloat {
        sources.reduce(CGFloat(0)) { max($0, $1.warmth(at: point)) }
    }

    /// How far a snowman melts in the warmth there is where it stands: from 0, whole, to 1, slush.
    /// A fire makes it sag and no more. A lamp held to it melts it right down.
    /// - Parameter point: The middle of the snowman.
    public static func snowmanMelt(at point: CGPoint, from sources: [HeatSource]) -> CGFloat {
        var most: CGFloat = 0
        for source in sources {
            let warmth = source.warmth(at: point)
            switch source.kind {
            case .campfire: most = max(most, min(warmth * 1.25, 1) * fireSag)
            case .lamp: most = max(most, min(warmth * 1.6, 1))
            }
        }
        return most
    }

    /// Where a campfire is laid: on the Dock if there is room on it, and failing that at the
    /// bottom of the screen; as near the middle as there is clear room for it.
    ///
    /// - Parameters:
    ///   - perches: The stretches of edge that can be seen.
    ///   - dockMiddle: Where the middle of the Dock is, if there is a Dock on the screen.
    ///   - screenMiddle: Where the middle of the screen is.
    ///   - taken: What already stands on the edges: nothing is laid on top of it.
    public static func campfirePlace(
        among perches: [AnimalPerch], dockMiddle: CGFloat?, screenMiddle: CGFloat,
        avoiding taken: [(owner: Surface.Owner, across: ClosedRange<CGFloat>)] = []
    ) -> (owner: Surface.Owner, x: CGFloat)? {
        let choices: [(Surface.Owner, CGFloat)] = (dockMiddle.map { [(.dock, $0)] } ?? []) + [(.ground, screenMiddle)]
        for (owner, middle) in choices {
            let half = campfireRoom / 2
            var best: CGFloat?
            for perch in perches where perch.owner == owner
                && perch.stretch.upperBound - perch.stretch.lowerBound >= campfireRoom {
                // Where its middle can be: clear of the ends of the stretch, and of everything
                // else that stands on it.
                var clear = [(perch.stretch.lowerBound + half)...(perch.stretch.upperBound - half)]
                for item in taken where item.owner == owner {
                    let shut = (item.across.lowerBound - half)...(item.across.upperBound + half)
                    clear = clear.flatMap { open -> [ClosedRange<CGFloat>] in
                        guard open.overlaps(shut) else { return [open] }
                        var left: [ClosedRange<CGFloat>] = []
                        if open.lowerBound < shut.lowerBound { left.append(open.lowerBound...shut.lowerBound) }
                        if open.upperBound > shut.upperBound { left.append(shut.upperBound...open.upperBound) }
                        return left
                    }
                }
                for open in clear {
                    let spot = min(max(middle, open.lowerBound), open.upperBound)
                    if best.map({ abs(spot - middle) < abs($0 - middle) }) ?? true { best = spot }
                }
            }
            if let best { return (owner, best) }
        }
        return nil
    }

    /// Where the penguins that come to a fire stand: the first on one side of it, the second
    /// on the other, the third beyond the first, and so on.
    /// - Returns: How far from the fire, to its right if above zero.
    public static func seat(_ index: Int) -> CGFloat {
        let row = CGFloat(max(index, 0) / 2)
        let side: CGFloat = index % 2 == 0 ? -1 : 1
        return side * (54 + 30 * row)
    }
}
