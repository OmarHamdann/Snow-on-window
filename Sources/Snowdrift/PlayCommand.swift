import Foundation
import SnowCore

/// The on/off choices added since version 3, which the menu and the settings window both offer.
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
    /// Clouds drift over the weather that has them.
    case clouds
    /// Drops of rain land on the glass of the screen and run down it.
    case rainOnGlass
    /// The glass mists over in damp weather, and the pointer wipes it.
    case mistedGlass
    /// Grass, flowers and mushrooms come up on window tops and the Dock after rain.
    case garden
    /// A small whirlwind crosses now and then, lifting what lies in its way.
    case whirlwinds
    /// Shooting stars on their own nights, the longest night, and the full moon on the snow.
    case skyCalendar
    /// What is lying when the app is closed is still lying when it is opened again.
    case remembersSnow
    /// A campfire burns on the Dock.
    case campfire
    /// A warm lamp goes about with the pointer.
    case warmLamp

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
        case .clouds: return \.clouds
        case .rainOnGlass: return \.rainOnGlass
        case .mistedGlass: return \.mistedGlass
        case .garden: return \.garden
        case .whirlwinds: return \.whirlwinds
        case .skyCalendar: return \.skyCalendar
        case .remembersSnow: return \.remembersSnow
        case .campfire: return \.campfire
        case .warmLamp: return \.warmLamp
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
        case .clouds: return L10n.text("switch.clouds", "Clouds with the Weather")
        case .rainOnGlass: return L10n.text("switch.rainOnGlass", "Rain on the Glass")
        case .mistedGlass: return L10n.text("switch.mistedGlass", "Misted Glass")
        case .garden: return L10n.text("switch.garden", "A Garden After Rain")
        case .whirlwinds: return L10n.text("switch.whirlwinds", "Whirlwinds")
        case .skyCalendar: return L10n.text("switch.skyCalendar", "The Sky's Own Calendar")
        case .remembersSnow: return L10n.text("switch.remembersSnow", "The Snow Remembers")
        case .campfire: return L10n.text("switch.campfire", "Campfire on the Dock")
        case .warmLamp: return L10n.text("switch.warmLamp", "Warm Lamp under the Pointer")
        }
    }

    /// A line or two of explanation, for under the switch or when the pointer rests on it.
    var localizedTip: String {
        switch self {
        case .animals:
            return L10n.text(
                "switch.animals.tip",
                "An animal comes out in some kinds of weather: a frog in the rain, a hedgehog among the leaves, butterflies in the blossom, an owl on starry nights, and a fox in the snow, which dives into it where it is deep. By day small birds come down onto windows and the Dock, and in the rain a duck and her ducklings paddle on any puddle wide enough for them. While Weather Plays with the Pointer is on they notice it: the frog hops away, the hedgehog rolls up, the owl flies off, the birds go up, the fox moves off, and a butterfly settles on the pointer when it has been still for a while."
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
        case .clouds:
            return L10n.text(
                "switch.clouds.tip",
                "Clouds drift across the top of the screen in the weather that has them: dark over rain and hail, pale over snow, a few over falling leaves. They gather when that weather comes on and break up, one at a time, after it has gone. The Wind setting carries them along, and lightning lights them. The kind of weather called Clouds has them whether this is on or not."
            )
        case .rainOnGlass:
            return L10n.text(
                "switch.rainOnGlass.tip",
                "In rain, sleet, hail and fog, drops land on the glass of the screen itself. They sit there until they dry, or grow heavy and run down in fits and starts, leaving a trail that dries behind them and taking the drops in their way with them."
            )
        case .mistedGlass:
            return L10n.text(
                "switch.mistedGlass.tip",
                "Damp and cold mist the glass of the screen over: a little in snow, more in rain, sleet and hail, and most in fog. Move the pointer through the mist to wipe it clear or to write in it; it comes back in under a minute. It is never thick: what is behind it can always be read. Breathe on the Glass works whether this is on or not."
            )
        case .garden:
            return L10n.text(
                "switch.garden.tip",
                "Rain wets the tops of the windows and the Dock, and a garden comes up there over a few minutes: grass first, then small flowers, and mushrooms last. It goes on growing for a while after the rain has stopped, and stays through fine weather. Snow, sleet or hail kills it, a few plants at a time. Shake a window hard and some of what grows on it is knocked back to shoots; move it gently and nothing happens."
            )
        case .skyCalendar:
            return L10n.text(
                "switch.skyCalendar.tip",
                "At night the sky keeps its own calendar. On the nights of the eight great yearly showers, the Perseids in August and the Geminids in December among them, shooting stars cross the screen, all of one shower flying the same way. On the longest night of the year the sky is full of stars. And on the two or three nights round every full moon the moon is up, and settled snow glitters in its light. All of it is worked out on this Mac from the date. It shows wherever the weather leaves some sky to be seen."
            )
        case .remembersSnow:
            return L10n.text(
                "switch.remembersSnow.tip",
                "Snow that is lying when Snowdrift is closed is still lying when it is opened again, on the same windows, if it is still snowing then and no more than three days have gone by. It goes on falling while nobody is looking: after the Mac has slept, or the app has been closed a while, everything is deeper. Sleet and sand are kept the same way. What is lying is written to a small file in the app's own folder on this Mac."
            )
        case .campfire:
            return L10n.text(
                "switch.campfire.tip",
                "A campfire burns on the Dock, or at the bottom of the screen where no Dock is to be seen. Snow near it melts and drips away, so that it stands in a clear patch. A snowman nearby sags, and straightens again once the fire is out. The fox comes and curls up beside it, and penguins standing on the same edge gather round. It burns low in rain, sleet and hail."
            )
        case .warmLamp:
            return L10n.text(
                "switch.warmLamp.tip",
                "A pool of warm light goes about with the pointer. Hold it near settled snow and the snow melts into a hollow and drips. Hold it on a snowman and the snowman melts right down, and grows back when the lamp is taken away. A snowball lying under it melts, and the mist on the glass dries round it."
            )
        case .whirlwinds:
            return L10n.text(
                "switch.whirlwinds.tip",
                "In snow, a sandstorm, autumn leaves and cherry blossom, a small whirlwind forms now and then. It runs along the top of a window, the Dock or the bottom of the screen, lifts what lies in its way, drops it further on, and dies away. One can be sent at any time, in any weather, with Send a Whirlwind, even with this switched off."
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
    /// A wall, an arch or a lantern goes up, built of snowballs.
    case buildWall
    case buildArch
    case buildLantern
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
        case .buildWall: return L10n.text("play.buildWall", "Build a Snow Wall")
        case .buildArch: return L10n.text("play.buildArch", "Build a Snow Arch")
        case .buildLantern: return L10n.text("play.buildLantern", "Build a Snow Lantern")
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
        case .buildWall:
            return L10n.text(
                "play.buildWall.tip",
                "A wall of snowballs goes up, three courses laid like bricks, on top of a window, on the Dock or at the bottom of the screen. The balls roll in gathering the snow that lies there. A snowball knocks out the ball it hits and whatever rested on it, and a hard shake of the window takes the top off. What falls breaks and is snow again."
            )
        case .buildArch:
            return L10n.text(
                "play.buildArch.tip",
                "Two pillars of snowballs with a round span over them, wide enough for a penguin to walk under. Knock out the keystone, or anything the span stands on, and the whole span comes down."
            )
        case .buildLantern:
            return L10n.text(
                "play.buildLantern.tip",
                "A cone of snowballs with a doorway at the foot and a candle inside, which glows at night. With too little of it left standing the candle goes out. Like everything built of snow it thaws by the fire, under the warm lamp and when the snow stops."
            )
        case .showPostcards:
            return L10n.text(
                "play.showPostcards.tip",
                "Postcards are kept in a folder of Snowdrift's own. This opens it in the Finder."
            )
        }
    }
}
