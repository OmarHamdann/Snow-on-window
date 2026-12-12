import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

@Suite("Whirlwinds")
struct WhirlwindTests {
    private func perch(_ owner: Surface.Owner, _ from: CGFloat, _ to: CGFloat, y: CGFloat) -> AnimalPerch {
        AnimalPerch(owner: owner, x: (from + to) / 2, y: y, stretch: from...to)
    }

    @Test("It forms at one end, runs to the other, and dies there")
    func theRun() {
        let wind = Whirlwind(owner: .dock, from: 200, to: 600, speed: 80, start: 10, wander: 6, wanderRate: 2)
        #expect(wind.direction == 1)
        #expect(abs(wind.travelTime - 5) < 0.0001)
        #expect(abs(wind.x(at: 10) - 200) < 0.001)
        #expect(abs(wind.x(at: wind.arrival) - 600) < 0.001)
        #expect(abs(wind.x(at: wind.end + 5) - 600) < 0.001)
        #expect(!wind.isOver(at: wind.end - 0.01))
        #expect(wind.isOver(at: wind.end))
        // It never leaves the stretch it was given, however it wanders.
        var time = 10.0
        var kept = true
        while time < wind.end {
            let x = wind.x(at: time)
            if x < 200 - 0.001 || x > 600 + 0.001 { kept = false }
            time += 0.05
        }
        #expect(kept)
    }

    @Test("It lifts nothing while it is spinning up or dying away")
    func whenItLifts() {
        let wind = Whirlwind(owner: .dock, from: 600, to: 200, speed: 100, start: 0)
        #expect(wind.direction == -1)
        #expect(wind.strength(at: 0) == 0)
        #expect(!wind.lifts(at: 0.2))
        #expect(wind.lifts(at: 1.5))
        #expect(abs(wind.strength(at: 2) - 1) < 0.0001)
        #expect(wind.lifts(at: wind.arrival))
        #expect(!wind.lifts(at: wind.end - 0.2))
        #expect(wind.strength(at: wind.end) == 0)
    }

    @Test("The funnel is narrow at the foot and wide at the top")
    func theFunnel() {
        #expect(abs(Whirlwind.width(atHeight: 0) - Whirlwind.footWidth) < 0.0001)
        #expect(abs(Whirlwind.width(atHeight: Whirlwind.height) - Whirlwind.topWidth) < 0.0001)
        #expect(Whirlwind.width(atHeight: 40) > Whirlwind.footWidth)
        #expect(Whirlwind.width(atHeight: 40) < Whirlwind.topWidth)
        #expect(abs(Whirlwind.width(atHeight: 500) - Whirlwind.topWidth) < 0.0001)
    }

    @Test("It runs along an edge that is long enough, and goes with the wind")
    func theRoute() {
        var generator = SeededGenerator(seed: 4)
        let short = perch(.window(1), 100, 200, y: 500)
        let long = perch(.window(2), 300, 900, y: 400)
        #expect(Whirlwinds.route(among: [short], wind: 0.3, using: &generator) == nil)
        #expect(Whirlwinds.route(among: [], wind: 0.3, using: &generator) == nil)
        for _ in 0..<20 {
            let right = Whirlwinds.route(among: [short, long], wind: 0.3, using: &generator)
            #expect(right?.owner == .window(2))
            #expect(right?.from == 300)
            #expect(right?.to == 900)
            let left = Whirlwinds.route(among: [short, long], wind: -0.3, using: &generator)
            #expect(left?.from == 900)
            #expect(left?.to == 300)
        }
        // In a calm it goes either way.
        var ways: Set<CGFloat> = []
        for _ in 0..<40 {
            if let route = Whirlwinds.route(among: [long], wind: 0, using: &generator) { ways.insert(route.from) }
        }
        #expect(ways == [300, 900])
    }

    @Test("Asked for at a spot, it runs along whatever is below the spot")
    func askedForAtASpot() {
        var generator = SeededGenerator(seed: 9)
        let ground = perch(.ground, 0, 1400, y: 0)
        let low = perch(.window(1), 200, 800, y: 300)
        let high = perch(.window(2), 300, 900, y: 600)
        for _ in 0..<10 {
            let between = Whirlwinds.route(among: [ground, low, high], wind: 0.2, near: CGPoint(x: 500, y: 450), using: &generator)
            #expect(between?.owner == .window(1))
            let above = Whirlwinds.route(among: [ground, low, high], wind: 0.2, near: CGPoint(x: 500, y: 800), using: &generator)
            #expect(above?.owner == .window(2))
            let aside = Whirlwinds.route(among: [ground, low, high], wind: 0.2, near: CGPoint(x: 1200, y: 800), using: &generator)
            #expect(aside?.owner == .ground)
        }
    }

    @Test("On a very long edge it runs only part of the way")
    func aLongEdge() {
        var generator = SeededGenerator(seed: 21)
        let ground = perch(.ground, 0, 3000, y: 0)
        for _ in 0..<30 {
            let anywhere = Whirlwinds.route(among: [ground], wind: 0.4, using: &generator)
            let length = (anywhere?.to ?? 0) - (anywhere?.from ?? 0)
            #expect(abs(length - Whirlwind.longestRun) < 0.001)
            #expect((anywhere?.from ?? -1) >= 0)
            #expect((anywhere?.to ?? 9999) <= 3000)
        }
        let asked = Whirlwinds.route(among: [ground], wind: -0.4, near: CGPoint(x: 1500, y: 300), using: &generator)
        #expect(abs((asked?.from ?? 0) - (1500 + Whirlwind.longestRun / 2)) < 0.001)
        #expect(abs((asked?.to ?? 0) - (1500 - Whirlwind.longestRun / 2)) < 0.001)
        // Asked for near the end, it still keeps to the edge.
        let atTheEnd = Whirlwinds.route(among: [ground], wind: 0.4, near: CGPoint(x: 2990, y: 300), using: &generator)
        #expect(abs((atTheEnd?.to ?? 0) - 3000) < 0.001)
    }

    @Test("They come by themselves where there is something lying to lift, and are made of it")
    func whereTheyCome() {
        #expect(Whirlwinds.comeBy(in: .snow))
        #expect(Whirlwinds.comeBy(in: .sandstorm))
        #expect(Whirlwinds.comeBy(in: .leaves))
        #expect(Whirlwinds.comeBy(in: .sakura))
        #expect(!Whirlwinds.comeBy(in: .rain))
        #expect(!Whirlwinds.comeBy(in: .fog))
        #expect(!Whirlwinds.comeBy(in: .clear))
        #expect(Whirlwinds.load(in: .snow) == .snow)
        #expect(Whirlwinds.load(in: .sandstorm) == .sand)
        #expect(Whirlwinds.load(in: .leaves) == .leaves)
        #expect(Whirlwinds.load(in: .sakura) == .petals)
        #expect(Whirlwinds.load(in: .clear) == .dust)
    }
}
