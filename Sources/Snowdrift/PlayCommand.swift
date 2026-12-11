import Foundation
import SnowCore

/// The on/off choices added in version 3, which the menu and the settings window both offer.
enum PlaySwitch: String, CaseIterable {
    /// A frog in the rain, a hedgehog among the leaves, butterflies in the blossom, an owl at night.
    case animals
    /// Rain, hail and wind can be heard, and thunder follows lightning.
    case sounds
    /// The pointer leaves furrows in settled snow.
    case snowDrawing
    /// A stack of tin cans to knock down with snowballs.
    case tinCans
    /// A row of ice skittles to bowl snowballs at.
    case skittles
    /// Something crosses the sky now and then.
    case flyBys
    /// A kite on a string held by the pointer.
    case kite
    /// Paper boats on the puddles the rain leaves.
    case paperBoats

    /// The setting it turns on and off.
    var setting: ReferenceWritableKeyPath<Settings, Bool> {
        switch self {
        case .animals: return \.animals
        case .sounds: return \.sounds
        case .snowDrawing: return \.drawsInSnow
        case .tinCans: return \.tinCans
        case .skittles: return \.skittles
        case .flyBys: return \.flyBys
        case .kite: return \.flyKite
        case .paperBoats: return \.paperBoats
        }
    }
}

@MainActor
extension PlaySwitch {
    var localizedName: String {
        switch self {
        case .animals: return L10n.text("switch.animals", "Animals")
        case .sounds: return L10n.text("switch.sounds", "Sounds")
        case .snowDrawing: return L10n.text("switch.snowDrawing", "Draw in the Snow")
        case .tinCans: return L10n.text("switch.tinCans", "Tin Cans to Knock Down")
        case .skittles: return L10n.text("switch.skittles", "Ice Skittles to Bowl At")
        case .flyBys: return L10n.text("switch.flyBys", "Fly-Bys")
        case .kite: return L10n.text("switch.kite", "Fly a Kite")
        case .paperBoats: return L10n.text("switch.paperBoats", "Paper Boats on Puddles")
        }
    }

    /// A line or two of explanation, for under the switch or when the pointer rests on it.
    var localizedTip: String {
        switch self {
        case .animals:
            return L10n.text(
                "switch.animals.tip",
                "An animal comes out in some kinds of weather: a frog in the rain, a hedgehog among the leaves, butterflies in the blossom, and an owl on starry nights. While Weather Plays with the Pointer is on they notice it: the frog hops away, the hedgehog rolls up, the owl flies off, and a butterfly settles on the pointer when it has been still for a while."
            )
        case .sounds:
            return L10n.text(
                "switch.sounds.tip",
                "The weather can be heard: rain and hail falling, the wind when it blows, thunder a moment after lightning, and crickets on summer nights. Snow falls silently. Snowdrift makes every sound itself; nothing is recorded and nothing is listened to."
            )
        case .snowDrawing:
            return L10n.text(
                "switch.snowDrawing.tip",
                "Move the pointer gently through settled snow and it leaves a furrow, as a finger does, with the snow heaped up beside it. Fresh snow fills it in again. A brisk sweep still rolls a snowball."
            )
        case .tinCans:
            return L10n.text(
                "switch.tinCans.tip",
                "While it snows, six tin cans stand in a pyramid on top of a window. Knock them down with snowballs: throw one with a click or its shortcut, or pick one up and throw it. Take one from the bottom and what stood on it comes down too. The board beside them counts your snowballs and, beside the star, shows the fewest you have ever needed. Shake the window hard and they fall off; move it gently and they stay."
            )
        case .skittles:
            return L10n.text(
                "switch.skittles.tip",
                "While it snows, five skittles of ice stand in a row at the bottom of the screen. Sweep the pointer through the snow to roll a snowball and send it at them, or throw one. A ball that is rolling fast enough goes through the lot; a slow one stops at the first. The board keeps the score as it does for the cans."
            )
        case .flyBys:
            return L10n.text(
                "switch.flyBys.tip",
                "Every few minutes something crosses the sky: a sleigh in the snow, wild geese among the autumn leaves and in the rain, a runaway kite in the blossom, a hot-air balloon among the fireflies and on clear days, and a comet on starry nights. Nothing flies in hail or fog."
            )
        case .kite:
            return L10n.text(
                "switch.kite.tip",
                "A kite flies on a string from the pointer, in any weather. The Wind setting decides which way it streams and how high it stands; when that is calm a light breeze still holds it up. Pull it into the wind and it climbs; run with the wind and it sinks. Take the pointer to another screen and it gets away."
            )
        case .paperBoats:
            return L10n.text(
                "switch.paperBoats.tip",
                "When the rain has filled a puddle at the bottom of the screen, a paper boat is set on it. The wind blows it across; in still air it drifts about. While Weather Plays with the Pointer is on, bring the pointer down beside it and it is pushed away. When its puddle dries up it is left aground."
            )
        }
    }
}

/// The things there are to do that have no keyboard shortcut of their own. The menu and the
/// settings window each offer them, and ask first whether they can be done just now.
enum PlayCommand: String, CaseIterable {
    /// A chick drops in beside a grown penguin.
    case addChick
    /// Every snowman gets back whatever it is missing.
    case dressSnowmen
    /// A few fireworks go up, whatever the day.
    case fireworks
    /// An igloo goes up for the penguins.
    case buildIgloo
    /// And comes down again.
    case removeIgloo
    /// Opens the folder the postcards are kept in.
    case showPostcards
}

@MainActor
extension PlayCommand {
    var localizedName: String {
        switch self {
        case .addChick: return L10n.text("play.addChick", "Add a Penguin Chick")
        case .dressSnowmen: return L10n.text("play.dressSnowmen", "Dress the Snowmen")
        case .fireworks: return L10n.text("play.fireworks", "Set Off Fireworks")
        case .buildIgloo: return L10n.text("play.buildIgloo", "Build an Igloo")
        case .removeIgloo: return L10n.text("igloo.remove", "Take Down the Igloo")
        case .showPostcards: return L10n.text("play.showPostcards", "Show Postcards in Finder")
        }
    }

    /// A line of explanation to show when the pointer rests on it.
    var localizedTip: String? {
        switch self {
        case .addChick:
            return L10n.text(
                "play.addChick.tip",
                "A chick drops in beside a grown penguin and keeps close to it from then on. There has to be a grown penguin out for it to follow."
            )
        case .dressSnowmen:
            return L10n.text(
                "play.dressSnowmen.tip",
                "A snowman's hat, scarf, carrot and stick arms each come off: take hold of one with the mouse and pull. Let it go over another snowman to put it on that one, or toss it. A snowball on the head knocks a hat off, and now and then a gust takes one. This gives every snowman back whatever it is missing."
            )
        case .fireworks:
            return L10n.text(
                "play.fireworks.tip",
                "A few fireworks go up over the desktop, whatever the day and whatever the weather."
            )
        case .buildIgloo:
            return L10n.text(
                "play.buildIgloo.tip",
                "An igloo goes up at the bottom of the screen, block by block, out of the snow lying there. At night and in a blizzard the penguins that can walk to it go indoors, and a lamp is lit. Click the igloo to knock: they come out to see who it is. There has to be a penguin out to build it for."
            )
        case .removeIgloo:
            return nil
        case .showPostcards:
            return L10n.text(
                "play.showPostcards.tip",
                "Postcards are kept in a folder of Snowdrift's own. This opens it in the Finder."
            )
        }
    }
}
