import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

private let screen = CGSize(width: 1470, height: 956)
private let ground = Surface(owner: .ground, y: 0, originX: 0, width: 1470, exposed: [0...1470])

private func thrown(
    _ times: CGFloat, up elevation: CGFloat = 0.1, from spot: CGPoint = CGPoint(x: 300, y: 450), facing: CGFloat = 1
) -> PaperThrow {
    PaperThrow(from: spot, speed: PaperPlanes.trimSpeed * times, elevation: elevation, facing: facing)
}

@Suite("Paper planes: how one flies")
struct PaperPlaneFlightTests {
    @Test func aGentleThrowGlidesDownAndLands() {
        let flight = PaperPlanes.fly(thrown(1.05, up: 0.05), in: screen, surfaces: [ground])
        #expect(flight.loops == 0)
        #expect(flight.stalls == 0)
        guard case .landed(let owner, let offset) = flight.end else {
            Issue.record("it did not land")
            return
        }
        #expect(owner == .ground)
        #expect(offset >= 0 && offset <= 1470)
        // It never climbs to speak of, and it takes its time: a glide, not a fall.
        let top = flight.samples.map(\.position.y).max() ?? 0
        #expect(top < 480)
        #expect(flight.duration > 5)
        // It comes down about as steeply as its glide says.
        let early = flight.sample(at: 2).position
        let later = flight.sample(at: 4).position
        let sink = (early.y - later.y) / 2
        #expect(sink > 30 && sink < 80)
        #expect(abs(flight.samples.last?.position.y ?? 99) < 0.001)
    }

    @Test func thrownUpItRunsOutOfSpeedAndSwoops() {
        let flight = PaperPlanes.fly(thrown(1.8, up: 0.7), in: screen, surfaces: [ground])
        #expect(flight.stalls >= 1)
        #expect(flight.loops == 0)
        // It went up before it came down.
        let top = flight.samples.map(\.position.y).max() ?? 0
        #expect(top > 500)
        #expect(flight.end != .gone)
    }

    @Test func thrownHardItGoesRightOver() {
        let flight = PaperPlanes.fly(thrown(3.3, up: 0.1), in: screen, surfaces: [ground])
        #expect(flight.loops == 1)
        // The nose goes round the once, and counting on: no jump back in what is handed over.
        let pitches = flight.samples.map(\.pitch)
        let biggestJump = zip(pitches, pitches.dropFirst()).map { abs($1 - $0) }.max() ?? 0
        #expect(biggestJump < 0.5)
        let most = pitches.max() ?? 0
        #expect(most > 2 * .pi)
        // And it lies flat at the end, not a whole turn out.
        let last = flight.samples.last?.pitch ?? 0
        let flat = abs(last - (last / (2 * .pi)).rounded() * 2 * .pi)
        #expect(flat < 0.001)
    }

    @Test func aLoopIsCountedWhereItGoesOverTheTop() {
        // Not thrown so hard, it still goes right over, the once, and glides away. Its nose
        // has come all the way round: the glide it ends in is a little short of a whole turn
        // on from the throw, which must not lose it its loop.
        let once = PaperPlanes.fly(thrown(2.6, up: 0.1), in: screen, surfaces: [ground])
        #expect(once.loops == 1)
        #expect(once.stalls == 0)
        let most = once.samples.map { $0.pitch }.max() ?? 0
        #expect(most > 2 * .pi)
        let last = once.samples.last?.pitch ?? 0
        #expect(abs(last - 2 * .pi) < 0.001)

        // Thrown a little harder than a glide, it climbs, runs out of speed with its nose up
        // and drops it again: no loop.
        let short = PaperPlanes.fly(thrown(1.9, up: 0.1), in: screen, surfaces: [ground])
        #expect(short.loops == 0)
        #expect(short.stalls == 1)
        let shortMost = short.samples.map { $0.pitch }.max() ?? 0
        #expect(shortMost < .pi / 2)

        // Between the two it gets past upright with no speed left and falls over backwards.
        // Its nose goes all the way round, but that is a stall and not a loop.
        let over = PaperPlanes.fly(thrown(2.1, up: 0.1), in: screen, surfaces: [ground])
        #expect(over.loops == 0)
        #expect(over.stalls == 1)
        let overMost = over.samples.map { $0.pitch }.max() ?? 0
        #expect(overMost > 2 * .pi)
    }

    @Test func itLandsOnAWindowInItsWay() {
        // A window top right across below it, snow on it.
        let ledge = Surface(owner: .window(7), y: 300, originX: 200, width: 1000, exposed: [200...1200])
        let flight = PaperPlanes.fly(
            thrown(1.05, up: 0.05), in: screen, surfaces: [ledge, ground], depth: { owner, _ in owner == .window(7) ? 6 : 0 }
        )
        guard case .landed(let owner, let offset) = flight.end else {
            Issue.record("it did not land")
            return
        }
        #expect(owner == .window(7))
        #expect(offset >= 10 && offset <= 990)
        let last = flight.samples.last?.position ?? .zero
        // On top of the snow, where it ended.
        #expect(abs(last.y - 306) < 0.001)
        #expect(abs(last.x - (200 + offset)) < 0.001)

        // The part of the edge that cannot be seen is no place to land: it goes on down.
        let hidden = Surface(owner: .window(7), y: 300, originX: 200, width: 1000, exposed: [])
        let past = PaperPlanes.fly(thrown(1.05, up: 0.05), in: screen, surfaces: [hidden, ground])
        #expect(past.end != .gone)
        if case .landed(let owner, _) = past.end { #expect(owner == .ground) }

        // Coming up from below, an edge does not stop it.
        let above = Surface(owner: .window(9), y: 500, originX: 0, width: 1470, exposed: [0...1470])
        let rising = PaperPlanes.fly(thrown(1.9, up: 0.9), in: screen, surfaces: [above, ground])
        let top = rising.samples.map(\.position.y).max() ?? 0
        #expect(top > 500)
        if case .landed(let owner, _) = rising.end { #expect(owner == .window(9)) }
    }

    @Test func itBanksRoundAtTheSideOfTheScreen() {
        // Low enough to be down again before it has crossed to the other side.
        let flight = PaperPlanes.fly(thrown(1.2, from: CGPoint(x: 1100, y: 250)), in: screen, surfaces: [ground])
        #expect(flight.turns == 1)
        // It stays on the screen all the way.
        let farthest = flight.samples.map(\.position.x).max() ?? 0
        #expect(farthest < 1470)
        // Seen end on in the middle of the turn, and facing the other way after it.
        let facings = flight.samples.map(\.facing)
        let endOn = facings.contains { abs($0) < 0.3 }
        #expect(endOn)
        #expect((facings.last ?? 1) == -1)
        // The same to the left.
        let other = PaperPlanes.fly(
            thrown(1.2, from: CGPoint(x: 370, y: 250), facing: -1), in: screen, surfaces: [ground]
        )
        #expect(other.turns == 1)
        let nearest = other.samples.map(\.position.x).min() ?? 0
        #expect(nearest > 0)
        #expect((other.samples.last?.facing ?? -1) == 1)
    }

    @Test func howeverFastItComesItTurnsInTime() {
        // Thrown hard at the side of the screen from close by, and from far off.
        for start in [1380.0, 1300, 1100, 700] as [CGFloat] {
            let flight = PaperPlanes.fly(
                thrown(3.6, up: 0.15, from: CGPoint(x: start, y: 300)), in: screen, surfaces: [ground]
            )
            #expect(flight.end != .gone)
            #expect(flight.turns >= 1)
            let farthest = flight.samples.map(\.position.x).max() ?? 0
            #expect(farthest < 1470)
        }
        // A long flight goes back and forth and is not lost for it.
        let long = PaperPlanes.fly(thrown(3.5, up: 0.17, from: CGPoint(x: 300, y: 700)), in: screen, surfaces: [ground])
        #expect(long.end != .gone)
        #expect(long.loops >= 1)
    }

    @Test func theWindCarriesIt() {
        let wide = CGSize(width: 6000, height: 956)
        let floor = Surface(owner: .ground, y: 0, originX: 0, width: 6000, exposed: [0...6000])
        let from = CGPoint(x: 2000, y: 450)
        func reach(_ wind: CGFloat) -> CGFloat {
            (PaperPlanes.fly(thrown(1.1, from: from), wind: wind, in: wide, surfaces: [floor]).samples.last?.position.x ?? 0) - from.x
        }
        let still = reach(0)
        let behind = reach(90)
        let against = reach(-90)
        #expect(behind > still + 300)
        #expect(against < still - 300)
        #expect(still > 800)
    }

    @Test func wetPaperFliesBadly() {
        let wide = CGSize(width: 6000, height: 956)
        let floor = Surface(owner: .ground, y: 0, originX: 0, width: 6000, exposed: [0...6000])
        let dry = PaperPlanes.fly(thrown(1.1, from: CGPoint(x: 2000, y: 450)), in: wide, surfaces: [floor])
        let wet = PaperPlanes.fly(thrown(1.1, from: CGPoint(x: 2000, y: 450)), soggy: true, in: wide, surfaces: [floor])
        let dryReach = (dry.samples.last?.position.x ?? 0) - 2000
        let wetReach = (wet.samples.last?.position.x ?? 0) - 2000
        #expect(wetReach < dryReach * 0.7)
        #expect(wet.duration < dry.duration)
    }

    @Test func whatIsHandedOverIsWhole() {
        for (times, up) in [(1.0, 0.05), (1.8, 0.7), (3.4, 0.2), (3.6, 1.0)] as [(CGFloat, CGFloat)] {
            let flight = PaperPlanes.fly(thrown(times, up: up), in: screen, surfaces: [ground])
            let times = flight.samples.map(\.time)
            let rising = zip(times, times.dropFirst()).allSatisfy { $1 > $0 }
            #expect(rising)
            // No sample is a jump from the one before it.
            let places = flight.samples.map(\.position)
            let biggest = zip(places, places.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }.max() ?? 0
            #expect(biggest < 40)
            #expect(flight.duration < PaperPlanes.longest)
            #expect(flight.samples.first?.position == CGPoint(x: 300, y: 450))
            // Asked for a time between two samples, it is between them; before and after, the ends.
            let middle = flight.sample(at: flight.duration / 2)
            #expect(middle.position.x.isFinite && middle.position.y.isFinite)
            #expect(flight.sample(at: -1) == flight.samples.first)
            #expect(flight.sample(at: 99) == flight.samples.last)
        }
        // The same throw is the same flight.
        let one = PaperPlanes.fly(thrown(2.0, up: 0.4), wind: 30, in: screen, surfaces: [ground])
        let two = PaperPlanes.fly(thrown(2.0, up: 0.4), wind: 30, in: screen, surfaces: [ground])
        #expect(one == two)
    }

    @Test func withNothingUnderItItLeaves() {
        let flight = PaperPlanes.fly(thrown(1.1), in: screen, surfaces: [])
        #expect(flight.end == .gone)
        #expect((flight.samples.last?.position.y ?? 0) < 0)
    }
}

@Suite("Paper planes: throwing")
struct PaperPlaneThrowTests {
    @Test func aShortcutThrowsTowardsTheFartherSide() {
        var generator = SeededGenerator(seed: 11)
        var gentle = 0
        var hard = 0
        for _ in 0..<200 {
            let left = PaperPlanes.toss(from: CGPoint(x: 200, y: 400), in: screen, using: &generator)
            #expect(left.facing == 1)
            let right = PaperPlanes.toss(from: CGPoint(x: 1300, y: 400), in: screen, using: &generator)
            #expect(right.facing == -1)
            #expect(left.speed >= PaperPlanes.trimSpeed && left.speed <= PaperPlanes.trimSpeed * 3.7)
            #expect(left.elevation >= 0 && left.elevation < 0.8)
            if left.speed < PaperPlanes.trimSpeed * 1.35 { gentle += 1 }
            if left.speed > PaperPlanes.trimSpeed * 3 { hard += 1 }
        }
        // Mostly it glides; now and then it is thrown hard enough to go over.
        #expect(gentle > 70 && gentle < 130)
        #expect(hard > 15 && hard < 60)
    }

    @Test func aHardThrowFromAShortcutLoops() {
        var generator = SeededGenerator(seed: 4)
        var loops = 0
        var hardOnes = 0
        for _ in 0..<300 {
            let toss = PaperPlanes.toss(from: CGPoint(x: 300, y: 450), in: screen, using: &generator)
            guard toss.speed > PaperPlanes.trimSpeed * 3 else { continue }
            hardOnes += 1
            if PaperPlanes.fly(toss, in: screen, surfaces: [ground]).loops >= 1 { loops += 1 }
        }
        #expect(hardOnes > 20)
        #expect(loops == hardOnes)
    }

    @Test func aFlickSendsItTheWayThePointerWent() {
        let spot = CGPoint(x: 500, y: 300)
        let right = PaperPlanes.flick(from: spot, pointerVelocity: CGVector(dx: 600, dy: 130))
        #expect(right.facing == 1)
        #expect(right.elevation > 0.15 && right.elevation < 0.3)
        #expect(abs(right.speed - hypot(600, 130) * 0.75) < 0.001)
        let left = PaperPlanes.flick(from: spot, pointerVelocity: CGVector(dx: -500, dy: 0))
        #expect(left.facing == -1)
        // Never downward, never slower than it flies, never harder than paper stands.
        let down = PaperPlanes.flick(from: spot, pointerVelocity: CGVector(dx: 400, dy: -900))
        #expect(down.elevation > 0)
        let slow = PaperPlanes.flick(from: spot, pointerVelocity: CGVector(dx: 20, dy: 0))
        #expect(slow.speed >= PaperPlanes.trimSpeed)
        let wild = PaperPlanes.flick(from: spot, pointerVelocity: CGVector(dx: 9000, dy: 9000))
        #expect(wild.speed <= PaperPlanes.trimSpeed * 3.6 + 0.001)
        #expect(wild.elevation <= 1.05 + 0.001)
    }
}

@Suite("Bubbles and seeds: how they drift")
struct DrifterTests {
    private func seed(
        wind: CGFloat = 0, wet: Bool = false, from: CGPoint = CGPoint(x: 700, y: 450), surfaces: [Surface] = [ground], number: UInt64 = 3
    ) -> Drift {
        var generator = SeededGenerator(seed: number)
        return Drifters.drift(
            .seed, from: from, puff: CGVector(dx: 30, dy: 60), wind: wind, isWet: wet, in: screen, surfaces: surfaces,
            using: &generator
        )
    }

    @Test func aSeedComesDownSlowlyAndSettles() {
        let drift = seed()
        guard case .settled(let owner, let offset) = drift.end else {
            Issue.record("it did not settle")
            return
        }
        #expect(owner == .ground)
        // Somewhere under where it was blown, with no wind; and in no hurry.
        #expect(abs(offset - 700) < 480)
        #expect(drift.duration > 9 && drift.duration < 30)
        #expect(abs(drift.samples.last?.position.y ?? 99) < 0.001)
    }

    @Test func theWindCarriesThem() {
        let still = seed().samples.last?.position.x ?? 0
        let wide = CGSize(width: 9000, height: 956)
        let floor = Surface(owner: .ground, y: 0, originX: 0, width: 9000, exposed: [0...9000])
        var generator = SeededGenerator(seed: 3)
        let blown = Drifters.drift(
            .seed, from: CGPoint(x: 700, y: 450), puff: CGVector(dx: 30, dy: 60), wind: 80, in: wide, surfaces: [floor],
            using: &generator
        )
        let far = blown.samples.last?.position.x ?? 0
        #expect(far > still + 600)
        // On an ordinary screen a wind like that takes it off the side.
        #expect(seed(wind: 150).end == .gone)
    }

    @Test func itSettlesOnWhatIsInItsWay() {
        let ledge = Surface(owner: .window(7), y: 300, originX: 400, width: 600, exposed: [400...1000])
        let drift = seed(surfaces: [ledge, ground])
        guard case .settled(let owner, let offset) = drift.end else {
            Issue.record("it did not settle")
            return
        }
        #expect(owner == .window(7))
        #expect(abs((drift.samples.last?.position.x ?? 0) - (400 + offset)) < 0.001)
        #expect(abs((drift.samples.last?.position.y ?? 0) - 300) < 0.001)
        // A bubble sits on its underside: its middle stops short by most of its radius.
        var generator = SeededGenerator(seed: 8)
        let bubble = Drifters.drift(
            .bubble, from: CGPoint(x: 700, y: 330), puff: .zero, radius: 10, life: 60, in: screen,
            surfaces: [ledge, ground], depth: { _, _ in 4 }, using: &generator
        )
        #expect(bubble.end == .settled(owner: .window(7), offset: (bubble.samples.last?.position.x ?? 0) - 400))
        #expect(abs((bubble.samples.last?.position.y ?? 0) - 312) < 0.001)
    }

    @Test func aBubbleLastsItsTimeAndNoLonger() {
        var generator = SeededGenerator(seed: 2)
        let bubble = Drifters.drift(
            .bubble, from: CGPoint(x: 700, y: 600), puff: CGVector(dx: 120, dy: 30), radius: 7, life: 6, in: screen,
            surfaces: [ground], using: &generator
        )
        #expect(bubble.end == .spent)
        #expect(abs(bubble.duration - 6) < 0.05)
        // Still in the air when it goes.
        #expect((bubble.samples.last?.position.y ?? 0) > 100)
    }

    @Test func bigBubblesGoFirstAndNoneLastsInTheWet() {
        var generator = SeededGenerator(seed: 6)
        var small = 0.0
        var big = 0.0
        var wet = 0.0
        for _ in 0..<200 {
            small += Drifters.bubbleLife(radius: 5, isWet: false, using: &generator)
            big += Drifters.bubbleLife(radius: 13, isWet: false, using: &generator)
            let rained = Drifters.bubbleLife(radius: 8, isWet: true, using: &generator)
            #expect(rained <= 2.6)
            wet += rained
        }
        #expect(big < small * 0.75)
        #expect(wet < small * 0.3)
        // A big one sinks faster than a small one.
        func fall(_ radius: CGFloat) -> CGFloat {
            var generator = SeededGenerator(seed: 9)
            let drift = Drifters.drift(
                .bubble, from: CGPoint(x: 700, y: 800), puff: .zero, radius: radius, life: 8, in: screen,
                surfaces: [ground], using: &generator
            )
            return 800 - (drift.samples.last?.position.y ?? 0)
        }
        #expect(fall(13) > fall(5) + 40)
    }

    @Test func aClockfulSpreadsOut() {
        // A dozen seeds from one spot a little way above an edge do not all come down together.
        let ledge = Surface(owner: .window(7), y: 300, originX: 0, width: 1470, exposed: [0...1470])
        var generator = SeededGenerator(seed: 21)
        var places: [CGFloat] = []
        for _ in 0..<12 {
            let drift = Drifters.drift(
                .seed, from: CGPoint(x: 700, y: 400), puff: CGVector(dx: 60, dy: 40), in: screen, surfaces: [ledge],
                using: &generator
            )
            places.append(drift.samples.last?.position.x ?? 0)
        }
        let spread = (places.max() ?? 0) - (places.min() ?? 0)
        #expect(spread > 70)
        #expect(spread < 400)
    }

    @Test func rainBeatsASeedDown() {
        let dry = seed()
        let wet = seed(wet: true)
        #expect(wet.duration < dry.duration * 0.6)
    }

    @Test func whatIsHandedOverIsWhole() {
        for number in 1...12 {
            let drift = seed(wind: CGFloat(number * 9) - 50, number: UInt64(number))
            let times = drift.samples.map(\.time)
            let rising = zip(times, times.dropFirst()).allSatisfy { $1 > $0 }
            #expect(rising)
            let places = drift.samples.map(\.position)
            let biggest = zip(places, places.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }.max() ?? 0
            #expect(biggest < 60)
            #expect(drift.position(at: -1) == drift.samples.first?.position)
            #expect(drift.position(at: 999) == drift.samples.last?.position)
            let middle = drift.position(at: drift.duration / 2)
            #expect(middle.x.isFinite && middle.y.isFinite)
        }
        // The same breath, by the same dice, is the same way.
        #expect(seed(wind: 20, number: 5) == seed(wind: 20, number: 5))
        #expect(seed(wind: 20, number: 5) != seed(wind: 20, number: 6))
    }
}
