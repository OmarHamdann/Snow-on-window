import CoreGraphics
import Foundation

/// A garden after rain: grass, small flowers and mushrooms that come up along the tops of the
/// windows and the Dock once rain has wetted them.
///
/// Rain soaks the ground, and each plant comes up when it is wet enough for it: grass first,
/// mushrooms last. Once up, a plant grows for a minute or two, as long as the ground is still
/// damp, which it is for a good while after the rain has stopped. Cold weather kills the lot,
/// a few at a time, and a hard shake of a window knocks some of what stands on it back to shoots.
public struct Garden: Sendable {
    public enum Kind: Int, CaseIterable, Sendable {
        case grass, flower, mushroom
    }

    /// What the weather of the moment is to a garden.
    public enum Weather: Equatable, Sendable {
        /// Rain: the ground soaks, and things come up.
        case wet
        /// Neither one nor the other: the ground dries, slowly.
        case mild
        /// Frost: nothing green lasts.
        case cold

        public static func of(_ kind: EffectKind) -> Weather {
            switch kind {
            case .rain: return .wet
            case .snow, .sleet, .hail: return .cold
            case .leaves, .sakura, .fireflies, .meteors, .fog, .cloudy, .aurora, .clear, .sandstorm: return .mild
            }
        }
    }

    public struct Plant: Equatable, Sendable {
        /// How far along its edge it stands, from the left end.
        public let offset: CGFloat
        public let kind: Kind
        /// Which of its kind it is: the colour of a flower, the shape of a tuft.
        public let variety: Int
        /// How wet the ground has to be, from 0 to 1, before it comes up.
        public let thirst: CGFloat
        /// Seconds it takes to grow from a shoot to its full height.
        public let pace: Double
        /// From 0 to 1: how long it stands up to frost, among its neighbours.
        public let hardiness: Double
        /// From 0 to 1: how hard a shake it stands up to, among its neighbours.
        public let grip: Double
        /// Seconds it has been growing. Negative while it is not up.
        public internal(set) var age: Double = -1

        public var isUp: Bool { age >= 0 }

        /// 0 not up, 1 a shoot, 2 half grown, 3 full grown.
        public var stage: Int {
            guard age >= 0 else { return 0 }
            if age < pace * 0.28 { return 1 }
            return age < pace * 0.68 ? 2 : Garden.fullStage
        }
    }

    /// A plant has come to look different.
    public struct Change: Equatable, Sendable {
        public let owner: Surface.Owner
        /// Which plant of that edge's bed.
        public let index: Int
        public let from: Int
        public let to: Int
    }

    public static let varieties = 4
    public static let fullStage = 3
    /// Seconds of rain that soak the ground right through.
    public static let soakTime: Double = 110
    /// Seconds soaked ground takes to dry out again.
    public static let dryTime: Double = 900
    /// A shake gentler than this, in points per second of slip, harms nothing: well above
    /// anything an ordinary move of a window gives.
    public static let firmness: CGFloat = 200
    /// How far apart they stand.
    public static let spacing: ClosedRange<CGFloat> = 15...36
    /// Bare edge left at each end.
    public static let margin: CGFloat = 9
    /// No more than this many on one edge.
    public static let bedLimit = 44

    /// What grows on each edge, from left to right.
    public private(set) var beds: [Surface.Owner: [Plant]] = [:]
    /// How far along each edge has been planted.
    private var laid: [Surface.Owner: CGFloat] = [:]
    /// From 0, dry, to 1, soaked.
    public private(set) var wetness: CGFloat = 0
    /// Seconds the cold has lasted.
    public private(set) var coldFor: Double = 0

    public init() {}

    public var count: Int { beds.values.reduce(0) { $0 + $1.count } }
    public var upCount: Int { beds.values.reduce(0) { $0 + $1.filter(\.isUp).count } }
    public var fullCount: Int { beds.values.reduce(0) { $0 + $1.filter { $0.stage == Garden.fullStage }.count } }

    /// Whether anything could still change without the weather changing first.
    public func isAtRest(in weather: Weather) -> Bool {
        switch weather {
        case .wet: return wetness >= 1 && fullCount == count
        case .mild: return wetness <= 0
        case .cold: return upCount == 0
        }
    }

    /// Plants an edge, or as much more of it as there now is; what stood beyond the end of an
    /// edge that has grown shorter is lost.
    /// - Parameter room: How many more plants there may be, at most.
    public mutating func lay<G: RandomNumberGenerator>(
        on owner: Surface.Owner, width: CGFloat, room: Int = .max, using generator: inout G
    ) {
        var plants = beds[owner] ?? []
        let reached = laid[owner] ?? 0
        if width < reached - 0.5 {
            plants.removeAll { $0.offset > width - Self.margin }
            laid[owner] = width
        } else if width > reached + Self.spacing.upperBound || (reached == 0 && width >= 2 * Self.margin + 8) {
            var x = max(reached, Self.margin) + (reached == 0 ? .random(in: 0...14, using: &generator) : 0)
            var added = 0
            while x <= width - Self.margin, plants.count < Self.bedLimit, added < room {
                plants.append(Self.seed(at: x, using: &generator))
                added += 1
                x += .random(in: Self.spacing, using: &generator)
            }
            laid[owner] = width
        }
        beds[owner] = plants
    }

    private static func seed<G: RandomNumberGenerator>(at x: CGFloat, using generator: inout G) -> Plant {
        let pick = Double.random(in: 0..<1, using: &generator)
        let kind: Kind = pick < 0.5 ? .grass : (pick < 0.82 ? .flower : .mushroom)
        let thirst: ClosedRange<CGFloat>
        let pace: ClosedRange<Double>
        switch kind {
        case .grass: (thirst, pace) = (0.1...0.7, 45...90)
        case .flower: (thirst, pace) = (0.3...0.95, 70...150)
        case .mushroom: (thirst, pace) = (0.45...0.98, 55...110)
        }
        return Plant(
            offset: x, kind: kind, variety: .random(in: 0..<varieties, using: &generator),
            thirst: .random(in: thirst, using: &generator), pace: .random(in: pace, using: &generator),
            hardiness: .random(in: 0...1, using: &generator), grip: .random(in: 0..<1, using: &generator)
        )
    }

    /// An edge has gone, and its bed with it.
    public mutating func forget(_ owner: Surface.Owner) {
        beds[owner] = nil
        laid[owner] = nil
    }

    /// Everything goes, and the ground is dry.
    public mutating func clear() {
        beds = [:]
        laid = [:]
        wetness = 0
        coldFor = 0
    }

    /// Lets `seconds` of the weather go by.
    /// - Returns: Every plant that now looks different, edge by edge and from left to right.
    @discardableResult
    public mutating func advance(by seconds: Double, in weather: Weather) -> [Change] {
        let dt = max(seconds, 0)
        switch weather {
        case .wet:
            wetness = min(1, wetness + CGFloat(dt / Self.soakTime))
            coldFor = 0
        case .mild:
            wetness = max(0, wetness - CGFloat(dt / Self.dryTime))
            coldFor = 0
        case .cold:
            wetness = 0
            coldFor += dt
        }
        var changes: [Change] = []
        for owner in beds.keys.sorted(by: Self.inOrder) {
            guard var plants = beds[owner] else { continue }
            for index in plants.indices {
                let before = plants[index].stage
                if weather == .cold {
                    // The frost takes them one after another, the tender ones first.
                    if plants[index].isUp, coldFor >= 2 + plants[index].hardiness * 26 { plants[index].age = -1 }
                } else if !plants[index].isUp {
                    if wetness >= plants[index].thirst { plants[index].age = 0 }
                } else if plants[index].age < plants[index].pace, wetness > 0.03 {
                    plants[index].age = min(plants[index].age + dt, plants[index].pace)
                }
                let after = plants[index].stage
                if after != before { changes.append(Change(owner: owner, index: index, from: before, to: after)) }
            }
            beds[owner] = plants
        }
        return changes
    }

    /// How much of what stands on an edge a shake of this force is too much for, from 0 to 1.
    /// Never the lot: some of it holds on through anything.
    public static func share(shakenLooseBy force: CGFloat) -> Double {
        force < firmness ? 0 : min(0.15 + Double((force - firmness) / 600), 0.85)
    }

    /// A window has been shaken, and what stands on it with it: what cannot hold on against a
    /// shake that hard is knocked back to a shoot, and the harder the shake the more that is.
    /// Each plant has its own hold, so shaking again just as hard knocks back nothing more:
    /// only a harder shake does. Grass bends and mostly stays. Shoots have nothing to lose.
    /// - Parameter force: How fast what stands on the edge was slipping along it, or the edge
    ///   dropping from under it, in points per second.
    @discardableResult
    public mutating func shake(_ owner: Surface.Owner, force: CGFloat) -> [Change] {
        let share = Self.share(shakenLooseBy: force)
        guard share > 0, var plants = beds[owner] else { return [] }
        var changes: [Change] = []
        for index in plants.indices where plants[index].stage >= 2 {
            guard plants[index].grip < (plants[index].kind == .grass ? share * 0.4 : share) else { continue }
            changes.append(Change(owner: owner, index: index, from: plants[index].stage, to: 1))
            plants[index].age = 0
        }
        beds[owner] = plants
        return changes
    }

    /// The same order every time, whatever order a dictionary gives its keys in.
    private static func inOrder(_ a: Surface.Owner, _ b: Surface.Owner) -> Bool {
        func rank(_ owner: Surface.Owner) -> (Int, UInt64) {
            switch owner {
            case .ground: return (0, 0)
            case .dock: return (1, 0)
            case .window(let id): return (2, UInt64(id))
            }
        }
        return rank(a) < rank(b)
    }
}
