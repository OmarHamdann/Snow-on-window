import Foundation

/// How loud each of the app's sounds is to be, from 0 for silent to 1.
public struct SoundMix: Equatable, Sendable {
    public var rain: Double
    public var hail: Double
    public var wind: Double
    public var crickets: Double
    /// A campfire crackling. Not of the weather: it is heard while one is burning.
    public var fire: Double

    public init(rain: Double = 0, hail: Double = 0, wind: Double = 0, crickets: Double = 0, fire: Double = 0) {
        self.rain = rain
        self.hail = hail
        self.wind = wind
        self.crickets = crickets
        self.fire = fire
    }

    public static let silence = SoundMix()

    public var isSilent: Bool {
        max(rain, hail, wind, crickets, fire) <= 0.001
    }

    /// How loud a campfire is: less so when it burns low in the wet.
    public static func fireLevel(low: Bool) -> Double {
        low ? 0.32 : 0.55
    }

    /// What a kind of weather sounds like.
    ///
    /// Rain and hail are heard falling. Snow, leaves and petals fall without a sound, and what
    /// is heard with them is the wind, which is louder the harder it is set to blow and when it
    /// comes in squalls. Summer nights have crickets. Fog is silent, and so is a clear day.
    ///
    /// - Parameters:
    ///   - intensity: How much of the weather there is, as the Intensity setting has it.
    ///   - wind: The wind setting, from -1 to 1. Which way it blows makes no difference.
    public static func of(_ kind: EffectKind, intensity: Double, wind: Double, gusts: Bool, isNight: Bool) -> SoundMix {
        let amount = min(max(intensity / Settings.intensityRange.upperBound, 0), 1)
        let blow = min(abs(wind) + (gusts ? 0.25 : 0), 1)
        switch kind {
        case .rain: return SoundMix(rain: 0.3 + 0.7 * amount, wind: 0.5 * blow)
        case .hail: return SoundMix(rain: 0.15 * amount, hail: 0.35 + 0.65 * amount, wind: 0.5 * blow)
        case .snow: return SoundMix(wind: 0.08 + 0.75 * blow)
        // Sleet is heard, though not as loudly as rain: half of it is snow.
        case .sleet: return SoundMix(rain: 0.12 + 0.3 * amount, wind: 0.1 + 0.6 * blow)
        // A sandstorm is wind before anything, with the hiss of the grains under it.
        case .sandstorm: return SoundMix(rain: 0.05 + 0.08 * amount, wind: min(0.5 + 0.5 * blow, 1))
        case .leaves: return SoundMix(wind: 0.12 + 0.6 * blow)
        case .sakura: return SoundMix(wind: 0.05 + 0.45 * blow)
        case .fireflies: return SoundMix(crickets: 0.35 + 0.35 * amount)
        case .meteors: return SoundMix(wind: 0.05, crickets: 0.12)
        case .fog: return .silence
        case .cloudy: return SoundMix(wind: 0.04 + 0.4 * blow)
        case .aurora: return SoundMix(wind: 0.1)
        case .clear: return isNight ? SoundMix(crickets: 0.3) : .silence
        }
    }
}

/// Makes the app's sounds out of arithmetic: noise, filtered and shaped. There are no recordings.
///
/// Each sound is a list of samples between -1 and 1, at `sampleRate` samples a second. The ones
/// that go on and on (rain, hail, wind, crickets) are made so that the end runs into the
/// beginning without a click, and can be played round and round.
public enum SoundSynth {
    /// Samples a second. Half of what a recording uses: nothing here needs the very top notes.
    public static let sampleRate = 22050.0

    /// Everything the app plays, made in one go.
    public struct Sounds: Sendable {
        public var rain: [Float]
        public var hail: [Float]
        public var wind: [Float]
        public var crickets: [Float]
        /// A campfire: a low roar, and the sticks cracking.
        public var fire: [Float]
        /// Claps of thunder, each different.
        public var thunder: [[Float]]
        /// Fireworks bursting, each different.
        public var fireworks: [[Float]]
        /// A balloon popping.
        public var pop: [Float]
        /// Tin cans going over, each time a little differently.
        public var clatter: [[Float]]
        /// A skittle of ice knocked over.
        public var clack: [[Float]]
        /// Everything is down: two notes, as of a small bell.
        public var chime: [Float]
        /// A whirlwind: air rushing, rising and falling away.
        public var whoosh: [Float]
    }

    public static func all() -> Sounds {
        Sounds(
            rain: rain(seconds: 9, seed: 0x7A1),
            hail: hail(seconds: 7, seed: 0x4A1),
            wind: wind(seconds: 13, seed: 0x1D),
            crickets: crickets(seconds: 8, seed: 0xC71C),
            fire: fire(seconds: 11, seed: 0xF1),
            thunder: [thunder(seed: 1), thunder(seed: 2), thunder(seed: 3)],
            fireworks: [firework(seed: 1), firework(seed: 2), firework(seed: 3)],
            pop: pop(seed: 5),
            clatter: [clatter(seed: 1), clatter(seed: 2), clatter(seed: 3)],
            clack: [clack(seed: 1), clack(seed: 2)],
            chime: chime(),
            whoosh: whoosh(seed: 3)
        )
    }

    // MARK: - Building blocks

    /// Lets the low notes of what goes through it pass and holds back the high ones, from about
    /// `cutoff` cycles a second upward.
    private struct LowPass {
        private var held: Float = 0
        private var share: Float

        init(cutoff: Double) {
            share = Float(1 - exp(-2 * Double.pi * cutoff / SoundSynth.sampleRate))
        }

        mutating func retune(to cutoff: Double) {
            share = Float(1 - exp(-2 * Double.pi * cutoff / SoundSynth.sampleRate))
        }

        mutating func step(_ sample: Float) -> Float {
            held += share * (sample - held)
            return held
        }
    }

    /// Rings at about `pitch` cycles a second when noise is put through it: the whistle in a wind.
    private struct Resonator {
        private var low: Float = 0
        private var band: Float = 0

        mutating func step(_ sample: Float, pitch: Double, sharpness: Float) -> Float {
            let turn = Float(2 * sin(Double.pi * pitch / SoundSynth.sampleRate))
            low += turn * band
            let high = sample - low - band / sharpness
            band += turn * high
            return band
        }
    }

    /// One sample of plain noise, between -1 and 1.
    private static func noise(_ generator: inout SeededGenerator) -> Float {
        Float(generator.next() >> 40) / 8_388_608 - 1
    }

    /// A number between 0 and 1.
    private static func chance(_ generator: inout SeededGenerator) -> Double {
        Double(generator.next() >> 11) / 9_007_199_254_740_992
    }

    /// Makes a sound that can be played round and round: its last stretch, `overlap` samples
    /// long, is faded out over its first, so that the end runs into the beginning.
    static func joined(_ samples: [Float], overlap: Int) -> [Float] {
        let count = samples.count - overlap
        guard overlap > 0, count > overlap else { return samples }
        var out = Array(samples[0..<count])
        for index in 0..<overlap {
            // The two are unrelated noise, so it is their power, not their height, that is shared out.
            let share = Float(index) / Float(overlap)
            out[index] = samples[index] * share.squareRoot() + samples[count + index] * (1 - share).squareRoot()
        }
        return out
    }

    /// The loudness of a sound: the root of the mean of its samples squared.
    public static func loudness(of samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        var total: Double = 0
        for sample in samples { total += Double(sample) * Double(sample) }
        return Float((total / Double(samples.count)).squareRoot())
    }

    /// Scales a sound to a given loudness, without letting any sample go over the top.
    static func leveled(_ samples: [Float], to loudness: Float) -> [Float] {
        let now = Self.loudness(of: samples)
        guard now > 0 else { return samples }
        let gain = loudness / now
        return samples.map { min(max($0 * gain, -0.98), 0.98) }
    }

    /// How many times a second a sound crosses zero, which is a rough measure of its pitch:
    /// a hiss crosses thousands of times a second, a rumble a few hundred.
    public static func crossings(of samples: [Float]) -> Double {
        guard samples.count > 1 else { return 0 }
        var count = 0
        for index in 1..<samples.count where (samples[index - 1] < 0) != (samples[index] < 0) { count += 1 }
        return Double(count) / (Double(samples.count) / sampleRate)
    }

    // MARK: - The sounds

    /// Rain: a steady hiss, with the patter of single drops over it.
    public static func rain(seconds: Double, seed: UInt64) -> [Float] {
        var generator = SeededGenerator(seed: seed)
        let overlap = Int(sampleRate * 0.5)
        let count = Int(seconds * sampleRate) + overlap
        var top = LowPass(cutoff: 4200)
        var topAgain = LowPass(cutoff: 4200)
        var bottom = LowPass(cutoff: 500)
        var tone = LowPass(cutoff: 2600)
        let phases = (0..<2).map { _ in chance(&generator) * 2 * Double.pi }
        var drop: Float = 0
        var fade: Float = 0
        var out = [Float](repeating: 0, count: count)
        for index in 0..<count {
            let time = Double(index) / sampleRate
            let white = noise(&generator)
            // The hiss: noise with the bottom taken out of it and the very top softened.
            let soft = topAgain.step(top.step(white))
            let hiss = soft - bottom.step(soft)
            // It comes and goes a little, as rain does.
            let swell = Float(1 + 0.12 * sin(time * 1.9 + phases[0]) + 0.08 * sin(time * 0.83 + phases[1]))
            // A drop lands near by every so often: a tick that dies away in a few thousandths of a second.
            if chance(&generator) < 90 / sampleRate {
                drop = Float(0.3 + 0.7 * chance(&generator))
                fade = Float(exp(-1 / ((0.003 + 0.006 * chance(&generator)) * sampleRate)))
            }
            let tick = tone.step(noise(&generator) * drop)
            drop *= fade
            out[index] = hiss * 0.55 * swell + tick * 0.5
        }
        return leveled(joined(out, overlap: overlap), to: 0.16)
    }

    /// Hail: hard little knocks, many a second, over the faintest hiss.
    public static func hail(seconds: Double, seed: UInt64) -> [Float] {
        var generator = SeededGenerator(seed: seed)
        let overlap = Int(sampleRate * 0.4)
        let count = Int(seconds * sampleRate) + overlap
        var top = LowPass(cutoff: 5200)
        var bottom = LowPass(cutoff: 1300)
        var bed = LowPass(cutoff: 3000)
        var knock: Float = 0
        var fade: Float = 0
        var out = [Float](repeating: 0, count: count)
        for index in 0..<count {
            if chance(&generator) < 32 / sampleRate {
                let weight = chance(&generator)
                knock = Float(0.2 + 0.8 * weight * weight)
                fade = Float(exp(-1 / ((0.002 + 0.004 * chance(&generator)) * sampleRate)))
            }
            let burst = noise(&generator) * knock
            knock *= fade
            out[index] = (top.step(burst) - bottom.step(burst)) * 1.4 + bed.step(noise(&generator)) * 0.03
        }
        return leveled(joined(out, overlap: overlap), to: 0.09)
    }

    /// Wind: a low rushing that rises and falls, with a faint whistle in it.
    public static func wind(seconds: Double, seed: UInt64) -> [Float] {
        var generator = SeededGenerator(seed: seed)
        let overlap = Int(sampleRate * 1.5)
        let count = Int(seconds * sampleRate) + overlap
        var first = LowPass(cutoff: 300)
        var second = LowPass(cutoff: 300)
        var whistle = Resonator()
        let phases = (0..<4).map { _ in chance(&generator) * 2 * Double.pi }
        var out = [Float](repeating: 0, count: count)
        for index in 0..<count {
            let time = Double(index) / sampleRate
            // Two slow waves that never quite keep step: the wind getting up and dying down.
            let gust = 0.5 + 0.3 * sin(time * 0.71 + phases[0]) + 0.2 * sin(time * 1.37 + phases[1])
            if index % 64 == 0 {
                // As it gets up, more of the higher notes come through.
                first.retune(to: 240 + 620 * gust)
                second.retune(to: 240 + 620 * gust)
            }
            let white = noise(&generator)
            let rush = second.step(first.step(white))
            let pitch = 520 + 260 * sin(time * 0.53 + phases[2]) + 90 * sin(time * 2.1 + phases[3])
            let whine = whistle.step(white, pitch: pitch, sharpness: 9)
            out[index] = rush * Float(0.45 + 0.55 * gust) + whine * Float(0.012 * gust * gust)
        }
        return leveled(joined(out, overlap: overlap), to: 0.14)
    }

    /// Crickets: three of them, each chirping at its own pitch and its own pace.
    public static func crickets(seconds: Double, seed: UInt64) -> [Float] {
        var generator = SeededGenerator(seed: seed)
        let count = Int(seconds * sampleRate)
        var out = [Float](repeating: 0, count: count)
        let singers: [(pitch: Double, every: Double, loud: Float)] = [(4100, 0.5, 0.5), (4480, 0.8, 0.34), (3860, 1.0, 0.26)]
        let pulse = 0.016
        let gap = 0.014
        for singer in singers {
            // Each keeps a steady beat that divides the loop exactly, so it comes round in time.
            let chirps = Int((seconds / singer.every).rounded())
            let beat = seconds / Double(chirps)
            let offset = chance(&generator) * beat
            for chirp in 0..<chirps {
                let start = offset + Double(chirp) * beat
                let loud = singer.loud * Float(0.75 + 0.25 * chance(&generator))
                // A chirp is three quick pulses of one note.
                for part in 0..<3 {
                    let begins = start + Double(part) * (pulse + gap)
                    let first = Int(begins * sampleRate)
                    let length = Int(pulse * sampleRate)
                    for step in 0..<length {
                        let position = Double(step) / Double(length)
                        let shape = Float(sin(Double.pi * position))
                        let value = Float(sin(2 * Double.pi * singer.pitch * Double(step) / sampleRate))
                        // What runs off the end comes round to the start, as the loop does.
                        out[(first + step) % count] += value * shape * shape * loud
                    }
                }
            }
        }
        return out.map { min(max($0 * 0.5, -0.98), 0.98) }
    }

    /// A fire burning: a soft low roar that swells and sinks, and the sticks cracking, most of
    /// them quietly and one now and then with a sharp snap.
    public static func fire(seconds: Double, seed: UInt64) -> [Float] {
        var generator = SeededGenerator(seed: seed &+ 0xF12E)
        let count = Int(seconds * sampleRate)
        let overlap = Int(0.5 * sampleRate)
        var low = LowPass(cutoff: 380)
        var lower = LowPass(cutoff: 380)
        var swell = LowPass(cutoff: 1.2)
        var roar = [Float](repeating: 0, count: count + overlap)
        for index in 0..<roar.count {
            let breath = min(max(1 + 30 * swell.step(noise(&generator)), 0.45), 1.7)
            roar[index] = lower.step(low.step(noise(&generator))) * breath
        }
        var out = leveled(joined(roar, overlap: overlap), to: 0.045)
        // The cracks: short bursts of noise, sharp at the start and gone in a few hundredths of a second.
        for _ in 0..<Int(seconds * 7) {
            let first = Int(chance(&generator) * Double(count))
            let sharp = chance(&generator) < 0.17
            let loud = Float(sharp ? 0.4 + 0.35 * chance(&generator) : 0.07 + 0.18 * chance(&generator))
            let lasts = sharp ? 0.012 + 0.02 * chance(&generator) : 0.004 + 0.012 * chance(&generator)
            let length = max(Int(lasts * sampleRate), 8)
            var tone = LowPass(cutoff: sharp ? 5200 : 3200)
            for step in 0..<length {
                let fade = Float(exp(-5 * Double(step) / Double(length)))
                // What runs off the end comes round to the start, as the loop does.
                out[(first + step) % count] += tone.step(noise(&generator)) * fade * loud
            }
        }
        return out.map { min(max($0, -0.98), 0.98) }
    }

    /// A balloon popping: one sharp snap, gone in a tenth of a second.
    public static func pop(seed: UInt64) -> [Float] {
        var generator = SeededGenerator(seed: seed &+ 0xB0B)
        let count = Int(0.16 * sampleRate)
        var body = LowPass(cutoff: 1400)
        var out = [Float](repeating: 0, count: count)
        for index in 0..<count {
            let time = Double(index) / sampleRate
            let white = noise(&generator)
            // The snap itself, and the hollow knock of the air behind it.
            out[index] = white * Float(exp(-time / 0.006)) * 0.7 + body.step(white) * Float(exp(-time / 0.03)) * 1.6
        }
        let peak = out.map { abs($0) }.max() ?? 0
        guard peak > 0 else { return out }
        return out.map { $0 * 0.8 / peak }
    }

    /// Tin cans knocked over: a few thin clanks one on top of another, and a rattle as they
    /// come to rest. Different seeds give different ones.
    public static func clatter(seed: UInt64) -> [Float] {
        var generator = SeededGenerator(seed: seed &* 0xCA2 &+ 0x71)
        let count = Int(0.7 * sampleRate)
        var out = [Float](repeating: 0, count: count)
        // Each clank is a tap that sets a thin sheet of metal ringing at a couple of pitches.
        let clanks = 3 + Int(chance(&generator) * 3)
        for clank in 0..<clanks {
            let start = clank == 0 ? 0 : Int((0.03 + chance(&generator) * 0.34) * sampleRate)
            let pitch = 1500 + chance(&generator) * 1500
            let strength = Float(clank == 0 ? 1 : 0.35 + chance(&generator) * 0.5)
            var low = Resonator()
            var high = Resonator()
            for index in start..<count {
                let time = Double(index - start) / sampleRate
                guard time < 0.22 else { break }
                // The tap itself lasts a couple of thousandths of a second; the rest is the ringing.
                let tap = time < 0.002 ? noise(&generator) : 0
                let ring = low.step(tap, pitch: pitch, sharpness: 22) + high.step(tap, pitch: pitch * 1.73, sharpness: 26) * 0.7
                out[index] += ring * strength * Float(exp(-time / 0.045))
            }
        }
        let peak = out.map { abs($0) }.max() ?? 0
        guard peak > 0 else { return out }
        return out.map { $0 * 0.8 / peak }
    }

    /// A whirlwind: air rushing round, that rises in pitch as it spins up, flutters, and falls away.
    public static func whoosh(seed: UInt64) -> [Float] {
        var generator = SeededGenerator(seed: seed &* 0x77 &+ 0x1F)
        let seconds = 3.2
        let count = Int(seconds * sampleRate)
        var body = LowPass(cutoff: 300)
        var air = LowPass(cutoff: 900)
        var out = [Float](repeating: 0, count: count)
        for index in 0..<count {
            let time = Double(index) / sampleRate
            let along = time / seconds
            // It swells over the first third and dies over the rest.
            let swell = sin(Double.pi * pow(along, 0.6))
            // Round and round: the rush comes and goes several times a second, faster as it spins up.
            let flutter = 0.72 + 0.28 * sin(2 * Double.pi * (3 + 5 * along) * time)
            if index % 64 == 0 {
                body.retune(to: 220 + 520 * swell)
                air.retune(to: 600 + 1500 * swell)
            }
            let white = noise(&generator)
            out[index] = (body.step(white) * 1.6 + air.step(white) * 0.5) * Float(swell * swell * flutter)
        }
        let peak = out.map { abs($0) }.max() ?? 0
        guard peak > 0 else { return out }
        return out.map { $0 * 0.7 / peak }
    }

    /// A skittle of ice knocked over: one hollow clack, a little glassy.
    public static func clack(seed: UInt64) -> [Float] {
        var generator = SeededGenerator(seed: seed &* 0x1CE &+ 0x5)
        let count = Int(0.28 * sampleRate)
        var out = [Float](repeating: 0, count: count)
        let pitch = 820 + chance(&generator) * 260
        var body = Resonator()
        var glass = Resonator()
        for index in 0..<count {
            let time = Double(index) / sampleRate
            let tap = time < 0.003 ? noise(&generator) : 0
            out[index] = (body.step(tap, pitch: pitch, sharpness: 9) + glass.step(tap, pitch: pitch * 2.9, sharpness: 18) * 0.45)
                * Float(exp(-time / 0.035))
        }
        let peak = out.map { abs($0) }.max() ?? 0
        guard peak > 0 else { return out }
        return out.map { $0 * 0.8 / peak }
    }

    /// Everything is down: two notes one after the other, the second higher, as of a small bell.
    public static func chime() -> [Float] {
        let count = Int(1.1 * sampleRate)
        var out = [Float](repeating: 0, count: count)
        for (start, pitch) in [(0.0, 1318.5), (0.17, 1760.0)] {
            let first = Int(start * sampleRate)
            for index in first..<count {
                let time = Double(index - first) / sampleRate
                // A bell's own overtone sits a little under three times its note.
                let note = sin(2 * Double.pi * pitch * time) + 0.32 * sin(2 * Double.pi * pitch * 2.76 * time) * exp(-time / 0.08)
                // It comes in over a couple of thousandths of a second, not with a click.
                out[index] += Float(note * exp(-time / 0.24) * min(time / 0.002, 1))
            }
        }
        let peak = out.map { abs($0) }.max() ?? 0
        guard peak > 0 else { return out }
        return out.map { $0 * 0.6 / peak }
    }

    /// A firework bursting a little way off: a thump, and then the crackle of its sparks dying
    /// away. Different seeds give different ones.
    public static func firework(seed: UInt64) -> [Float] {
        var generator = SeededGenerator(seed: seed &* 0x51ED &+ 0xF1)
        let seconds = 1.8
        let count = Int(seconds * sampleRate)
        var first = LowPass(cutoff: 240)
        var second = LowPass(cutoff: 240)
        var middle = LowPass(cutoff: 1100)
        var crisp = LowPass(cutoff: 3200)
        var tick: Float = 0
        var fade: Float = 0
        var out = [Float](repeating: 0, count: count)
        for index in 0..<count {
            let time = Double(index) / sampleRate
            // The thump: deep, and over in a fifth of a second; with a knock in the middle notes
            // that small speakers can carry.
            let thump = second.step(first.step(noise(&generator))) * Float(exp(-time / 0.16)) * 3.2
            let knock = middle.step(noise(&generator)) * Float(exp(-time / 0.045)) * 0.7
            // The crackle: sparse ticks that start a moment after and thin out.
            let since = time - 0.12
            if since > 0, chance(&generator) < 85 * exp(-since / 0.45) / sampleRate {
                tick = Float(0.12 + 0.3 * chance(&generator))
                fade = Float(exp(-1 / (0.0015 * sampleRate)))
            }
            let crackle = crisp.step(noise(&generator) * tick)
            tick *= fade
            let tail = min((seconds - time) / 0.3, 1)
            out[index] = (thump + knock + crackle) * Float(tail)
        }
        let peak = out.map { abs($0) }.max() ?? 0
        guard peak > 0 else { return out }
        return out.map { $0 * 0.8 / peak }
    }

    /// A clap of thunder, about six and a half seconds of it: a crack, and then a rumble that
    /// rolls and dies away. Different seeds give different claps.
    public static func thunder(seed: UInt64) -> [Float] {
        var generator = SeededGenerator(seed: seed &* 0x9E37 &+ 0x7D)
        let seconds = 6.5
        let count = Int(seconds * sampleRate)
        // The rumble is several rolls, one after another, each swelling quickly and dying slowly.
        var rolls: [(at: Double, height: Double, dies: Double)] = [(0, 1, 0.9)]
        for _ in 0..<(3 + Int(chance(&generator) * 3)) {
            rolls.append((0.15 + 2.3 * chance(&generator), 0.3 + 0.5 * chance(&generator), 0.7 + 0.9 * chance(&generator)))
        }
        var first = LowPass(cutoff: 200)
        var second = LowPass(cutoff: 200)
        var middle = LowPass(cutoff: 650)
        var middleAgain = LowPass(cutoff: 650)
        var sharp = LowPass(cutoff: 1800)
        var deep = [Float](repeating: 0, count: count)
        var roll = [Float](repeating: 0, count: count)
        var crack = [Float](repeating: 0, count: count)
        for index in 0..<count {
            let time = Double(index) / sampleRate
            deep[index] = second.step(first.step(noise(&generator)))
            // The deep rumble is most of it; small speakers have no such low notes, and what
            // they carry of a clap is this roll in the middle.
            roll[index] = middleAgain.step(middle.step(noise(&generator)))
            if time < 0.5 {
                crack[index] = sharp.step(noise(&generator)) * Float(exp(-time / 0.07)) * 0.5
            }
        }
        deep = leveled(deep, to: 0.26)
        roll = leveled(roll, to: 0.16)
        var rumble = [Float](repeating: 0, count: count)
        for index in 0..<count { rumble[index] = deep[index] + roll[index] }
        var out = [Float](repeating: 0, count: count)
        var peak: Float = 0
        for index in 0..<count {
            let time = Double(index) / sampleRate
            var height = 0.0
            for roll in rolls where time >= roll.at {
                let since = time - roll.at
                height += roll.height * (1 - exp(-since / 0.04)) * exp(-since / roll.dies)
            }
            // It is gone by the end, however it was rolling.
            let tail = min((seconds - time) / 0.6, 1)
            out[index] = (rumble[index] * Float(height) + crack[index]) * Float(tail)
            peak = max(peak, abs(out[index]))
        }
        guard peak > 0 else { return out }
        return out.map { $0 * 0.9 / peak }
    }
}
