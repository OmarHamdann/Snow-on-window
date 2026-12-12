import CoreGraphics
import Testing
@testable import SnowCore

@Suite("Penguins on ice: the rinks")
struct IceRinkTests {
    @Test func newIceIsThinAndCarriesNothingUntilItHasThickened() {
        var rink = IceRink(center: 400, halfWidth: 50)
        #expect(rink.isThin)
        #expect(!rink.bears)
        rink.advance(by: IceRink.thinFor - 1)
        #expect(!rink.bears)
        rink.advance(by: 1.5)
        #expect(!rink.isThin)
        #expect(rink.bears)
        #expect(rink.stretch == 350...450)
    }

    @Test func aSnowballCracksThinIceAndTheNextGoesThrough() {
        var rink = IceRink(center: 400, halfWidth: 50)
        #expect(rink.strike(at: 410, radius: 11) == .cracked)
        #expect(rink.cracks == [10])
        #expect(!rink.isBroken)
        #expect(rink.strike(at: 380, radius: 11) == .brokeThrough)
        #expect(rink.hole == -20)
        #expect(rink.isBroken)
        // What comes down after that has nothing left to break.
        #expect(rink.strike(at: 400, radius: 11) == .held)
        #expect(rink.strike(at: 400, radius: 30) == .held)
    }

    @Test func aBigSnowballGoesThroughThinIceAtOnce() {
        var rink = IceRink(center: 400, halfWidth: 50)
        #expect(rink.strike(at: 400, radius: IceRink.heavyBall) == .brokeThrough)
        #expect(rink.hole == 0)
    }

    @Test func oneThatComesDownBesideItMisses() {
        var rink = IceRink(center: 400, halfWidth: 50)
        #expect(rink.strike(at: 460, radius: 30) == .missed)
        #expect(rink.strike(at: 339, radius: 30) == .missed)
        #expect(rink.cracks.isEmpty)
        #expect(!rink.isBroken)
    }

    @Test func thickIceTakesAnything() {
        var rink = IceRink(center: 400, halfWidth: 50)
        rink.advance(by: IceRink.thinFor + 1)
        for _ in 0..<5 { #expect(rink.strike(at: 405, radius: 40) == .held) }
        #expect(rink.cracks.isEmpty)
        #expect(rink.bears)
    }

    @Test func aHoleIsKeptClearOfTheRim() {
        var rink = IceRink(center: 400, halfWidth: 30)
        #expect(rink.strike(at: 429, radius: 20) == .brokeThrough)
        let hole = rink.hole ?? 0
        #expect(hole + IceRink.holeHalfWidth <= 30)
        #expect(hole > 0)
    }

    @Test func aHoleFreezesOverAndTheIceIsThinAgain() {
        var rink = IceRink(center: 400, halfWidth: 50)
        rink.advance(by: 30)
        _ = rink.strike(at: 400, radius: 20)
        #expect(rink.isBroken)
        // The ice does not thicken while it has a hole in it.
        rink.advance(by: IceRink.mendTime - 1)
        #expect(rink.isBroken)
        #expect(!rink.bears)
        rink.advance(by: 2)
        #expect(!rink.isBroken)
        #expect(rink.cracks.isEmpty)
        #expect(rink.isThin)
        #expect(rink.age == 0)
        rink.advance(by: IceRink.thinFor)
        #expect(rink.bears)
    }

    @Test func aCrackHealsOnceTheIceHasThickened() {
        var rink = IceRink(center: 400, halfWidth: 50)
        _ = rink.strike(at: 400, radius: 10)
        rink.advance(by: IceRink.thinFor + 1)
        // It carries, crack and all, and the crack can still be seen for a while.
        #expect(rink.bears)
        #expect(rink.cracks.count == 1)
        rink.advance(by: IceRink.scarTime)
        #expect(rink.cracks.isEmpty)
    }
}
