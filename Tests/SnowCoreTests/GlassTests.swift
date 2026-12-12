import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

private func isClose(_ a: CGFloat, _ b: CGFloat, within tolerance: CGFloat = 0.001) -> Bool {
    abs(a - b) <= tolerance
}

@Suite("The glass: what weather wets it and mists it over")
struct GlassWeatherTests {
    @Test func dryWeatherLeavesTheGlassAlone() {
        for kind in [EffectKind.leaves, .sakura, .fireflies, .meteors, .cloudy, .aurora, .clear] {
            for intensity in [0.25, 1, 2] {
                #expect(Glass.weather(for: kind, intensity: intensity) == .none)
            }
        }
        #expect(GlassWeather.none.isNone)
        #expect(!GlassWeather.none.isWet)
        #expect(Glass.mistLevel(for: .none) == 0)
    }

    @Test func snowIsTooColdForWaterButTheColdMistsTheGlassALittle() {
        for intensity in [0.25, 1, 2] {
            let snow = Glass.weather(for: .snow, intensity: intensity)
            #expect(!snow.isWet)
            #expect(snow.beads == 0 && snow.runs == 0)
            #expect(snow.mist > 0.2 && snow.mist < Glass.weather(for: .rain, intensity: intensity).mist)
            #expect(!snow.isNone)
        }
    }

    @Test func wetWeatherPutsDropsOnItAndFogMistsItOverMost() {
        let rain = Glass.weather(for: .rain, intensity: 1)
        let sleet = Glass.weather(for: .sleet, intensity: 1)
        let hail = Glass.weather(for: .hail, intensity: 1)
        let fog = Glass.weather(for: .fog, intensity: 1)
        for wet in [rain, sleet, hail, fog] {
            #expect(wet.isWet)
            #expect(wet.mist > 0)
            #expect(!wet.isNone)
        }
        // Rain wets the glass most, fog least; fog mists it over most.
        #expect(rain.beads > sleet.beads && sleet.beads > hail.beads && hail.beads > fog.beads)
        #expect(rain.runs > sleet.runs && sleet.runs > hail.runs && hail.runs > fog.runs)
        #expect(fog.mist > sleet.mist && sleet.mist > rain.mist && rain.mist > hail.mist)
        // As a cell of the glass holds it.
        #expect(Glass.mistLevel(for: fog) > Glass.mistLevel(for: rain))
        #expect(Glass.mistLevel(for: GlassWeather(mist: 1)) == 255)
        #expect(Glass.mistLevel(for: rain) == 128)
    }

    @Test func heavierRainMeansMoreWaterOnTheGlass() {
        let light = Glass.weather(for: .rain, intensity: 0.4)
        let heavy = Glass.weather(for: .rain, intensity: 1.8)
        #expect(heavy.beads > light.beads)
        #expect(heavy.runs > light.runs)
        // Out of range is as much as the least or the most.
        #expect(Glass.weather(for: .rain, intensity: 50) == Glass.weather(for: .rain, intensity: 2))
        #expect(Glass.weather(for: .rain, intensity: -3) == Glass.weather(for: .rain, intensity: 0.25))
    }

    @Test func nothingIsEverMoreThanItCanBe() {
        for kind in EffectKind.allCases {
            for intensity in [0.25, 1, 2] {
                let weather = Glass.weather(for: kind, intensity: intensity)
                #expect(weather.mist >= 0 && weather.mist <= 1)
                #expect(weather.beads >= 0 && weather.runs >= 0)
            }
        }
        let odd = GlassWeather(beads: -4, runs: -1, mist: 7)
        #expect(odd.beads == 0 && odd.runs == 0 && odd.mist == 1)
        // What is behind misted glass can always be read.
        #expect(Glass.fullMist <= 0.25)
        // A breath is big enough to write a word in.
        #expect(Glass.breathRadius > 100)
        #expect(Glass.breathCore > 0 && Glass.breathCore < 1)
    }

    @Test func howManyDropsSitAndHowOftenOneRunsGoByTheSizeOfTheGlass() throws {
        let rain = Glass.weather(for: .rain, intensity: 1)
        let small = Glass.beadCount(for: rain, size: CGSize(width: 800, height: 600))
        let large = Glass.beadCount(for: rain, size: CGSize(width: 1470, height: 890))
        #expect(small >= 1)
        #expect(large > small)
        #expect(Glass.beadCount(for: rain, size: CGSize(width: 6000, height: 4000)) == Glass.mostBeads)
        #expect(Glass.beadCount(for: .none, size: CGSize(width: 1470, height: 890)) == 0)
        #expect(Glass.beadCount(for: rain, size: .zero) == 0)

        let narrow = try #require(Glass.runInterval(for: rain, width: 800))
        let wide = try #require(Glass.runInterval(for: rain, width: 1600))
        // Twice the glass, twice as many drops running.
        #expect(abs(narrow - wide * 2) < 0.0001)
        #expect(Glass.runInterval(for: .none, width: 1470) == nil)
        #expect(Glass.runInterval(for: rain, width: 0) == nil)
    }
}

@Suite("The glass: a drop running down it")
struct GlassRunTests {
    private func run(seed: UInt64, from start: CGPoint = CGPoint(x: 700, y: 800), size: CGFloat = 7, floor: CGFloat = 0) -> Glass.Run {
        var generator = SeededGenerator(seed: seed)
        return Glass.run(from: start, size: size, floor: floor, using: &generator)
    }

    @Test func itStartsWhereItIsAndOnlyEverGoesDown() {
        for seed in UInt64(1)...40 {
            let run = run(seed: seed)
            #expect(run.points.first == CGPoint(x: 700, y: 800))
            #expect(run.points.count == run.times.count)
            #expect(run.points.count >= 3)
            for (above, below) in zip(run.points, run.points.dropFirst()) {
                #expect(below.y <= above.y)
            }
            for (earlier, later) in zip(run.times, run.times.dropFirst()) {
                #expect(later >= earlier)
            }
            #expect(run.times.first == 0)
            #expect(run.duration > 0.3)
            #expect(run.size == 7)
        }
    }

    @Test func itWandersALittleAndNeverFar() {
        for seed in UInt64(1)...40 {
            let run = run(seed: seed)
            let drop = run.points.first!.y - run.points.last!.y
            #expect(drop >= 140)
            #expect(drop <= 470)
            for point in run.points {
                // A few points either way for every hundred it falls: nearly straight down.
                #expect(abs(point.x - 700) < 12 + drop * 0.12)
            }
            for (from, to) in zip(run.points, run.points.dropFirst()) {
                #expect(abs(to.x - from.x) < 7)
            }
        }
    }

    @Test func itHangsNowAndThenWhereItIs() {
        var hangs = 0
        for seed in UInt64(1)...40 {
            let run = run(seed: seed)
            for index in 1..<run.points.count where run.points[index] == run.points[index - 1] {
                hangs += 1
                // It stays there for a moment that can be seen.
                #expect(run.times[index] - run.times[index - 1] >= 0.12)
            }
        }
        #expect(hangs > 20)
    }

    @Test func itStopsAtTheBottomOfTheGlassAtTheLatest() {
        for seed in UInt64(1)...40 {
            let run = run(seed: seed, from: CGPoint(x: 300, y: 90), floor: 10)
            #expect(run.points.last!.y >= 10 - 0.001)
            #expect(run.points.allSatisfy { $0.y >= 10 - 0.001 })
        }
        // One that starts at the bottom has nowhere to go.
        let stuck = run(seed: 3, from: CGPoint(x: 300, y: 10), floor: 10)
        #expect(stuck.points == [CGPoint(x: 300, y: 10)])
        #expect(stuck.duration == 0)
        #expect(stuck.length == 0)
    }

    @Test func aBiggerDropGetsFurther() {
        var small: CGFloat = 0
        var big: CGFloat = 0
        for seed in UInt64(1)...60 {
            small += run(seed: seed, from: CGPoint(x: 0, y: 5000), size: 4).length
            big += run(seed: seed, from: CGPoint(x: 0, y: 5000), size: 9).length
        }
        #expect(big > small * 1.6)
    }

    @Test func theSameSeedGivesTheSameRunAndAnotherADifferentOne() {
        #expect(run(seed: 11) == run(seed: 11))
        #expect(run(seed: 11) != run(seed: 12))
    }

    @Test func howFarAlongItIsRisesFromNoughtToOne() throws {
        let run = run(seed: 5)
        let progress = run.progress
        #expect(progress.count == run.points.count)
        #expect(progress.first == 0)
        #expect(abs(try #require(progress.last) - 1) < 0.000001)
        for (earlier, later) in zip(progress, progress.dropFirst()) {
            #expect(later >= earlier)
        }
        // Where it hangs it gets no further along.
        for index in 1..<run.points.count where run.points[index] == run.points[index - 1] {
            #expect(progress[index] == progress[index - 1])
        }
    }

    @Test func itKnowsWhatLiesInItsWayAndWhenItGetsThere() throws {
        let run = Glass.Run(
            points: [CGPoint(x: 100, y: 500), CGPoint(x: 100, y: 400), CGPoint(x: 100, y: 400), CGPoint(x: 120, y: 300)],
            times: [0, 1, 1.5, 2.5], size: 7
        )
        // Straight below where it starts, halfway down the first leg.
        let below = try #require(run.time(passing: CGPoint(x: 103, y: 450), within: 5))
        #expect(abs(below - 0.5) < 0.0001)
        // On the second leg, after it has hung for a moment.
        let later = try #require(run.time(passing: CGPoint(x: 110, y: 350), within: 5))
        #expect(later > 1.5 && later < 2.5)
        // Where it starts counts as at once, and where it ends as at the end.
        #expect(run.time(passing: CGPoint(x: 100, y: 503), within: 5) == 0)
        let last = try #require(run.time(passing: CGPoint(x: 120, y: 298), within: 5))
        #expect(abs(last - 2.5) < 0.0001)
        // Off to one side, above the start and below the end are not in its way.
        #expect(run.time(passing: CGPoint(x: 140, y: 450), within: 5) == nil)
        #expect(run.time(passing: CGPoint(x: 100, y: 520), within: 5) == nil)
        #expect(run.time(passing: CGPoint(x: 120, y: 280), within: 5) == nil)
        // A wider drop reaches further to the side.
        #expect(run.time(passing: CGPoint(x: 112, y: 450), within: 14) != nil)
    }

    @Test func whereItIsAtAMomentLiesOnItsWay() throws {
        let run = run(seed: 9)
        #expect(run.position(at: -1) == run.points.first)
        #expect(run.position(at: 0) == run.points.first)
        #expect(run.position(at: run.duration + 5) == run.points.last)
        // Halfway through a leg it is halfway along it.
        let moving = (1..<run.points.count).first { run.times[$0] > run.times[$0 - 1] && run.points[$0] != run.points[$0 - 1] }
        let leg = try #require(moving)
        let middle = run.position(at: (run.times[leg - 1] + run.times[leg]) / 2)
        #expect(isClose(middle.x, (run.points[leg - 1].x + run.points[leg].x) / 2, within: 0.0001))
        #expect(isClose(middle.y, (run.points[leg - 1].y + run.points[leg].y) / 2, within: 0.0001))
        // And it never goes back up as time goes on.
        var last = run.points.first!.y
        for step in 0...200 {
            let y = run.position(at: run.duration * Double(step) / 200).y
            #expect(y <= last + 0.0001)
            last = y
        }
    }
}

@Suite("The glass: mist, wiping it, and breathing on it")
struct MistFieldTests {
    private func clear() -> MistField {
        MistField(size: CGSize(width: 400, height: 200), cell: 4)
    }

    /// Glass misted right over.
    private func misted(_ amount: UInt8 = 255) -> MistField {
        var field = clear()
        field.fill(amount)
        return field
    }

    @Test func itStartsClear() {
        let field = clear()
        #expect(field.columns == 100)
        #expect(field.rows == 50)
        #expect(field.cover.count == 5000)
        #expect(field.cover.allSatisfy { $0 == 0 })
        #expect(field.isClear)
        #expect(field.even == 0)
        #expect(field.share == 0)
        #expect(field.mist(at: CGPoint(x: 200, y: 100)) == 0)
        // A size that is not a whole number of cells still has a cell for its last strip.
        let odd = MistField(size: CGSize(width: 401, height: 199), cell: 4)
        #expect(odd.columns == 101)
        #expect(odd.rows == 50)
    }

    @Test func fillingItPutsTheSameMistEverywhere() {
        var field = clear()
        field.fill(128)
        #expect(field.cover.allSatisfy { $0 == 128 })
        #expect(field.even == 128)
        #expect(!field.isClear)
        #expect(abs(field.share - 128.0 / 255) < 0.0001)
        field.fill(0)
        #expect(field.isClear)
        #expect(field == clear())
    }

    @Test func aStrokeWipesTheGlassClearAlongItAndNowhereElse() throws {
        var field = misted()
        let stroke = field.wipe(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 100), radius: 10, feather: 8)
        let changed = try #require(stroke)
        #expect(field.even == nil)
        // Clear along the stroke and within its radius.
        for x in stride(from: CGFloat(102), through: 298, by: 14) {
            #expect(field.mist(at: CGPoint(x: x, y: 100)) == 0)
            #expect(field.mist(at: CGPoint(x: x, y: 106)) == 0)
            #expect(field.mist(at: CGPoint(x: x, y: 94)) == 0)
        }
        // Thinning out beyond that: some mist, not all of it.
        let edge = field.mist(at: CGPoint(x: 200, y: 114))
        #expect(edge > 0.05 && edge < 0.95)
        // Untouched further off, past both ends too.
        #expect(field.mist(at: CGPoint(x: 200, y: 124)) == 1)
        #expect(field.mist(at: CGPoint(x: 200, y: 76)) == 1)
        #expect(field.mist(at: CGPoint(x: 74, y: 100)) == 1)
        #expect(field.mist(at: CGPoint(x: 326, y: 100)) == 1)
        // The ends are rounded: clear just past each end, straight on.
        #expect(field.mist(at: CGPoint(x: 94, y: 100)) == 0)
        #expect(field.mist(at: CGPoint(x: 306, y: 100)) == 0)

        // What it says changed covers all that did.
        for row in 0..<field.rows {
            for column in 0..<field.columns where field.cover[row * field.columns + column] < 255 {
                #expect(changed.columns.contains(column) && changed.rows.contains(row))
            }
        }
        #expect(field.share < 0.97 && field.share > 0.88)
    }

    @Test func theTopOfTheGlassIsTheFirstRowOfThePicture() {
        var field = misted()
        field.wipe(from: CGPoint(x: 50, y: 190), to: CGPoint(x: 50, y: 190), radius: 6, feather: 0)
        // Near the top of the glass, so near the start of the picture.
        let rows = (0..<field.rows).filter { row in (0..<field.columns).contains { field.cover[row * field.columns + $0] < 255 } }
        #expect(rows.min()! <= 2)
        #expect(rows.max()! <= 5)
    }

    @Test func aDabWipesARoundPatch() {
        var field = misted()
        field.wipe(from: CGPoint(x: 200, y: 100), to: CGPoint(x: 200, y: 100), radius: 12, feather: 0)
        #expect(field.mist(at: CGPoint(x: 200, y: 100)) == 0)
        #expect(field.mist(at: CGPoint(x: 208, y: 100)) == 0)
        #expect(field.mist(at: CGPoint(x: 200, y: 108)) == 0)
        // Round, not square: the corner of the box around it is still misted.
        #expect(field.mist(at: CGPoint(x: 210, y: 110)) == 1)
        #expect(field.mist(at: CGPoint(x: 216, y: 100)) == 1)
    }

    @Test func goingOverTheSamePlaceAgainTakesNoMore() {
        var field = misted()
        field.wipe(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 100), radius: 10, feather: 8)
        let once = field
        // A second stroke that only grazes the first with its thin edge never puts mist back.
        field.wipe(from: CGPoint(x: 100, y: 124), to: CGPoint(x: 300, y: 124), radius: 10, feather: 8)
        for index in field.cover.indices {
            #expect(field.cover[index] <= once.cover[index])
        }
        // The very same stroke again changes nothing, so its edge stays as soft as it was.
        var again = once
        let second = again.wipe(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 100), radius: 10, feather: 8)
        #expect(second == nil)
        #expect(again == once)
    }

    @Test func thinMistIsWipedTooAndThereIsNothingToWipeOnClearGlass() {
        var thin = misted(90)
        let stroke = thin.wipe(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 100), radius: 10, feather: 8)
        #expect(stroke != nil)
        #expect(thin.mist(at: CGPoint(x: 200, y: 100)) == 0)
        // Nowhere is there more than there was.
        #expect(thin.cover.allSatisfy { $0 <= 90 })
        #expect(abs(thin.mist(at: CGPoint(x: 200, y: 130)) - 90.0 / 255) < 0.0001)

        var bare = clear()
        let nothing = bare.wipe(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 100), radius: 10, feather: 8)
        #expect(nothing == nil)
        #expect(bare == clear())
    }

    @Test func aStrokeOffTheGlassIsNoTroubleAndOneHalfOffWipesTheHalfThatIsOn() {
        var field = misted()
        let missed = field.wipe(from: CGPoint(x: -500, y: 900), to: CGPoint(x: -400, y: 950), radius: 10, feather: 8)
        #expect(missed == nil)
        #expect(field.even == 255)
        let changed = field.wipe(from: CGPoint(x: -100, y: 50), to: CGPoint(x: 40, y: 50), radius: 10, feather: 8)
        #expect(changed != nil)
        #expect(field.mist(at: CGPoint(x: 2, y: 50)) == 0)
        #expect(field.mist(at: CGPoint(x: 38, y: 50)) == 0)
        // Asking about somewhere off the glass is no trouble either.
        #expect(field.mist(at: CGPoint(x: -10, y: 50)) == 0)
        #expect(field.mist(at: CGPoint(x: 100, y: 5000)) == 0)
    }

    @Test func aBreathMistsARoundPatchThickestInTheMiddle() throws {
        var field = clear()
        let breath = field.breathe(at: CGPoint(x: 200, y: 100), radius: 60, core: 0.5)
        let changed = try #require(breath)
        #expect(!field.isClear)
        // Misted right over in the middle, and out as far as its core.
        #expect(field.mist(at: CGPoint(x: 200, y: 100)) == 1)
        #expect(field.mist(at: CGPoint(x: 222, y: 100)) == 1)
        #expect(field.mist(at: CGPoint(x: 200, y: 122)) == 1)
        // Thinner toward the edge, and nothing beyond it.
        let middling = field.mist(at: CGPoint(x: 246, y: 100))
        #expect(middling > 0.2 && middling < 0.8)
        #expect(field.mist(at: CGPoint(x: 254, y: 100)) < middling)
        #expect(field.mist(at: CGPoint(x: 266, y: 100)) == 0)
        #expect(field.mist(at: CGPoint(x: 200, y: 166)) == 0)
        // Round: the corner of the box around it is clear.
        #expect(field.mist(at: CGPoint(x: 250, y: 150)) == 0)
        for row in 0..<field.rows {
            for column in 0..<field.columns where field.cover[row * field.columns + column] > 0 {
                #expect(changed.columns.contains(column) && changed.rows.contains(row))
            }
        }
    }

    @Test func aBreathAddsToThinMistAndTakesNothingFromThick() {
        var thin = misted(60)
        thin.breathe(at: CGPoint(x: 200, y: 100), radius: 60)
        #expect(thin.mist(at: CGPoint(x: 200, y: 100)) == 1)
        #expect(thin.cover.allSatisfy { $0 >= 60 })
        #expect(abs(thin.mist(at: CGPoint(x: 380, y: 20)) - 60.0 / 255) < 0.0001)

        var thick = misted()
        let nothing = thick.breathe(at: CGPoint(x: 200, y: 100), radius: 60)
        #expect(nothing == nil)
        #expect(thick == misted())

        // A weaker breath leaves less, and one off the glass leaves nothing.
        var weak = clear()
        weak.breathe(at: CGPoint(x: 200, y: 100), radius: 60, strength: 100)
        #expect(abs(weak.mist(at: CGPoint(x: 200, y: 100)) - 100.0 / 255) < 0.0001)
        var missed = clear()
        let off = missed.breathe(at: CGPoint(x: 900, y: -400), radius: 60)
        #expect(off == nil)
        #expect(missed.isClear)
    }

    @Test func aBreathMistsOverWhatWasWrittenInTheLastOne() {
        var field = clear()
        field.breathe(at: CGPoint(x: 200, y: 100), radius: 80)
        field.wipe(from: CGPoint(x: 170, y: 100), to: CGPoint(x: 230, y: 100), radius: 8, feather: 6)
        #expect(field.mist(at: CGPoint(x: 200, y: 100)) == 0)
        field.breathe(at: CGPoint(x: 200, y: 100), radius: 80)
        #expect(field.mist(at: CGPoint(x: 200, y: 100)) == 1)
    }

    @Test func theWholeGlassMistsOverStepByStepAsTheWeatherHasIt() {
        var field = clear()
        var steps = 0
        while field.settle(toward: 128, rise: 3, fall: 4) != nil {
            steps += 1
            // All of it together, so it is known to be even all the way.
            #expect(field.even != nil)
            if steps > 500 { break }
        }
        #expect(steps == 43)
        #expect(field.even == 128)
        #expect(field.cover.allSatisfy { $0 == 128 })
        // And clears again, a little faster.
        steps = 0
        while field.settle(toward: 0, rise: 3, fall: 4) != nil { steps += 1 }
        #expect(steps == 32)
        #expect(field.isClear)
    }

    @Test func aWipedPatchMistsOverAgainUpToWhatTheWeatherMakesOfIt() {
        var field = misted(128)
        field.wipe(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 100), radius: 10, feather: 8)
        #expect(field.even == nil)

        let moved = field.settle(toward: 128, rise: 50, fall: 50)
        #expect(moved != nil)
        #expect(abs(field.mist(at: CGPoint(x: 200, y: 100)) - 50.0 / 255) < 0.0001)
        // The rest of the glass was as the weather has it, and has not changed.
        #expect(abs(field.mist(at: CGPoint(x: 380, y: 20)) - 128.0 / 255) < 0.0001)
        #expect(field.even == nil)

        field.settle(toward: 128, rise: 50, fall: 50)
        #expect(field.even == nil)
        field.settle(toward: 128, rise: 50, fall: 50)
        // All back, never past it, and it knows there is nothing left to do.
        #expect(field.even == 128)
        #expect(field.cover.allSatisfy { $0 == 128 })
        let nothing = field.settle(toward: 128, rise: 50, fall: 50)
        #expect(nothing == nil)
    }

    @Test func aStepSaysWhichPartOfTheGlassItChanged() throws {
        // All of it, while the whole glass mists over together.
        var whole = clear()
        let all = whole.settle(toward: 128, rise: 3, fall: 4)
        #expect(all == MistField.Box(columns: 0...99, rows: 0...49))

        // Only round the stroke, while a wiped stroke mists over again: the stroke ran along
        // the middle of the glass, from a quarter of the way across to three quarters.
        var field = misted(128)
        let stroke = field.wipe(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 100), radius: 10, feather: 8)
        let wiped = try #require(stroke)
        let first = field.settle(toward: 128, rise: 50, fall: 50)
        let healed = try #require(first)
        #expect(healed == wiped)
        #expect(healed.columns.lowerBound > 15)
        #expect(healed.columns.upperBound < 85)
        #expect(healed.rows.lowerBound > 15)
        #expect(healed.rows.upperBound < 35)

        // And less of it each time, as the edges of the stroke are the first to be back.
        let second = field.settle(toward: 128, rise: 50, fall: 50)
        let later = try #require(second)
        #expect(later.rows.count <= healed.rows.count)
        #expect(later.columns.count <= healed.columns.count)
    }

    @Test func aStepCanSayWhatChangedBlockByBlock() {
        // Two short strokes, far apart: one near the top left corner and one near the bottom right.
        var field = misted(128)
        field.wipe(from: CGPoint(x: 30, y: 170), to: CGPoint(x: 50, y: 170), radius: 6, feather: 4)
        field.wipe(from: CGPoint(x: 350, y: 30), to: CGPoint(x: 370, y: 30), radius: 6, feather: 4)
        var taken = field
        var whole = field

        // In blocks of twenty-five cells the glass is four blocks by two, and only the two
        // blocks with a stroke in them are named.
        let blocks = taken.settle(toward: 128, rise: 20, fall: 20, blocks: 25)
        #expect(blocks.count == 2)
        let first = blocks.first { $0.columns.upperBound < 25 && $0.rows.upperBound < 25 }
        let second = blocks.first { $0.columns.lowerBound >= 75 && $0.rows.lowerBound >= 25 }
        #expect(first != nil)
        #expect(second != nil)
        // Each box is close round its own stroke, which is 20 points long and 20 across.
        #expect(blocks.allSatisfy { $0.columns.count <= 11 && $0.rows.count <= 6 })

        // One box round everything that changed is most of the glass, and the glass itself
        // ends up the same either way.
        let all = whole.settle(toward: 128, rise: 20, fall: 20)
        #expect((all?.columns.count ?? 0) > 80)
        #expect((all?.rows.count ?? 0) > 30)
        #expect(taken == whole)

        // A stroke across the line between two blocks is named in both.
        var across = misted(128)
        across.wipe(from: CGPoint(x: 90, y: 100), to: CGPoint(x: 110, y: 100), radius: 6, feather: 4)
        let both = across.settle(toward: 128, rise: 20, fall: 20, blocks: 25)
        #expect(both.count == 4 || both.count == 2)
        #expect(both.contains { $0.columns.upperBound == 24 })
        #expect(both.contains { $0.columns.lowerBound == 25 })

        // Misted alike all over, it changes all together: one box, the whole glass.
        var even = clear()
        let together = even.settle(toward: 128, rise: 3, fall: 4, blocks: 25)
        #expect(together == [MistField.Box(columns: 0...99, rows: 0...49)])
        // And with nothing to do, nothing is named.
        var done = misted(128)
        let none = done.settle(toward: 128, rise: 3, fall: 4, blocks: 25)
        #expect(none.isEmpty)
    }

    @Test func aBreathGoesAndLeavesTheGlassAsTheWeatherHasIt() {
        // On clear glass it goes altogether.
        var dry = clear()
        dry.breathe(at: CGPoint(x: 200, y: 100), radius: 60)
        var steps = 0
        while dry.settle(toward: 0, rise: 3, fall: 4) != nil { steps += 1 }
        #expect(steps == 64)
        #expect(dry == clear())

        // On misted glass it goes down to the mist around it, and no further.
        var damp = misted(100)
        damp.breathe(at: CGPoint(x: 200, y: 100), radius: 60)
        damp.wipe(from: CGPoint(x: 20, y: 20), to: CGPoint(x: 60, y: 20), radius: 8, feather: 6)
        while damp.settle(toward: 100, rise: 3, fall: 4) != nil {}
        #expect(damp == misted(100))
    }

    @Test func aStrokeGoingStraightOnBendsNowhere() {
        // At a steady pace in a straight line, it is pulled toward the point half way.
        let control = MistField.bend(
            before: CGPoint(x: 0, y: 50), from: CGPoint(x: 40, y: 50), to: CGPoint(x: 80, y: 50)
        )
        #expect(abs(control.x - 60) < 0.001 && abs(control.y - 50) < 0.001)

        var bent = misted()
        let boxes = bent.wipe(
            from: CGPoint(x: 100, y: 100), bendingToward: CGPoint(x: 200, y: 100), to: CGPoint(x: 300, y: 100),
            radius: 10, feather: 8
        )
        var straight = misted()
        straight.wipe(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 100), radius: 10, feather: 8)
        // The same stroke, to within the rounding of one step of mist in a cell.
        let apart = zip(bent.cover, straight.cover).map { abs(Int($0) - Int($1)) }.max() ?? 0
        #expect(apart <= 1)
        #expect(boxes.count > 1)
    }

    @Test func aStrokeGoesRoundTheCurveTheHandWasDrawing() {
        // Three sightings of a pointer on its way round a circle, a sixth of the way apart.
        let before = CGPoint(x: 140, y: 40)
        let from = CGPoint(x: 170, y: 91.96)
        let to = CGPoint(x: 230, y: 91.96)
        var bent = misted()
        let boxes = bent.wipe(
            from: from, bendingToward: MistField.bend(before: before, from: from, to: to), to: to,
            radius: 10, feather: 8
        )
        var straight = misted()
        straight.wipe(from: from, to: to, radius: 10, feather: 8)

        // Outside the straight line between the two, where the circle runs, the curved stroke
        // has wiped and the straight one has not.
        #expect(bent.mist(at: CGPoint(x: 200, y: 112)) < 0.5)
        #expect(straight.mist(at: CGPoint(x: 200, y: 112)) == 1)
        // Inside it, the other way about.
        #expect(bent.mist(at: CGPoint(x: 200, y: 78)) == 1)
        #expect(straight.mist(at: CGPoint(x: 200, y: 78)) < 0.9)
        // Both begin and end at the same places.
        #expect(bent.mist(at: from) == 0 && bent.mist(at: to) == 0)

        // What it says changed covers all that did.
        for row in 0..<bent.rows {
            for column in 0..<bent.columns where bent.cover[row * bent.columns + column] < 255 {
                let covered = boxes.contains { $0.columns.contains(column) && $0.rows.contains(row) }
                #expect(covered)
            }
        }
    }

    @Test func aStrokeThatTurnsBackOrSlowsDownIsNotDrawnSwingingWide() {
        // Turning back on itself: it leaves the corner as good as straight.
        let corner = CGPoint(x: 100, y: 0)
        let turned = MistField.bend(before: CGPoint(x: 0, y: 0), from: corner, to: CGPoint(x: 0, y: 2))
        #expect(hypot(turned.x - corner.x, turned.y - corner.y) < 1)
        // Slowing down: no further out than half of the short stretch.
        let slowed = MistField.bend(before: CGPoint(x: 0, y: 0), from: corner, to: CGPoint(x: 104, y: 0))
        #expect(abs(slowed.x - 102) < 0.001 && abs(slowed.y) < 0.001)
        // Not moving at all: where it is.
        let still = MistField.bend(before: CGPoint(x: 0, y: 0), from: corner, to: corner)
        #expect(still == corner)
        // And a curved stroke on clear glass has nothing to wipe.
        var bare = clear()
        let nothing = bare.wipe(
            from: CGPoint(x: 100, y: 100), bendingToward: CGPoint(x: 150, y: 130), to: CGPoint(x: 200, y: 100),
            radius: 10, feather: 8
        )
        #expect(nothing.isEmpty)
    }

    @Test func aStepOfNothingChangesNothing() {
        var field = misted(40)
        field.breathe(at: CGPoint(x: 200, y: 100), radius: 60)
        let before = field
        let moved = field.settle(toward: 40, rise: 0, fall: 0)
        #expect(moved == nil)
        #expect(field == before)
        var whole = misted(40)
        let none = whole.settle(toward: 200, rise: 0, fall: 0)
        #expect(none == nil)
        #expect(whole == misted(40))
    }
}
