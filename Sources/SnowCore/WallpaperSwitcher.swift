import CoreGraphics
import Foundation

/// Where the app keeps the wallpapers it paints, and what each file is called.
public struct WallpaperLibrary: Equatable, Sendable {
    /// Bumped when the paintings change, so pictures painted by an older version are not reused.
    public static let paintingVersion = 1

    public let directory: URL

    public init(directory: URL) {
        self.directory = directory.standardizedFileURL
    }

    /// `Snowdrift/Wallpapers` inside the user's Application Support folder.
    public static func defaultDirectory(inApplicationSupport support: URL) -> URL {
        support.appendingPathComponent("Snowdrift", isDirectory: true)
            .appendingPathComponent("Wallpapers", isDirectory: true)
    }

    /// The file for one kind of weather, painted at one size. Each screen size gets its own painting.
    public func fileURL(for effect: EffectKind, pixelSize: CGSize) -> URL {
        fileURL(for: effect, sky: nil, pixelSize: pixelSize)
    }

    /// The file for one kind of weather under one sky. Without a sky it is the painting as it
    /// always was: by day, or for the weather of the night, at night under a full moon.
    public func fileURL(for effect: EffectKind, sky: SkyLook?, pixelSize: CGSize) -> URL {
        let tag = sky?.fileTag ?? ""
        let name = "\(effect.rawValue)\(tag)-v\(Self.paintingVersion)-\(Int(pixelSize.width))x\(Int(pixelSize.height)).jpg"
        return directory.appendingPathComponent(name)
    }

    /// Of the files in the library's folder, the night paintings that show some other moon than
    /// tonight's. The moon will not be that shape again for weeks, so they can be cleared out.
    public static func nightPaintings(in names: [String], notOf step: Int) -> [String] {
        names.filter { name in
            guard let marker = name.range(of: "-night-m"), let painted = Int(name[marker.upperBound...].prefix(2)) else {
                return false
            }
            return painted != step
        }
    }

    /// Whether a file is one of the app's own paintings.
    ///
    /// The same folder can be spelled more than one way (through a symbolic link, or `/tmp` and
    /// `/private/tmp`), and macOS may hand a path back in a different spelling from the one it was
    /// given. Both sides are reduced to the real location before comparing, because mistaking a
    /// painting for the user's own picture would mean never putting their picture back.
    public func contains(_ url: URL) -> Bool {
        Self.realPath(url.deletingLastPathComponent()) == Self.realPath(directory)
    }

    private static func realPath(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }

    /// Whether two file locations are the same file, however each is spelled.
    /// Compares the folders, which must exist, and then the names, so it works for a file not yet written.
    public static func isSameFile(_ a: URL, _ b: URL) -> Bool {
        a.lastPathComponent == b.lastPathComponent
            && realPath(a.deletingLastPathComponent()) == realPath(b.deletingLastPathComponent())
    }

    /// The size to paint for a screen: its full resolution, but no larger than `maxDimension` on its long side.
    public static func pixelSize(points: CGSize, scale: CGFloat, maxDimension: CGFloat = 5120) -> CGSize {
        var width = (points.width * scale).rounded()
        var height = (points.height * scale).rounded()
        let longest = max(width, height)
        if longest > maxDimension, longest > 0 {
            width = (width * maxDimension / longest).rounded()
            height = (height * maxDimension / longest).rounded()
        }
        return CGSize(width: max(width, 1), height: max(height, 1))
    }
}

/// The desktop, as far as wallpapers go. The real one talks to macOS; tests use a stand-in.
public protocol WallpaperDesktop: AnyObject {
    /// The picture a screen is showing now.
    func wallpaper(onScreen identifier: String) -> URL?

    @discardableResult
    func setWallpaper(_ url: URL, onScreen identifier: String) -> Bool
}

/// Puts the app's paintings on the desktop and, just as carefully, takes them off again.
///
/// The rule it follows is simple and can be run at any time, as often as needed:
///
/// - A screen that should show a painting gets it. If the screen was showing the user's own
///   picture, that picture is remembered first.
/// - A screen that should not, but is still showing a painting, gets the remembered picture back.
/// - A screen showing the user's own picture when it should is never touched.
///
/// Because it only ever looks at what is showing now, it puts things right after a crash, after a
/// screen is plugged in, and on each Space as the user visits it (macOS keeps a wallpaper per Space
/// and only lets an app change the one in view).
public final class WallpaperSwitcher {
    /// The user's own wallpaper for each screen, as last seen. Kept between launches by whoever owns this.
    public private(set) var originals: [String: URL]
    /// Called whenever `originals` changes, so it can be saved.
    public var onOriginalsChange: (([String: URL]) -> Void)?

    private let desktop: WallpaperDesktop
    private let library: WallpaperLibrary
    private let fileExists: (URL) -> Bool

    public init(
        desktop: WallpaperDesktop,
        library: WallpaperLibrary,
        originals: [String: URL] = [:],
        fileExists: @escaping (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }
    ) {
        self.desktop = desktop
        self.library = library
        self.originals = originals
        self.fileExists = fileExists
    }

    /// Makes every screen show what it should.
    ///
    /// - Parameters:
    ///   - screens: Every connected screen.
    ///   - wanted: The painting each screen should show. A screen left out should show the user's own wallpaper.
    public func reconcile(screens: [String], wanted: [String: URL]) {
        var remembered = originals

        for screen in screens {
            let current = desktop.wallpaper(onScreen: screen)
            let showingOurs = current.map { library.contains($0) } ?? false

            if let target = wanted[screen] {
                // Whatever the user has up now is theirs: note it before covering it.
                if let current, !showingOurs { remembered[screen] = current.standardizedFileURL }
                if current.map({ WallpaperLibrary.isSameFile($0, target) }) != true {
                    desktop.setWallpaper(target, onScreen: screen)
                }
            } else if showingOurs, let original = remembered[screen], fileExists(original) {
                desktop.setWallpaper(original, onScreen: screen)
            }
        }

        if remembered != originals {
            originals = remembered
            onOriginalsChange?(remembered)
        }
    }
}
