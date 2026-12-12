import Foundation

/// Things the app does at the press of a key combination, wherever the pointer is.
///
/// The combinations are registered with macOS, which tells the app when one of them is pressed.
/// The app is never shown any other key.
public enum ShortcutAction: String, CaseIterable, Sendable {
    case toggleWeather
    /// Moves on to the next ready-made scene.
    case nextScene
    /// Whatever flies past in the weather of the moment crosses the sky now: the sleigh in
    /// the snow, geese in autumn, and so on.
    case sendFlyBy
    /// Saves a picture of the weather as the app has drawn it.
    case postcard
    /// Mists the glass over round the pointer, as breathing on it does, to write in.
    case breatheOnGlass
    /// Crumbs fall from where the pointer is onto whatever is below it, and the birds come for them.
    case scatterCrumbs
    /// A small whirlwind runs along whatever is below the pointer, lifting what lies there.
    case sendWhirlwind
    /// A paper plane is thrown from where the pointer is, and glides on the wind.
    case throwPaperPlane
    /// A string of soap bubbles from where the pointer is.
    case blowBubbles
    /// A dandelion clock is blown from where the pointer is, and its seeds drift off.
    case blowDandelion
    /// Lights the campfire on the Dock, or puts it out.
    case lightCampfire
    /// Turns the warm lamp under the pointer on or off.
    case warmLamp
    /// A snowball flies to where the pointer is and breaks there.
    case throwSnowball
    /// A handful of snowballs, one after another, round where the pointer is.
    case snowballFlurry
    /// A fresh snowball to roll, on whatever is under the pointer.
    case rollSnowball
    /// A snowman is built on the ground below the pointer.
    case buildSnowman
    /// Snowballs are stacked into a wall, an arch or a snow lantern on the ground below the pointer.
    case buildWithSnowballs
    /// A penguin drops in where the pointer is.
    case addPenguin
    case sendSnowplough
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
        case .sendFlyBy: return "L"
        case .postcard: return "K"
        case .breatheOnGlass: return "H"
        case .scatterCrumbs: return "E"
        case .sendWhirlwind: return "V"
        case .throwPaperPlane: return "T"
        case .blowBubbles: return "O"
        case .blowDandelion: return "D"
        case .lightCampfire: return "F"
        case .warmLamp: return "M"
        case .buildWithSnowballs: return "U"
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
        case .sendFlyBy: return 37
        case .postcard: return 40
        case .breatheOnGlass: return 4
        case .scatterCrumbs: return 14
        case .sendWhirlwind: return 9
        case .throwPaperPlane: return 17
        case .blowBubbles: return 31
        case .blowDandelion: return 2
        case .lightCampfire: return 3
        case .warmLamp: return 46
        case .buildWithSnowballs: return 32
        case .clearSnow: return 8
        }
    }

    /// Whether it only does anything while it is snowing. Those that work whatever the
    /// weather come first in the list.
    public var needsSnow: Bool {
        switch self {
        case .toggleWeather, .nextScene, .sendFlyBy, .postcard, .breatheOnGlass, .scatterCrumbs,
             .sendWhirlwind, .throwPaperPlane, .blowBubbles, .blowDandelion, .lightCampfire, .warmLamp:
            return false
        default: return true
        }
    }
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
