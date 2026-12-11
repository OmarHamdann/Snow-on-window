import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

/// A pretend desktop that remembers what each screen shows and counts how often it was changed.
private final class FakeDesktop: WallpaperDesktop {
    var showing: [String: URL] = [:]
    private(set) var changes: [(screen: String, url: URL)] = []

    func wallpaper(onScreen identifier: String) -> URL? {
        showing[identifier]
    }

    func setWallpaper(_ url: URL, onScreen identifier: String) -> Bool {
        showing[identifier] = url
        changes.append((identifier, url))
        return true
    }
}

@Suite("WallpaperLibrary")
struct WallpaperLibraryTests {
    private let library = WallpaperLibrary(directory: URL(fileURLWithPath: "/Users/someone/Library/Application Support/Snowdrift/Wallpapers"))

    @Test func paintingsLiveInTheAppsOwnFolderInApplicationSupport() {
        let support = URL(fileURLWithPath: "/Users/someone/Library/Application Support")
        #expect(WallpaperLibrary.defaultDirectory(inApplicationSupport: support).path
            == "/Users/someone/Library/Application Support/Snowdrift/Wallpapers")
    }

    @Test func eachWeatherAndScreenSizeHasItsOwnFile() {
        let big = library.fileURL(for: .snow, pixelSize: CGSize(width: 2940, height: 1912))
        #expect(big.lastPathComponent == "snow-v1-2940x1912.jpg")
        #expect(library.fileURL(for: .sakura, pixelSize: CGSize(width: 2940, height: 1912)) != big)
        #expect(library.fileURL(for: .snow, pixelSize: CGSize(width: 1920, height: 1080)) != big)
        #expect(big.deletingLastPathComponent().path == library.directory.path)
    }

    @Test func eachSkyHasItsOwnFileAndTheDaytimeSkyIsThePlainOne() {
        let size = CGSize(width: 2940, height: 1912)
        let plain = library.fileURL(for: .snow, pixelSize: size)
        // By day the painting is the one made with no sky in mind, so it is not painted twice.
        #expect(library.fileURL(for: .snow, sky: SkyLook(part: .day, moonStep: 9), pixelSize: size) == plain)
        #expect(library.fileURL(for: .snow, sky: nil, pixelSize: size) == plain)
        #expect(library.fileURL(for: .snow, sky: SkyLook(part: .dawn, moonStep: 9), pixelSize: size).lastPathComponent
            == "snow-dawn-v1-2940x1912.jpg")
        #expect(library.fileURL(for: .snow, sky: SkyLook(part: .dusk, moonStep: 9), pixelSize: size).lastPathComponent
            == "snow-dusk-v1-2940x1912.jpg")
        // A night painting is of one night's moon, and of one side of the equator.
        #expect(library.fileURL(for: .snow, sky: SkyLook(part: .night, moonStep: 9), pixelSize: size).lastPathComponent
            == "snow-night-m09-v1-2940x1912.jpg")
        #expect(library.fileURL(for: .fog, sky: SkyLook(part: .night, moonStep: 14, southern: true), pixelSize: size).lastPathComponent
            == "fog-night-m14s-v1-2940x1912.jpg")
        // All of them are the library's own.
        #expect(library.contains(library.fileURL(for: .clear, sky: SkyLook(part: .night, moonStep: 27), pixelSize: size)))
    }

    @Test func nightPaintingsOfAnotherMoonAreTheOnesToClearOut() {
        let names = [
            "snow-v1-2940x1912.jpg", "snow-dawn-v1-2940x1912.jpg", "snow-night-m09-v1-2940x1912.jpg",
            "snow-night-m10-v1-2940x1912.jpg", "fog-night-m09s-v1-1920x1080.jpg", "aurora-night-m27-v1-2940x1912.jpg",
            "notes.txt", "odd-night-mxx.jpg",
        ]
        #expect(WallpaperLibrary.nightPaintings(in: names, notOf: 9)
            == ["snow-night-m10-v1-2940x1912.jpg", "aurora-night-m27-v1-2940x1912.jpg"])
        #expect(WallpaperLibrary.nightPaintings(in: names, notOf: 3).count == 4)
        #expect(WallpaperLibrary.nightPaintings(in: [], notOf: 0).isEmpty)
    }

    @Test func knowsItsOwnPaintingsFromTheUsersPictures() {
        #expect(library.contains(library.fileURL(for: .rain, pixelSize: CGSize(width: 100, height: 100))))
        #expect(!library.contains(URL(fileURLWithPath: "/System/Library/Desktop Pictures/Something.heic")))
        #expect(!library.contains(URL(fileURLWithPath: "/Users/someone/Pictures/snow-v1-100x100.jpg")))
        // A folder inside the library is not the library.
        #expect(!library.contains(library.directory.appendingPathComponent("Other/picture.jpg")))
    }

    @Test func recognisesItsOwnFolderHoweverThePathIsSpelled() throws {
        // A real folder, and a link that is a second way of spelling it.
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("snowdrift-\(UUID().uuidString)")
        let folder = base.appendingPathComponent("Wallpapers")
        let link = base.appendingPathComponent("Link")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder)

        let library = WallpaperLibrary(directory: link)
        let throughLink = library.fileURL(for: .snow, pixelSize: CGSize(width: 10, height: 10))
        let direct = folder.appendingPathComponent(throughLink.lastPathComponent)

        #expect(library.contains(throughLink))
        #expect(library.contains(direct))
        #expect(WallpaperLibrary.isSameFile(throughLink, direct))
        // A detour through another folder and back does not fool it either.
        let roundabout = base.appendingPathComponent("Other/../Wallpapers/" + direct.lastPathComponent)
        #expect(library.contains(roundabout))
        #expect(!WallpaperLibrary.isSameFile(direct, folder.appendingPathComponent("rain-v1-10x10.jpg")))
        #expect(!library.contains(base.appendingPathComponent("picture.jpg")))
    }

    @Test func paintsAtTheScreensFullResolution() {
        #expect(WallpaperLibrary.pixelSize(points: CGSize(width: 1470, height: 956), scale: 2) == CGSize(width: 2940, height: 1912))
        #expect(WallpaperLibrary.pixelSize(points: CGSize(width: 1920, height: 1080), scale: 1) == CGSize(width: 1920, height: 1080))
    }

    @Test func veryLargeScreensAreCappedKeepingTheirShape() {
        let size = WallpaperLibrary.pixelSize(points: CGSize(width: 3008, height: 1692), scale: 2)
        #expect(size.width == 5120)
        #expect(abs(size.width / size.height - 3008.0 / 1692.0) < 0.01)
    }
}

@Suite("WallpaperSwitcher")
struct WallpaperSwitcherTests {
    private let library = WallpaperLibrary(directory: URL(fileURLWithPath: "/tmp/snowdrift-tests/Wallpapers"))
    private let holiday = URL(fileURLWithPath: "/Users/someone/Pictures/Holiday.heic")
    private let mountains = URL(fileURLWithPath: "/Users/someone/Pictures/Mountains.jpg")
    private let size = CGSize(width: 2940, height: 1912)

    private var winter: URL { library.fileURL(for: .snow, pixelSize: size) }
    private var spring: URL { library.fileURL(for: .sakura, pixelSize: size) }

    private func makeSwitcher(_ desktop: FakeDesktop, originals: [String: URL] = [:], missing: Set<URL> = []) -> WallpaperSwitcher {
        WallpaperSwitcher(desktop: desktop, library: library, originals: originals, fileExists: { !missing.contains($0) })
    }

    @Test func aPaintingGoesUpAndTheUsersPictureIsRemembered() {
        let desktop = FakeDesktop()
        desktop.showing = ["a": holiday]
        let switcher = makeSwitcher(desktop)
        var saved: [String: URL]?
        switcher.onOriginalsChange = { saved = $0 }

        switcher.reconcile(screens: ["a"], wanted: ["a": winter])

        #expect(desktop.showing["a"] == winter)
        #expect(switcher.originals == ["a": holiday])
        #expect(saved == ["a": holiday])
    }

    @Test func turningItOffPutsTheUsersPictureBack() {
        let desktop = FakeDesktop()
        desktop.showing = ["a": holiday]
        let switcher = makeSwitcher(desktop)
        switcher.reconcile(screens: ["a"], wanted: ["a": winter])

        switcher.reconcile(screens: ["a"], wanted: [:])

        #expect(desktop.showing["a"] == holiday)
    }

    @Test func changingTheWeatherSwapsThePaintingButKeepsTheSameOriginal() {
        let desktop = FakeDesktop()
        desktop.showing = ["a": holiday]
        let switcher = makeSwitcher(desktop)
        switcher.reconcile(screens: ["a"], wanted: ["a": winter])

        switcher.reconcile(screens: ["a"], wanted: ["a": spring])

        #expect(desktop.showing["a"] == spring)
        // One of our own paintings is never mistaken for the user's picture.
        #expect(switcher.originals == ["a": holiday])
    }

    @Test func nothingIsTouchedWhenEverythingIsAlreadyRight() {
        let desktop = FakeDesktop()
        desktop.showing = ["a": holiday]
        let switcher = makeSwitcher(desktop)
        switcher.reconcile(screens: ["a"], wanted: ["a": winter])
        let before = desktop.changes.count

        switcher.reconcile(screens: ["a"], wanted: ["a": winter])
        switcher.reconcile(screens: ["a"], wanted: ["a": winter])

        #expect(desktop.changes.count == before)
    }

    @Test func theUsersOwnPictureIsNeverTouchedWhileTheOptionIsOff() {
        let desktop = FakeDesktop()
        desktop.showing = ["a": holiday]
        let switcher = makeSwitcher(desktop, originals: ["a": mountains])

        switcher.reconcile(screens: ["a"], wanted: [:])

        #expect(desktop.changes.isEmpty)
        #expect(desktop.showing["a"] == holiday)
    }

    @Test func ifTheUserPicksANewPictureWhileAPaintingIsUpTheirChoiceWins() {
        let desktop = FakeDesktop()
        desktop.showing = ["a": holiday]
        let switcher = makeSwitcher(desktop)
        switcher.reconcile(screens: ["a"], wanted: ["a": winter])

        // The user opens System Settings and chooses something else, then switches the option off.
        desktop.showing["a"] = mountains
        switcher.reconcile(screens: ["a"], wanted: [:])

        #expect(desktop.showing["a"] == mountains)
    }

    @Test func aPictureTheUserPickedMeanwhileBecomesTheOneToPutBack() {
        let desktop = FakeDesktop()
        desktop.showing = ["a": holiday]
        let switcher = makeSwitcher(desktop)
        switcher.reconcile(screens: ["a"], wanted: ["a": winter])

        desktop.showing["a"] = mountains
        switcher.reconcile(screens: ["a"], wanted: ["a": spring])
        #expect(desktop.showing["a"] == spring)
        #expect(switcher.originals == ["a": mountains])

        switcher.reconcile(screens: ["a"], wanted: [:])
        #expect(desktop.showing["a"] == mountains)
    }

    @Test func eachScreenIsHandledOnItsOwn() {
        let desktop = FakeDesktop()
        desktop.showing = ["a": holiday, "b": mountains]
        let switcher = makeSwitcher(desktop)

        // The weather is on for screen a only.
        switcher.reconcile(screens: ["a", "b"], wanted: ["a": winter])
        #expect(desktop.showing == ["a": winter, "b": mountains])
        #expect(switcher.originals == ["a": holiday])

        // Then on for both, then off for a.
        switcher.reconcile(screens: ["a", "b"], wanted: ["a": winter, "b": winter])
        switcher.reconcile(screens: ["a", "b"], wanted: ["b": winter])
        #expect(desktop.showing == ["a": holiday, "b": winter])
        #expect(switcher.originals == ["a": holiday, "b": mountains])
    }

    @Test func aPaintingLeftUpAfterACrashIsClearedAtTheNextLaunch() {
        // The app was killed with a painting showing; the original was saved earlier.
        let desktop = FakeDesktop()
        desktop.showing = ["a": winter]
        let switcher = makeSwitcher(desktop, originals: ["a": holiday])

        switcher.reconcile(screens: ["a"], wanted: [:])

        #expect(desktop.showing["a"] == holiday)
    }

    @Test func aSpaceStillShowingAPaintingIsPutRightWhenVisited() {
        // macOS keeps a wallpaper per Space. The option was switched off on another Space;
        // now the user comes to this one, which still has the painting.
        let desktop = FakeDesktop()
        desktop.showing = ["a": spring]
        let switcher = makeSwitcher(desktop, originals: ["a": holiday])

        switcher.reconcile(screens: ["a"], wanted: [:])

        #expect(desktop.showing["a"] == holiday)
    }

    @Test func ifTheOriginalPictureHasBeenDeletedThePaintingStays() {
        let desktop = FakeDesktop()
        desktop.showing = ["a": winter]
        let switcher = makeSwitcher(desktop, originals: ["a": holiday], missing: [holiday])

        switcher.reconcile(screens: ["a"], wanted: [:])

        // Better a painting than a blank desktop.
        #expect(desktop.showing["a"] == winter)
        #expect(desktop.changes.isEmpty)
    }

    @Test func aScreenWhosePaintingIsNotReadyYetIsLeftAlone() {
        let desktop = FakeDesktop()
        desktop.showing = ["a": holiday, "b": mountains]
        let switcher = makeSwitcher(desktop)

        // Only screen a's painting has been painted so far.
        switcher.reconcile(screens: ["a", "b"], wanted: ["a": winter])

        #expect(desktop.showing["b"] == mountains)
    }

    @Test func aScreenThatIsNotConnectedIsIgnored() {
        let desktop = FakeDesktop()
        desktop.showing = ["a": holiday]
        let switcher = makeSwitcher(desktop)

        switcher.reconcile(screens: ["a"], wanted: ["a": winter, "gone": winter])

        #expect(desktop.showing["gone"] == nil)
        #expect(desktop.changes.count == 1)
    }

    @Test func aPaintingReportedBackUnderAnotherSpellingIsStillKnownAsOurs() throws {
        // macOS can report a wallpaper's path spelled differently from how it was set.
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("snowdrift-\(UUID().uuidString)")
        let folder = base.appendingPathComponent("Wallpapers")
        let link = base.appendingPathComponent("Link")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder)

        let library = WallpaperLibrary(directory: link)
        let asSet = library.fileURL(for: .snow, pixelSize: size)
        let asReported = folder.appendingPathComponent(asSet.lastPathComponent)
        let desktop = FakeDesktop()
        desktop.showing = ["a": holiday]
        let switcher = WallpaperSwitcher(desktop: desktop, library: library, fileExists: { _ in true })

        switcher.reconcile(screens: ["a"], wanted: ["a": asSet])
        desktop.showing["a"] = asReported
        let changesSoFar = desktop.changes.count

        // Nothing to do: it is already showing the right painting.
        switcher.reconcile(screens: ["a"], wanted: ["a": asSet])
        #expect(desktop.changes.count == changesSoFar)
        // And the painting is never mistaken for the user's picture.
        #expect(switcher.originals == ["a": holiday])

        switcher.reconcile(screens: ["a"], wanted: [:])
        #expect(desktop.showing["a"] == holiday)
    }

    @Test func rememberedPicturesAreOnlySavedWhenTheyChange() {
        let desktop = FakeDesktop()
        desktop.showing = ["a": holiday]
        let switcher = makeSwitcher(desktop)
        var saves = 0
        switcher.onOriginalsChange = { _ in saves += 1 }

        switcher.reconcile(screens: ["a"], wanted: ["a": winter])
        switcher.reconcile(screens: ["a"], wanted: ["a": spring])
        switcher.reconcile(screens: ["a"], wanted: [:])

        #expect(saves == 1)
    }
}
