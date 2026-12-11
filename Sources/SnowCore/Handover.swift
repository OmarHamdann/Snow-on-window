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

    /// Settled snow, icicles, frost, snowmen and snowballs.
    public static func snow(under kind: EffectKind) -> Aftermath {
        switch kind {
        case .snow, .hail, .aurora: return .keeps
        // Rain washes it away.
        case .rain: return .goes(over: 30)
        // Fog is damp, and eats snow faster than dry air does.
        case .fog: return .goes(over: 60)
        // Anything else is mild, and it thaws at its own pace.
        case .leaves, .sakura, .fireflies, .meteors, .clear: return .goes(over: 80)
        }
    }

    /// Rain water: the film on window tops and the puddles on the ground.
    public static func water(under kind: EffectKind) -> Aftermath {
        switch kind {
        case .rain: return .keeps
        case .snow, .hail, .aurora: return .freezes(goneIn: 70)
        // Nothing dries in a fog.
        case .fog: return .goes(over: 120)
        case .leaves, .sakura, .fireflies, .meteors, .clear: return .goes(over: 40)
        }
    }

    /// Fallen leaves or petals of the kind `litter`.
    public static func litter(_ litter: EffectKind, under kind: EffectKind) -> Aftermath {
        if kind == litter { return .keeps }
        switch kind {
        // The first snow covers them where they lie.
        case .snow: return .keeps
        // Rain and hail beat them off the edges.
        case .rain, .hail: return .goes(over: 25)
        case .leaves, .sakura, .fireflies, .meteors, .fog, .aurora, .clear: return .goes(over: 45)
        }
    }

    /// How fast settled snow goes down in this weather, in points of depth a second, for snow
    /// that lies `deepest` points deep at most. Nothing where it keeps.
    public static func thawRate(under kind: EffectKind, deepest: CGFloat) -> CGFloat {
        guard let seconds = snow(under: kind).lifetime, seconds > 0 else { return 0 }
        return deepest / seconds
    }
}
