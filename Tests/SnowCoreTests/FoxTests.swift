import CoreGraphics
import Testing
@testable import SnowCore

@Suite("A fox in the snow")
struct FoxTests {
    @Test func theSnowHasAFoxAndNothingElseDoes() {
        #expect(Animal.of(.snow) == .fox)
        for kind in EffectKind.allCases where kind != .snow {
            #expect(Animal.of(kind) != .fox)
        }
        #expect(Animal.fox.count(intensity: 0.3) == 1)
        #expect(Animal.fox.count(intensity: 2) == 1)
    }

    @Test func aFoxGoesToAFireAndLiesDownBesideIt() {
        var generator = SeededGenerator(seed: 2)
        let towards = FoxMind.next(
            at: 100, within: 0...800, facing: -1, depth: { _ in 0 }, hasListened: false, tiredness: 0, fire: 400, using: &generator
        )
        #expect(towards == .trot(to: 400 - FoxMind.fireside))
        let fromTheRight = FoxMind.next(
            at: 700, within: 0...800, facing: 1, depth: { _ in 0 }, hasListened: false, tiredness: 0, fire: 400, using: &generator
        )
        #expect(fromTheRight == .trot(to: 400 + FoxMind.fireside))
        let there = FoxMind.next(
            at: 400 - FoxMind.fireside + 2, within: 0...800, facing: 1, depth: { _ in 0 }, hasListened: false, tiredness: 0, fire: 400,
            using: &generator
        )
        #expect(there == .sleep)
        // With no room on its own side of the fire it lies on the other.
        let cramped = FoxMind.next(
            at: 5, within: 0...800, facing: 1, depth: { _ in 0 }, hasListened: false, tiredness: 0, fire: 20, using: &generator
        )
        #expect(cramped == .trot(to: 20 + FoxMind.fireside))
    }

    @Test func aTiredFoxSleeps() {
        var generator = SeededGenerator(seed: 4)
        let move = FoxMind.next(
            at: 100, within: 0...800, facing: 1, depth: { _ in 30 }, hasListened: true, tiredness: 1.2, fire: nil, using: &generator
        )
        #expect(move == .sleep)
    }

    @Test func aFoxOnlyDivesAfterListeningAndOnlyIntoDeepSnow() {
        var generator = SeededGenerator(seed: 6)
        var dives = 0
        for _ in 0..<300 {
            let unheard = FoxMind.next(
                at: 300, within: 0...800, facing: 1, depth: { _ in 30 }, hasListened: false, tiredness: 0, fire: nil, using: &generator
            )
            if case .pounce = unheard { Issue.record("it dived without listening first") }
            let shallow = FoxMind.next(
                at: 300, within: 0...800, facing: 1, depth: { _ in 3 }, hasListened: true, tiredness: 0, fire: nil, using: &generator
            )
            if case .pounce = shallow { Issue.record("it dived into snow too thin to dive into") }
            let deep = FoxMind.next(
                at: 300, within: 0...800, facing: -1, depth: { _ in 30 }, hasListened: true, tiredness: 0, fire: nil, using: &generator
            )
            if case .pounce(let spot) = deep {
                dives += 1
                // Just in front of its nose, which is to the left of it.
                #expect(abs(spot - 274) < 0.001)
            }
        }
        #expect(dives > 150)
    }

    @Test func aFoxNeverTrotsOffTheEndOfItsStretch() {
        var generator = SeededGenerator(seed: 8)
        for step in 0..<500 {
            let x = CGFloat(step % 301)
            let move = FoxMind.next(
                at: x, within: 0...300, facing: step % 2 == 0 ? 1 : -1, depth: { _ in 0 }, hasListened: false, tiredness: 0,
                fire: nil, using: &generator
            )
            if case .trot(let spot) = move {
                #expect(spot >= -0.001 && spot <= 300.001)
                #expect(abs(spot - x) >= 20 - 0.001)
            }
        }
    }

    @Test func aFoxMakesOffTheOtherWayOrIsCornered() {
        #expect(FoxMind.flight(from: 300, within: 0...800, awayFrom: 260) == 560)
        #expect(FoxMind.flight(from: 300, within: 0...800, awayFrom: 340) == 40)
        #expect(FoxMind.flight(from: 780, within: 0...800, awayFrom: 700) == nil)
        #expect(FoxMind.flight(from: 100, within: 0...800, awayFrom: 140) == 0)
    }

    @Test func aPounceGoesUpAndComesDownOnItsNose() {
        let pounce = FoxPounce(distance: 26)
        #expect(pounce.position(at: 0) == .zero)
        let landing = pounce.position(at: pounce.duration)
        #expect(abs(landing.x - 26) < 0.001)
        #expect(abs(landing.y) < 0.001)
        let top = pounce.position(at: pounce.duration / 2)
        #expect(abs(top.y - pounce.height) < 0.001)
        #expect(pounce.pitch(at: 0) > 0.5)
        #expect(pounce.pitch(at: pounce.duration) < -1.2)
        let left = FoxPounce(distance: -26)
        #expect(left.position(at: left.duration).x < 0)
    }

    @Test func printsAreAStrideApartHoweverTheWayIsCutUp() {
        let whole = FoxTracks.prints(from: 3, to: 100)
        #expect(whole.first == 9)
        #expect(whole.last == 99)
        #expect(whole.count == 11)
        let pieces = FoxTracks.prints(from: 3, to: 40) + FoxTracks.prints(from: 40, to: 77.5) + FoxTracks.prints(from: 77.5, to: 100)
        #expect(pieces == whole)
        // Going the other way leaves the same prints.
        #expect(FoxTracks.prints(from: 100, to: 3) == whole)
        #expect(FoxTracks.prints(from: 10, to: 10).isEmpty)
        #expect(FoxTracks.prints(from: 10, to: 12).isEmpty)
    }
}
