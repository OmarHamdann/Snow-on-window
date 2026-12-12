# Developing Snowdrift

"Snowdrift" and the bundle identifier `local.snowdrift.Snowdrift` are working placeholders. Change both before giving the app to anyone (see [Releasing](#releasing)).

## Building

| Command | Result |
|---|---|
| `./Scripts/build-app.sh` | Optimised app for this Mac's processor |
| `./Scripts/build-app.sh --universal` | One app for both Apple silicon and Intel |
| `./Scripts/build-app.sh --debug` | Unoptimised build |
| `swift test` | Runs the unit tests |

The app built this way is signed "ad hoc": it runs on the Mac that built it. To share it, see [Releasing](#releasing).

## Tests

```bash
swift test
```

The tests cover the window-change detection, the landing-surface calculation, the piles, each kind of weather, the scenes and when the weather changes by itself, squalls and what they blow away, how a hailstone bounces, what a penguin chooses to do and how it slides, falls and is bowled over, what snow and leaves do on a window that is dragged, flicked, shaken or resized, telling a system zoom from a real resize, snowman building and perching, how a snowball falls, rolls, collides and breaks and that its snow is all accounted for afterwards, how a snowman rocks and what puts it over, rain water building up, levelling, dripping, spilling and drying, where the puddles lie, where icicles can hang, how they grow and melt and which of them an everyday drag, a flick and a shake break, the frost pattern, what each kind of weather does to what another left behind, avalanches, a snowman melting and snow gathering on a hat, the pointer reactions, the run and pause rules, the Dock estimate, settings, wallpaper switching, and the language rules. For version 3 they also cover dawn, day, dusk and night and the moon's phase, the penguins' jumps and what a colony does, the animals, a snowman's outfit, the sound mix and the made sounds, the calendar of occasions, the igloo, drawing in snow, the snowball games, the fly-bys, the kite and the paper boats, and the layout of a postcard. For real weather they read the service's answers from real ones kept in the tests, and check what each weather code becomes, how the wind is turned into the slider, when the sun rises for a town far away, and that the addresses asked hold the rounded position and nothing else. For round one of version 4 they cover how much cloud each kind of weather has and the order the clouds come and go in, how each kind of snow falls, lies, drifts, holds on and packs, which kind falls at which temperature, how a steady wind scours one end of a window top and piles the other, how an overhang grows, what breaks it and that its snow is all accounted for afterwards, what slush does, what each kind of weather does to the glass, the way a drop runs down it, and the mist: wiping it along a straight stroke and round a curved one, breathing on it, and how it comes back. For the rest of version 4 they cover what sand is like, how it runs off a corner in a stream and heaps up below, and how the wind builds a dune; how a whirlwind runs and when it lifts; the sky's calendar: every shower on its best night, the solstices where the almanacs put them, the longest night north and south of the equator, and a full moon on the night of a real eclipse of it; where a bird shelters and how it hops to crumbs, what the fox does and when it dives, and the ducks keeping to their water; the garden coming up, the frost that takes it and the shake that knocks it back; thin ice and what a snowball does to it; how a paper plane glides, stalls, loops and turns, and that a loop is counted where it goes over the top; bubbles and seeds; how a wall, an arch and a lantern go up and what a blow or a jolt brings down; what the fire and the lamp melt; and the snow's memory: what is written down, when it is put back and when not, how much falls while nobody looks, that nonsense in the file does no harm, and what the almanac counts. They also check the English and Arabic word lists against each other and against the code, so a missing or misspelt entry fails a test rather than showing up as English in an Arabic menu.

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
| `SNOWDRIFT_SWITCH=2:fog,5:night=on,6:clear,9:flyby,12:kite=on,15:shortcut=postcard@700x400` | The same for the rest of version 3: the new kinds of weather, night whatever the hour, something flying past, a kite, a postcard. Also `aurora`, `sky=dusk`, `moon=14`, `occasion=…`, `play=fireworks`, `penguin=chick`, `igloo=…`, `game=…`, `draw=…`, `sound`, `find=Berlin` and `real`. |
| `SNOWDRIFT_SWITCH=1:sleet,6:snow=wet,8:snow=lay@14,10:trigger=overhang-right,20:clouds,22:glass,24:shortcut=breatheOnGlass@700x450` | The same for round one of version 4: sleet, a kind of snow, an overhang built on the right-hand end of every window top, what the clouds and the glass are doing, and a breath on the glass. Also `cloudy`, `snow=powder`, `trigger=overhang-left`, `clouds=off`, `rainOnGlass=off`, `mistedGlass=off`, `wipe`, `run`, `pointer=700x450` and `look=light`. |
| `SNOWDRIFT_SWITCH=1:sandstorm,6:trigger=whirlwind,9:rain,12:shortcut=scatterCrumbs@700x560,20:night=on,21:date=2026-12-13` | The same for the rest of version 4: a sandstorm, a whirlwind, crumbs for the birds, night whatever the hour, and the sky as it is on another date. Also `trigger=birds`, `fox`, `fox-tired`, `garden`, `garden-frost`, `shooting-star`, `plane`, `plane-hard`, `bubbles`, `seeds`, `wall`, `arch`, `lantern`, `work-hit`, `work-shake` and `work-list`; `campfire=on`, `warmLamp=on` and the other switches of `PlaySwitch` by name; `play=buildWall` and the other commands of `PlayCommand`; `memory=save`, `away=1800` (as though the Mac had slept half an hour), `almanac`, `almanac=show`, and `quit`, which quits as the menu's Quit does. |
| `SNOWDRIFT_OFFLINE=1` | The app never goes on the internet, whatever is chosen: real weather then reports that the service could not be reached |
| `SNOWDRIFT_WEATHER_FILE=/path/answer.json`, `SNOWDRIFT_PLACES_FILE=/path/places.json` | Real weather reads the weather service's answers from these files instead of asking it |
| `SNOWDRIFT_MUTE=1` | Sounds go through every step with the volume at nothing |
| `SNOWDRIFT_SUPPORT_DIR=/some/folder` | Wallpapers, postcards, the lying snow and the almanac are kept there instead of in Application Support |
| `SNOWDRIFT_WALLPAPER_DRY_RUN=1` | Paints wallpapers and reports what it would do, without changing the desktop picture |
| `SNOWDRIFT_FAKE_POWER=battery` | Tries the battery rules while plugged in |

For example:

```bash
SNOWDRIFT_DEFAULTS_SUITE=snowdrift-test SNOWDRIFT_DEBUG=1 build/Snowdrift.app/Contents/MacOS/Snowdrift
```
