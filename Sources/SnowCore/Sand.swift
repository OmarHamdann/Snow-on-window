import CoreGraphics
import Foundation

/// The rules of a sandstorm that are not the sand's own: those are `SnowCondition.sand`.
public enum Sandstorm {
    /// The least the wind blows in one, as a share of the hardest the wind setting goes. A
    /// sandstorm in a calm would be no sandstorm.
    public static let leastWind = 0.55

    /// The wind a sandstorm blows with, for a wind setting from -1 to 1: the way the setting
    /// says, and to the right when it says neither, and never less than `leastWind`.
    public static func wind(forSetting wind: Double) -> Double {
        let strength = min(max(abs(wind), leastWind), 1)
        return wind < 0 ? -strength : strength
    }

    /// How thick the haze of blown sand hangs in the air, from 0 to 1, for an Intensity setting.
    public static func haze(forIntensity intensity: Double) -> Double {
        let range = Settings.intensityRange
        let amount = min(max(intensity, range.lowerBound), range.upperBound)
        return min(0.3 + 0.3 * amount, 1)
    }
}

/// The ripples the wind leaves on sand that lies: each a long gentle slope up from the wind
/// and a short steep face in its lee.
public enum Dunes {
    /// From one ripple to the next along the edge, in points.
    public static let wavelength: CGFloat = 22
    /// The most a ripple stands up from trough to crest, in points.
    public static let height: CGFloat = 1.8
    /// The share of a ripple that is its long slope.
    public static let windward: CGFloat = 0.72
    /// Ripples are this share of the depth of the sand at most, so that thin sand has small ones.
    public static let share: CGFloat = 0.3

    /// How far the top of the sand stands above, or lies below, where it would be if it lay smooth.
    /// - Parameters:
    ///   - x: How far along the edge, in points.
    ///   - depth: How deep the sand is there. Where there is none there is no ripple.
    ///   - lee: +1 when the wind blows to the right, -1 when to the left: the steep faces look that way.
    public static func ripple(at x: CGFloat, depth: CGFloat, lee: CGFloat) -> CGFloat {
        guard depth > 0 else { return 0 }
        var phase = (x / wavelength).truncatingRemainder(dividingBy: 1)
        if phase < 0 { phase += 1 }
        if lee < 0 { phase = 1 - phase }
        // Up the long slope and down the short one, rounded at the crest and in the trough.
        let slope = phase < windward ? phase / windward : (1 - phase) / (1 - windward)
        let rounded = slope * slope * (3 - 2 * slope)
        return (rounded - 0.5) * min(height, depth * share)
    }
}
