import CoreGraphics
import Foundation

/// How a paper plane is thrown.
public struct PaperThrow: Equatable, Sendable {
    /// Where it leaves the hand.
    public var from: CGPoint
    /// How fast, in points a second, over the ground.
    public var speed: CGFloat
    /// How steeply upward, in radians from level. Below level is a throw downward.
    public var elevation: CGFloat
    /// 1 thrown to the right, -1 to the left.
    public var facing: CGFloat

    public init(from: CGPoint, speed: CGFloat, elevation: CGFloat, facing: CGFloat) {
        self.from = from
        self.speed = speed
        self.elevation = elevation
        self.facing = facing < 0 ? -1 : 1
    }
}

/// One flight of a paper plane, worked out whole before any of it is shown.
public struct PaperFlight: Equatable, Sendable {
    public struct Sample: Equatable, Sendable {
        /// Seconds since it left the hand.
        public var time: Double
        public var position: CGPoint
        /// Which way the nose points along its way, in radians up from level. It goes on
        /// counting through a loop, so that turning it by this never spins it backwards.
        public var pitch: CGFloat
        /// 1 flying to the right, -1 to the left, and in between while it banks round and is
        /// seen end on.
        public var facing: CGFloat

        public init(time: Double, position: CGPoint, pitch: CGFloat, facing: CGFloat) {
            self.time = time
            self.position = position
            self.pitch = pitch
            self.facing = facing
        }
    }

    public enum End: Equatable, Sendable {
        /// It came down on an edge, this far along it from the edge's left end.
        case landed(owner: Surface.Owner, offset: CGFloat)
        /// It left the screen.
        case gone
    }

    public var samples: [Sample]
    public var end: End
    /// How many times it went right over, nose up and round.
    public var loops: Int
    /// How many times it ran out of speed with its nose up, and dropped it.
    public var stalls: Int
    /// How many times it banked round at the side of the screen.
    public var turns: Int

    public var duration: Double { samples.last?.time ?? 0 }

    /// Where it is and how it lies at a time into the flight; where it ended, after that.
    public func sample(at time: Double) -> Sample {
        guard let first = samples.first, let last = samples.last else {
            return Sample(time: 0, position: .zero, pitch: 0, facing: 1)
        }
        if time <= first.time { return first }
        if time >= last.time { return last }
        // The samples are evenly spaced until it lands; a search finds the pair either way.
        var low = 0
        var high = samples.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if samples[middle].time <= time { low = middle } else { high = middle }
        }
        let a = samples[low]
        let b = samples[high]
        let share = CGFloat((time - a.time) / max(b.time - a.time, 1e-9))
        return Sample(
            time: time,
            position: CGPoint(
                x: a.position.x + (b.position.x - a.position.x) * share,
                y: a.position.y + (b.position.y - a.position.y) * share
            ),
            pitch: a.pitch + (b.pitch - a.pitch) * share,
            facing: a.facing + (b.facing - a.facing) * share
        )
    }
}

/// How a paper plane flies.
///
/// It is the glider of the textbooks, seen from the side: its weight pulls it down, the air
/// drags on it as the square of its speed, and its wings lift it, also as the square of its
/// speed, at right angles to the way it is going. At one speed, its trim, the lift carries
/// its weight and it glides steadily down. Thrown faster than that it climbs, loses its speed
/// in climbing, drops its nose and swoops: thrown harder still it goes right over in a loop.
/// A steady wind carries the whole of this along with it. At the side of the screen it banks
/// round and comes back.
public enum PaperPlanes {
    /// How hard everything is pulled down, in points per second squared.
    public static let gravity: CGFloat = 480
    /// The speed at which its lift carries its weight.
    public static let trimSpeed: CGFloat = 180
    /// How far it glides for each point it sinks, at its trim.
    public static let glide: CGFloat = 3.4
    /// The same for one going fast. A dart thrown hard is clean through the air, and one
    /// mushing along nose up is not: without that much in hand no throw would take it over.
    public static let cleanGlide: CGFloat = 11

    /// How far it goes for each point of height the air takes from it, at a speed.
    static func glide(at speed: CGFloat) -> CGFloat {
        let share = min(max((speed / trimSpeed - 1.15) / 0.85, 0), 1)
        return glide + (cleanGlide - glide) * share
    }
    /// It never quite stops in the air.
    static let slowest: CGFloat = 28
    /// How fast the nose can come round, in radians a second.
    static let quickestTurn: CGFloat = 7.5
    /// How near the side of the screen it starts to bank round, and how long that takes.
    static let turnMargin: CGFloat = 120
    static let turnTime: Double = 0.85
    static let step: Double = 1.0 / 120
    static let samplesEvery = 4
    /// No flight is longer than this.
    public static let longest: Double = 30
    /// How fast a full wind carries it, in points a second.
    public static let fullWind: CGFloat = 110
    /// How many paper planes there are at once.
    public static let most = 5
    /// How long one lies where it landed before it is tidied away, in seconds; and in the wet.
    public static let lies: ClosedRange<Double> = 120...170
    public static let liesWet: ClosedRange<Double> = 14...24
    /// How near the pointer has to pass to flick one, and how fast, in points a second.
    public static let flickReach: CGFloat = 34
    public static let flickSpeed: CGFloat = 320

    /// The throw a keyboard shortcut makes from a spot: towards whichever side of the screen
    /// is farther off, a little upward, and now gently, now hard.
    public static func toss<G: RandomNumberGenerator>(
        from spot: CGPoint, in size: CGSize, using generator: inout G
    ) -> PaperThrow {
        let facing: CGFloat = spot.x < size.width / 2 ? 1 : -1
        let chance = Double.random(in: 0..<1, using: &generator)
        let speed: CGFloat
        let elevation: CGFloat
        if chance < 0.5 {
            // A gentle one: it glides.
            speed = trimSpeed * .random(in: 1.0...1.3, using: &generator)
            elevation = .random(in: 0.03...0.22, using: &generator)
        } else if chance < 0.82 {
            // Thrown up: it climbs, runs out of speed and swoops.
            speed = trimSpeed * .random(in: 1.45...1.85, using: &generator)
            elevation = .random(in: 0.3...0.75, using: &generator)
        } else {
            // Hard: over it goes.
            speed = trimSpeed * .random(in: 3.15...3.6, using: &generator)
            elevation = .random(in: 0...0.25, using: &generator)
        }
        return PaperThrow(from: spot, speed: speed, elevation: elevation, facing: facing)
    }

    /// The throw a flick of the pointer gives one that is lying there: the way the pointer
    /// went, never downward, and as hard as it went, within what paper stands.
    public static func flick(from spot: CGPoint, pointerVelocity: CGVector) -> PaperThrow {
        let pace = hypot(pointerVelocity.dx, pointerVelocity.dy)
        let speed = min(max(pace * 0.75, trimSpeed * 1.05), trimSpeed * 3.6)
        let rise = atan2(pointerVelocity.dy, abs(pointerVelocity.dx))
        return PaperThrow(
            from: spot, speed: speed, elevation: min(max(rise, 0.08), 1.05),
            facing: pointerVelocity.dx < 0 ? -1 : 1
        )
    }

    /// Works out a whole flight.
    /// - Parameters:
    ///   - wind: How fast the air itself is moving to the right, in points a second.
    ///   - soggy: Whether it is raining on it: wet paper is heavy and flies badly.
    ///   - size: The screen. It turns back at the sides and may go above the top.
    ///   - surfaces: The edges it can come down on, where they can be seen.
    ///   - depth: How deep the snow lies on an edge at a place across the screen.
    public static func fly(
        _ thrown: PaperThrow, wind: CGFloat = 0, soggy: Bool = false, in size: CGSize,
        surfaces: [Surface], depth: (Surface.Owner, CGFloat) -> CGFloat = { _, _ in 0 }
    ) -> PaperFlight {
        let pull = soggy ? gravity * 1.25 : gravity
        let lift = pull / (trimSpeed * trimSpeed)

        // What it is thrown with is over the ground: through the air it is that less the wind.
        var facing: CGFloat = thrown.facing
        let overGround = CGVector(
            dx: facing * thrown.speed * cos(thrown.elevation), dy: thrown.speed * sin(thrown.elevation)
        )
        let throughAir = CGVector(dx: overGround.dx - wind, dy: overGround.dy)
        var speed = max(hypot(throughAir.dx, throughAir.dy), slowest)
        // Thrown downwind harder than the wind blows, it still faces the way it was thrown.
        var climb = atan2(throughAir.dy, facing * throughAir.dx)
        var position = thrown.from
        var time = 0.0
        var turning: (from: CGFloat, began: Double, takes: Double)?
        var turns = 0
        var stalls = 0
        var isStalled = false
        var loops = 0
        let turn = 2 * CGFloat.pi
        var samples = [PaperFlight.Sample(time: 0, position: position, pitch: climb, facing: facing)]
        var end = PaperFlight.End.gone
        var steps = 0
        var landedGoing: CGFloat = 0

        flight: while time < longest {
            let dt = CGFloat(step)
            // The wings and the air.
            var turnRate = (lift * speed * speed - pull * cos(climb)) / speed
            turnRate = min(max(turnRate, -quickestTurn), quickestTurn)
            let drag = lift / (soggy ? glide * 0.5 : glide(at: speed))
            speed += (-pull * sin(climb) - drag * speed * speed) * dt
            speed = max(speed, slowest)
            let climbBefore = climb
            climb += turnRate * dt
            // Out of speed with the nose up: a stall.
            let level = atan2(sin(climb), cos(climb))
            if !isStalled, speed < trimSpeed * 0.42, level > 0.3 {
                isStalled = true
                stalls += 1
            } else if isStalled, speed > trimSpeed * 0.8 {
                isStalled = false
            }
            // Over the top, upside down with the nose still coming round. Flying, that is a
            // loop. Out of speed it has only fallen over backwards, which is part of a stall.
            // It is counted here and not in whole turns made since the throw: a flight ends in
            // a glide, nose a little down, which is never quite a whole turn on from a throw
            // that was level or upward.
            if ((climb - .pi) / turn).rounded(.down) > ((climbBefore - .pi) / turn).rounded(.down), !isStalled {
                loops += 1
            }

            // At the side of the screen it banks round and comes back.
            let across = facing * speed * cos(climb) + wind
            if let turn = turning {
                let share = (time - turn.began) / turn.takes
                if share >= 1 {
                    facing = -turn.from
                    turning = nil
                } else {
                    facing = turn.from * CGFloat(cos(.pi * share))
                }
            } else if turns < 8, across != 0 {
                // The faster it comes, the sooner it has to start: half way round it is as far
                // on as it is going to get. One that is too near already turns the tighter.
                let room = (across > 0 ? size.width - position.x : position.x) - 14
                let needed = abs(across) * CGFloat(turnTime / .pi)
                if room < max(turnMargin, needed + 16) {
                    let takes = min(max(Double(.pi * max(room, 0) / abs(across)), 0.3), turnTime)
                    turning = (facing < 0 ? -1 : 1, time, takes)
                    turns += 1
                }
            }

            let before = position
            // Right at the side of the screen there is no more way to make: whatever it is
            // doing there, a loop or a turn begun too late, it does not go out through the side.
            var onward = (facing * speed * cos(climb) + wind) * dt
            let ahead = onward > 0 ? size.width - 6 - position.x : position.x - 6
            if ahead < 40 { onward *= max(ahead, 0) / 40 }
            position.x += onward
            position.y += speed * sin(climb) * dt
            time += step
            steps += 1

            // Coming down through an edge where it can be seen, it has landed.
            if position.y < before.y {
                var best: (surface: Surface, top: CGFloat)?
                for surface in surfaces where surface.exposed.contains(where: { $0.contains(position.x) }) {
                    let top = surface.y + max(depth(surface.owner, position.x), 0)
                    guard before.y >= top, position.y < top else { continue }
                    if best == nil || top > best!.top { best = (surface, top) }
                }
                if let best {
                    position.y = best.top
                    landedGoing = facing * speed * cos(climb) + wind
                    end = .landed(owner: best.surface.owner, offset: position.x - best.surface.originX)
                    samples.append(.init(time: time, position: position, pitch: climb, facing: facing))
                    // It slides a little way and lies flat, within what there is of the edge.
                    let room = best.surface.exposed.first { $0.contains(position.x) } ?? (position.x...position.x)
                    let low = min(room.lowerBound + 10, position.x)
                    let high = max(room.upperBound - 10, position.x)
                    let stop = min(max(position.x + min(max(landedGoing * 0.1, -40), 40), low), high)
                    let flat = (climb / (2 * .pi)).rounded() * 2 * .pi
                    let way: CGFloat = facing < 0 ? -1 : 1
                    let slide = 0.32
                    for part in 1...4 {
                        let share = CGFloat(part) / 4
                        let eased = 1 - (1 - share) * (1 - share)
                        let x = position.x + (stop - position.x) * eased
                        samples.append(.init(
                            time: time + slide * Double(share),
                            position: CGPoint(x: x, y: best.surface.y + max(depth(best.surface.owner, x), 0)),
                            pitch: climb + (flat - climb) * eased,
                            facing: facing + (way - facing) * eased
                        ))
                    }
                    end = .landed(owner: best.surface.owner, offset: stop - best.surface.originX)
                    break flight
                }
            }
            // Blown or flown right off the screen. One that is banking round is on its way back.
            if position.y < -40 || (turning == nil && (position.x < -60 || position.x > size.width + 60)) {
                samples.append(.init(time: time, position: position, pitch: climb, facing: facing))
                break flight
            }
            if steps % samplesEvery == 0 {
                samples.append(.init(time: time, position: position, pitch: climb, facing: facing))
            }
        }
        if case .gone = end, let last = samples.last, last.time < time {
            samples.append(.init(time: time, position: position, pitch: climb, facing: facing))
        }
        return PaperFlight(samples: samples, end: end, loops: loops, stalls: stalls, turns: turns)
    }
}
