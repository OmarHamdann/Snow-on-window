import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

@Suite("Sandstorm and dunes")
struct SandTests {
    private let ground = Surface(owner: .ground, y: 0, originX: 0, width: 1400, exposed: [0...1400])
    private let ledge = Surface(owner: .window(1), y: 400, originX: 300, width: 500, exposed: [300...800])

    private func sandy(wind: CGFloat = 70, seed: UInt64 = 7) -> SnowSimulation {
        var configuration = SnowSimulation.Configuration()
        configuration.traits = SnowCondition.sand.traits
        configuration.icicles = false
        var simulation = SnowSimulation(size: CGSize(width: 1400, height: 900), configuration: configuration, seed: seed)
        simulation.setWind(wind, squall: 0)
        simulation.setSurfaces([ground, ledge])
        return simulation
    }

    private func run(_ simulation: inout SnowSimulation, for seconds: CGFloat) {
        var left = seconds
        while left > 0 {
            simulation.step(deltaTime: 1.0 / 30.0)
            left -= 1.0 / 30.0
        }
    }

    @Test("Sand is never a kind of snow to choose, and only a sandstorm brings it")
    func onlyASandstormBringsSand() {
        #expect(!SnowCondition.choices.contains(.sand))
        for choice in SnowCondition.choices {
            #expect(choice.suited(to: .sandstorm) == .sand)
        }
        for kind in EffectKind.allCases where kind != .sandstorm {
            #expect(SnowCondition.sand.suited(to: kind) != .sand)
        }
        #expect(SnowCondition.sand.suited(to: .snow) == .ordinary)
    }

    @Test("Nobody can be left with sand for snow in their settings")
    func settingsNeverKeepSand() {
        let defaults = UserDefaults(suiteName: "sand-\(UUID().uuidString)")!
        let settings = Settings(defaults: defaults)
        settings.snowCondition = .sand
        #expect(settings.snowCondition == .ordinary)
    }

    @Test("Sand neither packs nor melts nor overhangs, and it runs off where snow drops off")
    func whatSandIsLike() {
        let sand = SnowCondition.sand.traits
        #expect(sand.pours)
        #expect(sand.packing == 0)
        #expect(sand.seep == 0)
        #expect(sand.sticking == 0)
        #expect(sand.rainShare == 0)
        #expect(sand.windCarry > 3)
        for snow in [SnowCondition.powder, .ordinary, .wet, .slush] {
            #expect(!snow.traits.pours)
            #expect(snow.traits.windCarry == 1)
        }
    }

    @Test("A sandstorm always blows, the way the wind is set, and to the right in a calm")
    func aSandstormAlwaysBlows() {
        #expect(abs(Sandstorm.wind(forSetting: 0) - Sandstorm.leastWind) < 0.0001)
        #expect(abs(Sandstorm.wind(forSetting: 0.2) - Sandstorm.leastWind) < 0.0001)
        #expect(abs(Sandstorm.wind(forSetting: -0.2) + Sandstorm.leastWind) < 0.0001)
        #expect(abs(Sandstorm.wind(forSetting: 0.9) - 0.9) < 0.0001)
        #expect(abs(Sandstorm.wind(forSetting: -1) + 1) < 0.0001)
        #expect(Sandstorm.haze(forIntensity: 2) > Sandstorm.haze(forIntensity: 0.25))
        #expect(Sandstorm.haze(forIntensity: 2) <= 1)
    }

    @Test("Ripples are small, face downwind, and are not there where there is no sand")
    func ripples() {
        #expect(Dunes.ripple(at: 40, depth: 0, lee: 1) == 0)
        var highest: CGFloat = -10
        var lowest: CGFloat = 10
        var crestAt: CGFloat = 0
        for step in 0..<220 {
            let x = CGFloat(step) * 0.1
            let ripple = Dunes.ripple(at: x, depth: 20, lee: 1)
            if ripple > highest {
                highest = ripple
                crestAt = x
            }
            lowest = min(lowest, ripple)
        }
        #expect(abs((highest - lowest) - Dunes.height) < 0.05)
        // The crest is well past the middle: the long slope is on the side the wind comes from.
        #expect(crestAt > Dunes.wavelength * 0.6)
        // Blowing the other way it is the same ripple the other way round.
        let mirrored = Dunes.ripple(at: Dunes.wavelength - crestAt, depth: 20, lee: -1)
        #expect(abs(mirrored - highest) < 0.05)
        // Thin sand has small ripples.
        let thin = (0..<220).map { Dunes.ripple(at: CGFloat($0) * 0.1, depth: 2, lee: 1) }
        let spread = (thin.max() ?? 0) - (thin.min() ?? 0)
        #expect(spread < Dunes.height * 0.5)
    }

    @Test("Sand flies far flatter than snow falls")
    func sandFliesFlat() {
        var sand = sandy()
        run(&sand, for: 2)
        var flat = 0
        var grains = 0
        for slot in sand.particles.indices where sand.particles[slot].isAlive && sand.particles[slot].kind == .flake {
            let before = sand.position(ofSlot: slot, at: sand.time)
            let after = sand.position(ofSlot: slot, at: sand.time + 1)
            grains += 1
            if abs(after.x - before.x) > 1.5 * abs(after.y - before.y) { flat += 1 }
        }
        #expect(grains > 50)
        // Nearly all of them go further sideways than down.
        #expect(flat * 10 >= grains * 9)
        // And the air is kept full of them, though each is across the screen in a few seconds.
        #expect(sand.flakeCount * 10 >= sand.targetFlakeCount * 7)
    }

    @Test("Sand that has more than the end of an edge can hold runs off it in a thin stream")
    func sandRunsOffInAStream() {
        var sand = sandy(wind: 0)
        sand.configuration.intensity = 0
        sand.layDown(depth: 24)
        var poured = false
        var streams: [SnowSimulation.SandStream] = []
        var lumps = 0
        for _ in 0..<240 {
            sand.step(deltaTime: 1.0 / 30.0)
            if sand.piles[.window(1)]?.isPouring == true { poured = true }
            streams += sand.sandStreams
            lumps += sand.particles.filter { $0.isAlive && $0.kind == .clump }.count
        }
        #expect(poured)
        #expect(!streams.isEmpty)
        // Nothing dropped off in lumps: it all went down the streams.
        #expect(lumps == 0)
        // Each leaves from just clear of one of the two corners and comes straight down on
        // the ground below it.
        let atTheCorners = streams.allSatisfy { stream in
            let corner: CGFloat = stream.side > 0 ? 801.5 : 298.5
            return abs(stream.mouth.x - corner) < 0.01 && abs(stream.foot.x - corner) < 0.01
        }
        #expect(atTheCorners)
        let comeDown = streams.allSatisfy { $0.lands && $0.foot.y >= 0 && $0.foot.y < 30 && $0.mouth.y > 400 }
        #expect(comeDown)
        // And once it has run out there is nothing left to draw.
        run(&sand, for: 20)
        #expect(sand.sandStreams.isEmpty)
        #expect(sand.piles[.window(1)]?.isPouring == false)
    }

    @Test("A stream with nothing under it falls off the bottom of the screen")
    func aStreamWithNothingUnderIt() {
        var configuration = SnowSimulation.Configuration()
        configuration.traits = SnowCondition.sand.traits
        configuration.intensity = 0
        var sand = SnowSimulation(size: CGSize(width: 1400, height: 900), configuration: configuration, seed: 7)
        sand.setSurfaces([ledge])
        sand.layDown(depth: 24)
        var streams: [SnowSimulation.SandStream] = []
        for _ in 0..<120 {
            sand.step(deltaTime: 1.0 / 30.0)
            streams += sand.sandStreams
        }
        #expect(!streams.isEmpty)
        let fallClear = streams.allSatisfy { !$0.lands && $0.foot.y < 0 }
        #expect(fallClear)
    }

    @Test("What a stream carries lands on whatever is below the corner, and heaps up there")
    func aStreamHeapsUpBelow() {
        var sand = sandy(wind: 0)
        sand.configuration.intensity = 0
        sand.layDown(depth: 24)
        run(&sand, for: 12)
        let heap = sand.piles[.ground]?.pile.height(atLocalX: 802) ?? 0
        let away = sand.piles[.ground]?.pile.height(atLocalX: 1100) ?? 0
        #expect(heap > 0.5)
        #expect(away < 0.01)
    }

    @Test("Snow still drops off the end in lumps, and never pours")
    func snowDoesNotPour() {
        var configuration = SnowSimulation.Configuration()
        configuration.intensity = 0
        var snow = SnowSimulation(size: CGSize(width: 1400, height: 900), configuration: configuration, seed: 7)
        snow.setSurfaces([ground, ledge])
        snow.layDown(depth: 30)
        var poured = false
        for _ in 0..<240 {
            snow.step(deltaTime: 1.0 / 30.0)
            if snow.piles[.window(1)]?.isPouring == true { poured = true }
        }
        #expect(!poured)
    }

    @Test("When the weather turns, sand trickles away down the same streams and nothing drips")
    func sandTricklesAwayWithoutDripping() {
        var sand = sandy(wind: 0)
        sand.configuration.intensity = 0
        sand.layDown(depth: 8)
        run(&sand, for: 3)
        let before = sand.piles[.window(1)]?.pile.totalArea ?? 0
        #expect(before > 100)
        // The weather has changed to something that does not keep it.
        sand.thawRate = 8.0 / 20
        var poured = false
        var dripped = 0
        for _ in 0..<(30 * 26) {
            sand.step(deltaTime: 1.0 / 30.0)
            if sand.piles[.window(1)]?.isPouring == true { poured = true }
            dripped += sand.drainMeltDrips().count
        }
        #expect(poured)
        #expect(dripped == 0)
        let after = sand.piles[.window(1)]?.pile.totalArea ?? 0
        #expect(after < 1)
    }

    @Test("The wind heaps sand up towards the downwind end of a window top")
    func theWindBuildsADune() {
        var sand = sandy(wind: 80)
        sand.configuration.intensity = 0
        sand.layDown(depth: 8)
        // It only drifts while the storm is blowing.
        sand.configuration.intensity = 0.01
        run(&sand, for: 40)
        let upwind = sand.piles[.window(1)]?.pile.height(atLocalX: 40) ?? 0
        let downwind = sand.piles[.window(1)]?.pile.height(atLocalX: 440) ?? 0
        #expect(downwind > upwind + 2)
    }

    @Test("Nothing but another sandstorm keeps sand, and a sandstorm keeps nothing else")
    func handingOver() {
        #expect(Handover.sand(under: .sandstorm) == .keeps)
        for kind in EffectKind.allCases where kind != .sandstorm {
            #expect(Handover.sand(under: kind).lifetime != nil)
        }
        let washed = Handover.sand(under: .rain).lifetime ?? 0
        let left = Handover.sand(under: .clear).lifetime ?? 0
        #expect(washed < left)
        #expect(Handover.snow(under: .sandstorm).lifetime != nil)
        #expect(Handover.water(under: .sandstorm).lifetime != nil)
        #expect(Handover.litter(.leaves, under: .sandstorm).lifetime != nil)
        #expect(!Handover.isCold(.sandstorm))
        #expect(!Handover.isSameFall(.sandstorm, .snow))
        #expect(Handover.isSameFall(.sandstorm, .sandstorm))
    }

    @Test("A sandstorm is dry, loud with wind, and no weather for birds")
    func whatGoesWithASandstorm() {
        #expect(Glass.weather(for: .sandstorm, intensity: 1) == .none)
        #expect(Clouds.cover(for: .sandstorm, intensity: 1) == .none)
        #expect(!Birds.areOut(in: .sandstorm, isNight: false))
        #expect(Animal.of(.sandstorm) == nil)
        #expect(FlyBy.of(.sandstorm, isNight: false) == nil)
        let calm = SoundMix.of(.sandstorm, intensity: 1, wind: 0, gusts: false, isNight: false)
        let snow = SoundMix.of(.snow, intensity: 1, wind: 0, gusts: false, isNight: false)
        #expect(calm.wind > snow.wind)
        #expect(Garden.Weather.of(.sandstorm) == .mild)
    }

    @Test("There is a scene for it, and the seasons bring it on summer days only")
    func theScene() {
        #expect(WeatherScene.desertWind.recipe.effect == .sandstorm)
        #expect(WeatherScene.desertWind.recipe.gusts)
        for season in Season.allCases {
            for hour in 0..<24 {
                let has = WeatherForecaster.candidates(season: season, hour: hour).contains { $0.scene == .desertWind }
                let expected = season == .summer && !WeatherForecaster.isNight(hour: hour)
                #expect(has == expected)
            }
        }
    }
}
