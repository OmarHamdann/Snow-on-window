import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

@Suite("Sounds: what each kind of weather sounds like")
struct SoundMixTests {
    @Test func rainAndHailAreHeardFallingAndLouderTheMoreThereIs() {
        let light = SoundMix.of(.rain, intensity: 0.25, wind: 0, gusts: false, isNight: false)
        let heavy = SoundMix.of(.rain, intensity: 2, wind: 0, gusts: false, isNight: false)
        #expect(light.rain > 0.3 && heavy.rain > light.rain)
        #expect(heavy.rain == 1)
        #expect(light.hail == 0 && light.crickets == 0)
        let hail = SoundMix.of(.hail, intensity: 1.4, wind: 0.3, gusts: true, isNight: false)
        #expect(hail.hail > hail.rain && hail.hail > 0.5)
        #expect(hail.wind > 0)
    }

    @Test func snowLeavesAndPetalsFallSilentlyAndOnlyTheWindIsHeard() {
        for kind in [EffectKind.snow, .leaves, .sakura] {
            let calm = SoundMix.of(kind, intensity: 1, wind: 0, gusts: false, isNight: false)
            let windy = SoundMix.of(kind, intensity: 1, wind: -0.7, gusts: false, isNight: false)
            let squally = SoundMix.of(kind, intensity: 1, wind: -0.7, gusts: true, isNight: false)
            #expect(calm.rain == 0 && calm.hail == 0 && calm.crickets == 0)
            #expect(calm.wind > 0 && calm.wind < 0.15, "\(kind)")
            // Which way it blows makes no difference; how hard does, and squalls add to it.
            #expect(windy.wind > calm.wind + 0.25)
            #expect(squally.wind > windy.wind)
            #expect(windy == SoundMix.of(kind, intensity: 1, wind: 0.7, gusts: false, isNight: false))
        }
        // A blizzard howls.
        let blizzard = WeatherScene.blizzard.recipe
        #expect(SoundMix.of(.snow, intensity: blizzard.intensity, wind: blizzard.wind, gusts: blizzard.gusts, isNight: false).wind > 0.8)
    }

    @Test func fogIsSilentAndSoIsAClearDayButNightsHaveCrickets() {
        #expect(SoundMix.of(.fog, intensity: 2, wind: 1, gusts: true, isNight: false).isSilent)
        #expect(SoundMix.of(.clear, intensity: 1, wind: 0.5, gusts: false, isNight: false).isSilent)
        #expect(SoundMix.of(.clear, intensity: 1, wind: 0, gusts: false, isNight: true).crickets > 0)
        #expect(SoundMix.of(.fireflies, intensity: 1, wind: 0, gusts: false, isNight: true).crickets > 0.4)
        #expect(SoundMix.silence.isSilent)
        #expect(!SoundMix(wind: 0.1).isSilent)
    }

    @Test func nothingIsEverLouderThanFull() {
        for kind in EffectKind.allCases {
            for intensity in [0.25, 1, 2, 5] {
                for wind in [-1, -0.3, 0, 0.6, 1, 3] {
                    for gusts in [false, true] {
                        let mix = SoundMix.of(kind, intensity: intensity, wind: wind, gusts: gusts, isNight: true)
                        #expect(mix.fire == 0, "No weather has a fire in it")
                        for level in [mix.rain, mix.hail, mix.wind, mix.crickets] {
                            #expect((0...1).contains(level), "\(kind) \(intensity) \(wind)")
                        }
                    }
                }
            }
        }
    }
}

@Suite("Sounds: made from arithmetic")
struct SoundSynthTests {
    @Test func aLoopIsAsLongAsAskedAndStaysWithinBounds() {
        let sounds: [(String, [Float])] = [
            ("rain", SoundSynth.rain(seconds: 2, seed: 1)), ("hail", SoundSynth.hail(seconds: 2, seed: 1)),
            ("wind", SoundSynth.wind(seconds: 4, seed: 1)), ("crickets", SoundSynth.crickets(seconds: 2, seed: 1)),
            ("fire", SoundSynth.fire(seconds: 2, seed: 1)),
        ]
        for (name, samples) in sounds {
            let seconds = name == "wind" ? 4.0 : 2.0
            #expect(samples.count == Int(seconds * SoundSynth.sampleRate), "\(name)")
            #expect(samples.allSatisfy { $0 >= -1 && $0 <= 1 }, "\(name)")
            #expect(SoundSynth.loudness(of: samples) > 0.02, "\(name)")
            #expect(SoundSynth.loudness(of: samples) < 0.3, "\(name)")
        }
    }

    @Test func theSameSeedGivesTheSameSoundAndAnotherSeedAnother() {
        #expect(SoundSynth.rain(seconds: 1.5, seed: 4) == SoundSynth.rain(seconds: 1.5, seed: 4))
        #expect(SoundSynth.rain(seconds: 1.5, seed: 4) != SoundSynth.rain(seconds: 1.5, seed: 5))
        #expect(SoundSynth.thunder(seed: 1) != SoundSynth.thunder(seed: 2))
    }

    @Test func aLoopsEndRunsIntoItsBeginning() {
        // A rising line, so that it can be seen what goes where.
        let line = (0..<100).map { Float($0) }
        let joined = SoundSynth.joined(line, overlap: 20)
        #expect(joined.count == 80)
        // The first sample is what would have followed the last.
        #expect(joined[0] == 80)
        #expect(joined[79] == 79)
        // Past the join it is untouched.
        #expect(Array(joined[20...]) == Array(line[20..<80]))
        // Too short to join, it is left alone.
        #expect(SoundSynth.joined([1, 2, 3], overlap: 5) == [1, 2, 3])
        #expect(SoundSynth.joined(line, overlap: 0) == line)
    }

    @Test func rainHissesAndWindAndThunderAreLow() {
        let rain = SoundSynth.crossings(of: SoundSynth.rain(seconds: 2, seed: 2))
        let wind = SoundSynth.crossings(of: SoundSynth.wind(seconds: 4, seed: 2))
        let thunder = SoundSynth.crossings(of: SoundSynth.thunder(seed: 2))
        // Rain crosses zero thousands of times a second; wind and thunder many times fewer.
        #expect(rain > 3000)
        #expect(wind < 1500)
        #expect(thunder < 1500)
        #expect(rain > wind * 3)
        #expect(rain > thunder * 3)
    }

    @Test func aFireIsALowRoarWithSharpCracksInIt() {
        let fire = SoundSynth.fire(seconds: 6, seed: 4)
        let loudness = SoundSynth.loudness(of: fire)
        let peak = fire.map { abs($0) }.max() ?? 0
        // Quiet on the whole, with snaps that stand well out of it.
        #expect(loudness > 0.02 && loudness < 0.12)
        #expect(peak > loudness * 4)
        #expect(peak <= 0.98)
        // And a different fire each time it is made from a different seed.
        #expect(SoundSynth.fire(seconds: 1, seed: 4) != SoundSynth.fire(seconds: 1, seed: 5))
        // It is heard only while one burns, and less when it burns low.
        #expect(SoundMix(fire: SoundMix.fireLevel(low: false)).isSilent == false)
        #expect(SoundMix.fireLevel(low: true) < SoundMix.fireLevel(low: false))
        #expect(SoundMix.fireLevel(low: false) <= 1)
    }

    @Test func cricketsAreShortChirpsWithQuietBetween() {
        let crickets = SoundSynth.crickets(seconds: 4, seed: 9)
        let quiet = crickets.filter { abs($0) < 0.001 }.count
        #expect(Double(quiet) / Double(crickets.count) > 0.6)
        #expect((crickets.map { abs($0) }.max() ?? 0) > 0.15)
        // The chirps come round in time with the loop: its first and last moments are both quiet or both part of one chirp.
        #expect(abs(crickets[0] - crickets[crickets.count - 1]) < 0.3)
    }

    @Test func thunderCracksThenRollsAndDiesAway() {
        let clap = SoundSynth.thunder(seed: 3)
        #expect(clap.count == Int(6.5 * SoundSynth.sampleRate))
        let peak = clap.map { abs($0) }.max() ?? 0
        #expect(abs(peak - 0.9) < 0.001)
        // It is over by the end.
        #expect(abs(clap[clap.count - 1]) < 0.01)
        let half = clap.count / 2
        #expect(SoundSynth.loudness(of: Array(clap[..<half])) > 2 * SoundSynth.loudness(of: Array(clap[half...])))
    }

    @Test func cansClatterSkittlesClackAndABellRingsTwice() {
        let rate = SoundSynth.sampleRate
        for seed in 1...3 as ClosedRange<UInt64> {
            let clatter = SoundSynth.clatter(seed: seed)
            #expect(Double(clatter.count) / rate < 1)
            #expect(abs((clatter.map { abs($0) }.max() ?? 0) - 0.8) < 0.001)
            // Metal: thin and high, nothing like the thud of a firework.
            #expect(SoundSynth.crossings(of: clatter) > 2000, "seed \(seed)")
            // It dies away: the last quarter is far quieter than the first.
            let quarter = clatter.count / 4
            #expect(SoundSynth.loudness(of: Array(clatter[(quarter * 3)...])) < SoundSynth.loudness(of: Array(clatter[..<quarter])) * 0.2)
        }
        #expect(SoundSynth.clatter(seed: 1) != SoundSynth.clatter(seed: 2))

        let clack = SoundSynth.clack(seed: 1)
        #expect(Double(clack.count) / rate < 0.4)
        #expect(abs((clack.map { abs($0) }.max() ?? 0) - 0.8) < 0.001)
        // Lower than the cans, and over sooner.
        #expect(SoundSynth.crossings(of: clack) < SoundSynth.crossings(of: SoundSynth.clatter(seed: 1)))
        let tail = Array(clack[(clack.count / 2)...])
        #expect(SoundSynth.loudness(of: tail) < 0.02)

        let chime = SoundSynth.chime()
        #expect(abs((chime.map { abs($0) }.max() ?? 0) - 0.6) < 0.001)
        // Silent at the very start, sounding within a hundredth of a second, and the second
        // note comes in after the first: it is louder just after 0.17 s than just before.
        #expect(abs(chime[0]) < 0.001)
        func loudness(from start: Double, to end: Double) -> Float {
            SoundSynth.loudness(of: Array(chime[Int(start * rate)..<Int(end * rate)]))
        }
        #expect(loudness(from: 0, to: 0.03) > 0.1)
        #expect(loudness(from: 0.18, to: 0.22) > loudness(from: 0.12, to: 0.16))
        #expect(loudness(from: 0.95, to: 1.05) < 0.03)
        // A clear note, not a noise: about the pitch of its two notes, counted by its crossings.
        let pitch = SoundSynth.crossings(of: chime) / 2
        #expect(pitch > 1100 && pitch < 2400, "about \(pitch) cycles a second")
    }

    @Test func aFireworkThumpsAndCracklesAndABalloonSnaps() {
        let bang = SoundSynth.firework(seed: 1)
        #expect(bang.count == Int(1.8 * SoundSynth.sampleRate))
        #expect(abs((bang.map { abs($0) }.max() ?? 0) - 0.8) < 0.001)
        #expect(abs(bang[bang.count - 1]) < 0.01)
        // Most of it is in the first third of a second.
        let early = Int(0.35 * SoundSynth.sampleRate)
        #expect(SoundSynth.loudness(of: Array(bang[..<early])) > 3 * SoundSynth.loudness(of: Array(bang[early...])))
        #expect(SoundSynth.firework(seed: 1) != SoundSynth.firework(seed: 2))

        let pop = SoundSynth.pop(seed: 5)
        #expect(pop.count < Int(0.2 * SoundSynth.sampleRate))
        #expect(abs((pop.map { abs($0) }.max() ?? 0) - 0.8) < 0.001)
        // It is over almost as it begins.
        let half = pop.count / 2
        #expect(SoundSynth.loudness(of: Array(pop[..<half])) > 5 * SoundSynth.loudness(of: Array(pop[half...])))
    }

    @Test func loudnessAndPitchAreMeasuredAsTheySay() {
        #expect(SoundSynth.loudness(of: []) == 0)
        #expect(SoundSynth.loudness(of: [0.5, -0.5, 0.5, -0.5]) == 0.5)
        // A note of 100 cycles a second crosses zero 200 times a second.
        let note = (0..<Int(SoundSynth.sampleRate)).map { Float(sin(2 * Double.pi * 100 * (Double($0) + 0.5) / SoundSynth.sampleRate)) }
        #expect(abs(SoundSynth.crossings(of: note) - 200) < 2)
    }
}
