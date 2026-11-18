# Snowdrift

A menu bar app for macOS that draws weather over your desktop. Snow falls in front of everything, settles along the tops of your windows, the Dock and desktop widgets, and slides off when you drag a window away. Clicks pass straight through it.

"Snowdrift" and the bundle identifier `local.snowdrift.Snowdrift` are working placeholders. Change both before giving the app to anyone (see [Releasing](#releasing)).

## What it does

- **Five kinds of weather:** snow, rain (with an optional rainbow when it stops), autumn leaves, sakura petals and fireflies.
- **Settles on real things:** window tops, desktop widgets, the Dock and the bottom of the screen. Move or close a window and what was on it falls.
- **Intensity and wind** sliders, and an on/off switch for each screen.
- **Winter extras** while it snows: click anywhere to throw a snowball, a snowplough that clears the Dock, snowmen you can stand on the desktop and drag about, and a sleigh that flies past now and then.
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

**The menu** has everything for day-to-day use: turn the weather on or off, pick a kind, drag the intensity and wind sliders, and reach the winter extras. The top line says what the weather is doing and, if it is held back, why (for example "Snowing lightly: on battery").

**The settings window** has the same options with room to explain them, plus three that are only there:

- **Open at Login.** macOS shows its own notice the first time, saying a login item was added. You can also manage it in System Settings › General › Login Items.
- **Hide from screenshots and screen sharing.** On by default, so the weather stays out of your screenshots and calls where macOS allows it.
- **Language.** Follows your Mac, or pick English or Arabic. The change shows at once.

**Snowmen** stand on the desktop behind your windows. Drag one to move it; right-click it to remove it. They are out only while it snows, and remember where you left them.

## Privacy and permissions

Snowdrift asks for **no permissions**: not Screen Recording, not Accessibility, not Input Monitoring.

What it reads, all of it on your Mac:

| What | Why | How |
|---|---|---|
| Position, size and stacking order of on-screen windows | To know where snow can land | The public window list (`CGWindowListCopyWindowInfo`). Titles and contents are never read, which is why no Screen Recording permission is needed. |
| The Dock's size, position and number of icons | To estimate where the top of the Dock is | The Dock's own preferences and the list of running apps. The exact outline would need Accessibility permission, so it is estimated instead. |
| Power source and Low Power Mode | To ease off on battery | The system's power information |
| Where you click (left button only) | To throw a snowball there | Only while "Throw Snowballs on Click" is on and it is snowing. The click still goes to whatever you clicked. Nothing about the keyboard is read. |
| Your current wallpaper's file location | To put it back afterwards | Only while "Change Wallpaper with the Weather" is on |

What it stores:

- Settings, in `~/Library/Preferences/local.snowdrift.Snowdrift.plist`.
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
| `SnowSimulation`, `DriftSimulation`, `RainField`, `FireflySwarm` | `Sources/SnowCore/` | The weather itself: where every flake, leaf, drop and firefly is, and how the piles build and fall. |
| `Settings` | `Sources/SnowCore/Settings.swift` | Everything the user can choose, kept in `UserDefaults`. |
| `EffectEngine` | `Sources/Snowdrift/EffectEngine.swift` | The protocol each kind of weather implements (`SnowEffect`, `RainEffect`, `DriftEffect`, `FireflyEffect`). |
| `OverlayWindowController` | `Sources/Snowdrift/OverlayWindowController.swift` | One transparent, click-through window per screen, above other windows and on every Space. |
| `OverlayManager` | `Sources/Snowdrift/OverlayManager.swift` | Keeps one overlay per screen, and decides when to run, ease off or pause. |
| `MenuBarController` | `Sources/Snowdrift/MenuBarController.swift` | The menu bar icon and its menu. |
| `SettingsView`, `SettingsWindowController` | `Sources/Snowdrift/` | The settings window, written in SwiftUI. |
| `Localizer` | `Sources/Snowdrift/Localizer.swift` | Supplies the app's words in the language in use. |

**Drawing.** Each particle is a Core Animation layer handed its whole path once; the system's compositor then moves it on the GPU. The app's own code wakes about 30 times a second (15 on battery) only to plan what comes next. This was chosen by measurement: on an Apple silicon MacBook, snow at full strength used between 2.4% and 2.8% of one processor core this way, against about 11.5% with SpriteKit at 60 frames a second and 3.6% with a Metal view at 30.

## Tests

```bash
swift test
```

The tests cover the window-change detection, the landing-surface calculation, the piles, each kind of weather, the run and pause rules, the Dock estimate, settings, wallpaper switching, and the language rules. They also check the English and Arabic word lists against each other and against the code, so a missing or misspelt entry fails a test rather than showing up as English in an Arabic menu.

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
| `SNOWDRIFT_WALLPAPER_DRY_RUN=1` | Paints wallpapers and reports what it would do, without changing the desktop picture |
| `SNOWDRIFT_FAKE_POWER=battery` | Tries the battery rules while plugged in |

For example:

```bash
SNOWDRIFT_DEFAULTS_SUITE=snowdrift-test SNOWDRIFT_DEBUG=1 build/Snowdrift.app/Contents/MacOS/Snowdrift
```

## Known limits

- **The Dock's outline is an estimate.** It is worked out from the Dock's settings, so snow may stop a little short of the Dock's ends or overhang them slightly.
- **Wallpapers change on the current Space only.** macOS does not let an app set the picture of other Spaces; each one changes when you next visit it with the option on.
- **"Match real weather" is not built.** It would need the internet, which this app never uses.
- **A chosen language does not move the window's title bar buttons.** Menus and the settings window's contents follow the language picked in the app; the close button's side follows the Mac's own language.
- **Small icon sizes on older displays.** On macOS 27 the two smallest icon sizes are drawn on a dark plate on non-Retina displays. Retina displays show the icon as drawn.
# Snow-on-window
