import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

private func isClose(_ a: CGFloat, _ b: CGFloat, tolerance: CGFloat = 0.001) -> Bool {
    abs(a - b) <= tolerance
}

private func edge(_ owner: Surface.Owner, y: CGFloat, from: CGFloat, to: CGFloat) -> Surface {
    Surface(owner: owner, y: y, originX: from, width: to - from, exposed: [from...to])
}

@Suite("Animals: which, how many, and where they stand")
struct AnimalPerchTests {
    @Test func eachKindOfWeatherHasItsAnimalOrNone() {
        #expect(Animal.of(.rain) == .frog)
        #expect(Animal.of(.leaves) == .hedgehog)
        #expect(Animal.of(.sakura) == .butterflies)
        #expect(Animal.of(.meteors) == .owl)
        // Snow has the fox, which comes by itself; the penguins are put out by hand.
        #expect(Animal.of(.snow) == .fox)
        #expect(Animal.of(.sleet) == nil)
        #expect(Animal.of(.hail) == nil)
        #expect(Animal.of(.fireflies) == nil)
    }

    @Test func heavierWeatherBringsOutMoreOfThem() {
        #expect(Animal.frog.count(intensity: 0.3) == 1)
        #expect(Animal.frog.count(intensity: 1) == 2)
        #expect(Animal.frog.count(intensity: 2) == 3)
        #expect(Animal.butterflies.count(intensity: 0.2) == 2)
        #expect(Animal.butterflies.count(intensity: 1) == 4)
        #expect(Animal.butterflies.count(intensity: 3) == 6)
        #expect(Animal.owl.count(intensity: 3) == 1)
        #expect(Animal.hedgehog.count(intensity: 0.1) == 1)
    }

    @Test func theyStandOnlyWhereThereIsRoomAndItCanBeSeen() {
        // A window top with a stretch in the middle covered by another window, and the ground.
        let top = Surface(owner: .window(1), y: 500, originX: 100, width: 600, exposed: [100...300, 520...700])
        let short = edge(.window(2), y: 300, from: 800, to: 850)
        let ground = edge(.ground, y: 0, from: 0, to: 1400)
        let found = AnimalPerches.stretches(on: [top, short, ground], atLeast: 60, margin: 20, sides: 0...1400)
        #expect(found.map(\.owner) == [.window(1), .window(1), .ground])
        #expect(found[0].stretch == 120...280)
        #expect(found[1].stretch == 540...680)
        #expect(found[2].stretch == 20...1380)
        #expect(found.allSatisfy { $0.stretch.contains($0.x) })
        #expect(found[0].y == 500)
    }

    @Test func anEdgeUnderTheMenuBarIsLeftOut() {
        let high = edge(.window(1), y: 940, from: 100, to: 700)
        let low = edge(.window(2), y: 400, from: 100, to: 700)
        let found = AnimalPerches.stretches(on: [high, low], atLeast: 60, margin: 20, sides: 0...1400, below: 900)
        #expect(found.map(\.owner) == [.window(2)])
    }

    @Test func aLedgeNarrowerThanTheEdgeIsWhatCounts() {
        var top = edge(.window(1), y: 500, from: 100, to: 700)
        top.ledge = 110...690
        let found = AnimalPerches.stretches(on: [top], atLeast: 60, margin: 20, sides: 0...1400)
        #expect(found.first?.stretch == 130...670)
    }

    @Test func aSpotThatHasBeenCoveredIsNoLongerAPlaceToStand() {
        var top = edge(.window(1), y: 500, from: 100, to: 700)
        #expect(AnimalPerches.stretch(at: 400, on: top, margin: 20, sides: 0...1400) == 120...680)
        // Another window comes to lie over the middle of it.
        top.exposed = [100...300, 520...700]
        #expect(AnimalPerches.stretch(at: 400, on: top, margin: 20, sides: 0...1400) == nil)
        #expect(AnimalPerches.stretch(at: 250, on: top, margin: 20, sides: 0...1400) == 120...280)
    }

    @Test func aPlaceIsChosenOnAStretchItLikesIfThereIsOne() {
        let perches = [
            AnimalPerch(owner: .window(1), x: 0, y: 500, stretch: 100...200),
            AnimalPerch(owner: .ground, x: 0, y: 0, stretch: 0...1400),
        ]
        var generator = SeededGenerator(seed: 7)
        for _ in 0..<40 {
            let anywhere = AnimalPerches.choose(from: perches, using: &generator)
            #expect(anywhere.map { $0.stretch.contains($0.x) } == true)
            let onWindow = AnimalPerches.choose(from: perches, prefers: { $0.owner != .ground }, using: &generator)
            #expect(onWindow?.owner == .window(1))
            // Nothing it likes: it takes what there is.
            let fallback = AnimalPerches.choose(from: perches, prefers: { $0.owner == .dock }, using: &generator)
            #expect(fallback != nil)
        }
        #expect(AnimalPerches.choose(from: [], using: &generator) == nil)
    }

    @Test func longerStretchesAreChosenMoreOften() {
        let perches = [
            AnimalPerch(owner: .window(1), x: 0, y: 500, stretch: 0...100),
            AnimalPerch(owner: .window(2), x: 0, y: 300, stretch: 0...900),
        ]
        var generator = SeededGenerator(seed: 11)
        var long = 0
        for _ in 0..<400 where AnimalPerches.choose(from: perches, using: &generator)?.owner == .window(2) { long += 1 }
        #expect(long > 320 && long < 395)
    }
}

@Suite("Animals: the frog, the butterfly, the owl and the resting pointer")
struct AnimalMotionTests {
    @Test func aHopRisesAndComesDownWhereItSaid() {
        let hop = FrogHop(distance: 50)
        #expect(hop.position(at: 0) == .zero)
        #expect(isClose(hop.position(at: hop.duration).x, 50))
        #expect(isClose(hop.position(at: hop.duration).y, 0))
        // Highest in the middle, and as high as it says.
        #expect(isClose(hop.position(at: hop.duration / 2).y, hop.height))
        #expect(isClose(hop.position(at: hop.duration / 2).x, 25))
        // A longer hop is higher and takes longer.
        let long = FrogHop(distance: -100)
        #expect(long.height > hop.height && long.duration > hop.duration)
        #expect(isClose(long.position(at: long.duration).x, -100))
    }

    @Test func aFrogStaysOnItsStretch() {
        var generator = SeededGenerator(seed: 3)
        var x: CGFloat = 400
        let stretch: ClosedRange<CGFloat> = 300...520
        for _ in 0..<200 {
            guard let hop = FrogMind.hop(from: x, within: stretch, using: &generator) else {
                Issue.record("a frog with room to hop did not")
                return
            }
            x += hop.distance
            #expect(stretch.contains(x))
            #expect(abs(hop.distance) <= 62.001)
        }
    }

    @Test func atTheEndOfItsStretchItHopsBackIn() {
        var generator = SeededGenerator(seed: 5)
        for _ in 0..<30 {
            #expect((FrogMind.hop(from: 300, within: 300...520, using: &generator)?.distance ?? 0) > 0)
            #expect((FrogMind.hop(from: 518, within: 300...520, using: &generator)?.distance ?? 0) < 0)
        }
        // With nowhere to go at all it stays where it is.
        #expect(FrogMind.hop(from: 305, within: 300...310, using: &generator) == nil)
    }

    @Test func itHopsAwayFromWhatFrightensIt() {
        var generator = SeededGenerator(seed: 9)
        for _ in 0..<30 {
            let right = FrogMind.escape(from: 400, within: 100...900, awayFrom: 370, using: &generator)
            #expect((right?.distance ?? 0) >= 64)
            let left = FrogMind.escape(from: 400, within: 100...900, awayFrom: 430, using: &generator)
            #expect((left?.distance ?? 0) <= -64)
        }
        // Near the end it goes as far as there is room for.
        let short = FrogMind.escape(from: 860, within: 100...900, awayFrom: 800, using: &generator)
        #expect(short.map { isClose($0.distance, 40) } == true)
        // And with its back to the end it is cornered.
        #expect(FrogMind.escape(from: 890, within: 100...900, awayFrom: 850, using: &generator) == nil)
    }

    @Test func aButterflyNeverFliesStraightButArrives() {
        var generator = SeededGenerator(seed: 21)
        let area = CGRect(x: 0, y: 0, width: 1400, height: 900)
        let start = CGPoint(x: 100, y: 200)
        let end = CGPoint(x: 900, y: 600)
        for _ in 0..<20 {
            let points = ButterflyFlight.waypoints(from: start, to: end, in: area, using: &generator)
            #expect(points.first == start)
            #expect(points.last == end)
            #expect(points.count >= 4)
            #expect(points.allSatisfy { area.contains($0) || $0.x == area.maxX || $0.y == area.maxY })
            // Longer than the straight line, and not by a silly amount.
            let straight = hypot(end.x - start.x, end.y - start.y)
            let flown = ButterflyFlight.length(of: points)
            #expect(flown > straight && flown < straight * 1.6)
            // First to one side of the line and then to the other.
            let sides = points.dropFirst().dropLast().map { point -> CGFloat in
                (end.x - start.x) * (point.y - start.y) - (end.y - start.y) * (point.x - start.x)
            }
            for (one, next) in zip(sides, sides.dropFirst()) { #expect(one * next < 0) }
        }
    }

    @Test func aButterflyKeptToItsAreaStaysInIt() {
        var generator = SeededGenerator(seed: 2)
        let area = CGRect(x: 0, y: 100, width: 300, height: 200)
        for _ in 0..<20 {
            let points = ButterflyFlight.waypoints(
                from: CGPoint(x: 5, y: 105), to: CGPoint(x: 295, y: 110), in: area, sway: 60, using: &generator
            )
            #expect(points.allSatisfy { $0.x >= 0 && $0.x <= 300 && $0.y >= 100 && $0.y <= 300 })
        }
        // Nowhere to go is no journey.
        let still = ButterflyFlight.waypoints(from: CGPoint(x: 5, y: 105), to: CGPoint(x: 5, y: 105), in: area, using: &generator)
        #expect(still.count == 2)
    }

    @Test func thePointerIsAtRestOnceItHasStayedPut() {
        var rest = PointerRest(patience: 2.5, slack: 5)
        let spot = CGPoint(x: 400, y: 300)
        #expect(rest.update(spot, at: 0) == nil)
        #expect(rest.update(CGPoint(x: 402, y: 301), at: 1) == nil)
        #expect(rest.update(CGPoint(x: 401, y: 300), at: 2.6) == spot)
        #expect(rest.hasLeft(CGPoint(x: 403, y: 300)) == false)
        #expect(rest.hasLeft(CGPoint(x: 420, y: 300)))
        // It moves: the wait starts again from where it stops.
        #expect(rest.update(CGPoint(x: 500, y: 300), at: 3) == nil)
        #expect(rest.update(CGPoint(x: 500, y: 300), at: 5) == nil)
        #expect(rest.update(CGPoint(x: 500, y: 300), at: 5.6) == CGPoint(x: 500, y: 300))
        // Off the screen there is nothing to rest.
        #expect(rest.update(nil, at: 6) == nil)
        #expect(rest.hasLeft(nil))
        #expect(rest.update(CGPoint(x: 500, y: 300), at: 6.5) == nil)
    }

    @Test func anOwlLooksTowardsWhatItWatches() {
        let eyes = CGPoint(x: 500, y: 500)
        let right = OwlGaze.offset(toward: CGPoint(x: 900, y: 500), from: eyes)
        #expect(isClose(right.dx, 1.5) && isClose(right.dy, 0))
        let below = OwlGaze.offset(toward: CGPoint(x: 500, y: 100), from: eyes)
        #expect(isClose(below.dx, 0) && isClose(below.dy, -1.5))
        // Something close by is looked at less sharply.
        let near = OwlGaze.offset(toward: CGPoint(x: 530, y: 500), from: eyes)
        #expect(isClose(near.dx, 0.75))
        #expect(OwlGaze.offset(toward: eyes, from: eyes) == .zero)
    }
}
