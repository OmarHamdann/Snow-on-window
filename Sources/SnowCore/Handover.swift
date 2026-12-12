import CoreGraphics
import Foundation

/// What becomes of the things one kind of weather left lying about when another takes over.
public enum Aftermath: Equatable, Sendable {
    /// They lie as they were for as long as this weather lasts.
    case keeps
    /// They turn to ice where they lie, and are gone in about this many seconds.
    case freezes(goneIn: CGFloat)
    /// They melt, dry, wash or blow away, and are gone in about this many seconds.
    case goes(over: CGFloat)

    /// Seconds until they are gone; nil if they keep.
    public var lifetime: CGFloat? {
        switch self {
        case .keeps: return nil
        case .freezes(let seconds), .goes(let seconds): return seconds
        }
    }
}

/// The rules for one kind of weather handing over to another.
///
/// When the weather changes, the old weather does not vanish. It stops falling, and what it left
/// behind is then at the mercy of the new: rain washes snow away, a mild night thaws it slowly,
/// hail leaves it lying, and the first frost turns puddles to ice.
public enum Handover {
    /// Whether it is cold enough in this weather for snow and ice to keep.
    public static func isFreezing(_ kind: EffectKind) -> Bool {
        // The northern lights are seen on clear, bitter nights.
        kind == .snow || kind == .hail || kind == .aurora
    }

    /// Whether it is cold enough in this weather for penguins to be out. Sleet is no weather
    /// for snow to keep in, but it is winter all the same.
    public static func isCold(_ kind: EffectKind) -> Bool {
        isFreezing(kind) || kind == .sleet
    }

    /// Whether two kinds of weather are one and the same thing falling, only colder or milder:
    /// snow and sleet. Changing from one to the other is not a change of weather so much as a
    /// change in the snow, and what lies on the windows carries on from where it is.
    public static func isSameFall(_ one: EffectKind, _ other: EffectKind) -> Bool {
        let wintry: Set<EffectKind> = [.snow, .sleet]
        return one == other || (wintry.contains(one) && wintry.contains(other))
    }

    /// Settled snow, icicles, frost, snowmen and snowballs.
    public static func snow(under kind: EffectKind) -> Aftermath {
        switch kind {
        case .snow, .hail, .aurora: return .keeps
        // Rain washes it away.
        case .rain: return .goes(over: 30)
        // Sleet is barely above freezing: it wets the snow and takes it slowly.
        case .sleet: return .goes(over: 200)
        // Fog is damp, and eats snow faster than dry air does.
        case .fog: return .goes(over: 60)
        // A sandstorm is hot and dry.
        case .sandstorm: return .goes(over: 50)
        // Anything else is mild, and it thaws at its own pace.
        case .leaves, .sakura, .fireflies, .meteors, .cloudy, .clear: return .goes(over: 80)
        }
    }

    /// Rain water: the film on window tops and the puddles on the ground.
    public static func water(under kind: EffectKind) -> Aftermath {
        switch kind {
        // Sleet is as wet as rain.
        case .rain, .sleet: return .keeps
        case .snow, .hail, .aurora: return .freezes(goneIn: 70)
        // Nothing dries in a fog.
        case .fog: return .goes(over: 120)
        // And nothing dries faster than in a hot wind.
        case .sandstorm: return .goes(over: 25)
        // Under cloud it dries, but not as fast as in the sun.
        case .cloudy: return .goes(over: 60)
        case .leaves, .sakura, .fireflies, .meteors, .clear: return .goes(over: 40)
        }
    }

    /// Fallen leaves or petals of the kind `litter`.
    public static func litter(_ litter: EffectKind, under kind: EffectKind) -> Aftermath {
        if kind == litter { return .keeps }
        switch kind {
        // The first snow covers them where they lie.
        case .snow: return .keeps
        // Rain, sleet and hail beat them off the edges.
        case .rain, .sleet, .hail: return .goes(over: 25)
        // A sandstorm blows them clean away.
        case .sandstorm: return .goes(over: 15)
        case .leaves, .sakura, .fireflies, .meteors, .fog, .cloudy, .aurora, .clear: return .goes(over: 45)
        }
    }

    /// Sand a sandstorm left lying. Nothing but another sandstorm keeps it: rain washes it
    /// off, and in anything else it trickles away off the ends of what it lies on.
    public static func sand(under kind: EffectKind) -> Aftermath {
        switch kind {
        case .sandstorm: return .keeps
        case .rain, .sleet: return .goes(over: 35)
        case .snow, .hail, .leaves, .sakura, .fireflies, .meteors, .fog, .cloudy, .aurora, .clear:
            return .goes(over: 90)
        }
    }

    /// How fast settled snow goes down in this weather, in points of depth a second, for snow
    /// that lies `deepest` points deep at most. Nothing where it keeps.
    public static func thawRate(under kind: EffectKind, deepest: CGFloat) -> CGFloat {
        guard let seconds = snow(under: kind).lifetime, seconds > 0 else { return 0 }
        return deepest / seconds
    }
}
