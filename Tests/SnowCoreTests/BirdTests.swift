import CoreGraphics
import Testing
@testable import SnowCore

@Suite("Birds that perch")
struct BirdTests {
    private func perch(on owner: Surface.Owner = .window(1), y: CGFloat = 300, _ stretch: ClosedRange<CGFloat>) -> AnimalPerch {
        AnimalPerch(owner: owner, x: (stretch.lowerBound + stretch.upperBound) / 2, y: y, stretch: stretch)
    }

    private func eave(of owner: Surface.Owner = .window(2), y: CGFloat, _ shown: ClosedRange<CGFloat>) -> Eave {
        Eave(owner: owner, y: y, originX: shown.lowerBound, width: shown.upperBound - shown.lowerBound, exposed: [shown])
    }

    @Test func birdsAreAboutByDayAndNotInWeatherThatKnocksThemAbout() {
        for kind in EffectKind.allCases {
            #expect(!Birds.areOut(in: kind, isNight: true))
        }
        #expect(Birds.areOut(in: .clear, isNight: false))
        #expect(Birds.areOut(in: .snow, isNight: false))
        #expect(Birds.areOut(in: .rain, isNight: false))
        #expect(!Birds.areOut(in: .hail, isNight: false))
        #expect(!Birds.areOut(in: .meteors, isNight: false))
        #expect(!Birds.areOut(in: .fireflies, isNight: false))
        #expect(!Birds.areOut(in: .aurora, isNight: false))
    }

    @Test func onlyTheWetSendsThemUnderCover() {
        #expect(Birds.keepUnderCover(in: .rain))
        #expect(Birds.keepUnderCover(in: .sleet))
        #expect(!Birds.keepUnderCover(in: .snow))
        #expect(!Birds.keepUnderCover(in: .clear))
        #expect(Birds.areFluffed(in: .snow))
        #expect(!Birds.areFluffed(in: .sakura))
    }

    @Test func aWindowAboveShelters() {
        let found = BirdShelter.covered([perch(100...500)], by: [eave(y: 420, 300...700)])
        #expect(found.count == 1)
        #expect(found.first?.stretch == 300...500)
        #expect(found.first?.owner == .window(1))
        #expect(found.first?.y == 300)
    }

    @Test func aWindowTooNearTooFarOrToOneSideSheltersNothing() {
        let standing = [perch(100...500)]
        // No room to stand under it.
        #expect(BirdShelter.covered(standing, by: [eave(y: 330, 300...700)]).isEmpty)
        // So far up that the rain blows in underneath.
        #expect(BirdShelter.covered(standing, by: [eave(y: 800, 300...700)]).isEmpty)
        // Below the place to stand.
        #expect(BirdShelter.covered(standing, by: [eave(y: 200, 300...700)]).isEmpty)
        // Off to one side, with only a sliver over the edge.
        #expect(BirdShelter.covered(standing, by: [eave(y: 420, 490...900)]).isEmpty)
    }

    @Test func aWindowDoesNotShelterItsOwnTop() {
        #expect(BirdShelter.covered([perch(on: .window(2), 100...500)], by: [eave(of: .window(2), y: 420, 100...500)]).isEmpty)
    }

    @Test func aBirdHopsTowardsCrumbsAndPecksWhenItReachesThem() {
        var generator = SeededGenerator(seed: 7)
        let far = BirdMind.next(at: 100, within: 0...400, crumb: 200, isHuddled: false, using: &generator)
        guard case .hop(let hop) = far else {
            Issue.record("a bird far from the crumbs should hop: \(far)")
            return
        }
        #expect(hop.distance > 0)
        #expect(hop.distance <= 24)
        let back = BirdMind.next(at: 300, within: 0...400, crumb: 200, isHuddled: false, using: &generator)
        guard case .hop(let other) = back else {
            Issue.record("a bird far from the crumbs should hop: \(back)")
            return
        }
        #expect(other.distance < 0)
        #expect(BirdMind.next(at: 196, within: 0...400, crumb: 200, isHuddled: false, using: &generator) == .peck)
    }

    @Test func aBirdNeverHopsOffTheEndOfItsStretchOrPastTheCrumbs() {
        var generator = SeededGenerator(seed: 11)
        for step in 0..<400 {
            let x = CGFloat(step % 81)
            if case .hop(let hop) = BirdMind.next(at: x, within: 0...80, crumb: nil, isHuddled: step % 2 == 0, using: &generator) {
                #expect(x + hop.distance >= -0.001)
                #expect(x + hop.distance <= 80.001)
                #expect(abs(hop.distance) > 0)
            }
            if case .hop(let hop) = BirdMind.next(at: 10, within: 0...80, crumb: 40, isHuddled: false, using: &generator) {
                #expect(10 + hop.distance < 40)
            }
        }
    }

    @Test func aHuddledBirdMostlyStaysWhereItIs() {
        var generator = SeededGenerator(seed: 3)
        var hops = 0
        var huddledHops = 0
        for _ in 0..<600 {
            if case .hop = BirdMind.next(at: 200, within: 0...400, crumb: nil, isHuddled: false, using: &generator) { hops += 1 }
            if case .hop = BirdMind.next(at: 200, within: 0...400, crumb: nil, isHuddled: true, using: &generator) { huddledHops += 1 }
        }
        #expect(huddledHops * 2 < hops)
    }

    @Test func crumbsLieInsideTheirStretchAndAreEatenOneAtATime() {
        var generator = SeededGenerator(seed: 5)
        var crumbs = Crumbs(owner: .ground, around: 10, count: 9, within: 0...300, using: &generator)
        #expect(crumbs.count == 9)
        #expect(crumbs.offsets.allSatisfy { (0...300).contains($0) })
        #expect(crumbs.offsets == crumbs.offsets.sorted())

        // Nothing in reach from far away.
        let missed = crumbs.peck(at: 250)
        #expect(missed == nil)
        #expect(crumbs.count == 9)

        var eaten = 0
        while let near = crumbs.nearest(to: 0) {
            let taken = crumbs.peck(at: near)
            #expect(taken == near)
            eaten += 1
        }
        #expect(eaten == 9)
        #expect(crumbs.isEmpty)
        let nothing = crumbs.peck(at: 10)
        #expect(nothing == nil)
    }

    @Test func aBirdComesDownFromAboveAndArrivesOnItsPerch() {
        var generator = SeededGenerator(seed: 9)
        let size = CGSize(width: 1470, height: 956)
        for step in 0..<200 {
            let perch = CGPoint(x: CGFloat(step) * 7, y: CGFloat(step % 9) * 90)
            let flight = BirdFlight.approach(to: perch, in: size, using: &generator)
            #expect(flight.end == perch)
            #expect(flight.start.y > perch.y)
            #expect(flight.start.y <= size.height + 30)
            #expect(flight.start.x >= -40 && flight.start.x <= size.width + 40)
            #expect(flight.duration >= 0.35 && flight.duration < 2)
            // It comes in over the edge, never up through it.
            for share in stride(from: CGFloat(0), through: 1, by: 0.1) {
                #expect(flight.position(at: share).y >= perch.y - 0.001)
            }
        }
    }

    @Test func aBirdFliesUpAndAwayFromWhatDroveItOff() {
        var generator = SeededGenerator(seed: 13)
        let spot = CGPoint(x: 500, y: 300)
        for _ in 0..<100 {
            let right = BirdFlight.escape(from: spot, awayFrom: 440, using: &generator)
            #expect(right.end.x > spot.x)
            #expect(right.heading == 1)
            let left = BirdFlight.escape(from: spot, awayFrom: 560, using: &generator)
            #expect(left.end.x < spot.x)
            #expect(left.heading == -1)
            let any = BirdFlight.escape(from: spot, awayFrom: nil, using: &generator)
            #expect(any.end.y > spot.y + 200)
            #expect(any.start == spot)
        }
    }
}
