import AppKit
import ImageIO
import SnowCore

/// Developer aids, off unless asked for through environment variables. Nothing here runs in normal use.
///
/// - `SNOWDRIFT_DEBUG=1` prints one line of counters per screen every two seconds.
/// - `SNOWDRIFT_SNAPSHOT_DIR=/some/folder` with `SNOWDRIFT_SNAPSHOT_TIMES=5,20` writes a PNG of each
///   overlay at those times (seconds after launch). The image is the app's own drawing on a dark
///   backdrop; it is not a screenshot and needs no permission.
/// - `SNOWDRIFT_TOGGLE_TIMES=5,9` flips the On/Off setting at those times, as the menu item would.
/// - `SNOWDRIFT_SWITCH=6:leaves,12:wind=0.8,15:intensity=2,20:screens=off` changes settings at those
///   times, as the menu would.
///   Also `snowman` (builds one), `snowman=drop@700x400` (carries the first one there and lets go),
///   `snowmen=list`, `pointer=400x300` and `pointer=off` (a stand-in pointer), `trigger=lightning`,
///   `trigger=meteor`; the full list is beside the parser in `OverlayManager`.
///   For snowballs and snowmen: `roll=at@700x400` (a snowball that lands on whatever is below
///   there), `size=20`, `bowl=600` (sets the newest one rolling), `throw=700x600`, `roll=drop@120`,
///   `roll=stack`, `knock=3` (sets the first snowman rocking; 9 puts it over), `snowmen=hit` and
///   `snowmen=hitmap` (where a click would land on each piece and where it would pass through).
///   For keyboard shortcuts: `shortcut=throwSnowball@700x400` (does what that shortcut does, with
///   the pointer there; the names are those of `ShortcutAction`), `hotkeys` (says which
///   combinations macOS let the app register) and `hotkey=rollSnowball` (as if its keys had been
///   pressed). No key is ever pressed or read by any of these.
///   For what lies on windows: `mouse=down` and `mouse=up` (as if a button were held, so a window
///   moved by a script is followed as closely as a drag), `snow=lay@14` (snow that deep on every
///   window top; with leaves or petals, that many of them), `piles=list`, `watch=1234` (120 lines
///   a second to standard error about what lies on the window with that number: where it is drawn,
///   where the window is known to be, how much there is) and `watch=off`, `hidden=on` and
///   `hidden=off` (as if the weather were covered, as it is while Mission Control is showing).
///   Also `language=ar` (or `en`, `system`), `menu` (prints the menu as text), `settings` (opens the
///   settings window), `settings=close`, and `settings=shot` (saves a picture of the settings window
///   in the snapshot folder without showing it), and `quit` (quits as the menu's Quit does).
///   For version 2: `scene=blizzard` (the names are those of `WeatherScene`), `gusts=on` and
///   `gusts=off`, `trigger=squall` (brings a squall on now, in rain and hail; in snow, leaves and
///   petals the first one comes nineteen seconds after the weather starts),
///   `rhythm=seasons` (the names are those of `WeatherRhythm`), `forecast` (changes the weather
///   now, as it would when next due), `forecast=1@22` (the same, as if it were January at ten at
///   night) and `weather` (says what the weather is set to).
///   For penguins: `penguin=add` and `penguin=add@700x500` (one drops in), `penguins=list`,
///   `penguins=clear`, `penguin=drop@700x400` (carries the first one there and lets go),
///   `penguin=throw@600x300`, `penguin=walk@900`, `penguin=knock@400` (a snowball going that fast
///   hits the first one), `penguin=poke` (clicks it), `penguins=near` (for three seconds, as though
///   the pointer were beside each one), `penguins=hit` (where a click would land on each one and
///   where it would pass through) and `penguins=shot` (a picture of each in the snapshot folder).
///   For version 3, round one: `snow=lay@14` in rain lays water that deep (as a share of a full
///   film) on every window top and fills the puddles; `trigger=avalanche` (the deepest pile slides
///   off its window now), `trigger=icicles` and `trigger=icicles-half` (full-grown or half-grown
///   icicles under every window with snow on it), `trigger=frost` (the corners frost over now),
///   `ice=on` and `ice=off` (the Icicles and Frost setting), `snowmen=melt@0.5` (shows every
///   snowman that far melted and holds it; `snowmen=melt@off` hands them back to the weather),
///   `snowmen=cap@0.8` and `penguins=cap@0.8` (that share of a full cap of snow on every hat or
///   head) and `snowmen=shed` (knocks the snow off every hat). Changing the weather itself, with
///   `rain`, `snow`, `hail`, `leaves` and so on, is what shows one kind handing over to another:
///   `piles=list` and `snowmen=list` then also say what is still lying about and how far it has gone.
///   For the rest of version 3: `fog`, `aurora` and `clear` (the new kinds of weather),
///   `night=on`, `night=off` and `night=clock` (dark out, and bedtime for the penguins, whatever
///   the hour), `sky=dusk` and `moon=14` (how the wallpaper's sky is painted), `penguin=chick`,
///   `penguin=hop`, `penguin=slide`, `igloo=build`, `igloo=knock` and `igloo=remove`,
///   `snowman=pluck-hat`, `snowman=toss-scarf`, `snowman=wear`, `snowman=headshot` and the rest of
///   the dressing-up, `occasion=ramadan` and `occasion=newYear+ownDay`, `play=fireworks` (any
///   `PlayCommand` by name), `animals=off` and `kite=on` (any `PlaySwitch` by name), `sound`
///   (says what is playing and how loud), `volume=0.3`, `trigger=thunder`,
///   `draw=300x70@900x70` (the pointer drawn gently through the snow from one spot to the
///   other), `game=list`, `game=tinCans`, `game=skittles@roll`, `flyby` (sends whatever flies
///   past in this weather), `trigger=kite-away` and `shortcut=postcard@700x400` (saves a
///   postcard of the screen that spot is on). The comments beside the parser in
///   `OverlayManager` have the whole of it.
///   For real weather: `rhythm=real`, `town=Berlin@52.5x13.4` (chooses a town without a
///   search) and `town=none`, `find=Berlin` (searches, as the settings window would), `real`
///   (says how things stand), `real=look` (asks now, as Ask Now does),
///   `real=/some/answer.json` (the weather service's answers are read from that file from then
///   on, and it is asked at once), `real=held` and `real=free` (as though the weather had just
///   been chosen by hand, or had not).
/// - `SNOWDRIFT_OFFLINE=1` (read by `RealWeatherService`) keeps the app off the internet whatever
///   is chosen: real weather then finds the service unreachable.
/// - `SNOWDRIFT_WEATHER_FILE=/some/answer.json` and `SNOWDRIFT_PLACES_FILE=/some/places.json`
///   (read by `RealWeatherService`) give the weather service's answers from files instead.
/// - `SNOWDRIFT_MUTE=1` (read by `SoundPlayer`) goes through every step of making and playing
///   the sounds with the volume at nothing, and `SNOWDRIFT_SOUND_DIR=/some/folder` writes each
///   sound the app makes there as a WAV file.
/// - `SNOWDRIFT_WALLPAPER_DRY_RUN=1` (read by `WallpaperManager`) paints and saves wallpapers and decides
///   what to show, but never changes the real desktop picture; it prints what it would have done.
/// - `SNOWDRIFT_SUPPORT_DIR=/some/folder` (read by `WallpaperManager` and `OverlayManager`) keeps
///   the paintings and the postcards there instead of in Application Support.
/// - `SNOWDRIFT_ART_DIR=/some/folder` writes every picture the app draws there as a PNG. With
///   `SNOWDRIFT_ART_ONLY=1` the small pictures only, see-through and without the wallpapers,
///   and a file called `done` once they are all written.
/// - `SNOWDRIFT_DEFAULTS_SUITE=name` (read by `AppDelegate`) keeps settings in a separate store, so
///   testing never changes the real preferences.
/// - `SNOWDRIFT_ASSUME_AWAKE=1` (read by `OverlayManager`) keeps the snow going while the display is asleep,
///   the screen is locked, or the overlay is covered.
/// - `SNOWDRIFT_FAKE_POWER=battery`, `lowpower` or `mains` (read by `PowerMonitor`) tries each power rule regardless of the real supply.
/// - `SNOWDRIFT_ACCUMULATION=5` (read by `SnowEffect`) makes piles build five times faster.
/// Developer aid (`SNOWDRIFT_DEBUG=1`): says on standard error what the animals and the other
/// things that act by themselves are doing, as they do it. Silent in normal use.
enum Narrator {
    static let isOn = ProcessInfo.processInfo.environment["SNOWDRIFT_DEBUG"] == "1"

    static func say(_ what: @autoclosure () -> String) {
        guard isOn else { return }
        FileHandle.standardError.write(Data((what() + "\n").utf8))
    }
}

@MainActor
final class DebugTools {
    private let controllers: () -> [OverlayWindowController]
    private var timers: [Timer] = []

    /// Writes every picture the app draws to `directory` as PNGs on a dark backdrop.
    static func writeArtwork(to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let smallOnly = ProcessInfo.processInfo.environment["SNOWDRIFT_ART_ONLY"] == "1"
        for (name, image) in Artwork.catalogue() {
            guard let image else { continue }
            if smallOnly {
                writePNG(image, to: directory.appendingPathComponent("\(name).png"), backdrop: .clear)
            } else {
                writePNG(image, to: directory.appendingPathComponent("\(name).png"))
            }
        }
        if smallOnly {
            FileManager.default.createFile(atPath: directory.appendingPathComponent("done").path, contents: nil)
            return
        }
        // The wallpapers too, at a size that is quick to look over, with how long a full-size one takes.
        for effect in EffectKind.allCases {
            let started = CFAbsoluteTimeGetCurrent()
            guard let painting = WallpaperPainter.paint(effect, pixelSize: CGSize(width: 2940, height: 1912)) else { continue }
            let seconds = CFAbsoluteTimeGetCurrent() - started
            let url = directory.appendingPathComponent("wallpaper-\(effect.rawValue).jpg")
            WallpaperPainter.write(painting, to: url)
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
            FileHandle.standardError.write(Data(
                "wallpaper \(effect.rawValue): painted 2940x1912 in \(String(format: "%.2f", seconds)) s, \(size / 1024) KB\n".utf8
            ))
        }
        // And under each sky of the day, small, with a different moon in each night.
        let small = CGSize(width: 1470, height: 956)
        for (index, effect) in EffectKind.allCases.enumerated() {
            for part in DayPart.allCases {
                let sky = SkyLook(part: part, moonStep: 3 + index * 3, southern: index == 4)
                guard let painting = WallpaperPainter.paint(effect, sky: sky, pixelSize: small) else { continue }
                WallpaperPainter.write(painting, to: directory.appendingPathComponent("sky-\(effect.rawValue)-\(part.rawValue).jpg"))
            }
        }
        // The moon through its month, as the paintings show it.
        for step in stride(from: 0, to: MoonPhase.steps, by: 2) {
            let sky = SkyLook(part: .night, moonStep: step)
            guard let painting = WallpaperPainter.paint(.clear, sky: sky, pixelSize: small) else { continue }
            WallpaperPainter.write(painting, to: directory.appendingPathComponent(String(format: "moon-%02d.jpg", step)))
        }
    }

    static func makeIfRequested(
        controllers: @escaping () -> [OverlayWindowController],
        toggle: @escaping () -> Void,
        switchTo: @escaping (String) -> Void
    ) -> DebugTools? {
        let environment = ProcessInfo.processInfo.environment
        if let artDirectory = environment["SNOWDRIFT_ART_DIR"] {
            writeArtwork(to: URL(fileURLWithPath: artDirectory, isDirectory: true))
        }
        let toggleTimes = (environment["SNOWDRIFT_TOGGLE_TIMES"] ?? "")
            .split(separator: ",")
            .compactMap { TimeInterval($0.trimmingCharacters(in: .whitespaces)) }
        let logs = environment["SNOWDRIFT_DEBUG"] == "1"
        let directory = environment["SNOWDRIFT_SNAPSHOT_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        // Pairs of "seconds:name".
        let switches: [(TimeInterval, String)] = (environment["SNOWDRIFT_SWITCH"] ?? "")
            .split(separator: ",")
            .compactMap { entry in
                let parts = entry.split(separator: ":")
                guard parts.count == 2, let time = TimeInterval(parts[0]) else { return nil }
                return (time, String(parts[1]))
            }
        guard logs || directory != nil || !toggleTimes.isEmpty || !switches.isEmpty else { return nil }

        let tools = DebugTools(controllers: controllers)
        if logs { tools.startLogging() }
        for time in toggleTimes {
            let timer = Timer(timeInterval: time, repeats: false) { _ in toggle() }
            RunLoop.main.add(timer, forMode: .common)
            tools.timers.append(timer)
        }
        for (time, name) in switches {
            let timer = Timer(timeInterval: time, repeats: false) { _ in switchTo(name) }
            RunLoop.main.add(timer, forMode: .common)
            tools.timers.append(timer)
        }
        if let directory {
            let times = (environment["SNOWDRIFT_SNAPSHOT_TIMES"] ?? "10")
                .split(separator: ",")
                .compactMap { TimeInterval($0.trimmingCharacters(in: .whitespaces)) }
            tools.scheduleSnapshots(in: directory, at: times)
        }
        return tools
    }

    /// Draws the snowmen and penguins on a screen into a snapshot of it. Given a context in
    /// points with its origin at the bottom-left corner of the screen, and the screen's frame.
    var drawCharacters: ((CGContext, CGRect) -> Void)?

    private init(controllers: @escaping () -> [OverlayWindowController]) {
        self.controllers = controllers
    }

    private func startLogging() {
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                for (index, controller) in self.controllers().enumerated() {
                    FileHandle.standardError.write(Data("[screen \(index)] \(controller.debugSummary)\n".utf8))
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        timers.append(timer)
    }

    private func scheduleSnapshots(in directory: URL, at times: [TimeInterval]) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for time in times {
            let timer = Timer(timeInterval: time, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    for (index, controller) in self.controllers().enumerated() {
                        let frame = controller.geometry.frame
                        guard let image = controller.renderSnapshot(adding: { [weak self] context in
                            self?.drawCharacters?(context, frame)
                        }) else { continue }
                        // A whole number of seconds is written plainly, anything else to a tenth.
                        let stamp = time == time.rounded() ? "\(Int(time))" : String(format: "%.1f", time)
                        let name = "screen\(index)-t\(stamp).png"
                        Self.writePNG(image, to: directory.appendingPathComponent(name))
                        let clear = Int((Self.transparentShare(of: image) * 100).rounded())
                        let drift = String(format: "%.2f", Double(controller.debugDeviation))
                        FileHandle.standardError.write(Data(
                            "[screen \(index)] snapshot \(name): \(clear)% of the frame is fully transparent; "
                            .appending("layers are within \(drift) pt of the simulation\n").utf8
                        ))
                    }
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            timers.append(timer)
        }
    }

    /// How much of a rendered frame is completely see-through. It should be nearly all of it:
    /// anything else would hide the desktop behind the overlay.
    private static func transparentShare(of image: CGImage) -> Double {
        guard let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return 0 }
        let length = CFDataGetLength(data)
        var clear = 0
        var total = 0
        // Alpha is the fourth byte of each pixel. Every 16th pixel is plenty.
        for offset in stride(from: 3, to: length, by: 64) {
            total += 1
            if bytes[offset] == 0 { clear += 1 }
        }
        return total == 0 ? 0 : Double(clear) / Double(total)
    }

    /// What pictures are flattened onto: dark, so that white snow is seen, or white when
    /// `SNOWDRIFT_SNAPSHOT_BACKDROP=white` asks to see how things look over a pale window.
    static let usualBackdrop: CGColor = ProcessInfo.processInfo.environment["SNOWDRIFT_SNAPSHOT_BACKDROP"] == "white"
        ? CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        : CGColor(srgbRed: 0.1, green: 0.13, blue: 0.2, alpha: 1)

    /// Flattens the transparent overlay onto a dark backdrop so white snow is visible, then saves it.
    /// - Parameter backdrop: What to flatten it onto, if not the usual.
    static func writePNG(_ image: CGImage, to url: URL, backdrop chosen: CGColor? = nil) {
        let backdrop = chosen ?? usualBackdrop
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: image.width,
            height: image.height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return }

        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(backdrop)
        context.fill(bounds)
        context.draw(image, in: bounds)

        guard let flattened = context.makeImage(),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)
        else { return }
        CGImageDestinationAddImage(destination, flattened, nil)
        CGImageDestinationFinalize(destination)
    }
}
