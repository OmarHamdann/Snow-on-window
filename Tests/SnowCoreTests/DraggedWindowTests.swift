import CoreGraphics
import Testing
@testable import SnowCore

/// What settled snow does when its window is moved the way people really move windows.
///
/// Each drag is run through `WindowDrag`, which hands the simulation what the app would have seen
/// of it, and is repeated with the readings falling at different moments, since no two real drags
/// are read alike.
@Suite("Snow on a dragged window")
struct DraggedWindowTests {
    private let size = CGSize(width: 1470, height: 956)
    private let ground = Surface(owner: .ground, y: 0, originX: 0, width: 1470, exposed: [0...1470])
    private let ledge = Surface(
        owner: .window(1), y: 500, originX: 400, width: 600, exposed: [410...990], ledge: 410...990
    )

    private struct Outcome {
        /// The share of the pile that was gone for good once everything had come down.
        var lost: CGFloat
        /// The largest share of the pile that was off the window at any one moment.
        var offAtOnce: CGFloat
        /// How far above the window's top any snow in the air got, at the end of the drag or later.
        var rise: CGFloat
    }

    private func outcomes(of drag: WindowDrag, seeds: ClosedRange<UInt64> = 1...6) -> [Outcome] {
        seeds.map { seed in
            var configuration = SnowSimulation.Configuration()
            configuration.flakeDensity = 0
            var simulation = SnowSimulation(size: size, configuration: configuration, seed: seed)
            simulation.setSurfaces([ledge, ground])
            simulation.layDown(depth: 14)
            // The ends slump to their natural shape before anything is measured.
            for _ in 0..<150 { simulation.step(deltaTime: 1.0 / 30.0) }
            let before = simulation.piles[ledge.owner]?.pile.totalArea ?? 0

            var drag = drag
            drag.seed = seed
            var least = before
            var rise: CGFloat = 0
            drag.run(on: &simulation, ledge: ledge, others: [ground]) { simulation, seconds in
                guard let state = simulation.piles[.window(1)] else { return }
                least = min(least, state.pile.totalArea)
                guard seconds >= drag.duration else { return }
                for clump in simulation.particles where clump.isAlive && clump.kind == .clump {
                    rise = max(rise, clump.position.y - state.surface.y)
                }
            }
            let after = simulation.piles[ledge.owner]?.pile.totalArea ?? 0
            return Outcome(lost: 1 - after / before, offAtOnce: 1 - least / before, rise: rise)
        }
    }

    private func mean(_ values: [CGFloat]) -> CGFloat {
        values.reduce(0, +) / CGFloat(max(values.count, 1))
    }

    // MARK: Moving a window the way one usually does

    @Test func anEverydayDragLosesNoSnowAtAll() {
        let drags: [(name: String, distance: CGVector, seconds: Double)] = [
            ("slowly sideways", CGVector(dx: 300, dy: 0), 1.2),
            ("sideways", CGVector(dx: 400, dy: 0), 0.6),
            ("right across", CGVector(dx: -390, dy: 0), 0.9),
            ("down", CGVector(dx: 0, dy: -300), 0.5),
            ("up", CGVector(dx: 0, dy: 300), 0.5),
            ("across and down", CGVector(dx: 300, dy: -200), 0.6),
        ]
        for drag in drags {
            for outcome in outcomes(of: .move(by: drag.distance, in: drag.seconds)) {
                #expect(outcome.lost < 0.002, "dragged \(drag.name)")
                #expect(outcome.offAtOnce < 0.002, "dragged \(drag.name)")
            }
        }
    }

    @Test func aGentleWiggleLosesNoSnowAtAll() {
        for shake in [
            WindowDrag.shake(by: CGVector(dx: 15, dy: 0), timesPerSecond: 1.5, for: 2),
            WindowDrag.shake(by: CGVector(dx: 40, dy: 0), timesPerSecond: 2, for: 2),
            WindowDrag.shake(by: CGVector(dx: 0, dy: 20), timesPerSecond: 2, for: 2),
        ] {
            for outcome in outcomes(of: shake) { #expect(outcome.lost < 0.002) }
        }
    }

    // MARK: Moving one harder

    @Test func aQuickDragLosesATrickleAtMost() {
        let results = outcomes(of: .move(by: CGVector(dx: 400, dy: 0), in: 0.45))
        #expect(results.allSatisfy { $0.lost < 0.1 })
    }

    @Test func aFlickThrowsOffAGoodPartOfTheSnowButNotAllOfIt() {
        let results = outcomes(of: .move(by: CGVector(dx: 450, dy: 0), in: 0.25))
        #expect(results.allSatisfy { $0.lost > 0.05 && $0.lost < 0.6 })
        #expect(mean(results.map(\.lost)) > 0.12)
    }

    @Test func theHarderAWindowIsThrownTheMoreItLoses() {
        let quick = mean(outcomes(of: .move(by: CGVector(dx: 450, dy: 0), in: 0.45)).map(\.lost))
        let brisk = mean(outcomes(of: .move(by: CGVector(dx: 450, dy: 0), in: 0.33)).map(\.lost))
        let flick = mean(outcomes(of: .move(by: CGVector(dx: 450, dy: 0), in: 0.22)).map(\.lost))
        #expect(quick < brisk)
        #expect(brisk < flick)
    }

    @Test func shakingAWindowHardClearsMostOfItsSnow() {
        let results = outcomes(of: .shake(by: CGVector(dx: 80, dy: 0), timesPerSecond: 4, for: 4))
        #expect(results.allSatisfy { $0.lost > 0.4 })
    }

    @Test func shakingLongerClearsMore() {
        let short = mean(outcomes(of: .shake(by: CGVector(dx: 80, dy: 0), timesPerSecond: 4, for: 1.5)).map(\.lost))
        let long = mean(outcomes(of: .shake(by: CGVector(dx: 80, dy: 0), timesPerSecond: 4, for: 4)).map(\.lost))
        #expect(short < long)
    }

    // MARK: Up and down

    @Test func aWindowYankedDownLeavesSnowInTheAirThatLandsOnItAgain() {
        let results = outcomes(of: .move(by: CGVector(dx: 0, dy: -350), in: 0.2))
        #expect(mean(results.map(\.offAtOnce)) > 0.3)
        // Nearly all of it comes back: only what drifts past the ends is lost.
        #expect(results.allSatisfy { $0.lost < 0.04 })
    }

    @Test func aWindowThrownUpwardKeepsItsSnowAndNeverSendsItFar() {
        let results = outcomes(of: .move(by: CGVector(dx: 0, dy: 350), in: 0.2))
        #expect(results.allSatisfy { $0.lost < 0.04 })
        // Whatever is tossed goes a hand's breadth up, not across the screen.
        #expect(results.allSatisfy { $0.rise < 110 })
    }

    @Test func bouncingAWindowUpAndDownKeepsNearlyAllItsSnow() {
        let results = outcomes(of: .shake(by: CGVector(dx: 0, dy: 50), timesPerSecond: 3, for: 2))
        #expect(results.allSatisfy { $0.lost < 0.08 })
    }
}
