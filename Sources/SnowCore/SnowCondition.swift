import CoreGraphics
import Foundation

/// What the snow is like, which goes by how cold it is.
public enum SnowCondition: String, CaseIterable, Sendable {
    /// Dry powder, as falls when it is very cold: small light flakes that the wind blows
    /// about, lying loose and packing badly.
    case powder
    /// Snow as it usually is.
    case ordinary
    /// Wet snow, as falls close to freezing: big heavy flakes that stick where they land,
    /// stand up steeply, and pack into good snowballs.
    case wet
    /// Slush: what sleet lays. Half water, it lies thin, slides off what it lies on, and
    /// drips away as fast as it comes.
    case slush
    /// Sand: not snow at all, but it falls and lies by the same rules. A sandstorm brings it.
    /// Dry grains the wind carries nearly flat, lying in low rippled dunes that the wind moves
    /// along, and running off the end of an edge in a thin stream. It never melts or packs.
    case sand

    /// The kinds of snow there are to choose between. Slush is not one of them: it is what
    /// sleet brings, whatever is chosen. Nor is sand, which only a sandstorm brings.
    public static let choices: [SnowCondition] = [.powder, .ordinary, .wet]

    /// The snow that falls at a temperature, in degrees Celsius: powder in a hard frost, wet
    /// snow close to freezing and above it.
    public static func falling(atCelsius temperature: Double) -> SnowCondition {
        if temperature <= -6 { return .powder }
        if temperature > -1 { return .wet }
        return .ordinary
    }

    /// The snow there is in a kind of weather: in sleet it is slush whatever was chosen, and
    /// slush is never what snow is made of.
    public func suited(to kind: EffectKind) -> SnowCondition {
        if kind == .sandstorm { return .sand }
        if kind == .sleet { return .slush }
        return self == .slush || self == .sand ? .ordinary : self
    }

    /// How snow of this kind behaves.
    public var traits: SnowTraits {
        switch self {
        case .ordinary:
            return SnowTraits()
        case .powder:
            return SnowTraits(
                flakeSize: 0.82, fallSpeed: 0.85, sway: 1.35, windHold: 1.3,
                slope: 0.7, edge: 0.6, skim: 2.2, shelter: 0.6,
                drifting: 2.4, sticking: 0.02, overhang: 6,
                grip: 0.7, packing: 0.5
            )
        case .wet:
            return SnowTraits(
                flakeSize: 1.28, fallSpeed: 1.35, sway: 0.55, windHold: 0.8,
                slope: 1.6, edge: 2, skim: 0.15, shelter: 1.3,
                drifting: 0.3, sticking: 0.45, overhang: 18,
                grip: 1.5, packing: 1.6
            )
        case .slush:
            return SnowTraits(
                flakeSize: 0.9, fallSpeed: 2.2, sway: 0.25, windHold: 0.6,
                amount: 0.6, flakeArea: 0.3, rainShare: 0.45,
                slope: 0.35, edge: 0.4, skim: 0, shelter: 1,
                drifting: 0, sticking: 0, overhang: 0,
                grip: 0.5, seep: 0.016, packing: 0.3
            )
        case .sand:
            return SnowTraits(
                flakeSize: 0.62, fallSpeed: 1.15, sway: 0.1, windHold: 5,
                amount: 0.8, flakeArea: 1.3,
                slope: 0.62, edge: 0.55, skim: 1.6, shelter: 0.7,
                drifting: 1.2, sticking: 0, overhang: 0,
                grip: 0.85, packing: 0, pours: true
            )
        }
    }
}

/// How one kind of snow behaves: in the air, lying, in the wind, and in the hand. Nearly all
/// of these are how many times as much as ordinary snow, so ordinary snow is 1 throughout.
public struct SnowTraits: Equatable, Sendable {
    // In the air.
    /// How big the flakes are.
    public var flakeSize: CGFloat
    /// How fast they fall.
    public var fallSpeed: CGFloat
    /// How far they swing from side to side as they fall.
    public var sway: CGFloat
    /// How far the wind carries them.
    public var windHold: CGFloat
    /// How many of them there are in the air.
    public var amount: CGFloat
    /// How much snow each one adds to where it lands.
    public var flakeArea: CGFloat
    /// The share of what falls that is rain, from 0 to 1. Rain adds nothing to the snow lying.
    public var rainShare: CGFloat

    // Lying.
    /// How steeply it stands before it slides.
    public var slope: CGFloat
    /// How high it stands at the open end of an edge before it drops off.
    public var edge: CGFloat

    // In the wind.
    /// How readily a squall takes it off the top of a pile. Nothing at 0.
    public var skim: CGFloat
    /// How deep the snow a squall leaves alone is.
    public var shelter: CGFloat
    /// How readily a steady wind moves it along the edge it lies on. Nothing at 0.
    public var drifting: CGFloat
    /// The share of what the wind takes over the downwind end of an edge that sticks there
    /// and builds an overhang, from 0 to 1. The rest blows away.
    public var sticking: CGFloat
    /// How far an overhang reaches out, in points, before it breaks off under its own weight.
    public var overhang: CGFloat

    // On a window that moves.
    /// How well it holds on.
    public var grip: CGFloat

    // Melting.
    /// The share of its depth that melts out of it each second as it lies, whatever the
    /// weather: nothing for snow, something for slush.
    public var seep: CGFloat

    // In the hand.
    /// How well it packs: how much of the snow a rolled snowball passes over ends up in it.
    public var packing: CGFloat

    // Leaving an edge.
    /// Whether what goes over the end of an edge runs off in a thin steady stream, as sand
    /// does, and not in lumps, as snow does. What pours does not drip either: when the weather
    /// that brought it is over, it trickles away down the same streams.
    public var pours: Bool

    /// How many times further than its own speed the wind is taken to carry what falls, when
    /// working out how much of it comes in from the side of the screen: 1 for snow of every
    /// kind, and far more for sand, which the wind has nearly flat.
    public var windCarry: CGFloat { windHold > 2 ? windHold : 1 }

    public init(
        flakeSize: CGFloat = 1, fallSpeed: CGFloat = 1, sway: CGFloat = 1, windHold: CGFloat = 1,
        amount: CGFloat = 1, flakeArea: CGFloat = 1, rainShare: CGFloat = 0,
        slope: CGFloat = 1, edge: CGFloat = 1, skim: CGFloat = 1, shelter: CGFloat = 1,
        drifting: CGFloat = 1, sticking: CGFloat = 0.08, overhang: CGFloat = 11,
        grip: CGFloat = 1, seep: CGFloat = 0, packing: CGFloat = 1, pours: Bool = false
    ) {
        self.flakeSize = flakeSize
        self.fallSpeed = fallSpeed
        self.sway = sway
        self.windHold = windHold
        self.amount = amount
        self.flakeArea = flakeArea
        self.rainShare = min(max(rainShare, 0), 0.9)
        self.slope = slope
        self.edge = edge
        self.skim = skim
        self.shelter = shelter
        self.drifting = drifting
        self.sticking = min(max(sticking, 0), 1)
        self.overhang = overhang
        self.grip = grip
        self.seep = seep
        self.packing = packing
        self.pours = pours
    }
}

/// The overhang the wind builds beyond the downwind end of an edge: a lip of snow standing
/// out over nothing, as thick at its root as the snow it grows out of.
public enum Cornice {
    /// The share of the box it fits in that is snow: it tapers to its tip.
    public static let fill: CGFloat = 0.6
    /// It is taken to be at least this thick at the root, in points, so that a little snow
    /// does not make a long thin one.
    public static let leastRoot: CGFloat = 3
    /// How much taller the snow can stand at the end of the edge for each point the overhang
    /// reaches out: the wind packs the end up behind the overhang, into a face that stands
    /// until the overhang goes.
    public static let support: CGFloat = 2.4
    /// How thick the lip is where it leaves the snow, for each point it reaches out.
    public static let taper: CGFloat = 1.1

    /// How much snow there is in an overhang, in square points.
    /// - Parameters:
    ///   - reach: How far it stands out beyond the end of the edge, in points.
    ///   - root: How deep the snow is at the end of the edge.
    public static func area(reach: CGFloat, root: CGFloat) -> CGFloat {
        fill * max(reach, 0) * max(root, leastRoot)
    }

    /// How much further an overhang reaches for `area` square points of snow added to it.
    public static func growth(for area: CGFloat, root: CGFloat) -> CGFloat {
        max(area, 0) / (fill * max(root, leastRoot))
    }

    /// How high the snow can stand at the end of an edge that has an overhang beyond it.
    public static func edgeHeight(_ usual: CGFloat, reach: CGFloat) -> CGFloat {
        usual + support * max(reach, 0)
    }

    /// How thick the lip is drawn where it leaves the snow: thicker the further it reaches, and
    /// never thicker than the snow it grows out of.
    public static func thickness(reach: CGFloat, root: CGFloat) -> CGFloat {
        min(max(root, 0), max(taper * max(reach, 0), leastRoot))
    }
}
