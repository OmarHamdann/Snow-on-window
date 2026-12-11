import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

@Suite("Paper boats: where the wind and the pointer send them")
struct PaperBoatTests {
    @Test func aBoatNeedsWaterToFloatOn() {
        #expect(PaperBoat.room(onWaterOfHalfWidth: 10) == nil)
        #expect(PaperBoat.room(onWaterOfHalfWidth: PaperBoat.leastWater - 0.1) == nil)
        let narrow = PaperBoat.room(onWaterOfHalfWidth: PaperBoat.leastWater)
        let wide = PaperBoat.room(onWaterOfHalfWidth: 80)
        #expect(narrow != nil)
        #expect((narrow ?? -1) >= 0)
        // It never pokes out over the edge of the water.
        #expect((wide ?? 0) + PaperBoat.length / 2 < 80)
        #expect((wide ?? 0) > (narrow ?? 0) + 40)
    }

    @Test func theWindBlowsItToTheBankItBlowsTowardsAndThereItLies() {
        var generator = SeededGenerator(seed: 3)
        let room: CGFloat = 50
        let right = PaperBoat.leg(from: -20, room: room, wind: 0.5, using: &generator)
        #expect(right?.to == room)
        let left = PaperBoat.leg(from: -20, room: room, wind: -0.5, using: &generator)
        #expect(left?.to == -room)
        // Already there: it stays.
        #expect(PaperBoat.leg(from: room, room: room, wind: 0.5, using: &generator) == nil)
        #expect(PaperBoat.leg(from: -room + 1, room: room, wind: -0.2, using: &generator) == nil)
        // A harder wind gets it there sooner.
        let gentle = PaperBoat.leg(from: -room, room: room, wind: 0.1, using: &generator)
        let hard = PaperBoat.leg(from: -room, room: room, wind: 1, using: &generator)
        #expect((gentle?.duration ?? 0) > (hard?.duration ?? 99) * 3)
        // And it never arrives in no time at all, however short the way.
        #expect((PaperBoat.leg(from: room - 3, room: room, wind: 1, using: &generator)?.duration ?? 0) >= 0.8)
    }

    @Test func inStillAirItDriftsAboutAndStaysOnItsPuddle() {
        var generator = SeededGenerator(seed: 9)
        let room: CGFloat = 40
        var x: CGFloat = 0
        var farthest: CGFloat = 0
        for _ in 0..<200 {
            guard let leg = PaperBoat.leg(from: x, room: room, wind: 0, using: &generator) else {
                Issue.record("a boat with room should drift")
                return
            }
            #expect(abs(leg.to) <= room)
            // It goes somewhere, and takes its time over it.
            #expect(abs(leg.to - x) >= room * 0.3 - 0.001)
            #expect(leg.duration >= 2)
            #expect(Double(abs(leg.to - x)) / leg.duration <= 5.001)
            farthest = max(farthest, abs(leg.to))
            x = leg.to
        }
        #expect(farthest > room * 0.8)
        // With no room at all there is nowhere to drift to.
        #expect(PaperBoat.leg(from: 0, room: 1, wind: 0, using: &generator) == nil)
    }

    @Test func thePointerPushesItAwayButNotOffTheWater() {
        let room: CGFloat = 50
        // From the left it goes right, and the other way about.
        #expect((PaperBoat.nudge(from: 0, pointerAt: -15, room: room)?.to ?? 0) > 20)
        #expect((PaperBoat.nudge(from: 0, pointerAt: 15, room: room)?.to ?? 0) < -20)
        // The nearer the pointer, the further it is sent.
        let near = PaperBoat.nudge(from: 0, pointerAt: -5, room: room)?.to ?? 0
        let far = PaperBoat.nudge(from: 0, pointerAt: -35, room: room)?.to ?? 0
        #expect(near > far)
        // Out of reach it takes no notice.
        #expect(PaperBoat.nudge(from: 0, pointerAt: -PaperBoat.reach - 1, room: room) == nil)
        // It stops at the bank, and one already against the bank stays there.
        #expect(PaperBoat.nudge(from: 45, pointerAt: 30, room: room)?.to == room)
        #expect(PaperBoat.nudge(from: room, pointerAt: 30, room: room) == nil)
    }
}

@Suite("A kite on a string")
struct KiteFlightTests {
    /// Flies a kite from a still hand until it has had time to settle.
    private func settled(air: CGFloat, hand: CGPoint = CGPoint(x: 400, y: 300), seconds: CGFloat = 8) -> KiteFlight {
        var flight = KiteFlight(hand: hand)
        var time: CGFloat = 0
        while time < seconds {
            flight.step(1.0 / 60, hand: hand, air: air, floor: 0)
            time += 1.0 / 60
        }
        return flight
    }

    @Test func aBreezeCarriesItUpAndItComesToRestDownwind() {
        let breeze = KiteFlight.air(wind: 0, facing: 1)
        let flight = settled(air: breeze)
        #expect(flight.isTaut)
        #expect(flight.isAtRest, "speed \(flight.speed)")
        #expect(!flight.isDown)
        // Downwind of the hand and well above it.
        #expect(flight.kite.x > flight.hand.x + 60)
        #expect(flight.kite.y > flight.hand.y + 60)
        let degrees = flight.elevation * 180 / .pi
        #expect(degrees > 30 && degrees < 55, "\(degrees)")
        // All the string is out.
        #expect(abs(flight.line - flight.configuration.stringLength) < 0.01)
    }

    @Test func aHardWindHoldsItHigherAndTheWindDecidesTheSide() {
        let light = settled(air: KiteFlight.air(wind: 0, facing: 1))
        let hard = settled(air: KiteFlight.air(wind: 1, facing: 1))
        #expect(hard.elevation > light.elevation + 0.2)
        #expect(hard.elevation < .pi / 2)
        #expect(hard.isAtRest, "speed \(hard.speed)")
        let leftward = settled(air: KiteFlight.air(wind: -0.6, facing: 1))
        #expect(leftward.kite.x < leftward.hand.x - 40)
        #expect(leftward.lean < -0.1)
        #expect(hard.lean > 0.1)
        // When the setting is calm, the breeze blows the way it is facing.
        #expect(KiteFlight.air(wind: 0, facing: -1) < 0)
        #expect(KiteFlight.air(wind: 0.02, facing: -1) < 0)
        #expect(KiteFlight.air(wind: 0.3, facing: -1) > 0)
        #expect(abs(KiteFlight.air(wind: 1, facing: 1)) > abs(KiteFlight.air(wind: 0.2, facing: 1)))
    }

    @Test func theStringNeverStretchesHoweverTheHandIsJerked() {
        var generator = SeededGenerator(seed: 21)
        var flight = settled(air: 300)
        var hand = flight.hand
        for step in 0..<1200 {
            // Thrown about, and now and then a long way at once.
            let reach: CGFloat = step % 97 == 0 ? 400 : 30
            hand.x = min(max(hand.x + .random(in: -reach...reach, using: &generator), 0), 1400)
            hand.y = min(max(hand.y + .random(in: -reach...reach, using: &generator), 20), 900)
            let dt: CGFloat = step % 53 == 0 ? 0.2 : 1.0 / 60
            flight.step(dt, hand: hand, air: 300, floor: 0)
            let distance = hypot(flight.kite.x - flight.hand.x, flight.kite.y - flight.hand.y)
            #expect(distance <= flight.line + 0.01)
            #expect(flight.kite.x.isFinite && flight.kite.y.isFinite)
            #expect(flight.velocity.dx.isFinite && flight.velocity.dy.isFinite)
            #expect(flight.kite.y >= 0)
        }
        #expect(flight.hand == hand)
    }

    @Test func pullingIntoTheWindMakesItClimbAndRunningWithTheWindBringsItDown() {
        let air = KiteFlight.air(wind: 0, facing: 1)
        let steady = settled(air: air, hand: CGPoint(x: 700, y: 300))

        // Pulled against the wind: more air passes it, and it stands higher.
        var pulled = steady
        var hand = pulled.hand
        for _ in 0..<60 {
            hand.x -= 300.0 / 60
            pulled.step(1.0 / 60, hand: hand, air: air, floor: 0)
        }
        #expect(pulled.elevation > steady.elevation + 0.15)

        // Run with the wind as fast as it blows: no air passes the kite, and it sinks.
        var run = steady
        hand = run.hand
        for _ in 0..<90 {
            hand.x += air / 60
            run.step(1.0 / 60, hand: hand, air: air, floor: 0)
        }
        #expect(run.kite.y - run.hand.y < steady.kite.y - steady.hand.y - 40)
    }

    @Test func withNoAirAtAllItComesDown() {
        // Held high: it ends up hanging on its string under the hand.
        let hanging = settled(air: 0, hand: CGPoint(x: 400, y: 500), seconds: 12)
        #expect(hanging.kite.y < hanging.hand.y - 100)
        #expect(abs(hanging.kite.x - hanging.hand.x) < 30)
        #expect(!hanging.isDown)
        // Held low: it lies on the ground.
        let lying = settled(air: 0, hand: CGPoint(x: 400, y: 60), seconds: 12)
        #expect(lying.isDown)
        #expect(lying.kite.y == 0)
        #expect(lying.speed < 2)
    }

    @Test func theStringIsLetOutAsItGoesUp() {
        let hand = CGPoint(x: 300, y: 200)
        var flight = KiteFlight(hand: hand)
        let first = flight.line
        #expect(first < 40)
        for _ in 0..<30 { flight.step(1.0 / 60, hand: hand, air: 300, floor: 0) }
        #expect(flight.line > first + 50)
        #expect(flight.line < flight.configuration.stringLength)
        // However long it is since it was last looked at, no more than a quarter of a second
        // of it is made up at once.
        let before = flight.line
        flight.step(5, hand: hand, air: 300, floor: 0)
        #expect(flight.line - before <= flight.configuration.payOut * 0.25 + 0.001)
        for _ in 0..<60 { flight.step(1.0 / 60, hand: hand, air: 300, floor: 0) }
        #expect(flight.line == flight.configuration.stringLength)
    }

    @Test func aSlackStringHangsAndATautOneOnlyBows() {
        let taut = settled(air: 400)
        #expect(taut.isTaut)
        #expect(taut.sag < 12)
        #expect(taut.sag > 2)
        // The hand comes up to the kite: the string between them has nowhere to go but down.
        var slack = taut
        let hand = CGPoint(x: taut.kite.x - 30, y: taut.kite.y - 20)
        slack.step(1.0 / 60, hand: hand, air: 400, floor: 0)
        #expect(!slack.isTaut)
        #expect(slack.sag > 40)
        #expect(slack.sag <= slack.line / 2)
    }
}
