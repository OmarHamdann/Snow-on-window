import Foundation

/// Things the app does at the press of a key combination, wherever the pointer is.
///
/// The combinations are registered with macOS, which tells the app when one of them is pressed.
/// The app is never shown any other key.
public enum ShortcutAction: String, CaseIterable, Sendable {
    case toggleWeather
    /// Moves on to the next ready-made scene.
    case nextScene
    /// A snowball flies to where the pointer is and breaks there.
    case throwSnowball
    /// A handful of snowballs, one after another, round where the pointer is.
    case snowballFlurry
    /// A fresh snowball to roll, on whatever is under the pointer.
    case rollSnowball
    /// A snowman is built on the ground below the pointer.
    case buildSnowman
    /// A penguin drops in where the pointer is.
    case addPenguin
    case sendSnowplough
    case sendSleigh
    /// Melts away the snow that has settled.
    case clearSnow

    /// The letter on the key, as a US keyboard has it.
    public var key: Character {
        switch self {
        case .toggleWeather: return "W"
        case .nextScene: return "N"
        case .throwSnowball: return "S"
        case .snowballFlurry: return "A"
        case .rollSnowball: return "R"
        case .buildSnowman: return "B"
        case .addPenguin: return "G"
        case .sendSnowplough: return "P"
        case .sendSleigh: return "L"
        case .clearSnow: return "C"
        }
    }

    /// Where the key is on the keyboard, which is what macOS goes by: the same key whichever
    /// keyboard layout is in use.
    public var keyCode: UInt32 {
        switch self {
        case .toggleWeather: return 13
        case .nextScene: return 45
        case .throwSnowball: return 1
        case .snowballFlurry: return 0
        case .rollSnowball: return 15
        case .buildSnowman: return 11
        case .addPenguin: return 5
        case .sendSnowplough: return 35
        case .sendSleigh: return 37
        case .clearSnow: return 8
        }
    }

    /// Whether it only does anything while it is snowing.
    public var needsSnow: Bool { self != .toggleWeather && self != .nextScene }
}

/// The keys held down with a shortcut's letter.
public enum ShortcutModifiers: String, CaseIterable, Sendable {
    case controlOption
    case controlOptionShift
    case controlOptionCommand

    public var usesShift: Bool { self == .controlOptionShift }
    public var usesCommand: Bool { self == .controlOptionCommand }

    /// The signs for the keys, in the order macOS writes them.
    public var symbols: String {
        switch self {
        case .controlOption: return "⌃⌥"
        case .controlOptionShift: return "⌃⌥⇧"
        case .controlOptionCommand: return "⌃⌥⌘"
        }
    }

    /// A whole shortcut as it is written, for example "⌃⌥S".
    public func label(for action: ShortcutAction) -> String {
        symbols + String(action.key)
    }
}
