import CoreGraphics
import SnowCore

/// Makes the engine for a kind of weather.
@MainActor
enum EffectFactory {
    static func make(_ kind: EffectKind, size: CGSize) -> EffectEngine {
        switch kind {
        case .snow, .sleet: return SnowEffect(size: size)
        case .rain: return RainEffect(size: size)
        case .hail: return HailEffect(size: size)
        // Sand falls and lies by the rules snow does, so a sandstorm is the snow's engine
        // with sand in it.
        case .sandstorm: return SnowEffect(size: size, sand: true)
        case .leaves: return DriftEffect(size: size, kind: .leaves, style: .leaves, look: .leaves())
        case .sakura: return DriftEffect(size: size, kind: .sakura, style: .sakura, look: .sakura())
        case .fireflies: return FireflyEffect(size: size)
        case .meteors: return MeteorEffect(size: size)
        case .fog: return FogEffect(size: size)
        case .cloudy: return CloudyEffect(size: size)
        case .aurora: return AuroraEffect(size: size)
        case .clear: return ClearSkyEffect(size: size)
        }
    }
}
