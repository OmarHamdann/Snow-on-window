# Snowdrift

A menu bar app for macOS that draws weather over your desktop. Snow falls in front of everything, settles along the tops of your windows, the Dock and desktop widgets, and rides along when you move a window: it comes off only if you fling or shake it. Clicks pass straight through it.

"Snowdrift" and the bundle identifier `local.snowdrift.Snowdrift` are working placeholders. Change both before giving the app to anyone (see [Releasing](#releasing)).

## New since version 2

This is round one of version 3. The app still calls itself 2.0.0 until the rest is done.

- **Rain that collects.** Rain no longer vanishes where it lands. It lies as a film of water along your window tops and the Dock, drips off the ends, gathers in puddles on the bottom of the screen, flies off as spray when you flick or shake the window, and dries up after the rain (see [Rain that collects](#rain-that-collects)).
- **Icicles and frost.** Icicles grow under a window that has snow lying on top. Move the window as you ordinarily would and they hang on; jerk it and the longest snap off; shake it and nearly all of them come down. In a heavy fall, frost creeps in from the corners of the screen (see [Icicles and frost](#icicles-and-frost)).
- **Weather that hands over.** Changing the weather no longer wipes the screen clean. The old weather stops falling, and what it left lying is at the mercy of the new: rain washes the snow away, a snowman left out in the rain melts down to a patch of slush with its hat on top, the first snow covers the fallen leaves, and rain water freezes when it turns cold (see [When the weather changes](#when-the-weather-changes)).
- **Avalanches.** A window top that is nearly full of snow lets go by itself sooner or later, and most of the snow slides off one end with a puff of powder.
- **Snow caps.** Snow settles on a snowman's hat, and on a penguin's head until it shakes it off (see [Avalanches and snow caps](#avalanches-and-snow-caps)).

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
- **Rain that collects:** a film of water on window tops and the Dock that drips from the ends, puddles on the bottom of the screen, and spray when a wet window is flicked (see [Rain that collects](#rain-that-collects)).
- **Icicles and frost** in the snow: icicles under snowy windows that break off only when the window is jerked or shaken, and frost in the corners of the screen in a heavy fall (see [Icicles and frost](#icicles-and-frost)).
- **One kind of weather gives way to the next:** snow thaws in the rain, puddles freeze in the snow, fallen leaves are covered by it, and snowmen melt and grow back (see [When the weather changes](#when-the-weather-changes)).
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

**Snowmen** stand in front of everything, on the bottom of the screen, the Dock or the top of a window. Choose **Build a Snowman** to have one rolled together. Drag one to move it: wherever you let go, it drops onto whatever is below. One standing on a window rides along when the window moves, steps out of sight while its spot is covered by another window, and drops down if the window is closed. Click a snowman for a wave; right-click it to remove it. They stand for as long as it is cold, which it is in snow and in hail. In any other weather they melt where they stand, and they grow back when it is cold again (see [When the weather changes](#when-the-weather-changes)). They remember where you left them.

**Rolling your own.** Once some snow has settled, sweep the pointer sideways through it, along the Dock, the bottom of the screen or the top of a window. No clicking: the snow rolls up into a ball in front of the pointer, and the ball grows as you keep going, taking the snow it passes over with it. Come at a ball from the other side and you push it back the other way. Stop pushing and it rolls on a little by itself; push it off the end of a window and it falls to whatever is below.

A snowball can also be picked up with the mouse:

- **Drag it along the snow** and it rolls and grows, the same as sweeping. Pull upward to lift it off.
- **Let go over another ball** and it sits on top, as long as it is not bigger than the one below. The third one turns the stack into a snowman, as big or as small as its bottom ball.
- **Let go mid-swing** and it is thrown. It breaks on whatever it comes down on or hits, and its snow lands there. Lobbed gently onto a stack, it settles there.
- **Let go in the air** and it drops, and breaks where it lands. To put a ball down in one piece, let go while it is resting on the snow or on another ball.
- **Let go while dragging it along the snow** and it rolls on at the speed your hand was going.

A short brush through the snow does nothing; a ball forms only after a sweep of some length, so ordinary pointer movement does not litter the screen. Snowballs left alone melt after a while (tiny ones within a minute). When the weather turns to anything milder than snow or hail they melt one after another, a second apart, and all of them go when the weather is switched off or the app quits. **Roll Snowballs with the Pointer** in Winter Extras switches the sweeping off; **Roll a Snowball** drops a ready-made one.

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

Penguins are out in the cold, which means in snow and in hail, up to six at a time, each dressed a little differently. While it is snowing, choose **Add a Penguin** in Winter Extras and one drops in near the middle of the screen; with the keyboard shortcut it drops onto whatever is below the pointer. When the weather turns to anything milder they hop away one after another, and they come back when it is cold again.

**Left alone, a penguin**

- **stands about, flaps its flippers, and waddles** along the edge it is on and back, stopping for a breather after every walk;
- **keeps to its edge.** It turns back before the end of a window, and walks round nothing: a snowman, a snowball or another penguin in its way is as far as it goes;
- **stops and looks at the pointer** when it comes close;
- **gathers snow on its head** while it snows, and shakes it off once there is a full cap of it and it next stands still.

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

### Rain that collects

Rain that lands on a window top or on the Dock stays there as water. There is no switch for this: it is what rain now does.

- **It builds up from beads to a film.** The first drops cling where they land. As more arrive they run together into a film about three points deep, with gentle swells along it, which is as much as a flat top holds.
- **It drips from the ends.** Once the water at an open end of an edge stands deep enough it goes over in drops, which fall to whatever is below and add to the water there. In steady rain a full window top drips from both corners for as long as it rains.
- **It gathers in puddles on the bottom of the screen,** in shallow hollows that fill as it rains and widen as they fill. With the Dock along the bottom, the puddles lie in the strips of ground beside it.
- **Move the window at any ordinary pace** and the water rides along, as snow does.
- **Flick or shake the window** and some of the water is thrown off the end as a spray of small drops: about a seventh of it for one sharp flick, and anything from a twentieth to a quarter for a couple of seconds of shaking, depending on how hard. The rest stays.
- **It dries after the rain.** When the rain is swapped for leaves, petals, fireflies or shooting stars, the film thins and the puddles shrink, and in about forty seconds they are gone. If it turns to snow or hail instead, the water freezes where it lies and is gone in a little over a minute.

### Icicles and frost

**Icicles** grow along the bottom edge of a window while it snows, once snow is lying on top of it.

- **They grow slowly,** and faster the harder it snows. The longest reach their full length, about 34 points, in some three minutes of ordinary snowfall, and in twice that while the app is easing off on battery. Every row is different: long ones and short ones, at uneven gaps.
- **They hang where there is room to hang:** not from a window whose bottom edge is within about 40 points of the bottom of the screen, not over the Dock, and not where a window in front covers the space below the edge.
- **They ride along** when the window moves, and an ordinary drag leaves every one of them hanging.
- **A jerk breaks the long ones first.** A full-grown icicle stands less than half the jerk a short one does. So a brisk drag brings down none, or a few of the longest; a flick, somewhere between a fifth and two thirds of the row; and only shaking the window hard for a second or two brings down nearly all of them. What breaks off falls, lies a moment where it lands, and melts. The stubs stay, and grow again.
- **A jerk that nearly breaks one weakens it,** so a second or third tug brings down more than the first did. Left to grow, an icicle mends.
- **They melt in a thaw.** In rain or any other mild weather they shrink, dripping, as the snow on top goes. **Clear the Snow** takes them with it.

**Frost** creeps in from the four corners of the screen when the snow is heavy: from a little past the middle of the Intensity slider, and further the further the slider goes, reaching furthest in the Blizzard scene. It goes by what the slider says, so it forms on battery too, though the app is then drawing only half the snow. It takes about eighty seconds to grow, draws back in about forty when the snow eases off, and is gone within about twelve seconds of the weather turning mild.

**Icicles and Frost**, in Winter Extras and in the settings window, switches both off. It is on to begin with.

### When the weather changes

Switching from one kind of weather to another does not clear the screen. The old weather stops falling, what is still in the air comes down, and what it left lying stays until the new weather has dealt with it.

| What was left | In snow | In hail | In rain | In leaves, petals, fireflies or shooting stars |
|---|---|---|---|---|
| Settled snow, icicles and snowmen | stay | stay | washed away in about 30 seconds | thaw in about 80 seconds |
| Rain water on the edges and in the puddles | freezes, and is gone in about 70 seconds | the same | stays, and more collects | dries in about 40 seconds |
| Fallen leaves or petals | stay, and the snow covers them | knocked off in about 25 seconds | washed off in about 25 seconds | gone in about 45 seconds, unless more of the same kind are falling |

- **Snow goes down everywhere at the same pace,** so a dusting is gone in a moment and the deepest drift is the last to go.
- **A snowman melts where it stands.** It sinks and spreads, its hat comes down with it and tips, and at the end the hat is lying on a patch of slush. That dries up as the puddles do, or stays for as long as it rains. When it is cold again the hat is back first, and the snowman grows up under it in about eighteen seconds. Once it is more than half melted it cannot be picked up, and nothing runs into it.
- **Loose snowballs melt** one after another, a second apart.
- **Penguins leave.** Each gives a hop and is gone, one after another over a few seconds, and they come back when it is cold again.
- **Hail keeps everything,** since it is as cold as snow: the piles, the icicles, the snowmen and the penguins all stay. Nothing new settles, though, and no snowman or penguin can be added until it snows again.
- **The first snow covers the leaves.** Leaves and petals lying on a window stay where they are when it turns to snow, and disappear under it as it deepens.
- **A rainbow** still follows the rain if that option is on, whatever the rain is swapped for.

Switching the weather off altogether, or quitting, still clears everything at once.

### Avalanches and snow caps

**An avalanche** happens to a window top that is carrying nearly all the snow it can. Once it is four fifths full it may let go at any moment, as often as not within a minute. The whole cover slides along the edge, downwind if there is any wind, and between about half and three quarters of it pours over the end and tumbles to whatever is below with a puff of powder. What had not reached the end stays where it stopped, and that window then holds for at least a minute before it can go again. The Dock and the bottom of the screen never avalanche, and neither does a window while it is being moved or while its snow is thawing. There is no switch for avalanches.

**Snow caps.** While it snows, snow gathers

- **on a snowman's hat,** a full cap in a little over a minute of ordinary snowfall. It slides off when the snowman is picked up, clicked, hit by a snowball, rocked far over, jolted by its window or dropped, and then begins to gather again. In a thaw it is the first of the snowman to melt.
- **on a penguin's head,** in about half a minute. Once the cap is full and the penguin next stands still, it shakes it off. It also loses it when it flaps, is clicked or picked up, goes down on its belly or falls.

## Privacy and permissions

Snowdrift asks for **no permissions**: not Screen Recording, not Accessibility, not Input Monitoring.

What it reads, all of it on your Mac:

| What | Why | How |
|---|---|---|
| Position, size and stacking order of on-screen windows | To know where snow and rain can land and where icicles can hang, and to keep them on a window that is being moved | The public window list (`CGWindowListCopyWindowInfo`), read a few times a second, and for a window that is moving right now the same call for that one window in every frame. Titles and contents are never read, which is why no Screen Recording permission is needed. |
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
| `Handover`, `Aftermath` | `Sources/SnowCore/Handover.swift` | What becomes of the things one kind of weather left lying when another takes over: what keeps, what freezes, what goes, and how fast. |
| `WaterFilm`, `GroundPuddles`, `RainWater` | `Sources/SnowCore/RainWater.swift` | Rain that has landed: the film on each edge, the puddles on the ground, what drips off the ends, and what a jerk throws off. |
| `EaveComputer`, `IcicleRow`, `IceField` | `Sources/SnowCore/Icicles.swift` | Where icicles can hang, how each grows and melts, and which of them break when their window is jerked. |
| `FrostPattern`, `Frost` | `Sources/SnowCore/FrostPattern.swift` | The frost in a corner of the screen: its shape, and how far it has crept in for how heavy the snow is. |
| `Ramp`, `SnowmanMelt`, `SnowCap` | `Sources/SnowCore/Ramp.swift` | A slow change with a start, an end and a pace, and the two things that use it most: a snowman melting and snow gathering on a hat. |
| `SnowmanBuild`, `Perching` | `Sources/SnowCore/SnowmanBuild.swift` | How a snowman is rolled together, and what a snowman let go in mid-air lands on. |
| `RolledSnowball`, `SnowballStack`, `SnowSweep`, `ThrownSnowball` | `Sources/SnowCore/Snowball.swift` | How a snowball grows and turns as it rolls, when the pointer is sweeping or pushing one, how a thrown one flies, and the rules for stacking three into a snowman. |
| `SnowballBody`, `SnowmanBalance`, `SnowballBurst` | `Sources/SnowCore/SnowballBody.swift` | One snowball as a thing with weight (falling, rolling, slowing, breaking), how a snowman rocks and when it goes over, and the lumps of snow a broken ball becomes. |
| `SnowballField` | `Sources/SnowCore/SnowballField.swift` | Every loose snowball and standing snowman together: what each is on, what runs into what, and what the edges moving under them do to them. |
| `PenguinMind`, `PenguinGround`, `PenguinSlide`, `PenguinFall`, `PenguinKnock` | `Sources/SnowCore/Penguin.swift` | What a penguin does next, where on its edge it can walk, how a belly slide and a fall go, and what a snowball does to it. |
| `ShortcutAction`, `ShortcutModifiers` | `Sources/SnowCore/Shortcuts.swift` | The things a keyboard shortcut can do, and the keys for each. |
| `Settings` | `Sources/SnowCore/Settings.swift` | Everything the user can choose, kept in `UserDefaults`. |
| `EffectEngine` | `Sources/Snowdrift/EffectEngine.swift` | The protocol each kind of weather implements (`SnowEffect`, `RainEffect`, `HailEffect`, `DriftEffect`, `FireflyEffect`, `MeteorEffect`). Each can also wind down: stop falling, and let what it left go at the pace the new weather sets. |
| `SnowmanStage` | `Sources/Snowdrift/SnowmanStage.swift` | The snowmen and loose snowballs: small windows of their own that can be picked up, and that follow whatever they stand on. Draws what `SnowballField` works out. |
| `PenguinStage`, `PenguinFigure` | `Sources/Snowdrift/` | The penguins: all of those on a screen are layers in one see-through window the size of the screen, which takes a click only where a penguin is drawn. |
| `Drips`, `SnowCapLayer` | `Sources/Snowdrift/` | Draw the drops and broken icicles that fall, and the snow on a hat or a head. |
| `HotKeys` | `Sources/Snowdrift/HotKeys.swift` | Registers the keyboard shortcuts with macOS and reports when one is pressed. |
| `OverlayWindowController` | `Sources/Snowdrift/OverlayWindowController.swift` | One transparent, click-through window per screen, above other windows and on every Space. Keeps what lies on a window that is being dragged in step with it, frame by frame. When the weather changes it keeps the old kind on screen under the new one until it has nothing left to show. |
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

Round one of version 3 keeps to the same way of drawing. The water on an edge is one shape, redrawn when the water has changed and at most twice a second unless the window is jerked. The icicles under a window are one shape, redrawn only when one of them grows, melts or breaks, and moved with the window. Frost is drawn once, in bands from each corner outwards, and growing it is a matter of fading the next band in. Drops and broken icicles in the air are layers handed their whole path once, like every flake. A snowman melting, a puddle drying and snow gathering on a hat are each a single animation from how things stand to how they will end; a timer looks in once a second, and only while a snowman is melting, drying up or growing back.

It was measured on a different day and in a different way from the tables above: with the screen unlocked and the Mac in use and running on its battery, each figure being the app's share of one core over thirty seconds, and with a copy of the 2.0.0 build measured the same way alongside. The app was told to behave as it does on mains power, with all of the snow at 60 frames a second. On that day everything read about three times the earlier figures, version 2.0.0 included, and why was not found out. So only the comparison between the two columns means anything, and even that loosely: the same thing measured a few minutes apart differed by up to 0.4 of a point.

| What was going on | Version 2.0.0 | With round one |
|---|---|---|
| Snow alone | 2.6% | 2.7 to 3.3% |
| Snow lying deep on a window, with icicles under it in round one | 2.5 to 3.1% | 2.6 to 3.5% |
| A blizzard, with frost and icicles in round one | 3.3% | 3.3% |
| Rain, with water on every edge and in the puddles in round one | 1.2% | 1.5 to 1.6% |
| Rain turning to snow | 3.6% | 3.7 to 3.8% |
| Snow turning to rain, with two snowmen melting and a penguin leaving | not measured | 3.3 to 3.4% |

On those figures round one adds somewhere between nothing and a third of a point, most clearly in rain, where there is now water to keep. They also put the heavier snow scenes above the 3% this app aims to stay under, in both builds, on that day; in the earlier tables the same scenes read about 1%. At the pace the app really keeps on battery, half the snow at 30 frames a second, it read 1.5% for snow alone, 1.6% for deep snow with icicles, 1.8% for a thaw and 1.2% for rain with water. Nothing was measured on mains power.

## Tests

```bash
swift test
```

The tests cover the window-change detection, the landing-surface calculation, the piles, each kind of weather, the scenes and when the weather changes by itself, squalls and what they blow away, how a hailstone bounces, what a penguin chooses to do and how it slides, falls and is bowled over, what snow and leaves do on a window that is dragged, flicked, shaken or resized, telling a system zoom from a real resize, snowman building and perching, how a snowball falls, rolls, collides and breaks and that its snow is all accounted for afterwards, how a snowman rocks and what puts it over, rain water building up, levelling, dripping, spilling and drying, where the puddles lie, where icicles can hang, how they grow and melt and which of them an everyday drag, a flick and a shake break, the frost pattern, what each kind of weather does to what another left behind, avalanches, a snowman melting and snow gathering on a hat, the pointer reactions, the run and pause rules, the Dock estimate, settings, wallpaper switching, and the language rules. They also check the English and Arabic word lists against each other and against the code, so a missing or misspelt entry fails a test rather than showing up as English in an Arabic menu.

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
| `SNOWDRIFT_SWITCH=1:snow=lay@14,2:trigger=icicles,4:trigger=avalanche,8:rain,20:piles=list` | The same for round one of version 3: lay snow on every window top, hang icicles under it, set off an avalanche, turn to rain, and list what is still lying about. Also `trigger=frost`, `snowmen=melt@0.5`, `snowmen=cap@0.8`, `penguins=cap@0.8` and `ice=off`. |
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
- **Hail does not settle,** and does nothing to snowmen, snowballs or penguins. Those already out stand through it, but none can be added until it snows.
- **A squall does not sweep the Dock or the bottom of the screen,** and takes nothing from snow that is not deep. Snowmen, snowballs and penguins stand through it.
- **Rain water is a film, not a flood.** It lies on the edges that snow lies on, and in puddles on the bottom of the screen. It does not run down the side of a window.
- **Puddles form only where the bottom of the screen shows.** With the Dock along the bottom that means the two strips beside it, and a strip narrower than about 64 points gets none.
- **Raindrops and their ripples trail a window that is moved fast.** Each drop is aimed at where its edge was when it set off, as before. The water already lying on the window does keep up.
- **Icicles hang only under windows,** not under the Dock, and only where the space below the window's bottom edge is clear.
- **A rainbow also follows rain that turns to snow.** "Rainbow After Rain" shows whenever the rain stops or is swapped for something else, as it did in version 2.
- **Round one of version 3 was never tried by hand.** Every drag, flick and shake was made by a scripted window, and what was looked at were the app's own pictures of what it draws, not the screen. Things that take minutes were mostly brought on with the testing switches: a full film of water, full-grown icicles, frost at full cover, a snowman at a chosen stage of melting. Left alone on screen, icicles were seen to grow from nothing to nearly full length in about three minutes, and one avalanche to go by itself after a little over two; frost was watched for half a minute of its eighty seconds. Only one screen was connected, so nothing of round one was tried on a second. The new Arabic wording was not read by a native speaker.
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
