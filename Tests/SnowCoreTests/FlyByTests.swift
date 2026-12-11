import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

@Suite("Fly-bys: what crosses the sky, and which way")
struct FlyByTests {
    @Test func eachKindOfWeatherHasItsOwnOrNone() {
        #expect(FlyBy.of(.snow, isNight: false) == .sleigh)
        #expect(FlyBy.of(.snow, isNight: true) == .sleigh)
        #expect(FlyBy.of(.leaves, isNight: false) == .geese)
        #expect(FlyBy.of(.rain, isNight: false) == .geese)
        #expect(FlyBy.of(.sakura, isNight: false) == .kite)
        #expect(FlyBy.of(.fireflies, isNight: true) == .balloon)
        #expect(FlyBy.of(.meteors, isNight: true) == .comet)
        #expect(FlyBy.of(.aurora, isNight: false) == .comet)
        // A clear sky goes by the clock.
        #expect(FlyBy.of(.clear, isNight: false) == .balloon)
        #expect(FlyBy.of(.clear, isNight: true) == .comet)
        // Nothing flies through hail, and nothing could be seen in fog.
        #expect(FlyBy.of(.hail, isNight: false) == nil)
        #expect(FlyBy.of(.fog, isNight: true) == nil)
        // Every one of them turns up somewhere.
        let seen = Set(EffectKind.allCases.flatMap { kind in [true, false].compactMap { FlyBy.of(kind, isNight: $0) } })
        #expect(seen == Set(FlyBy.allCases))
    }

    @Test func whatTheWindCarriesGoesTheWayItBlows() {
        var generator = SeededGenerator(seed: 11)
        for _ in 0..<20 {
            #expect(FlyBy.kite.heading(wind: 0.6, using: &generator) == 1)
            #expect(FlyBy.kite.heading(wind: -0.3, using: &generator) == -1)
            #expect(FlyBy.balloon.heading(wind: -0.9, using: &generator) == -1)
        }
        // In still air, and for what flies under its own power, either way.
        var ways: [FlyBy: Set<CGFloat>] = [:]
        for _ in 0..<60 {
            ways[.kite, default: []].insert(FlyBy.kite.heading(wind: 0, using: &generator))
            ways[.geese, default: []].insert(FlyBy.geese.heading(wind: 0.9, using: &generator))
            ways[.sleigh, default: []].insert(FlyBy.sleigh.heading(wind: -0.9, using: &generator))
        }
        #expect(ways[.kite] == [1, -1])
        #expect(ways[.geese] == [1, -1])
        #expect(ways[.sleigh] == [1, -1])
    }

    @Test(arguments: FlyBy.allCases)
    func theWayAcrossKeepsToTheSky(flyBy: FlyBy) {
        var generator = SeededGenerator(seed: 5)
        let size = CGSize(width: 1470, height: 956)
        let span: CGFloat = 200
        for heading in [CGFloat(1), -1] {
            for _ in 0..<40 {
                let route = flyBy.route(in: size, span: span, heading: heading, using: &generator)
                // Going the way it was told to.
                #expect((route.end.x - route.start.x) * heading > 0)
                if flyBy.crossesTheScreen {
                    // In at one side and out at the other, and out of sight at both ends.
                    #expect(min(route.start.x, route.end.x) <= -span + 0.001)
                    #expect(max(route.start.x, route.end.x) >= size.width + span - 0.001)
                } else {
                    // The comet shows and fades inside the screen, well clear of its sides.
                    for point in [route.start, route.end] {
                        #expect(point.x > size.width * 0.08 && point.x < size.width * 0.92)
                    }
                }
                // All the way along it is in the upper part of the screen and under its top.
                for step in 0...20 {
                    let point = route.point(at: CGFloat(step) / 20)
                    #expect(point.y > size.height * 0.45, "\(flyBy) at \(step): \(point.y)")
                    #expect(point.y < size.height * 0.985, "\(flyBy) at \(step): \(point.y)")
                }
            }
        }
    }

    @Test func aRouteGoesFromItsStartToItsEndByWayOfTheBend() {
        let route = FlyBy.Route(start: CGPoint(x: 0, y: 10), control: CGPoint(x: 50, y: 110), end: CGPoint(x: 100, y: 10))
        #expect(route.point(at: 0) == route.start)
        #expect(route.point(at: 1) == route.end)
        // Halfway it is halfway across, and half as high above the ends as the bend is.
        let middle = route.point(at: 0.5)
        #expect(abs(middle.x - 50) < 0.001)
        #expect(abs(middle.y - 60) < 0.001)
    }

    @Test func theBalloonTakesItsTimeAndTheCometDoesNot() {
        #expect(FlyBy.balloon.crossing.lowerBound > FlyBy.geese.crossing.upperBound * 2)
        #expect(FlyBy.comet.crossing.upperBound < FlyBy.sleigh.crossing.lowerBound)
        for flyBy in FlyBy.allCases {
            #expect(flyBy.crossing.lowerBound >= 6)
        }
        // A few minutes apart.
        #expect(FlyBy.wait.lowerBound >= 180)
        #expect(FlyBy.wait.upperBound <= 900)
    }

    @Test func geeseFlyInAVBehindTheirLeader() {
        let skein = FlyBy.skein(of: 7)
        #expect(skein.count == 7)
        #expect(skein[0] == .zero)
        // Everyone else is behind the leader, some to each side.
        for place in skein.dropFirst() { #expect(place.x < -15) }
        let upper = skein.filter { $0.y > 0 }
        let lower = skein.filter { $0.y < 0 }
        #expect(upper.count == 4)
        #expect(lower.count == 2)
        // Further back along an arm is further out to the side: a V, not a line.
        for arm in [upper, lower] {
            let ordered = arm.sorted { $0.x > $1.x }
            for index in 1..<ordered.count {
                #expect(abs(ordered[index].y) > abs(ordered[index - 1].y))
                #expect(ordered[index].x < ordered[index - 1].x - 12)
            }
        }
        // No two are on top of each other.
        for first in skein.indices {
            for second in skein.indices where second > first {
                #expect(hypot(skein[first].x - skein[second].x, skein[first].y - skein[second].y) > 18)
            }
        }
        #expect(FlyBy.skein(of: 0).isEmpty)
        #expect(FlyBy.skein(of: 1) == [.zero])
    }
}
