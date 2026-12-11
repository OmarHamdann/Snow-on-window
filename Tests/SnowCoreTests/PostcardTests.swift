import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

@Suite("Postcards: what goes where, and what they are called")
struct PostcardTests {
    @Test func theCardShowsAllRoundThePictureAndMoreBelowIt() {
        let picture = CGSize(width: 1470, height: 956)
        let card = Postcard.cardSize(forPicture: picture)
        #expect(card.width == picture.width + 2 * Postcard.margin)
        #expect(card.height == picture.height + Postcard.margin + Postcard.foot)
        // The picture sits in from the left by the margin and up from the bottom by the foot,
        // which is the wider of the two: that is where the caption goes.
        #expect(Postcard.pictureOrigin == CGPoint(x: Postcard.margin, y: Postcard.foot))
        #expect(Postcard.foot > Postcard.margin * 2)
        #expect(Postcard.pictureOrigin.x + picture.width + Postcard.margin == card.width)
        #expect(Postcard.pictureOrigin.y + picture.height + Postcard.margin == card.height)
    }

    @Test func windowsBecomePanesWithTheFurthestBackFirst() {
        let screen = CGRect(x: 0, y: 0, width: 1470, height: 956)
        let front = WindowInfo(id: 1, bounds: CGRect(x: 100, y: 200, width: 600, height: 400))
        let back = WindowInfo(id: 2, bounds: CGRect(x: 300, y: 50, width: 800, height: 700))
        let panes = Postcard.panes(for: [front, back], on: screen)
        #expect(panes.count == 2)
        // The window list has the y axis pointing down from the top of the screen; a picture
        // is drawn with it pointing up from the bottom.
        #expect(panes[0].frame == CGRect(x: 300, y: 956 - 750, width: 800, height: 700))
        #expect(panes[1].frame == CGRect(x: 100, y: 956 - 600, width: 600, height: 400))
        #expect(!panes[0].isWidget)
    }

    @Test func onlyWhatIsOnThisScreenIsDrawnAndWidgetsAreMarked() {
        // A second screen to the right of the first.
        let screen = CGRect(x: 1470, y: 0, width: 1920, height: 1080)
        let elsewhere = WindowInfo(id: 1, bounds: CGRect(x: 100, y: 100, width: 500, height: 300))
        let here = WindowInfo(id: 2, bounds: CGRect(x: 1600, y: 300, width: 500, height: 300))
        let straddling = WindowInfo(id: 3, bounds: CGRect(x: 1300, y: 400, width: 400, height: 200))
        let widget = WindowInfo(id: 4, bounds: CGRect(x: 2000, y: 800, width: 160, height: 160), kind: .widget)
        let sliver = WindowInfo(id: 5, bounds: CGRect(x: 1700, y: 500, width: 300, height: 4))
        let panes = Postcard.panes(for: [elsewhere, here, straddling, widget, sliver], on: screen)
        #expect(panes.count == 3)
        // Measured from this screen's own corner. One that hangs over the edge is drawn where
        // it is: the picture's edge cuts it off.
        #expect(panes[0].frame == CGRect(x: 530, y: 1080 - 960, width: 160, height: 160))
        #expect(panes[0].isWidget)
        #expect(panes[1].frame.minX == -170)
        #expect(panes[2].frame == CGRect(x: 130, y: 1080 - 600, width: 500, height: 300))
        #expect(Postcard.panes(for: [], on: screen).isEmpty)
    }

    @Test func postcardsAreNamedForWhenTheyWereMadeAndNeverOverOneAnother() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 9, minute: 5, second: 7)))
        let name = Postcard.name(at: date, calendar: calendar)
        #expect(name == "Snowdrift 2026-12-11 at 09.05.07")
        // Names sort in the order the postcards were made.
        let later = try #require(calendar.date(byAdding: .second, value: 3, to: date))
        #expect(Postcard.name(at: later, calendar: calendar) > name)
        // Nothing in the name needs care in a file name.
        #expect(!name.contains("/") && !name.contains(":"))

        #expect(Postcard.freeName(name) { _ in false } == name)
        let taken: Set<String> = [name, name + " 2"]
        #expect(Postcard.freeName(name) { taken.contains($0) } == name + " 3")
    }

    @Test func theyAreKeptInAFolderOfTheAppsOwn() {
        let support = URL(fileURLWithPath: "/Users/someone/Library/Application Support", isDirectory: true)
        let folder = Postcard.defaultDirectory(inApplicationSupport: support)
        #expect(folder.path == "/Users/someone/Library/Application Support/Snowdrift/Postcards")
        // Beside the paintings, not among them.
        #expect(folder != WallpaperLibrary.defaultDirectory(inApplicationSupport: support))
        #expect(folder.deletingLastPathComponent() == WallpaperLibrary.defaultDirectory(inApplicationSupport: support).deletingLastPathComponent())
    }
}
