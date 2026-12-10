# Snowdrift

A menu bar app for macOS that draws weather over your desktop. Snow falls in front of everything, settles along the tops of your windows, the Dock and desktop widgets, and rides along when you move a window: it comes off only if you fling or shake it. Clicks pass straight through it.

"Snowdrift" and the bundle identifier `local.snowdrift.Snowdrift` are working placeholders. Change both before giving the app to anyone (see [Releasing](#releasing)).

## New in version 2

- **Penguins.** A penguin drops in and makes itself at home on your window tops, the Dock and the bottom of the screen. It waddles about, flaps, watches the pointer, rides along on a window you move, and slides away on its belly if you jerk the window from under it. Pick it up, put it down, or bowl it over with a snowball (see [Penguins](#penguins)).
- **Hail.** A seventh kind of weather: hailstones that come down fast, bounce off window tops and the Dock, and melt where they stop.
- **Gusty wind.** The wind now rises and dies away by itself. A squall blows the loose top of the snow off your windows and lifts leaves and petals back into the air.
- **Clear the Snow.** One command melts everything that has settled.
- **Scenes.** Nine ready-made kinds of day, such as Blizzard, Thunderstorm and Starry Night, each a single choice.
- **Automatic Weather.** The scene changes by itself, with the seasons or every so often. It goes by the calendar, not by a forecast: the app still never connects to the internet.
- **Three more keyboard shortcuts:** ⌃⌥N for the next scene, ⌃⌥G for a penguin, ⌃⌥C to clear the snow.

## What it does

- **Seven kinds of weather:** snow, rain (with lightning now and then, and an optional rainbow when it stops), hail that bounces off whatever it lands on, autumn leaves, sakura petals, fireflies, and shooting stars that burst into sparks where they land.
- **Scenes and automatic weather:** nine ready-made scenes that set the kind of weather, its strength and the wind in one go, and an option to have the scene change by itself (see [Scenes and automatic weather](#scenes-and-automatic-weather)).
- **Weather that plays with the pointer:** leaves and petals are swept into the air as the pointer brushes past, and fireflies gather round it when it rests.
- **Settles on real things:** window tops, desktop widgets, the Dock and the bottom of the screen. Close a window and what was on it falls.
- **Holds on like the real thing:** what has settled on a window stays on it when the window moves, is resized, or goes behind another window. How hard you move the window is what counts, not how far (see [Snow on a moving window](#snow-on-a-moving-window)).
- **Intensity and wind** sliders, gusts that come and go by themselves, and an on/off switch for each screen.
- **Winter extras** while it snows: click anywhere to throw a snowball, a snowplough that clears the Dock, a sleigh that flies past now and then, penguins, and snowmen. Sweep the pointer through settled snow and it rolls up into a snowball; stack three and you have a snowman. Or have one built for you, from three snowballs that roll in and stack up. Drag a snowman anywhere: let go over a window and it stands on the window and rides along with it.
- **Snowballs and snowmen with weight:** a snowball falls, rolls on until the snow slows it, runs into other snowballs, and goes off the end of whatever it is on. One that comes down hard breaks, and what it was made of falls as snow and settles again. A snowman rocks when its window is moved or a snowball hits it; hit or shaken hard enough it goes over and comes apart into snowballs (see [Snowballs and snowmen](#snowballs-and-snowmen)).
- **Penguins** that walk about on your windows, ride along when a window moves, and can be picked up, dropped, thrown and bowled over (see [Penguins](#penguins)).
- **Keyboard shortcuts** that work from any app: throw a snowball, let fly a flurry of them, roll a snowball, build a snowman, add a penguin, send the snowplough or the sleigh, clear the snow, step to the next scene, or turn the weather on and off (see [Keyboard shortcuts](#keyboard-shortcuts)).
- **Painted wallpapers** that change with the weather, if you switch that on. Your own wallpaper comes back when you switch it off.
- **Light on the Mac:** pauses when the screen is locked, asleep or covered by a full-screen app; halves itself on battery or in Low Power Mode, or pauses on battery if you prefer.
- **English and Arabic,** with the menu and settings window laid out right to left in Arabic.
- **Private:** works entirely on your Mac and never connects to the internet.

## Requirements

- macOS 14 or later, Apple silicon or Intel.
- To build: the Xcode Command Line Tools (`xcode-select --install`). Xcode itself is not needed.

## Build and run

```bash
./Scripts/build-app.sh
```

```bash
open build/Snowdrift.app
```

A snowflake appears in the menu bar; there is no Dock icon. Click the snowflake for the menu, or choose **Settings…** from it for the settings window.

Other ways to build:

| Command | Result |
|---|---|
| `./Scripts/build-app.sh` | Optimised app for this Mac's processor |
| `./Scripts/build-app.sh --universal` | One app for both Apple silicon and Intel |
| `./Scripts/build-app.sh --debug` | Unoptimised build |
| `swift test` | Runs the unit tests |

The app built this way is signed "ad hoc": it runs on the Mac that built it. To share it, see [Releasing](#releasing).

## Using it

**The menu** has everything for day-to-day use: turn the weather on or off, pick a kind or a scene, drag the intensity and wind sliders, and reach the winter extras. The top line says what the weather is doing and, if it is held back, why (for example "Snowing lightly: on battery").

**The settings window** has the same options with room to explain them, plus three that are only there:

- **Open at Login.** macOS shows its own notice the first time, saying a login item was added. You can also manage it in System Settings › General › Login Items.
- **Hide from screenshots and screen sharing.** On by default, so the weather stays out of your screenshots and calls where macOS allows it.
- **Language.** Follows your Mac, or pick English or Arabic. The change shows at once.

**Snowmen** stand in front of everything, on the bottom of the screen, the Dock or the top of a window. Choose **Build a Snowman** to have one rolled together. Drag one to move it: wherever you let go, it drops onto whatever is below. One standing on a window rides along when the window moves, steps out of sight while its spot is covered by another window, and drops down if the window is closed. Click a snowman for a wave; right-click it to remove it. They are out only while it snows, and remember where you left them.

**Rolling your own.** Once some snow has settled, sweep the pointer sideways through it, along the Dock, the bottom of the screen or the top of a window. No clicking: the snow rolls up into a ball in front of the pointer, and the ball grows as you keep going, taking the snow it passes over with it. Come at a ball from the other side and you push it back the other way. Stop pushing and it rolls on a little by itself; push it off the end of a window and it falls to whatever is below.

A snowball can also be picked up with the mouse:

- **Drag it along the snow** and it rolls and grows, the same as sweeping. Pull upward to lift it off.
- **Let go over another ball** and it sits on top, as long as it is not bigger than the one below. The third one turns the stack into a snowman, as big or as small as its bottom ball.
- **Let go mid-swing** and it is thrown. It breaks on whatever it comes down on or hits, and its snow lands there. Lobbed gently onto a stack, it settles there.
- **Let go in the air** and it drops, and breaks where it lands. To put a ball down in one piece, let go while it is resting on the snow or on another ball.
- **Let go while dragging it along the snow** and it rolls on at the speed your hand was going.

A short brush through the snow does nothing; a ball forms only after a sweep of some length, so ordinary pointer movement does not litter the screen. Snowballs left alone melt after a while (tiny ones within a minute), and all of them melt when the snow stops or the app quits. **Roll Snowballs with the Pointer** in Winter Extras switches the sweeping off; **Roll a Snowball** drops a ready-made one.

### Scenes and automatic weather

**A scene** sets the kind of weather, how heavy it is, the wind and the gusts in one go. There are nine: Gentle Snowfall, Blizzard, Light Shower, Thunderstorm, Hailstorm, Autumn Breeze, Blossom Drift, Summer Night and Starry Night. Pick one from **Scenes** in the menu or in the settings window. **Next Scene** steps through them in that order, and switches the weather on if it was off. Move a slider afterwards and the settings window shows the scene as Custom.

**Automatic Weather** changes the scene by itself:

- **Follow the Seasons** chooses, about once an hour, something that suits the month and the time of day. In winter that is snow, a blizzard or hail; in spring, blossom or a shower; in summer, showers and thunderstorms by day and fireflies by night; in autumn, leaves, showers and the odd thunderstorm. Shooting stars are kept for the night, which runs from seven in the evening to six in the morning.
- **New Scene Every 15 Minutes** and **New Scene Every Hour** take any of the nine at random, never the same one twice running. Fireflies and shooting stars can come up by day this way.

Following the seasons goes by this Mac's clock and calendar, and by the region chosen in System Settings, which says which way round the seasons are: in Australia, January is summer. It is not a forecast, and nothing is looked up on the internet. Weather you choose by hand stays for a full turn before it next changes by itself.

**Gusty Wind** is on to begin with. Every so often a squall comes through: the wind rises over a few seconds, blows hard, and dies away, the way the wind is set, or from either side in a calm. While it blows:

- snow, rain and hail slant over;
- **the loose top of the snow on a window is blown off it** and comes down further along, on whatever is below. Only deep snow loses anything: what lies below about seventeen points is sheltered, and so is everything on the Dock and the bottom of the screen;
- **leaves and petals lying on a window are lifted** into the air and flutter down again somewhere else.

**Clear the Snow**, in Winter Extras, melts everything that has settled, on every screen, in a second or two. Snowmen, snowballs and penguins stay, and new snow starts to settle straight away.

**Hail** comes down fast and nearly straight. Each stone bounces off the first thing in its way, a window top, the Dock or the bottom of the screen, a little lower each time, sometimes over the end of a window and down to whatever is below. Then it lies a moment and melts. Hail does not pile up. Some stones fall in front of the windows and pass them, the rest land on them.

### Penguins

Penguins are out while it snows, up to six at a time, each dressed a little differently. Choose **Add a Penguin** in Winter Extras and one drops in near the middle of the screen; with the keyboard shortcut it drops onto whatever is below the pointer.

**Left alone, a penguin**

- **stands about, flaps its flippers, and waddles** along the edge it is on and back, stopping for a breather after every walk;
- **keeps to its edge.** It turns back before the end of a window, and walks round nothing: a snowman, a snowball or another penguin in its way is as far as it goes;
- **stops and looks at the pointer** when it comes close.

**With the mouse**

- **Click it** and it hops and flaps. Click one that is lying down and it gets up.
- **Drag it** to carry it; it wriggles in the hand. Put it down on an edge and it stands there. Let go in the air and it falls to whatever is below: from higher than about sixty points it lands flat on its belly, lies there a moment, and gets up. Let go mid-swing and it is thrown.
- **Right-click it** to remove it. **Remove All Penguins** sends them all away.

**On a window**

- **It rides along** when the window moves, steps out of sight while its spot is covered by another window, and drops down if the window is closed.
- **An ordinary drag does not upset it.** Jerk or shake the window and it loses its footing, goes down on its belly and slides, off the end of the window if it has far enough to go.
- **A snowball that hits it hard enough bowls it over,** whether rolled into it or thrown at it. The harder and bigger the ball, the further the penguin slides, and a ball that hits one loses most of its speed.

Penguins remember where you left them from one launch to the next.

### Snowballs and snowmen

A loose snowball and a standing snowman are worked out as things with weight, not as pictures that are put somewhere.

**A snowball**

- **falls in an arc** when it is let go or runs off the end of a window, the Dock or anything else;
- **rolls on** after a push, turning as it goes and picking up the snow it rolls through, until the snow slows it to a stop;
- **knocks into other snowballs** and passes its speed on to them, so a row of them can be bowled along;
- **stays put on a window that is moved at an ordinary pace,** and is set rolling by one that is jerked or shaken;
- **breaks when it comes down hard.** A short drop it survives; a fall of about a hundred points or more, a throw, or being let go in the air by hand breaks it. Everything it was made of flies out as lumps of snow that keep the ball's speed, fall, and settle on the piles like any other snow. Roll a big ball out of the snow on one window, throw it at another, and the snow has moved house.

**A snowman, or a stack of two snowballs,**

- **rocks on its bottom ball** when its window is moved, when a snowball hits it, when it lands, and when you click it, then steadies itself;
- **rides out ordinary window moves.** A brisk drag leans it a few degrees and no more;
- **goes over when it is hit or shaken hard enough:** a big snowball thrown hard, or a window shaken violently under it. It comes apart into its snowballs, which roll and fly off like any others, and can be stacked into a snowman again;
- **lands whole** when you carry it and let go, and when what it stood on goes away. Landing hard, it throws up some of the snow it lands in.

The snowballs the weather throws when you click (or press the shortcut) count too: one that lands on a snowman makes it flinch and rock, and one that lands on a loose snowball shoves it.

**Throw a Snowball** and **Snowball Flurry** in Winter Extras throw one snowball, or seven in quick succession, at the pointer if a shortcut was pressed and at a spot in the middle of the screen otherwise.

### Keyboard shortcuts

These work whichever app is in front. The snowball and snowman ones act where the pointer is.

| Keys | What happens |
|---|---|
| ⌃⌥W | Turn the weather on or off |
| ⌃⌥N | Next scene |
| ⌃⌥S | Throw a snowball at the pointer |
| ⌃⌥A | Snowball flurry: seven in quick succession around the pointer |
| ⌃⌥R | Roll a snowball: one drops onto whatever is below the pointer |
| ⌃⌥B | Build a snowman on the bottom of the screen, below the pointer |
| ⌃⌥G | Add a penguin: one drops onto whatever is below the pointer |
| ⌃⌥P | Send the snowplough along the Dock |
| ⌃⌥L | Send the sleigh across the sky |
| ⌃⌥C | Clear the snow that has settled |

All but the first two work only while it is snowing, and are taken from the keyboard only then; the rest of the time those keys are left to other apps. In **Settings › Keyboard Shortcuts** you can hold ⌃⌥⇧ or ⌃⌥⌘ with the letter instead, or switch the shortcuts off. The menu shows each one beside its command. If macOS will not hand one of them over, the settings window says which.

### Snow on a moving window

Settled snow holds on to its window by friction, the way snow lies on a tray you are carrying.

- **Move a window at any ordinary pace** and all of its snow goes with it, however far you take it.
- **Jerk it sideways** and the snow is left behind for a moment: it slides back along the window top, and what reaches the end goes over it. A brisk drag loses a trickle from the trailing end; a flick loses between a tenth and a quarter.
- **Stop it dead** and the snow slides on forwards instead, off the leading end.
- **Shake it** and loose snow flies up as well. Shaken gently it drops back on the pile; shaken hard it tumbles off the ends, about a third of it in two seconds.
- **Pull it down fast** and the snow is left hanging in the air, then comes down and settles on the window again.
- **Stop it hard on the way up** and the snow hops and lands back.
- **Slide another window over it**, or drag it partly off the screen, and the hidden snow stays where it is and shows again later. Nothing new lands on the hidden part.
- **Resize it** and the snow stays where it lies on the screen. Only snow left with no window top under it falls.
- **Open Mission Control,** or let the system zoom the windows for a moment, and the snow waits. The windows shrink only for show, so each is taken to be where it rested until it is back there. While the weather itself is out of sight nothing on the windows changes at all.

While a window is being dragged, what lies on it is drawn on it frame by frame, so it stays with the window instead of trailing after it. What becomes of it (holding on, sliding, falling) is still worked out from how hard the window was moved.

Leaves and petals lying on a window follow the same rules, a little more loosely: they let go sooner, and one flicked into the air flutters down wherever it will.

The grip is far stronger than gravity alone would give at this scale, on purpose. A window is thrown about much harder for its size than any real ledge, and with true-to-scale friction every drag would leave the snow behind.

**Lightning** is a brief, faint flicker, off if you have asked macOS to reduce motion, and it has its own switch.

## Privacy and permissions

Snowdrift asks for **no permissions**: not Screen Recording, not Accessibility, not Input Monitoring.

What it reads, all of it on your Mac:

| What | Why | How |
|---|---|---|
| Position, size and stacking order of on-screen windows | To know where snow can land, and to keep it on a window that is being moved | The public window list (`CGWindowListCopyWindowInfo`), read a few times a second, and for a window that is moving right now the same call for that one window in every frame. Titles and contents are never read, which is why no Screen Recording permission is needed. |
| The Dock's size, position and number of icons | To estimate where the top of the Dock is | The Dock's own preferences and the list of running apps. The exact outline would need Accessibility permission, so it is estimated instead. |
| Power source and Low Power Mode | To ease off on battery | The system's power information |
| Where you click (left button only) | To throw a snowball there | Only while "Throw Snowballs on Click" is on and it is snowing. The click still goes to whatever you clicked. |
| That one of its own keyboard shortcuts was pressed | To throw a snowball, build a snowman and so on from any app | The shortcuts are registered with macOS as hot keys, and macOS tells the app only that one of them was pressed. Nothing else you type ever reaches the app, which is why no Input Monitoring or Accessibility permission is needed. Only while "Use keyboard shortcuts" is on. |
| Where the pointer is | So leaves scatter, fireflies gather and snow rolls into snowballs | Only while "Weather Plays with the Pointer" or, in snow, "Roll Snowballs with the Pointer" is on. Its position and whether a mouse button is down are read up to 60 times a second; nothing about what it is over, and no keys. |
| Where the pointer is, while penguins are out | So a penguin stops and looks when the pointer comes close | Its position only, read ten times a second, and only while it is snowing and there is at least one penguin. A click on a penguin, and a drag that starts on one, go to the app, as with a snowman; every other click goes to whatever is under it. |
| The month, the hour, and the region set in System Settings | To choose weather that suits the season and the time of day | Only while Automatic Weather is on. The region is used for one thing: to tell whether the seasons are the southern way round. Nothing is looked up or sent anywhere. |
| Your current wallpaper's file location | To put it back afterwards | Only while "Change Wallpaper with the Weather" is on |

What it stores:

- Settings, in `~/Library/Preferences/local.snowdrift.Snowdrift.plist`. Where each snowman and penguin stands is kept there too, and when the weather last changed by itself.
- Painted wallpapers, in `~/Library/Application Support/Snowdrift/Wallpapers` (created the first time you switch wallpapers on).

It makes no network connections. The source contains no networking code, and there are no analytics, telemetry or update checks.

To remove every trace: switch off Open at Login and the wallpaper option, quit, delete the app, then:

```bash
defaults delete local.snowdrift.Snowdrift
```

```bash
rm -rf ~/Library/Application\ Support/Snowdrift
```

## How it is built

A Swift package with two parts. `SnowCore` holds the logic and has no user interface, so it can be unit-tested; `Snowdrift` is the app.

| Component | File | Job |
|---|---|---|
| `WindowTracker` | `Sources/SnowCore/WindowTracker.swift` | Reads the window list and reports what moved, appeared or closed. Reads often while you are dragging something, and as rarely as every two seconds when nothing is happening. |
| `PhysicsSurfaces` | `Sources/SnowCore/PhysicsSurfaces.swift` | Turns the window list into the edges things can land on, leaving out the parts hidden by windows in front. |
| `SnowSimulation`, `DriftSimulation`, `RainField`, `HailField`, `FireflySwarm`, `MeteorShower` | `Sources/SnowCore/` | The weather itself: where every flake, leaf, drop, hailstone, firefly and shooting star is, and how the piles build and fall. |
| `Wind` | `Sources/SnowCore/Wind.swift` | The steady wind, its small gusts, and the squalls that come through every so often. |
| `WeatherScene`, `WeatherForecaster`, `Season` | `Sources/SnowCore/WeatherScene.swift` | The nine scenes and what each sets, and when the weather changes by itself and what to. |
| `LedgeMotion`, `RestingLoad` | `Sources/SnowCore/LedgePhysics.swift` | How fast a window top is really moving, worked out from where the window list says it is, and how what lies on it holds on, slides or is left in the air. |
| `ScalingHold` | `Sources/SnowCore/ScalingHold.swift` | Tells a window the system is shrinking for show (Mission Control and the like) from one that is really being resized, and reports it as still where it rested. |
| `SnowmanBuild`, `Perching` | `Sources/SnowCore/SnowmanBuild.swift` | How a snowman is rolled together, and what a snowman let go in mid-air lands on. |
| `RolledSnowball`, `SnowballStack`, `SnowSweep`, `ThrownSnowball` | `Sources/SnowCore/Snowball.swift` | How a snowball grows and turns as it rolls, when the pointer is sweeping or pushing one, how a thrown one flies, and the rules for stacking three into a snowman. |
| `SnowballBody`, `SnowmanBalance`, `SnowballBurst` | `Sources/SnowCore/SnowballBody.swift` | One snowball as a thing with weight (falling, rolling, slowing, breaking), how a snowman rocks and when it goes over, and the lumps of snow a broken ball becomes. |
| `SnowballField` | `Sources/SnowCore/SnowballField.swift` | Every loose snowball and standing snowman together: what each is on, what runs into what, and what the edges moving under them do to them. |
| `PenguinMind`, `PenguinGround`, `PenguinSlide`, `PenguinFall`, `PenguinKnock` | `Sources/SnowCore/Penguin.swift` | What a penguin does next, where on its edge it can walk, how a belly slide and a fall go, and what a snowball does to it. |
| `ShortcutAction`, `ShortcutModifiers` | `Sources/SnowCore/Shortcuts.swift` | The things a keyboard shortcut can do, and the keys for each. |
| `Settings` | `Sources/SnowCore/Settings.swift` | Everything the user can choose, kept in `UserDefaults`. |
| `EffectEngine` | `Sources/Snowdrift/EffectEngine.swift` | The protocol each kind of weather implements (`SnowEffect`, `RainEffect`, `HailEffect`, `DriftEffect`, `FireflyEffect`, `MeteorEffect`). |
| `SnowmanStage` | `Sources/Snowdrift/SnowmanStage.swift` | The snowmen and loose snowballs: small windows of their own that can be picked up, and that follow whatever they stand on. Draws what `SnowballField` works out. |
| `PenguinStage`, `PenguinFigure` | `Sources/Snowdrift/` | The penguins: all of those on a screen are layers in one see-through window the size of the screen, which takes a click only where a penguin is drawn. |
| `HotKeys` | `Sources/Snowdrift/HotKeys.swift` | Registers the keyboard shortcuts with macOS and reports when one is pressed. |
| `OverlayWindowController` | `Sources/Snowdrift/OverlayWindowController.swift` | One transparent, click-through window per screen, above other windows and on every Space. Keeps what lies on a window that is being dragged in step with it, frame by frame. |
| `OverlayManager` | `Sources/Snowdrift/OverlayManager.swift` | Keeps one overlay per screen, and decides when to run, ease off or pause. |
| `MenuBarController` | `Sources/Snowdrift/MenuBarController.swift` | The menu bar icon and its menu. |
| `SettingsView`, `SettingsWindowController` | `Sources/Snowdrift/` | The settings window, written in SwiftUI. |
| `Localizer` | `Sources/Snowdrift/Localizer.swift` | Supplies the app's words in the language in use. |

**Drawing.** Each particle is a Core Animation layer handed its whole path once; the system's compositor then moves it on the GPU. The app's own code wakes about 30 times a second (15 on battery) only to plan what comes next. This was chosen by measurement: on an Apple silicon MacBook, snow at full strength used between 2.4% and 2.8% of one processor core this way, against about 11.5% with SpriteKit at 60 frames a second and 3.6% with a Metal view at 30.

The one thing placed in every frame is what lies on a window while that window is being dragged: the window list is read too seldom for it to keep up otherwise. On the same MacBook, snow at its ordinary strength with the extras off used 1.0% of one core, 1.5% while a mouse button was held, and 2.6% for as long as a window was actually being dragged.

Snowballs and snowmen are the other exception, and only while one of them is moving: a clock ticks 60 times a second to work out and place whatever is rolling, flying or rocking, and stops the moment everything is at rest. Standing still they cost nothing: with a snowman and two snowballs on screen the app used the same as with snow alone, about 1%.

Moving, they cost more than the weather does, because each is a small window of its own and macOS charges far more for moving a window than for moving a layer. The charge is per frame, not per piece: one moving snowball costs nearly as much as three. Measured on the same MacBook, for as long as each lasted:

| What was going on | Share of one core |
|---|---|
| Snow alone, or snow with a snowman and two snowballs at rest | about 1% |
| A snowman rocking | 2.5% |
| Flurries of thrown snowballs, one after another | about 3% |
| A snowball rolling | 5.6 to 5.8% |
| Dragging a window with snow on it | 3.3% |
| Dragging a window with a snowman or snowball riding on it | 6.8 to 8.6% |

These were taken with the screen locked, which is when the Mac was free to measure on; the app was told to carry on as if it were not.

Penguins were built the other way on purpose. All of them on a screen are layers in a single window that never moves, and everything they do, walking, sliding, falling, is an animation the system plays. A timer looks at them ten times a second to decide what each does next, and stops while the weather is paused. The figures for version 2, on the same MacBook:

| What was going on | Share of one core |
|---|---|
| Snow alone | 0.85% |
| Snow with six penguins walking about | 1.0% |
| Hail at its ordinary strength, and at its heaviest | 0.7%, 1.15% |
| Snow lying deep on a window, before, during and after a squall | 0.9%, 1.25%, 1.0% |
| Dragging a window with snow on it, without and with a penguin riding on it | 3.1%, 3.75% |

These too were taken with the screen locked. Snow alone, six penguins, and hail were then measured again with the screen unlocked and in use, and came to 0.8%, 1.0% and 0.5%.

## Tests

```bash
swift test
```

The tests cover the window-change detection, the landing-surface calculation, the piles, each kind of weather, the scenes and when the weather changes by itself, squalls and what they blow away, how a hailstone bounces, what a penguin chooses to do and how it slides, falls and is bowled over, what snow and leaves do on a window that is dragged, flicked, shaken or resized, telling a system zoom from a real resize, snowman building and perching, how a snowball falls, rolls, collides and breaks and that its snow is all accounted for afterwards, how a snowman rocks and what puts it over, the pointer reactions, the run and pause rules, the Dock estimate, settings, wallpaper switching, and the language rules. They also check the English and Arabic word lists against each other and against the code, so a missing or misspelt entry fails a test rather than showing up as English in an Arabic menu.

## Translating

The words live in `Support/Localization/en.lproj/Localizable.strings` and `ar.lproj/Localizable.strings`. In the code each one is written as `L10n.text("key", "English wording")`.

To change wording, edit both files (and the English in the code, which the tests keep in step with the English file). To add a language:

1. Copy `en.lproj` to a new folder, for example `fr.lproj`, and translate the right-hand side of each line.
2. Add a case to `AppLanguage` in `Sources/SnowCore/AppLanguage.swift`, and to its `Preference`.
3. Add it to the language picker in `SettingsView.swift` and to `CFBundleLocalizations` in `Support/Info.plist`.

## The icon

The icon is drawn in code by `Scripts/make-icon.swift`. After changing the drawing:

```bash
swift Scripts/make-icon.swift
```

This rewrites `Support/AppIcon.icns`, which the build script copies into the app.

## Releasing

To give the app to other people without macOS warning them, it has to be signed with your Developer ID and notarized by Apple. `Scripts/release.sh` does both. These steps have not been run end to end on the Mac this was developed on, which had no Developer ID certificate; the script was tried only as far as signing with a stand-in identity.

**Once, to set up:**

1. Join the [Apple Developer Program](https://developer.apple.com/programs/) (paid, yearly).
2. Create a **Developer ID Application** certificate. In Xcode: Settings › Accounts › Manage Certificates › **+**. Without Xcode: make a signing request in Keychain Access (Certificate Assistant › Request a Certificate From a Certificate Authority), upload it under Certificates at developer.apple.com, then download and double-click the result. Confirm it is installed:

   ```bash
   security find-identity -v -p codesigning
   ```

3. Create an app-specific password at [account.apple.com](https://account.apple.com) (Sign-In and Security › App-Specific Passwords), then save your notarization login in the keychain under a name of your choosing. This command asks for the password; it is not stored in the project:

   ```bash
   xcrun notarytool store-credentials snowdrift-notary --apple-id you@example.com --team-id YOURTEAMID
   ```

4. In `Support/Info.plist`, change `CFBundleIdentifier` from `local.snowdrift.Snowdrift` to one you own, such as `com.yourname.snowdrift`. Settings are filed under this name, so changing it starts the app with fresh settings.

**For each release:**

```bash
./Scripts/release.sh --identity "Developer ID Application: Your Name (YOURTEAMID)" --profile snowdrift-notary --version 1.0.0
```

The script builds for both processors, signs with the hardened runtime and a secure timestamp, sends the app to Apple and waits for the answer, attaches Apple's ticket to the app, checks it as Gatekeeper would, and leaves `build/Snowdrift-1.0.0.zip` ready to share.

If Apple rejects it, the script prints a submission ID. To see why:

```bash
xcrun notarytool log SUBMISSION-ID --keychain-profile snowdrift-notary
```

Notes:

- The app needs no entitlements, and is not sandboxed. It reads the Dock's preferences and sets the desktop picture, which the App Sandbox does not allow as written, so this is a Developer ID app rather than a Mac App Store one.
- Add `--skip-notarize` to stop after signing, for a build to try on your own Mac.

## Developer aids

Environment variables switch on aids for testing; none runs in normal use. The full list is at the top of `Sources/Snowdrift/DebugTools.swift`. The most useful:

| Variable | Effect |
|---|---|
| `SNOWDRIFT_DEFAULTS_SUITE=name` | Keeps settings in a separate store, so trying things never touches your real settings |
| `SNOWDRIFT_DEBUG=1` | Prints counters every two seconds |
| `SNOWDRIFT_SWITCH=5:rain,10:language=ar,12:menu` | Changes settings at the given seconds after launch; `menu` prints the menu as text |
| `SNOWDRIFT_SWITCH=3:scene=blizzard,5:penguin=add,8:penguins=list` | The same for version 2: choose a scene, drop a penguin in, say what each penguin is doing. The whole list is in a comment in `OverlayManager.start()`. |
| `SNOWDRIFT_WALLPAPER_DRY_RUN=1` | Paints wallpapers and reports what it would do, without changing the desktop picture |
| `SNOWDRIFT_FAKE_POWER=battery` | Tries the battery rules while plugged in |

For example:

```bash
SNOWDRIFT_DEFAULTS_SUITE=snowdrift-test SNOWDRIFT_DEBUG=1 build/Snowdrift.app/Contents/MacOS/Snowdrift
```

## Known limits

- **The Dock's outline is an estimate.** It is worked out from the Dock's settings, so snow may stop a little short of the Dock's ends or overhang them slightly.
- **Wallpapers change on the current Space only.** macOS does not let an app set the picture of other Spaces; each one changes when you next visit it with the option on.
- **"Match real weather" is not built.** It would need the internet, which this app never uses. For the same reason nothing is sent to or received from other people's computers.
- **Automatic Weather goes by the calendar, not by the sky.** It knows the month and the hour, not whether it is raining outside. A region it does not know is taken to have northern seasons.
- **Hail does not settle,** and does nothing to snowmen, snowballs or penguins, which are out only in snow.
- **A squall does not sweep the Dock or the bottom of the screen,** and takes nothing from snow that is not deep. Snowmen, snowballs and penguins stand through it.
- **A penguin keeps to the edge it is on.** It does not hop from one window to another by itself or climb. It walks round nothing, and two penguins on one window top each keep to their own stretch.
- **A click on the empty corner of a penguin's picture lands on the penguin.** Like a snowman, it takes clicks anywhere in the box around its picture, 46 by 64 points. While one is falling, sliding or being carried along by a walk, the spot a click finds can be a little behind where it is drawn; it stops when the pointer comes near, so there is normally nothing to chase.
- **The penguins were never clicked or dragged with a real mouse while this was being built.** What was checked, by asking macOS which window a click at a given spot would go to: that a click on a penguin reaches it, standing or walking, and that clicks beside it, above it and elsewhere on the screen go through to what is underneath. Picking one up, dropping it and throwing it were tried by running the same code another way.
- **The keyboard shortcuts were never pressed while this was being built.** What was checked: that macOS accepts all ten combinations, and that each does its job when the same code is run another way. Pressing real keys from a script needs a permission the app itself never asks for.
- **A shortcut that another app also uses may act in both.** macOS lets more than one app ask for the same combination, so one press can reach both. Only a combination that something else holds for itself alone is refused, and the settings window says so. Either way, hold different keys or switch the shortcuts off.
- **A click near a snowman or snowball can land on it.** Each one takes clicks anywhere in the box around its picture, not only on the picture. The clear space a snowman has to lean into does let clicks through.
- **Snowballs and snowmen know about edges, not about each other's sides.** A snowball rolls along the top of one window, the Dock or the bottom of the screen and falls off its ends. It does not bounce off the side of a window, and two that are flying pass through each other.
- **A snowball that leaves the screen is gone,** and its snow with it.
- **Snow reacts to a jerk a beat late, and a sudden stop looks gentler than it was.** The app only knows how a window is moving from those same readings, so snow starts to slide a frame or two after the window was jerked, and a window stopped dead is seen to slow down over about a tenth of a second.
- **The first instant of a drag is not followed.** Up to a thirtieth of a second passes before a window is seen to have started moving, so when it is snatched away the snow sits still for a frame or two and then jumps the few points it is behind.
- **A window that changes size in proportion on its own is taken for a system zoom.** Some apps resize a window that way without the mouse, a video player doubling its picture for one. Its snow waits where it was for about a second before it is moved to the new edge.
- **Mission Control itself has not been tried.** Keeping the snow through it was built from how a system zoom looks in the window list and tried with a scripted window that shrinks and returns the same way, with the weather hidden meanwhile.
- **Snow does not cross from one screen to another.** Each screen keeps its own piles. Snow on the part of a window that is on another screen waits out of sight, and a window moved wholly to another screen arrives bare.
- **A chosen language does not move the window's title bar buttons.** Menus and the settings window's contents follow the language picked in the app; the close button's side follows the Mac's own language.
- **Small icon sizes on older displays.** On macOS 27 the two smallest icon sizes are drawn on a dark plate on non-Retina displays. Retina displays show the icon as drawn.
# Snow-on-window
