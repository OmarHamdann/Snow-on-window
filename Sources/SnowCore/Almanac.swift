import Foundation

/// Something uncommon that can happen in the weather, which the almanac remembers having seen.
public enum Sighting: String, CaseIterable, Codable, Sendable {
    /// The fox dived head-first into the snow.
    case foxDive
    /// A duck brought her ducklings to paddle on a puddle.
    case ducks
    /// A whirlwind crossed, lifting what lay in its way.
    case whirlwind
    /// Shooting stars fell on the night of one of the yearly showers.
    case shootingStars
    /// The sky was full of stars on the longest night of the year.
    case longestNight
    /// The full moon lit the snow.
    case moonlitSnow
    /// A paper plane went right over in a loop.
    case paperPlaneLoop
    /// A soap bubble settled on the snow and froze.
    case frozenBubble
    /// A lantern built of snowballs stood alight in the dark.
    case snowLantern
}

/// The app's book of records: the deepest snow there has been, how many snowmen have been
/// built, and which of the uncommon things have been seen and when. It is kept on the Mac and
/// goes nowhere else.
public struct Almanac: Codable, Equatable, Sendable {
    /// How often something has been seen, and when.
    public struct Seen: Codable, Equatable, Sendable {
        public var times: Int
        public var first: Date
        public var last: Date

        public init(times: Int, first: Date, last: Date) {
            self.times = times
            self.first = first
            self.last = last
        }
    }

    /// When the first thing was written in it.
    public var since: Date?
    /// The deepest the snow has lain anywhere, in points, and when it did.
    public var deepestSnow: Double
    public var deepestSnowAt: Date?
    public var snowmenBuilt: Int
    public var lastSnowmanAt: Date?
    /// What has been seen, under each thing's name. Kept by name so that a thing a later
    /// version knows of, and this one does not, is not lost by being read and written back.
    public var seen: [String: Seen]

    public init() {
        since = nil
        deepestSnow = 0
        deepestSnowAt = nil
        snowmenBuilt = 0
        lastSnowmanAt = nil
        seen = [:]
    }

    /// The same thing seen again within this long is the same sighting, not another.
    public static let sameSighting: TimeInterval = 120

    /// Snow has to lie this much deeper than the record to make a new one, in points.
    public static let recordStep = 0.5

    public var isEmpty: Bool {
        deepestSnow <= 0 && snowmenBuilt == 0 && seen.isEmpty
    }

    /// How often a thing has been seen, and when: nil if never.
    public func record(of sighting: Sighting) -> Seen? {
        seen[sighting.rawValue]
    }

    /// How many of the uncommon things have been seen at least once.
    public var sightingsSeen: Int {
        Sighting.allCases.filter { seen[$0.rawValue] != nil }.count
    }

    /// Writes down that something was seen.
    /// - Returns: Whether that changed anything worth keeping.
    @discardableResult
    public mutating func note(_ sighting: Sighting, at date: Date) -> Bool {
        if var known = seen[sighting.rawValue] {
            // Still the same one: a whirlwind is noted as it sets off and a fox may dive twice.
            guard date.timeIntervalSince(known.last) > Self.sameSighting else { return false }
            known.times += 1
            known.last = date
            seen[sighting.rawValue] = known
        } else {
            seen[sighting.rawValue] = Seen(times: 1, first: date, last: date)
        }
        if since == nil { since = date }
        return true
    }

    /// Writes down how deep the snow is lying, if it has never lain so deep.
    /// - Returns: Whether it was a record.
    @discardableResult
    public mutating func noteSnow(depth: Double, at date: Date) -> Bool {
        guard depth.isFinite, depth >= deepestSnow + Self.recordStep else { return false }
        deepestSnow = (depth * 10).rounded() / 10
        deepestSnowAt = date
        if since == nil { since = date }
        return true
    }

    /// Writes down that a snowman was built.
    public mutating func noteSnowman(at date: Date) {
        snowmenBuilt += 1
        lastSnowmanAt = date
        if since == nil { since = date }
    }
}
