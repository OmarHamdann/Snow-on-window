import AVFoundation
import SnowCore

/// A sound that something on the screen makes once: it is asked for by name and played if
/// the user has sounds switched on.
enum SoundCue {
    /// A firework bursts.
    case firework
    /// A balloon pops.
    case pop
    /// Tin cans go over.
    case clatter
    /// A skittle of ice goes over.
    case clack
    /// Everything is down.
    case chime
    /// A whirlwind spins up.
    case whoosh
}

/// Plays the app's sounds: rain, hail, wind and crickets, and thunder after lightning.
///
/// Every sound is made by the app itself, from arithmetic, the first time sound is wanted:
/// `SoundSynth` has the recipes. There are no recordings and nothing is fetched from anywhere.
/// The app only ever plays. It has no use for a microphone and never asks for one, so macOS
/// asks the user for nothing.
///
/// Nothing runs while there is nothing to hear: the sounds are made only once Sounds is
/// switched on, and the audio engine is stopped whenever every sound has faded to nothing.
@MainActor
final class SoundPlayer {
    private enum Voice: String, CaseIterable {
        case rain, hail, wind, crickets, fire
    }

    private var engine: AVAudioEngine?
    private var players: [Voice: AVAudioPlayerNode] = [:]
    private var loops: [Voice: AVAudioPCMBuffer] = [:]
    /// Sounds that are played once and are over: thunder, a firework. A few players, used in
    /// turn, so that one such sound can start while another is still dying away.
    private var singles: [AVAudioPlayerNode] = []
    private var nextSingle = 0
    private var claps: [AVAudioPCMBuffer] = []
    private var bangs: [AVAudioPCMBuffer] = []
    private var pop: AVAudioPCMBuffer?
    private var clatters: [AVAudioPCMBuffer] = []
    private var clacks: [AVAudioPCMBuffer] = []
    private var chime: AVAudioPCMBuffer?
    private var whoosh: AVAudioPCMBuffer?
    private var cuesHeard = 0
    private var isPreparing = false
    /// Whether the players have their loops and are going. They lose them when the engine is stopped.
    private var isPlaying = false

    private var mix = SoundMix.silence
    private var volume = 0.5
    private var isOn = false
    /// How loud each sound is at this instant, on its way to where it should be.
    private var levels: [Voice: Float] = [:]
    private var fadeTimer: Timer?
    private var lastClap = Date.distantPast
    /// Until when a clap of thunder or a firework is still sounding, so the engine is not stopped under it.
    private var thunderUntil = Date.distantPast
    private var clapsHeard = 0
    private var observer: NSObjectProtocol?

    /// Testing aid: SNOWDRIFT_MUTE=1 goes through every step with the volume at nothing.
    private let isMuted = ProcessInfo.processInfo.environment["SNOWDRIFT_MUTE"] == "1"
    /// Testing aid: SNOWDRIFT_SOUND_DIR=/some/folder saves each sound there as a WAV file when it is made.
    private let saveDirectory = ProcessInfo.processInfo.environment["SNOWDRIFT_SOUND_DIR"]

    private static let format = AVAudioFormat(standardFormatWithSampleRate: SoundSynth.sampleRate, channels: 1)

    /// Sets what is to be heard.
    /// - Parameters:
    ///   - mix: How loud each sound is for the weather of the moment.
    ///   - volume: The user's volume setting, 0 to 1.
    ///   - isOn: Whether anything is to be heard at all: Sounds is on and the weather is showing.
    func set(_ mix: SoundMix, volume: Double, isOn: Bool) {
        self.mix = mix
        self.volume = min(max(volume, 0), 1)
        self.isOn = isOn
        // Made as soon as sound is wanted, even in silent weather: a firework may go up in any.
        if isOn, engine == nil { prepare() }
        startFading()
    }

    /// Lightning has struck: thunder follows, after the moment sound takes to arrive.
    func thunder() {
        guard isOn, engine != nil, Date().timeIntervalSince(lastClap) > 2.5 else { return }
        lastClap = Date()
        let delay = Double.random(in: 0.4...2.2)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            MainActor.assumeIsolated { self?.clap() }
        }
    }

    /// Something on the screen has made a noise.
    func play(_ cue: SoundCue) {
        guard isOn else { return }
        switch cue {
        case .firework:
            guard let bang = bangs.randomElement() else { return }
            play(bang, at: Float(volume * Double.random(in: 0.3...0.55)))
        case .pop:
            guard let pop else { return }
            play(pop, at: Float(volume * 0.5))
        case .clatter:
            guard let clatter = clatters.randomElement() else { return }
            play(clatter, at: Float(volume * 0.5))
        case .clack:
            guard let clack = clacks.randomElement() else { return }
            play(clack, at: Float(volume * 0.55))
        case .chime:
            guard let chime else { return }
            play(chime, at: Float(volume * 0.4))
        case .whoosh:
            guard let whoosh else { return }
            play(whoosh, at: Float(volume * 0.5))
        }
        cuesHeard += 1
    }

    /// Stops everything at once: the app is quitting.
    func stop() {
        fadeTimer?.invalidate()
        fadeTimer = nil
        engine?.stop()
        isPlaying = false
    }

    /// Developer aid: what is playing, on one line.
    var debugLine: String {
        let parts = Voice.allCases.map { "\($0.rawValue) \(String(format: "%.2f", levels[$0] ?? 0))" }
        let state = engine == nil ? (isPreparing ? "being made" : "not made") : (engine?.isRunning == true ? "engine running" : "engine stopped")
        return "sound: \(isOn ? "on" : "off"), \(state), \(parts.joined(separator: " ")), volume \(String(format: "%.2f", volume)), "
            + "thunder \(clapsHeard), other sounds \(cuesHeard)\(isMuted ? ", muted" : "")"
    }

    // MARK: - Making the sounds

    private func prepare() {
        guard !isPreparing, engine == nil else { return }
        isPreparing = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let sounds = SoundSynth.all()
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.finishPreparing(sounds) }
            }
        }
    }

    private func buffer(_ samples: [Float]) -> AVAudioPCMBuffer? {
        guard let format = Self.format,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { return nil }
        samples.withUnsafeBufferPointer { source in
            if let base = source.baseAddress { channel.update(from: base, count: samples.count) }
        }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        return buffer
    }

    private func finishPreparing(_ sounds: SoundSynth.Sounds) {
        isPreparing = false
        guard engine == nil, let format = Self.format else { return }
        if let saveDirectory {
            let folder = URL(fileURLWithPath: saveDirectory, isDirectory: true)
            Self.save(sounds.rain, to: folder.appendingPathComponent("rain.wav"))
            Self.save(sounds.hail, to: folder.appendingPathComponent("hail.wav"))
            Self.save(sounds.wind, to: folder.appendingPathComponent("wind.wav"))
            Self.save(sounds.crickets, to: folder.appendingPathComponent("crickets.wav"))
            Self.save(sounds.fire, to: folder.appendingPathComponent("fire.wav"))
            for (index, clap) in sounds.thunder.enumerated() {
                Self.save(clap, to: folder.appendingPathComponent("thunder-\(index + 1).wav"))
            }
            for (index, bang) in sounds.fireworks.enumerated() {
                Self.save(bang, to: folder.appendingPathComponent("firework-\(index + 1).wav"))
            }
            Self.save(sounds.pop, to: folder.appendingPathComponent("pop.wav"))
            for (index, clatter) in sounds.clatter.enumerated() {
                Self.save(clatter, to: folder.appendingPathComponent("clatter\(index + 1).wav"))
            }
            Self.save(sounds.clack[0], to: folder.appendingPathComponent("clack.wav"))
            Self.save(sounds.chime, to: folder.appendingPathComponent("chime.wav"))
            Self.save(sounds.whoosh, to: folder.appendingPathComponent("whoosh.wav"))
        }

        let made = AVAudioEngine()
        let all: [(Voice, [Float])] = [
            (.rain, sounds.rain), (.hail, sounds.hail), (.wind, sounds.wind), (.crickets, sounds.crickets),
            (.fire, sounds.fire),
        ]
        for (voice, samples) in all {
            guard let loop = buffer(samples) else { continue }
            let player = AVAudioPlayerNode()
            made.attach(player)
            made.connect(player, to: made.mainMixerNode, format: format)
            player.volume = 0
            players[voice] = player
            loops[voice] = loop
        }
        singles = (0..<3).map { _ in
            let single = AVAudioPlayerNode()
            made.attach(single)
            made.connect(single, to: made.mainMixerNode, format: format)
            return single
        }
        claps = sounds.thunder.compactMap(buffer)
        bangs = sounds.fireworks.compactMap(buffer)
        pop = buffer(sounds.pop)
        clatters = sounds.clatter.compactMap(buffer)
        clacks = sounds.clack.compactMap(buffer)
        chime = buffer(sounds.chime)
        whoosh = buffer(sounds.whoosh)
        made.mainMixerNode.outputVolume = isMuted ? 0 : 1
        engine = made

        // When headphones are plugged in or pulled out the engine stops by itself, and is started again.
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: made, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isPlaying = false
                self?.startFading()
            }
        }
        startFading()
    }

    // MARK: - Playing

    /// Starts the engine if it is stopped, and sets the loops going.
    private func run() -> Bool {
        guard let engine else { return false }
        if !engine.isRunning {
            do {
                try engine.start()
            } catch {
                NSLog("Snowdrift: could not start sound: %@", String(describing: error))
                return false
            }
            isPlaying = false
        }
        if !isPlaying {
            for voice in Voice.allCases {
                guard let player = players[voice], let loop = loops[voice] else { continue }
                player.stop()
                player.scheduleBuffer(loop, at: nil, options: .loops)
                player.volume = levels[voice] ?? 0
                player.play()
            }
            isPlaying = true
        }
        return true
    }

    private func level(of voice: Voice) -> Double {
        switch voice {
        case .rain: return mix.rain
        case .hail: return mix.hail
        case .wind: return mix.wind
        case .crickets: return mix.crickets
        case .fire: return mix.fire
        }
    }

    /// Moves every sound towards how loud it should be, a little at a time, so that nothing
    /// starts or stops abruptly.
    private func startFading() {
        guard engine != nil, fadeTimer == nil else { return }
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.fade() }
        }
        RunLoop.main.add(timer, forMode: .common)
        fadeTimer = timer
    }

    private func fade() {
        var settled = true
        var audible = Date() < thunderUntil
        for voice in Voice.allCases {
            let target = isOn ? Float(level(of: voice) * volume) : 0
            let now = levels[voice] ?? 0
            let next = abs(target - now) < 0.01 ? target : now + (target - now) * 0.16
            if next != target { settled = false }
            if next > 0.001 { audible = true }
            levels[voice] = next
        }
        if audible {
            if run() {
                for voice in Voice.allCases { players[voice]?.volume = levels[voice] ?? 0 }
            }
        } else if let engine, engine.isRunning {
            // Nothing to hear: stop, so that nothing is running for the sake of silence.
            engine.stop()
            isPlaying = false
        }
        if settled, Date() >= thunderUntil {
            fadeTimer?.invalidate()
            fadeTimer = nil
        }
    }

    private func clap() {
        guard isOn, let clap = claps.randomElement() else { return }
        clapsHeard += 1
        play(clap, at: Float(volume * Double.random(in: 0.6...1)))
    }

    /// Plays a sound once, on whichever of the players has waited longest.
    private func play(_ sound: AVAudioPCMBuffer, at level: Float) {
        guard !singles.isEmpty, run() else { return }
        let single = singles[nextSingle % singles.count]
        nextSingle += 1
        single.volume = level
        single.scheduleBuffer(sound, at: nil, options: .interrupts)
        single.play()
        let over = Date().addingTimeInterval(Double(sound.frameLength) / SoundSynth.sampleRate + 0.5)
        thunderUntil = max(thunderUntil, over)
        startFading()
    }

    // MARK: - Saving, for testing

    /// Writes samples as a WAV file: one channel, sixteen bits.
    private static func save(_ samples: [Float], to url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var data = Data()
        func append<Value>(_ value: Value) {
            withUnsafeBytes(of: value) { data.append(contentsOf: $0) }
        }
        let byteCount = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8))
        append(UInt32(36 + byteCount).littleEndian)
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        append(UInt32(16).littleEndian)
        append(UInt16(1).littleEndian)
        append(UInt16(1).littleEndian)
        append(UInt32(SoundSynth.sampleRate).littleEndian)
        append(UInt32(SoundSynth.sampleRate * 2).littleEndian)
        append(UInt16(2).littleEndian)
        append(UInt16(16).littleEndian)
        data.append(contentsOf: Array("data".utf8))
        append(byteCount.littleEndian)
        for sample in samples {
            append(Int16(max(min(sample, 1), -1) * 32767).littleEndian)
        }
        try? data.write(to: url)
    }
}
