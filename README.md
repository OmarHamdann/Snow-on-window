# Snowdrift

A menu bar app for macOS that draws weather over your desktop. Snow falls in front of everything, settles along the tops of your windows, the Dock and desktop widgets, and rides along when you move a window: it comes off only if you fling or shake it. Clicks pass straight through it.

It works on your Mac alone, asks for no permissions, and goes on the internet only if you choose **Match Real Weather**.

## What it does

- **Thirteen kinds of weather** and fifteen ready-made scenes: snow, sleet, rain, hail, a sandstorm, autumn leaves, sakura petals, fireflies, shooting stars, fog, clouds, the northern lights and a clear sky. The weather can change by itself with the seasons, or follow the real weather of a town you name.
- **Snow that behaves like snow:** it settles on window tops, widgets, the Dock and the bottom of the screen, rides along with a window you move, drifts in the wind, builds overhangs, grows icicles and slides off in avalanches.
- **Rain that collects** on windows and in puddles, drops that run down the glass, mist on the screen that the pointer wipes away, and clouds that gather before a storm.
- **Snowballs and snowmen:** sweep the pointer through the snow to roll a ball, stack three for a snowman and dress it, throw snowballs, and build walls, arches and lanterns.
- **Penguins** that walk about on your windows, skate on frozen puddles, and can be picked up and thrown.
- **Animals and a garden:** birds that perch on your windows, a fox that dives into deep snow, ducks on the puddles, a frog, a hedgehog, butterflies and an owl, and a garden that comes up after rain.
- **A sky with its own calendar:** real meteor showers on their nights, the longest night, and a full moon that lights the snow. Whirlwinds lift what is lying and drop it further on.
- **Things to play with:** a kite, paper boats, paper planes, soap bubbles, dandelion clocks, tin cans, ice skittles, a campfire and a warm lamp.
- **Snow that remembers** where it lay from one launch to the next, and an almanac of records.
- **And more:** sounds, things that fly past, occasions, postcards, painted wallpapers, English and Arabic. It eases off on battery and pauses while the screen is locked, asleep or covered.

The [guide](docs/guide.md) explains all of it.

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

A snowflake appears in the menu bar; there is no Dock icon. Click it for the menu, or choose **Settings…** for the settings window. Other ways to build, the tests, and how to share the app are in [Developing](docs/developing.md).

## Keyboard shortcuts

Control and Option with a letter, from any app:

- **In any weather:** ⌃⌥W weather on or off, ⌃⌥N next scene, ⌃⌥L a fly-by, ⌃⌥K postcard, ⌃⌥H breathe on the glass, ⌃⌥E crumbs for the birds, ⌃⌥V whirlwind, ⌃⌥T paper plane, ⌃⌥O soap bubbles, ⌃⌥D dandelion clock, ⌃⌥F campfire, ⌃⌥M warm lamp.
- **While it snows:** ⌃⌥S snowball, ⌃⌥A flurry, ⌃⌥R roll a snowball, ⌃⌥B snowman, ⌃⌥U build with snowballs, ⌃⌥G penguin, ⌃⌥P snowplough, ⌃⌥C clear the snow.

What each one does, and how to change the keys, is in the [guide](docs/guide.md#keyboard-shortcuts).

## Privacy

- **No permissions:** not Screen Recording, Accessibility, Input Monitoring, Location Services or the microphone. Windows are found through the public window list: where they are, how big, and which is in front. Their titles and contents are never read.
- **Offline:** no analytics, no telemetry, no update checks. The one exception is **Match Real Weather**, off until you choose it: it then asks Open-Meteo for the weather every twenty minutes or so, sending only the rounded position of the town you picked, and the name you type while looking for it.
- **Kept on your Mac:** the settings, and in `~/Library/Application Support/Snowdrift/` any painted wallpapers and postcards, the snow left lying and the almanac.

The full account is in [Privacy and permissions](docs/privacy.md).

## More

- [Guide](docs/guide.md): every feature and setting.
- [Privacy and permissions](docs/privacy.md): what it reads, keeps and sends.
- [How it is built](docs/how-it-is-built.md): its parts, how it draws, and what that costs.
- [Developing](docs/developing.md): building, tests, testing switches, translations, the icon and releasing.
- [Known limits](docs/known-limits.md): what it cannot do, and what was never tried.
- [Changelog](CHANGELOG.md): what each version added.

# Snow-on-window
