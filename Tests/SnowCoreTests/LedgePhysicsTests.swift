import CoreGraphics
import Testing
@testable import SnowCore

@Suite("LedgeMotion")
struct LedgeMotionTests {
    private let dt: CGFloat = 1.0 / 30.0

    /// Feeds a reading on every step for `seconds`.
    private func follow(_ motion: inout LedgeMotion, reading: CGVector, from start: CGFloat, seconds: CGFloat) -> CGFloat {
        var time = start
        while time < start + seconds - 0.0001 {
            motion.read(reading, at: time)
            time += dt
            motion.advance(by: dt, to: time)
        }
        return time
    }

    @Test func aLedgeNobodyHasMovedIsAtRest() {
        var motion = LedgeMotion(at: 0)
        motion.advance(by: dt, to: dt)
        #expect(motion.velocity == .zero)
        #expect(motion.isAtRest)
    }

    @Test func aSteadyRunOfReadingsGivesThatSpeed() {
        var motion = LedgeMotion(at: 0)
        _ = follow(&motion, reading: CGVector(dx: 600, dy: -200), from: 0, seconds: 1)
        #expect(abs(motion.velocity.dx - 600) < 1)
        #expect(abs(motion.velocity.dy + 200) < 1)
        #expect(!motion.isAtRest)
    }

    @Test func theSpeedComesUpToAReadingSmoothly() {
        var motion = LedgeMotion(at: 0)
        var previous: CGFloat = 0
        var time: CGFloat = 0
        for _ in 0..<6 {
            motion.read(CGVector(dx: 1000, dy: 0), at: time)
            time += dt
            motion.advance(by: dt, to: time)
            // Always closing on the reading, never past it.
            #expect(motion.velocity.dx > previous)
            #expect(motion.velocity.dx < 1000)
            previous = motion.velocity.dx
        }
        // One step in, it has made up well under half of a second's worth of difference.
        var first = LedgeMotion(at: 0)
        first.read(CGVector(dx: 1000, dy: 0), at: 0)
        first.advance(by: dt, to: dt)
        #expect(first.velocity.dx > 300 && first.velocity.dx < 600)
    }

    @Test func oneWildReadingBarelyShows() {
        var motion = LedgeMotion(at: 0)
        var time = follow(&motion, reading: CGVector(dx: 1000, dy: 0), from: 0, seconds: 1)
        // A reading half as fast again, as happens when a read catches an extra frame of movement.
        motion.read(CGVector(dx: 1500, dy: 0), at: time)
        time += dt
        motion.advance(by: dt, to: time)
        #expect(motion.velocity.dx < 1250)
    }

    @Test func withNoMoreReadingsTheLedgeComesToRest() {
        var motion = LedgeMotion(at: 0)
        var time = follow(&motion, reading: CGVector(dx: 900, dy: 300), from: 0, seconds: 0.5)

        // For a moment it is taken to be still moving: one late reading is not a stop.
        time += dt
        motion.advance(by: dt, to: time)
        #expect(motion.velocity.dx > 850)

        for _ in 0..<30 {
            time += dt
            motion.advance(by: dt, to: time)
        }
        #expect(motion.velocity == .zero)
        #expect(motion.isAtRest)
    }

    @Test func aReadingAfterAStopSetsItGoingAgain() {
        var motion = LedgeMotion(at: 0)
        var time = follow(&motion, reading: CGVector(dx: 900, dy: 0), from: 0, seconds: 0.3)
        for _ in 0..<30 {
            time += dt
            motion.advance(by: dt, to: time)
        }
        #expect(motion.isAtRest)

        motion.read(CGVector(dx: -400, dy: 0), at: time)
        time += dt
        motion.advance(by: dt, to: time)
        #expect(motion.velocity.dx < -100)
        #expect(!motion.isAtRest)
    }
}

@Suite("RestingLoad")
struct RestingLoadTests {
    private let dt: CGFloat = 1.0 / 30.0
    private let grip = RestingLoad.Grip(holding: 9000, sliding: 6000, clinging: 9000)

    /// A load that has been riding a ledge moving steadily at `velocity`.
    private func loadRiding(at velocity: CGVector) -> RestingLoad {
        var load = RestingLoad(grip: grip)
        var ledge = CGVector.zero
        // Brought up to speed gently enough to hold on all the way.
        for _ in 0..<200 {
            ledge.dx += (velocity.dx - ledge.dx) * 0.05
            ledge.dy += (velocity.dy - ledge.dy) * 0.05
            _ = load.advance(by: dt, ledge: ledge)
        }
        let step = load.advance(by: dt, ledge: velocity)
        precondition(step.isQuiet)
        return load
    }

    @Test func aLoadOnAStillLedgeDoesNothing() {
        var load = RestingLoad(grip: grip)
        let step = load.advance(by: dt, ledge: .zero)
        #expect(step.isQuiet)
        #expect(load.isAtRest)
    }

    @Test func aLedgeThatSetsOffGentlyTakesItsLoadWithIt() {
        var load = RestingLoad(grip: grip)
        var ledge = CGVector.zero
        // Well within what friction can pull: 6000 points per second squared.
        for _ in 0..<15 {
            ledge.dx += 6000 * dt
            let step = load.advance(by: dt, ledge: ledge)
            #expect(step.isQuiet)
            #expect(load.velocity == ledge)
        }
        // However fast it ends up going.
        #expect(load.velocity.dx > 2900)
        #expect(!load.isAtRest)
    }

    @Test func aLedgeJerkedAwayLeavesItsLoadSlidingBack() {
        var load = RestingLoad(grip: grip)
        let ledge = CGVector(dx: 1500, dy: 0)

        let first = load.advance(by: dt, ledge: ledge)
        #expect(load.isSlipping)
        // Left behind: it slides the other way along the ledge.
        #expect(first.slide < 0)
        #expect(first.slipSpeed > 1000)
        // It is being dragged up to speed all the same.
        #expect(load.velocity.dx > 0 && load.velocity.dx < 1500)

        var slid = first.slide
        var steps = 1
        while load.isSlipping, steps < 100 {
            slid += load.advance(by: dt, ledge: ledge).slide
            steps += 1
        }
        // It catches up, having slid as far as friction at 6000 lets a 1500 difference run.
        #expect(load.velocity == ledge)
        #expect(abs(slid + 1500 * 1500 / (2 * 6000)) < 1)
    }

    @Test func aLedgeStoppedDeadLetsItsLoadSlideOn() {
        var load = loadRiding(at: CGVector(dx: 1200, dy: 0))

        var slid: CGFloat = 0
        var steps = 0
        repeat {
            slid += load.advance(by: dt, ledge: .zero).slide
            steps += 1
        } while load.isSlipping && steps < 100

        #expect(load.isAtRest)
        // Forwards, the way it was going.
        #expect(abs(slid - 1200 * 1200 / (2 * 6000)) < 1)
    }

    @Test func aLoadThatHasBrokenLooseSlidesFurtherThanOneThatIsOnlyJustHeld() {
        // Just inside what holding friction allows: no slip at all.
        var held = RestingLoad(grip: grip)
        #expect(held.advance(by: dt, ledge: CGVector(dx: 9000 * dt - 1, dy: 0)).isQuiet)

        // Just outside it: it lets go, and the weaker sliding friction takes over.
        var loose = RestingLoad(grip: grip)
        let step = loose.advance(by: dt, ledge: CGVector(dx: 9000 * dt + 1, dy: 0))
        #expect(step.slide < 0)
        #expect(loose.isSlipping)
    }

    @Test func aLedgeDroppingAwayLeavesItsLoadInTheAir() {
        var load = RestingLoad(grip: grip)
        let ledge = CGVector(dx: 0, dy: -2000)

        let first = load.advance(by: dt, ledge: ledge)
        #expect(first.separation > 1500)
        // It falls after the ledge as fast as it can, which is not fast enough.
        #expect(abs(load.velocity.dy + 9000 * dt) < 0.001)

        var steps = 1
        var last = first
        while last.separation > 0, steps < 100 {
            last = load.advance(by: dt, ledge: ledge)
            steps += 1
        }
        // Until it catches up and is riding again.
        #expect(load.velocity.dy == -2000)
        #expect(steps > 3)
    }

    @Test func aLedgeThatDropsGentlyKeepsItsLoad() {
        var load = RestingLoad(grip: grip)
        var ledge = CGVector.zero
        for _ in 0..<15 {
            ledge.dy -= 6000 * dt
            let step = load.advance(by: dt, ledge: ledge)
            #expect(step.separation == 0)
            #expect(load.velocity == ledge)
        }
    }

    @Test func aLedgeComingUpPushesItsLoadHoweverHard() {
        var load = RestingLoad(grip: grip)
        let step = load.advance(by: dt, ledge: CGVector(dx: 0, dy: 3000))
        #expect(step.isQuiet)
        #expect(load.velocity.dy == 3000)
    }

    @Test func aLedgeStoppedDeadOnItsWayUpTossesItsLoad() {
        var load = loadRiding(at: CGVector(dx: 0, dy: 1500))
        let step = load.advance(by: dt, ledge: .zero)
        // The load is still going up, and the ledge is not.
        #expect(step.separation > 1000)
        #expect(load.velocity.dy > 1000)
    }

    @Test func aLoadInTheAirIsNotPulledSideways() {
        var load = RestingLoad(grip: grip)
        // The ledge drops away and is jerked sideways at the same instant.
        let step = load.advance(by: dt, ledge: CGVector(dx: 1500, dy: -3000))
        #expect(step.separation > 0)
        #expect(load.velocity.dx == 0)
        // The whole of the sideways movement happens without it.
        #expect(abs(step.slide + 1500 * dt) < 0.001)
    }
}

@Suite("A load carried through time on its ledge")
struct CarriedLoadTests {
    /// A ledge is read to be going at `speed` thirty times a second for `seconds`, and then is
    /// read no more. The load is carried through that and the second after it with the clock
    /// moved on `dt` at a time.
    /// - Returns: How far the load slid along the ledge in all, and whether it ever slipped.
    private func carry(
        at speed: CGVector, for seconds: CGFloat, steppingBy dt: CGFloat
    ) -> (slide: CGFloat, slipped: Bool, load: RestingLoad) {
        var motion = LedgeMotion(at: 0)
        var load = RestingLoad()
        var slide: CGFloat = 0
        var slipped = false
        let stepsPerReading = Int((1.0 / 30.0 / dt).rounded())
        let steps = Int(((seconds + 1) / dt).rounded())
        for step in 0..<steps {
            let time = CGFloat(step) * dt
            if step % stepsPerReading == 0, time < seconds - 0.0001 { motion.read(speed, at: time) }
            let done = load.advance(by: dt, to: time + dt, on: &motion)
            slide += done.slide
            if done.slipSpeed > 0 { slipped = true }
        }
        return (slide, slipped, load)
    }

    @Test func howFarALoadSlidesDoesNotDependOnHowOftenTheClockIsMoved() {
        // Jerked to a speed no load could follow, held there, and stopped dead.
        let speed = CGVector(dx: 2400, dy: 0)
        let coarse = carry(at: speed, for: 0.4, steppingBy: 1.0 / 30.0)
        let medium = carry(at: speed, for: 0.4, steppingBy: 1.0 / 60.0)
        let fine = carry(at: speed, for: 0.4, steppingBy: 1.0 / 120.0)
        #expect(coarse.slipped && medium.slipped && fine.slipped)
        // It is left behind as the ledge sets off and carries on as it stops, so the two slides
        // largely cancel; what matters is that the answer is the same however it is stepped.
        #expect(abs(coarse.slide - fine.slide) < 0.01)
        #expect(abs(medium.slide - fine.slide) < 0.01)
        #expect(coarse.load.isAtRest && fine.load.isAtRest)
    }

    @Test func whetherALoadHoldsOnDoesNotDependOnHowOftenTheClockIsMoved() {
        // A speed the load only just follows when the ledge is jerked to it.
        var holds: CGFloat = 0
        for speed in stride(from: CGFloat(200), through: 3000, by: 50) {
            if carry(at: CGVector(dx: speed, dy: 0), for: 0.4, steppingBy: 1.0 / 120.0).slipped { break }
            holds = speed
        }
        #expect(holds >= 400)
        for dt in [1.0 / 30.0, 1.0 / 60.0] as [CGFloat] {
            #expect(!carry(at: CGVector(dx: holds, dy: 0), for: 0.4, steppingBy: dt).slipped)
            #expect(carry(at: CGVector(dx: holds + 50, dy: 0), for: 0.4, steppingBy: dt).slipped)
        }
    }

    @Test func aLongStepIsTakenInShortOnes() {
        // One step of a tenth of a second, against twelve of a hundred-and-twentieth.
        var oneMotion = LedgeMotion(at: 0)
        var oneLoad = RestingLoad()
        oneMotion.read(CGVector(dx: 2400, dy: 0), at: 0)
        let whole = oneLoad.advance(by: 0.1, to: 0.1, on: &oneMotion)

        var manyMotion = LedgeMotion(at: 0)
        var manyLoad = RestingLoad()
        manyMotion.read(CGVector(dx: 2400, dy: 0), at: 0)
        var slide: CGFloat = 0
        for step in 1...12 {
            slide += manyLoad.advance(by: 0.1 / 12, to: 0.1 * CGFloat(step) / 12, on: &manyMotion).slide
        }

        #expect(whole.slide != 0)
        #expect(abs(whole.slide - slide) < 0.001)
        #expect(abs(oneLoad.velocity.dx - manyLoad.velocity.dx) < 0.001)
        #expect(abs(oneMotion.velocity.dx - manyMotion.velocity.dx) < 0.001)
    }

    @Test func noTimeIsNoStep() {
        var motion = LedgeMotion(at: 0)
        var load = RestingLoad()
        motion.read(CGVector(dx: 2400, dy: 0), at: 0)
        #expect(load.advance(by: 0, to: 0, on: &motion).isQuiet)
        #expect(load.isAtRest)
    }
}
