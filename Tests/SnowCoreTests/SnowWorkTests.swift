import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

private func plan(_ kind: SnowWork, room: ClosedRange<CGFloat> = -200...200, seed: UInt64 = 7) -> SnowWorkPlan {
    var generator = SeededGenerator(seed: seed)
    return SnowWorkPlan.make(kind, room: room, using: &generator)
}

@Suite("Building with snowballs: the plans")
struct SnowWorkPlanTests {
    @Test func eachIsWhatItIsCalled() {
        let wall = plan(.wall)
        #expect(wall.balls.count == 17)
        #expect(wall.balls.filter { $0.course == 0 }.count == 6)
        #expect(wall.balls.map(\.course).max() == 2)
        // Long and low.
        #expect(wall.width > wall.height * 1.8)

        let arch = plan(.arch)
        #expect(arch.balls.count == 11)
        #expect(arch.balls.filter(\.isSpan).count == 5)
        // Nothing stands in the way through the middle of it, up to above head height.
        let inTheWay = arch.balls.filter { abs($0.center.x) < 14 && $0.center.y < 50 }
        #expect(inTheWay.isEmpty)
        let opening = (arch.balls.filter { $0.course == 0 }.map { abs($0.center.x) - $0.radius }.min() ?? 0) * 2
        #expect(opening > 36)

        let lantern = plan(.lantern)
        #expect(lantern.balls.count == 14)
        // A doorway in the middle of the bottom course, and a point at the top.
        let doorway = lantern.balls.filter { $0.course == 0 && abs($0.center.x) < 5 }
        #expect(doorway.isEmpty)
        #expect(lantern.balls.filter { $0.course == 4 }.count == 1)
        #expect(SnowWork.wall.next == .arch)
        #expect(SnowWork.lantern.next == .wall)
    }

    @Test func everyBallHasItsPlaceAndSomethingUnderIt() {
        for kind in SnowWork.allCases {
            for seed in 1...6 as ClosedRange<UInt64> {
                let made = plan(kind, seed: seed)
                for (index, ball) in made.balls.enumerated() {
                    // Within what it says it takes up, and on or above the ground.
                    #expect(abs(ball.center.x) + ball.radius <= made.width / 2 + 2)
                    #expect(ball.center.y - ball.radius >= -1.5)
                    #expect(ball.center.y + ball.radius <= made.height + 0.001)
                    if ball.course == 0 {
                        #expect(ball.restsOn.isEmpty)
                        #expect(abs(ball.center.y - ball.radius) < 1.5)
                    } else {
                        #expect(!ball.restsOn.isEmpty)
                    }
                    // What it rests on was put there before it, and is below it.
                    for under in ball.restsOn {
                        #expect(under < index)
                        #expect(made.balls[under].center.y < ball.center.y)
                    }
                    // No two in the same place.
                    for other in made.balls[..<index] {
                        let apart = hypot(other.center.x - ball.center.x, other.center.y - ball.center.y)
                        #expect(apart > (other.radius + ball.radius) * 0.7)
                    }
                }
                #expect(abs(made.width - SnowWorkPlan.footprint(of: kind)) < 0.001)
            }
        }
    }

    @Test func theyArePutUpOneAfterAnotherFromTheGround() {
        for kind in SnowWork.allCases {
            let made = plan(kind)
            let starts = made.balls.map(\.rollsAt)
            let inTurn = zip(starts, starts.dropFirst()).allSatisfy { $1 > $0 }
            #expect(inTurn)
            // Nothing is put on a ball that is not there yet.
            for ball in made.balls {
                for under in ball.restsOn { #expect(made.balls[under].placedAt <= ball.placedAt) }
                #expect(ball.hopsAt > ball.rollsAt)
                #expect(ball.placedAt >= ball.hopsAt)
                #expect(made.finishTime > ball.placedAt)
            }
            #expect(made.finishTime < 9)
        }
    }

    @Test func aBallRollsInGrowingAndIsLiftedIntoPlace() {
        let made = plan(.wall)
        guard let index = made.balls.firstIndex(where: { $0.course == 2 }) else {
            Issue.record("no top course")
            return
        }
        let ball = made.balls[index]
        // Before its turn it is not out.
        let before = made.state(of: index, at: ball.rollsAt - 0.1)
        #expect(!before.isOut)
        // Rolling: on the ground, small, getting bigger, turning.
        let early = made.state(of: index, at: ball.rollsAt + 0.1)
        let later = made.state(of: index, at: ball.rollsAt + 0.4)
        #expect(early.isOut && early.isRolling)
        #expect(early.scale < later.scale)
        #expect(abs(early.center.y - ball.radius * early.scale) < 0.001)
        #expect(abs(early.center.x) > abs(later.center.x))
        #expect(early.angle != later.angle)
        // Lifted: above where it will rest, part of the way.
        let lifting = made.state(of: index, at: (ball.hopsAt + ball.placedAt) / 2)
        #expect(!lifting.isRolling)
        #expect(lifting.center.y > ball.radius * 2)
        // And there it is, full size.
        let placed = made.state(of: index, at: ball.placedAt + 0.01)
        #expect(abs(placed.center.x - ball.center.x) < 0.001)
        #expect(abs(placed.center.y - ball.center.y) < 0.001)
        #expect(abs(placed.scale - 1) < 0.001)
        // One on the ground rolls right to its place, and is not lifted.
        guard let low = made.balls.firstIndex(where: { $0.course == 0 }) else { return }
        #expect(abs(made.balls[low].rollTo - made.balls[low].center.x) < 0.001)
        let rested = made.state(of: low, at: made.balls[low].placedAt)
        #expect(abs(rested.center.y - made.balls[low].center.y) < 0.001)
        // No jump anywhere along the way.
        var last = made.state(of: index, at: ball.rollsAt).center
        var biggest: CGFloat = 0
        var time = ball.rollsAt
        while time < ball.placedAt + 0.1 {
            time += 1.0 / 60
            let now = made.state(of: index, at: time).center
            biggest = max(biggest, hypot(now.x - last.x, now.y - last.y))
            last = now
        }
        #expect(biggest < 9)
    }

    @Test func theRollingOnesAreOnTheGroundTheyGather() {
        let made = plan(.wall)
        #expect(made.rollingStretches(at: -1).isEmpty)
        let first = made.rollingStretches(at: 0.2)
        #expect(first.count == 1)
        // Two are rolling at once in the thick of it, and none once it is built.
        let busy = made.rollingStretches(at: 2.0)
        #expect(busy.count >= 1 && busy.count <= 2)
        #expect(made.rollingStretches(at: made.finishTime).isEmpty)
        for stretch in first + busy {
            #expect(stretch.upperBound - stretch.lowerBound > 4)
            #expect(stretch.upperBound - stretch.lowerBound < 20)
        }
    }

    @Test func whereThereIsNoRoomOnOneSideTheyComeFromTheOther() {
        // Hard against the left end of its edge.
        let half = SnowWorkPlan.footprint(of: .wall) / 2
        let cramped = plan(.wall, room: -(half + 6)...260)
        for ball in cramped.balls where ball.course > 0 {
            #expect(ball.rollFrom > 0)
        }
        // Nothing starts beyond the end of the edge.
        for ball in cramped.balls {
            #expect(ball.rollFrom - ball.radius >= -(half + 6) - 0.001)
        }
        // With room both sides, they come from both.
        let roomy = plan(.wall)
        let fromLeft = roomy.balls.filter { $0.rollFrom < 0 }.count
        #expect(fromLeft > 5 && fromLeft < 12)
    }
}

@Suite("Building with snowballs: where they go")
struct SnowWorkSiteTests {
    private let ground = AnimalPerch(owner: .ground, x: 735, y: 0, stretch: 10...1460)
    private let window = AnimalPerch(owner: .window(7), x: 700, y: 500, stretch: 310...1090)

    private func site(
        _ kind: SnowWork = .wall, near point: CGPoint?,
        avoiding taken: [(owner: Surface.Owner, across: ClosedRange<CGFloat>)] = [],
        among perches: [AnimalPerch]? = nil, seed: UInt64 = 3
    ) -> SnowWorkSite? {
        var generator = SeededGenerator(seed: seed)
        return SnowWorkPlan.site(
            for: kind, among: perches ?? [ground, window], near: point, avoiding: taken, using: &generator
        )
    }

    @Test func itGoesOnTheEdgeUnderTheSpot() {
        // Just above the window's top: on the window, right under the spot.
        let onWindow = site(near: CGPoint(x: 600, y: 560))
        #expect(onWindow?.owner == .window(7))
        #expect(abs((onWindow?.x ?? 0) - 600) < 0.001)
        #expect(abs((onWindow?.y ?? 0) - 500) < 0.001)
        // Below the window's top there is only the ground under it.
        let onGround = site(near: CGPoint(x: 600, y: 300))
        #expect(onGround?.owner == .ground)
        // Resting right on the edge, or a hair under it, still means that edge.
        #expect(site(near: CGPoint(x: 600, y: 490))?.owner == .window(7))
        // Off the end of the window it goes down to the ground rather than a long way along.
        #expect(site(near: CGPoint(x: 100, y: 560))?.owner == .ground)
    }

    @Test func itKeepsOnItsEdgeAndSaysWhatRoomThereIs() {
        let half = SnowWorkPlan.footprint(of: .wall) / 2
        // Asked for at the very end of the window, it is moved in until it fits.
        guard let end = site(near: CGPoint(x: 312, y: 520)) else {
            Issue.record("no site")
            return
        }
        #expect(end.owner == .window(7))
        #expect(abs(end.x - (310 + half)) < 0.001)
        // No room to roll in from the left, all of the rest of the edge on the right.
        #expect(abs(end.room.lowerBound + half) < 0.001)
        #expect(abs(end.room.upperBound - (1090 - end.x)) < 0.001)
    }

    @Test func itKeepsClearOfWhatStandsThere() {
        let half = SnowWorkPlan.footprint(of: .wall) / 2
        let snowman: [(owner: Surface.Owner, across: ClosedRange<CGFloat>)] = [(.window(7), 560...640)]
        guard let beside = site(near: CGPoint(x: 600, y: 520), avoiding: snowman) else {
            Issue.record("no site")
            return
        }
        #expect(beside.owner == .window(7))
        let clear = beside.x + half <= 560 - SnowWorkPlan.clearance + 0.001
            || beside.x - half >= 640 + SnowWorkPlan.clearance - 0.001
        #expect(clear)
        // Its snowballs do not roll through the snowman either.
        let through = beside.x + beside.room.lowerBound < 600 && beside.x + beside.room.upperBound > 600
        #expect(!through)
        // Something on another edge is nothing to it.
        let elsewhere: [(owner: Surface.Owner, across: ClosedRange<CGFloat>)] = [(.ground, 560...640)]
        let free = site(near: CGPoint(x: 600, y: 520), avoiding: elsewhere)
        #expect(abs((free?.x ?? 0) - 600) < 0.001)
    }

    @Test func withNowhereLongEnoughThereIsNone() {
        let short = AnimalPerch(owner: .window(9), x: 100, y: 300, stretch: 60...140)
        #expect(site(near: CGPoint(x: 100, y: 320), among: [short]) == nil)
        #expect(site(near: nil, among: [short]) == nil)
        #expect(site(near: nil, among: []) == nil)
        // Long enough but for what stands on it.
        let crowded: [(owner: Surface.Owner, across: ClosedRange<CGFloat>)] = [(.window(7), 400...1000)]
        #expect(site(near: nil, avoiding: crowded, among: [window]) == nil)
    }

    @Test func withNoSpotGivenItGoesAnywhereThereIsRoom() {
        var owners: Set<String> = []
        for seed in 1...24 as ClosedRange<UInt64> {
            for kind in SnowWork.allCases {
                guard let found = site(kind, near: nil, seed: seed) else {
                    Issue.record("no site")
                    continue
                }
                let half = SnowWorkPlan.footprint(of: kind) / 2
                let stretch = found.owner == .ground ? ground.stretch : window.stretch
                #expect(found.x - half >= stretch.lowerBound - 0.001)
                #expect(found.x + half <= stretch.upperBound + 0.001)
                owners.insert(found.owner == .ground ? "ground" : "window")
            }
        }
        #expect(owners.count == 2)
    }
}

@Suite("Building with snowballs: knocking them down")
struct SnowWorkFallTests {
    @Test func whatRestsOnAFallenBallFallsToo() {
        let wall = plan(.wall)
        let all = Set(wall.balls.indices)
        // A ball of the top course comes down alone.
        guard let top = wall.balls.firstIndex(where: { $0.course == 2 }),
              let bottom = wall.balls.firstIndex(where: { $0.course == 0 && abs($0.center.x) < 10 }) else {
            Issue.record("no such balls")
            return
        }
        #expect(wall.falling(when: top, isKnockedOutOf: all) == [top])
        // One from the bottom middle brings down a wedge above it, and leaves the ends standing.
        let wedge = wall.falling(when: bottom, isKnockedOutOf: all)
        #expect(wedge.count >= 4)
        #expect(wedge.count < 12)
        let ends = wall.balls.indices.filter { wall.balls[$0].course == 0 && abs(wall.balls[$0].center.x) > 30 }
        #expect(!ends.isEmpty)
        for end in ends { #expect(!wedge.contains(end)) }
        // Everything in the wedge is at or above the ball that went.
        for index in wedge { #expect(wall.balls[index].center.y >= wall.balls[bottom].center.y - 0.001) }
        // One that is down already brings nothing down.
        #expect(wall.falling(when: top, isKnockedOutOf: all.subtracting([top])).isEmpty)
    }

    @Test func anArchStandsOrFallsAsOne() {
        let arch = plan(.arch)
        let all = Set(arch.balls.indices)
        let span = Set(arch.balls.indices.filter { arch.balls[$0].isSpan })
        guard let keystone = span.max(by: { arch.balls[$0].center.y < arch.balls[$1].center.y }),
              let foot = arch.balls.firstIndex(where: { $0.course == 0 && $0.center.x < 0 }) else {
            Issue.record("no such balls")
            return
        }
        // The keystone out: the whole span comes down, and the pillars stand.
        #expect(arch.falling(when: keystone, isKnockedOutOf: all) == span)
        // The foot of a pillar out: that pillar and the span, and the other pillar stands.
        let down = arch.falling(when: foot, isKnockedOutOf: all)
        #expect(down.isSuperset(of: span))
        #expect(down.count == span.count + 3)
        let otherPillar = arch.balls.indices.filter { !arch.balls[$0].isSpan && arch.balls[$0].center.x > 0 }
        for index in otherPillar { #expect(!down.contains(index)) }
    }

    @Test func aJoltTakesTheTopOffFirst() {
        let wall = plan(.wall)
        var standing = Set(wall.balls.indices)
        let first = wall.topmost(of: standing)
        #expect(first.count == 6)
        let allTop = first.allSatisfy { wall.balls[$0].course == 2 }
        #expect(allTop)
        standing.subtract(first)
        let second = wall.topmost(of: standing)
        #expect(second.count == 5)
        standing.subtract(second)
        #expect(wall.topmost(of: standing).count == 6)
        #expect(wall.topmost(of: []).isEmpty)
        // A lantern loses its point.
        let lantern = plan(.lantern)
        #expect(lantern.topmost(of: Set(lantern.balls.indices)).count == 1)
    }

    @Test func itThawsAsASnowmanDoes() {
        // It stands while it is cold, as a snowman does.
        let cold: [EffectKind] = [.snow, .hail, .aurora]
        let keeps = cold.map { SnowWorkPlan.thawTime(in: $0) == nil }
        #expect(keeps == [true, true, true])
        // Slowly in sleet, fast in rain, and between the two in anything milder.
        let sleet = SnowWorkPlan.thawTime(in: .sleet) ?? 0
        let rain = SnowWorkPlan.thawTime(in: .rain) ?? 0
        let clear = SnowWorkPlan.thawTime(in: .clear) ?? 0
        #expect(rain > 0)
        #expect(rain < clear)
        #expect(clear < sleet)
        let mild: [EffectKind] = [.leaves, .sakura, .fireflies, .meteors, .fog, .cloudy, .sandstorm]
        let thaws = mild.map { SnowWorkPlan.thawTime(in: $0) != nil }
        #expect(thaws == Array(repeating: true, count: mild.count))
    }

    @Test func aBlowLandsOnTheNearestBallInReach() {
        let wall = plan(.wall)
        let all = Set(wall.balls.indices)
        let target = wall.balls[5]
        #expect(wall.ball(at: target.center, of: all, reach: 4) == 5)
        // Just off its edge still counts; well away does not.
        let near = CGPoint(x: target.center.x, y: target.center.y)
        #expect(wall.ball(at: near, of: all.subtracting([5]), reach: 0) != 5)
        #expect(wall.ball(at: CGPoint(x: 400, y: 20), of: all, reach: 6) == nil)
        #expect(wall.ball(at: CGPoint(x: 0, y: 200), of: all, reach: 6) == nil)
        #expect(wall.ball(at: target.center, of: [], reach: 6) == nil)
    }
}
