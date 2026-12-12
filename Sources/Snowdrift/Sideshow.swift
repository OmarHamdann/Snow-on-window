import AppKit
import QuartzCore
import SnowCore

/// Everything drawn over one screen that is not the weather itself: the marks a penguin's feet
/// leave, the animals that come out in each kind of weather, the things that fly past, the games.
///
/// It lives in the weather's own window, so like the weather it never takes a click. Each kind
/// of thing is an act of its own; this class gives them what they share: the size of the
/// screen, the edges there are to stand on, and layers that ride along with those edges, so
/// that whatever stands on a window goes where the window goes without being told each time.
@MainActor
protocol SideAct: AnyObject {
    /// How often it needs waking just now, in times a second. Nothing while all it has to show
    /// looks after itself.
    var updatesPerSecond: Int { get }
    /// - Parameter now: The time on the sideshow's clock, which stops while nothing can be seen.
    func advance(at now: CFTimeInterval)
    /// The edges on the screen have changed.
    func surfacesDidChange()
    /// An edge has gone, and the layer that rode along with it.
    func forget(_ owner: Surface.Owner)
    /// An edge has been jerked harder than what lies on it can follow: `step` says how far
    /// that slipped along it and how fast the edge dropped away. Edges moved about in the
    /// ordinary way are never reported.
    func jolt(_ owner: Surface.Owner, by step: RestingLoad.Step)
    /// Takes away everything it has put on the screen, at once.
    func clear()
    /// Sends everything it has on the screen off in its own way. It goes on being woken until
    /// `isFinished`, and is then let go.
    func retire()
    var isFinished: Bool { get }
    var debugSummary: String { get }
    /// Developer aid: makes something of its own happen now. Returns whether it knew the name.
    func debugTrigger(_ name: String) -> Bool
    /// Developer aid: where on the screen the first thing it has out is, if it has anything.
    var debugSpot: CGPoint? { get }
    /// Nothing here can be seen any more, or it can be seen again. The clock everything keeps
    /// time by has stopped or started already; this is for what keeps time of its own.
    func setPaused(_ paused: Bool)
}

extension SideAct {
    func surfacesDidChange() {}
    func forget(_ owner: Surface.Owner) {}
    func jolt(_ owner: Surface.Owner, by step: RestingLoad.Step) {}
    func retire() { clear() }
    var isFinished: Bool { true }
    func debugTrigger(_ name: String) -> Bool { false }
    var debugSpot: CGPoint? { nil }
    func setPaused(_ paused: Bool) {}
}

/// What the user has chosen to have, of the things shown here.
struct SideOptions: Equatable {
    /// An animal comes out in the kinds of weather that have one.
    var animals = true
    /// What the day's occasion, if it is one, puts on the screen.
    var programme = OccasionProgramme.none
    /// The snowball games that are set up while it snows.
    var games: Set<KnockGame.Kind> = []
    /// Whether it is dark out by the clock.
    var isDark = false
    /// A kite flies on a string from the pointer.
    var kite = false
    /// Clouds drift over the weather that has them.
    var clouds = true
    /// Drops land on the glass of the screen in wet weather, and run down it.
    var rainOnGlass = true
    /// The glass mists over in damp weather.
    var mistedGlass = true
    /// Grass, flowers and mushrooms come up on the tops of the windows and the Dock after rain.
    var garden = true
    /// A small whirlwind crosses now and then where something is lying for it to lift.
    var whirlwinds = true
    /// A campfire burns on the Dock.
    var campfire = false
    /// A warm lamp goes about with the pointer.
    var warmLamp = false
    /// What the sky's own calendar has for tonight: nil by day, on an ordinary night, and when
    /// nothing is wanted of it.
    var sky: SkyNight?
}

@MainActor
final class Sideshow {
    /// Root of everything drawn here.
    let layer = CALayer()
    private(set) var size: CGSize
    /// The edges on this screen, in scene coordinates, as last worked out.
    private(set) var surfaces: [Surface] = []
    /// How fast each window that is moving was last read to be going, in points per second, y up.
    private(set) var velocities: [Surface.Owner: CGVector] = [:]
    /// Where the pointer is, in scene coordinates. Nil while it is on another screen, and
    /// while the weather is not to play with it.
    var pointer: CGPoint?
    /// Where the pointer is whether or not anything plays with it, for what has to keep out of its way.
    var nearPointer: CGPoint?
    /// The wind setting, from -1 to 1: what hangs or floats leans with it.
    var wind: Double = 0
    /// Where the pointer is at this very instant, in scene coordinates: nil while it is on
    /// another screen. For what has to keep up with it between one waking and the next.
    var pointerNow: () -> CGPoint? = { nil }
    /// The view all this is drawn in, whose display sets the pace for anything worked out frame by frame.
    weak var hostView: NSView?
    /// The most frames a second anything here may be worked out at.
    var framesPerSecond = 60
    /// Whether everything is stopped because none of it can be seen.
    private(set) var isPaused = false
    /// Called when something here makes a noise: a firework bursting, a balloon popping.
    var onCue: ((SoundCue) -> Void)?

    /// Asks for a sound. Nothing is heard unless the user has sounds switched on.
    func cue(_ sound: SoundCue) {
        onCue?(sound)
    }
    private let clock: LayerClock
    /// One layer for each edge that has something standing on it. Its position is the left end
    /// of the edge; what stands on the edge is inside it.
    private var anchors: [Surface.Owner: CALayer] = [:]
    /// The edges being dragged right now, which are drawn where the window is in this frame.
    private var followed: Set<Surface.Owner> = []

    let tracks = Footprints()
    /// Everything that is on just now, when each is next to be woken, and whether it is on its way out.
    private var acts: [(act: SideAct, due: CFTimeInterval, isLeaving: Bool)] = []
    /// The height of the menu bar, which nothing stands under.
    var topInset: CGFloat = 0
    /// The undersides of the windows on this screen: what there is to stand under, out of the
    /// rain. Only kept up to date while `needsEaves` says something here goes by them.
    var eaves: [Eave] = []
    /// How deep the snow lies at a spot on an edge, in scene coordinates. What stands on an
    /// edge stands on top of the snow there.
    var snowDepth: (Surface.Owner, CGFloat) -> CGFloat = { _, _ in 0 }
    /// Knocks a share of the snow lying on a stretch of an edge into the air, at a speed in
    /// points per second: what something does that lands in it.
    var kickUpSnow: (Surface.Owner, ClosedRange<CGFloat>, CGFloat, CGFloat) -> Void = { _, _, _, _ in }
    /// Lifts whatever the weather has left lying on a stretch of an edge, as a whirlwind does
    /// that is passing over it: its foot is at the spot given, and it is going right (+1) or left (-1).
    var whirl: (Surface.Owner, ClosedRange<CGFloat>, CGPoint, CGFloat) -> Void = { _, _, _, _ in }
    /// Takes the snow off a stretch of an edge, as a snowball rolling over it does, and says
    /// how much there was.
    var gatherSnow: (Surface.Owner, ClosedRange<CGFloat>) -> CGFloat = { _, _ in 0 }
    /// A snowball of some size has crumbled at a spot, going at some velocity, on an edge or
    /// in the air: what it was made of flies out as loose snow. It leaves no mark.
    var scatterSnow: (CGFloat, CGPoint, CGVector, Bool) -> Void = { _, _, _, _ in }
    /// Shows a puff of snow at a spot.
    var puff: (CGPoint) -> Void = { _ in }
    /// Whether it is dark out, for what shows a light.
    var isDark = false
    /// Where a fire is burning on this screen, if one is: its edge, and where along the screen.
    var fire: (owner: Surface.Owner, x: CGFloat)?
    /// Called when something happens here that is worth remembering having seen.
    var onSighting: ((Sighting) -> Void)?

    /// Makes a note of something worth remembering having seen.
    func note(_ sighting: Sighting) {
        onSighting?(sighting)
    }
    /// How each edge that carries something is moving, and a load lying on it that says when
    /// it has been jerked too hard for anything to hold on.
    private struct Ridden {
        var motion: LedgeMotion
        var load = RestingLoad()
        var last: CFTimeInterval
    }
    private var ridden: [Surface.Owner: Ridden] = [:]

    init(size: CGSize) {
        self.size = size
        clock = LayerClock(layer: layer)
        layer.actions = CALayer.noImplicitAnimations
        layer.frame = CGRect(origin: .zero, size: size)
        // In front of the weather and of the sleigh.
        layer.zPosition = 3
        acts.append((tracks, 0, false))
    }

    // MARK: - Acts

    func add(_ act: SideAct) {
        guard !acts.contains(where: { $0.act === act }) else { return }
        acts.append((act, 0, false))
    }

    /// Takes an act off at once, and everything it had on the screen with it.
    func remove(_ act: SideAct) {
        guard let index = acts.firstIndex(where: { $0.act === act }) else { return }
        acts.remove(at: index).act.clear()
    }

    /// Sends an act off: it leaves in its own way and is let go when it has gone.
    func retire(_ act: SideAct) {
        guard let index = acts.firstIndex(where: { $0.act === act }), !acts[index].isLeaving else { return }
        acts[index].isLeaving = true
        act.retire()
        // One with nothing out has nothing to take off, and is gone already.
        acts.removeAll { $0.isLeaving && $0.act.isFinished }
    }

    /// Developer aid: animals choose the tops of windows while there are any, so that a trial
    /// with a test window has them where it can shake them.
    private(set) var debugKeepsToWindows = false

    /// Whether a place to stand is one a trial wants: any at all, in normal use.
    func debugLikes(_ perch: AnimalPerch) -> Bool {
        guard debugKeepsToWindows else { return true }
        if case .window = perch.owner { return true }
        return false
    }

    /// Developer aid: makes something happen now in whichever act knows the name.
    func debugTrigger(_ name: String) -> Bool {
        if name == "on-windows" {
            debugKeepsToWindows = true
            return true
        }
        if name == "firework" {
            fireworks.volley(1)
            return true
        }
        if name == "shooting-star" { return sky?.debugTrigger(name) ?? false }
        if name == "plane" { return throwPaperPlane(from: pointer ?? nearPointer) }
        if name == "plane-hard" { return throwPaperPlane(from: pointer ?? nearPointer, hard: true) }
        if name == "bubbles" { return blow(.bubble, from: pointer ?? nearPointer) }
        if name == "seeds" { return blow(.seed, from: pointer ?? nearPointer) }
        if let kind = SnowWork(rawValue: name) { return buildWithSnowballs(kind, near: pointer ?? nearPointer) }
        if name == "whirlwind" {
            if !sendWhirlwind(near: pointer ?? nearPointer) {
                Narrator.say("whirlwind: nowhere to run, or one is out already")
            }
            return true
        }
        return acts.contains { $0.act.debugTrigger(name) }
    }

    /// Developer aid: where the first animal, or whatever else is out, is on the screen.
    var debugSpot: CGPoint? {
        acts.lazy.compactMap(\.act.debugSpot).first
    }

    /// The places there are to stand on this screen: every stretch of an edge that can be seen,
    /// kept `margin` clear of its ends, and at least `width` long.
    func perches(atLeast width: CGFloat, margin: CGFloat) -> [AnimalPerch] {
        AnimalPerches.stretches(
            on: surfaces, atLeast: width, margin: margin, sides: 0...size.width,
            below: size.height - topInset - 40
        )
    }

    /// The stretch something standing `offset` along an edge has to move about on, in the same
    /// terms: how far from the left end of the edge. Nil if the spot has been covered or has gone.
    func stretch(on owner: Surface.Owner, at offset: CGFloat, margin: CGFloat) -> ClosedRange<CGFloat>? {
        guard let surface = surface(of: owner),
              let found = AnimalPerches.stretch(
                  at: surface.originX + offset, on: surface, margin: margin, sides: 0...size.width
              ) else { return nil }
        return (found.lowerBound - surface.originX)...(found.upperBound - surface.originX)
    }

    /// Where a spot `offset` along an edge is on the screen at this instant.
    func point(on owner: Surface.Owner, at offset: CGFloat) -> CGPoint? {
        origin(of: owner).map { CGPoint(x: $0.x + offset, y: $0.y) }
    }

    /// The layer's clock, which stops while the weather cannot be seen.
    var now: CFTimeInterval { clock.now }

    func resize(to newSize: CGSize) {
        size = newSize
        CALayer.withoutAnimation { layer.frame = CGRect(origin: .zero, size: newSize) }
    }

    func setPaused(_ paused: Bool) {
        clock.setPaused(paused)
        isPaused = paused
        for item in acts { item.act.setPaused(paused) }
    }

    // MARK: - The kite

    private var kite: KiteAct?

    /// Puts a kite on a string in the pointer's hand, or takes it away.
    func setKite(_ wanted: Bool) {
        if wanted, kite == nil {
            let act = KiteAct(show: self)
            add(act)
            kite = act
        } else if !wanted, let act = kite {
            retire(act)
            kite = nil
        }
    }

    // MARK: - Animals

    /// The animal that is out, and the act that plays it.
    private var cast: (animal: Animal, act: SideAct)?

    /// Brings out the animal that belongs to the weather, and sends off the one that does not.
    /// - Parameter animal: Nil for none.
    func setAnimal(_ animal: Animal?, intensity: Double) {
        if let cast, cast.animal != animal {
            retire(cast.act)
            self.cast = nil
        }
        guard let animal else { return }
        if let cast {
            (cast.act as? FrogAct)?.setIntensity(intensity)
            (cast.act as? ButterflyAct)?.setIntensity(intensity)
            return
        }
        let act: SideAct
        switch animal {
        case .frog: act = FrogAct(show: self, intensity: intensity)
        case .hedgehog: act = HedgehogAct(show: self)
        case .butterflies: act = ButterflyAct(show: self, intensity: intensity)
        case .owl: act = OwlAct(show: self)
        case .fox: act = FoxAct(show: self)
        }
        add(act)
        cast = (animal, act)
    }

    /// Where the fox has settled down, if it is out and has: its edge and where along the screen.
    var foxRest: (owner: Surface.Owner, x: CGFloat)? {
        (cast?.act as? FoxAct)?.restingPlace
    }

    // MARK: - Birds

    private var birds: BirdAct?
    private var birdsShelter = false

    /// Brings the small birds out, or sends them off.
    /// - Parameters:
    ///   - count: How many there are about; none sends them off.
    ///   - underCover: It is wet, and they stand only where a window keeps the rain off them.
    ///   - fluffed: It is cold, and they sit puffed up.
    func setBirds(_ count: Int, underCover: Bool, fluffed: Bool) {
        birdsShelter = count > 0 && underCover
        if count > 0 {
            if birds == nil {
                let act = BirdAct(show: self)
                add(act)
                birds = act
            }
            birds?.set(count: count, underCover: underCover, fluffed: fluffed)
        } else if let act = birds {
            retire(act)
            birds = nil
        }
    }

    // MARK: - The garden

    private var garden: GardenAct?

    /// - Parameter weather: What the weather of the moment is to a garden: rain brings it up
    ///   and frost kills it.
    func setGarden(_ wanted: Bool, weather: Garden.Weather) {
        if wanted {
            if garden == nil {
                let act = GardenAct(show: self)
                add(act)
                garden = act
            }
            garden?.set(weather: weather)
        } else if let act = garden {
            retire(act)
            garden = nil
        }
    }

    // MARK: - The sky's own calendar

    private var sky: SkyAct?

    /// Puts tonight's sky up, or takes it down.
    /// - Parameters:
    ///   - night: Nil when there is nothing to show.
    ///   - showsSky: The weather leaves some sky to be seen.
    ///   - snowLies: There is snow about for moonlight to fall on.
    func setSky(_ night: SkyNight?, showsSky: Bool, snowLies: Bool) {
        guard let night else {
            if let act = sky {
                retire(act)
                sky = nil
            }
            return
        }
        if sky == nil {
            let act = SkyAct(show: self)
            add(act)
            sky = act
        }
        sky?.set(night, showsSky: showsSky, snowLies: snowLies)
    }

    // MARK: - Heat

    private var campfire: CampfireAct?
    private var lamp: LampAct?
    private var warm: [HeatSource.Kind: HeatSource] = [:]

    /// What is warm on this screen just now, in scene coordinates.
    var heat: [HeatSource] {
        [warm[.campfire], warm[.lamp]].compactMap { $0 }
    }

    /// Told whenever what is warm on this screen changes: a fire lit or put out, the lamp moved.
    var onHeat: (([HeatSource]) -> Void)?

    /// Says where something warm now is, or that it has gone.
    func setHeat(_ kind: HeatSource.Kind, _ source: HeatSource?) {
        guard warm[kind] != source else { return }
        warm[kind] = source
        onHeat?(heat)
    }

    /// Lights the campfire on this screen, or puts it out.
    /// - Parameters:
    ///   - low: It is wet out, and a fire burns low.
    ///   - isDark: It is night, when its light shows most.
    func setCampfire(_ wanted: Bool, low: Bool, isDark: Bool) {
        if wanted {
            if campfire == nil {
                let act = CampfireAct(show: self)
                act.set(low: low, isDark: isDark)
                add(act)
                campfire = act
                // At once, if there is somewhere for it: nobody waits a second for a fire to light.
                if !isPaused { act.layNow() }
            } else {
                campfire?.set(low: low, isDark: isDark)
            }
        } else if let act = campfire {
            retire(act)
            campfire = nil
        }
    }

    /// The stretch of its edge the campfire takes up, if one is burning here.
    var campfireSpan: (owner: Surface.Owner, across: ClosedRange<CGFloat>)? {
        campfire?.span
    }

    /// Turns the warm lamp under the pointer on or off.
    func setLamp(_ wanted: Bool) {
        if wanted, lamp == nil {
            let act = LampAct(show: self)
            add(act)
            lamp = act
        } else if !wanted, let act = lamp {
            retire(act)
            lamp = nil
        }
    }

    // MARK: - Things thrown and blown

    /// What the paper planes, bubbles and seeds need to know of the weather.
    var toyWeather = ToyWeather()
    private var planes: PaperPlaneAct?
    private var bubbles: DriftToyAct?
    private var seeds: DriftToyAct?

    /// Throws a paper plane from a spot in scene coordinates, or from the middle of the screen.
    @discardableResult
    func throwPaperPlane(from point: CGPoint?, hard: Bool = false) -> Bool {
        let act: PaperPlaneAct
        if let planes {
            act = planes
            act.comeBack()
        } else {
            act = PaperPlaneAct(show: self)
            planes = act
        }
        add(act)
        return act.throwOne(from: point, hard: hard)
    }

    /// Blows a breath of soap bubbles, or a dandelion clock, from a spot in scene coordinates.
    @discardableResult
    func blow(_ kind: Drifters.Kind, from point: CGPoint?) -> Bool {
        let act: DriftToyAct
        if let made = kind == .bubble ? bubbles : seeds {
            act = made
            act.comeBack()
        } else {
            act = DriftToyAct(show: self, kind: kind)
            if kind == .bubble { bubbles = act } else { seeds = act }
        }
        add(act)
        return act.blow(from: point)
    }

    // MARK: - Things built of snowballs

    private var works: SnowWorkAct?

    /// Starts building a wall, an arch or a lantern of snowballs under a spot in scene
    /// coordinates, or anywhere there is room.
    @discardableResult
    func buildWithSnowballs(_ kind: SnowWork, near point: CGPoint?) -> Bool {
        let act: SnowWorkAct
        if let works {
            act = works
        } else {
            act = SnowWorkAct(show: self)
            works = act
        }
        add(act)
        return act.build(kind, near: point)
    }

    /// What is built of snowballs on this screen: each one's edge, the stretch of the screen
    /// it takes up, and what it is.
    var snowWorkSpans: [(owner: Surface.Owner, across: ClosedRange<CGFloat>, kind: SnowWork)] {
        works?.spans ?? []
    }

    // MARK: - Whirlwinds

    private var whirlwinds: WhirlwindAct?
    private var whirlKind = EffectKind.clear

    /// - Parameters:
    ///   - comeByThemselves: Whether one crosses now and then without being asked for.
    ///   - kind: The weather of the moment, which is what a whirlwind is made of.
    func setWhirlwinds(_ comeByThemselves: Bool, in kind: EffectKind) {
        whirlKind = kind
        if comeByThemselves, whirlwinds == nil { makeWhirlwinds() }
        whirlwinds?.set(kind: kind, comesByItself: comeByThemselves)
    }

    @discardableResult
    private func makeWhirlwinds() -> WhirlwindAct {
        let act = WhirlwindAct(show: self)
        act.set(kind: whirlKind, comesByItself: false)
        add(act)
        whirlwinds = act
        return act
    }

    /// Sends a whirlwind now, along whatever is below a spot in scene coordinates, or anywhere.
    /// - Returns: False if one is out already, or nothing on this screen is long enough for one.
    @discardableResult
    func sendWhirlwind(near point: CGPoint?) -> Bool {
        (whirlwinds ?? makeWhirlwinds()).send(near: point)
    }

    /// Where a whirlwind is at this instant, if one is out: its foot, and how strongly it spins.
    var whirlwindNow: (foot: CGPoint, strength: CGFloat)? {
        whirlwinds?.whereabouts
    }

    /// Whether anything here goes by where the undersides of the windows are.
    var needsEaves: Bool { birdsShelter }
    var hasBirds: Bool { birds != nil }

    /// Scatters crumbs on whatever is below a spot, in scene coordinates, to bring the birds.
    /// - Returns: False if there are no birds about, or nothing below the spot for crumbs to lie on.
    @discardableResult
    func scatterCrumbs(at point: CGPoint) -> Bool {
        birds?.scatterCrumbs(at: point) ?? false
    }

    // MARK: - Occasions

    /// Fireworks are always to hand, for the days that have them and for when they are asked for.
    private(set) lazy var fireworks: FireworksAct = {
        let act = FireworksAct(show: self)
        add(act)
        return act
    }()
    private var lanterns: LanternAct?
    private var balloons: BalloonAct?

    /// Puts on whatever the day's occasion calls for, and takes off what it no longer does.
    func setOccasion(_ programme: OccasionProgramme) {
        // Not made until there is first something to let off.
        if programme.fireworks != nil || acts.contains(where: { $0.act is FireworksAct }) {
            fireworks.setPace(programme.fireworks)
        }
        if programme.lanterns {
            if let lanterns {
                lanterns.setLit(programme.lanternsLit)
            } else {
                let act = LanternAct(show: self, lit: programme.lanternsLit)
                add(act)
                lanterns = act
            }
        } else if let act = lanterns {
            retire(act)
            lanterns = nil
        }
        if programme.balloons {
            if balloons == nil {
                let act = BalloonAct(show: self)
                add(act)
                balloons = act
            }
        } else if let act = balloons {
            retire(act)
            balloons = nil
        }
    }

    // MARK: - Things that fly past

    /// Not made until the first one is sent.
    private lazy var flyBys: FlyByAct = {
        let act = FlyByAct(show: self)
        add(act)
        return act
    }()
    private var hasFlyBys = false

    /// Sends something across the sky. Returns false if something is already crossing it.
    @discardableResult
    func fly(_ flyBy: FlyBy, isNight: Bool) -> Bool {
        hasFlyBys = true
        return flyBys.fly(flyBy, isNight: isNight)
    }

    /// What is in the sky no longer belongs there: the weather has changed. It fades.
    func endFlyBy() {
        if hasFlyBys { flyBys.retire() }
    }

    /// What is crossing the sky at the moment, if anything is.
    var flyingNow: FlyBy? {
        hasFlyBys ? flyBys.flying : nil
    }

    // MARK: - Games

    /// Where the games' best scores are kept.
    var scores = ScoreBook()
    private var games: [KnockGame.Kind: KnockGameAct] = [:]
    /// What else stands on the edges of this screen and is not to have a game set up on top of
    /// it: the snowmen and the penguins' igloo, each with its edge and the stretch of the screen
    /// it takes up.
    var obstacles: () -> [(owner: Surface.Owner, across: ClosedRange<CGFloat>)] = { [] }

    /// Sets up the games that are wanted, and clears away those that are not.
    func setGames(_ wanted: Set<KnockGame.Kind>) {
        for (kind, act) in games where !wanted.contains(kind) {
            retire(act)
            games[kind] = nil
        }
        for kind in KnockGame.Kind.allCases where wanted.contains(kind) && games[kind] == nil {
            let act = KnockGameAct(kind: kind, show: self)
            add(act)
            games[kind] = act
        }
    }

    /// A thrown snowball has come down at `point`, going at `velocity`.
    /// - Returns: Whether it knocked anything over.
    @discardableResult
    func strike(at point: CGPoint, velocity: CGVector) -> Bool {
        var struck = false
        for act in games.values where act.strike(at: point, velocity: velocity) { struck = true }
        if works?.strike(at: point, velocity: velocity) == true { struck = true }
        return struck
    }

    /// A snowball that is rolling along or flying through is at `point`.
    /// - Returns: The share of its speed it keeps: all of it if nothing was in its way.
    func meet(ball id: String, at point: CGPoint, radius: CGFloat, velocity: CGVector) -> CGFloat {
        games.values.reduce(CGFloat(1)) { $0 * $1.meet(ball: id, at: point, radius: radius, velocity: velocity) }
            * (works?.meet(ball: id, at: point, radius: radius, velocity: velocity) ?? 1)
    }

    /// The stretches of the screen the other games take up, and on which edges.
    func gameSpans(apartFrom act: KnockGameAct) -> [(owner: Surface.Owner, across: ClosedRange<CGFloat>)] {
        games.values.filter { $0 !== act }.compactMap(\.span) + obstacles() + (campfire?.span.map { [$0] } ?? [])
            + snowWorkSpans.map { ($0.owner, $0.across) }
    }

    /// What stands where a fire might be laid: the games, the snowmen, the igloo, and what
    /// has been built of snowballs.
    var standingThings: [(owner: Surface.Owner, across: ClosedRange<CGFloat>)] {
        games.values.compactMap(\.span) + obstacles() + snowWorkSpans.map { ($0.owner, $0.across) }
    }

    /// Developer aid: where the middle of a piece of a game is, the highest one standing if
    /// none is named.
    func debugGameSpot(_ kind: KnockGame.Kind, piece: Int?) -> CGPoint? {
        games[kind]?.spot(ofPiece: piece)
    }

    var debugGames: [String] {
        KnockGame.Kind.allCases.compactMap { games[$0]?.debugPlace }
    }

    // MARK: - Edges

    func surface(of owner: Surface.Owner) -> Surface? {
        surfaces.first { $0.owner == owner }
    }

    /// The layer that rides along with an edge, made when first asked for. Nil if there is no
    /// such edge on this screen.
    func anchor(for owner: Surface.Owner) -> CALayer? {
        if let anchor = anchors[owner] { return anchor }
        guard let surface = surface(of: owner) else { return nil }
        let anchor = CALayer()
        anchor.actions = CALayer.noImplicitAnimations
        anchor.anchorPoint = .zero
        anchor.bounds = .zero
        anchor.position = CGPoint(x: surface.originX, y: surface.y)
        layer.addSublayer(anchor)
        anchors[owner] = anchor
        return anchor
    }

    func surfacesDidChange(_ newSurfaces: [Surface], velocities newVelocities: [Surface.Owner: CGVector]) {
        surfaces = newSurfaces
        velocities = newVelocities
        CALayer.withoutAnimation {
            for (owner, anchor) in anchors {
                guard let surface = surface(of: owner) else {
                    // The window has closed or left the screen, and what stood on it goes with it.
                    anchor.removeFromSuperlayer()
                    anchors[owner] = nil
                    followed.remove(owner)
                    ridden[owner] = nil
                    for item in acts { item.act.forget(owner) }
                    continue
                }
                // One that is being dragged is already where the window is in this frame.
                if !followed.contains(owner) {
                    anchor.position = CGPoint(x: surface.originX, y: surface.y)
                }
            }
        }
        // Each reading of a moving window that carries something goes to work out how hard it
        // is being thrown about.
        let now = clock.now
        for (owner, velocity) in newVelocities where anchors[owner] != nil {
            var riding = ridden[owner] ?? Ridden(motion: LedgeMotion(at: CGFloat(now)), last: now)
            riding.motion.read(velocity, at: CGFloat(now))
            ridden[owner] = riding
        }
        for item in acts { item.act.surfacesDidChange() }
        // Footprints go with the snow they were in: where a window has been made narrower, or
        // another has come over it, there is none left for them to be in.
        if !tracks.isEmpty {
            tracks.keep { [unowned self] owner, offset in stretch(on: owner, at: offset, margin: 0) != nil }
        }
    }

    /// Where the left end of an edge is at this instant: where the window has been dragged to,
    /// if it is being dragged, and otherwise where it was last read to be.
    func origin(of owner: Surface.Owner) -> CGPoint? {
        if followed.contains(owner), let anchor = anchors[owner] { return anchor.position }
        return surface(of: owner).map { CGPoint(x: $0.originX, y: $0.y) }
    }

    /// A window is being dragged, and this is where the left end of its top edge is in this
    /// frame; nil once it has stopped.
    func follow(_ owner: Surface.Owner, to origin: CGPoint?) {
        guard let anchor = anchors[owner] else { return }
        CALayer.withoutAnimation {
            if let origin {
                followed.insert(owner)
                anchor.position = origin
            } else if followed.remove(owner) != nil, let surface = surface(of: owner) {
                anchor.position = CGPoint(x: surface.originX, y: surface.y)
            }
        }
    }

    // MARK: - Being woken

    /// How often it needs waking just now. Nothing while all it has to show looks after itself.
    var updatesPerSecond: Int {
        // An edge on the move is followed closely, so that a jerk is felt when it happens.
        acts.reduce(ridden.isEmpty ? 0 : 30) { max($0, $1.act.updatesPerSecond) }
    }

    /// Wakes each act that is due.
    func advance() {
        let now = clock.now
        for (owner, riding) in ridden {
            var riding = riding
            let dt = min(max(now - riding.last, 0), 0.25)
            riding.last = now
            let step = riding.load.advance(by: CGFloat(dt), to: CGFloat(now), on: &riding.motion)
            if riding.motion.isAtRest, riding.load.isAtRest {
                ridden[owner] = nil
            } else {
                ridden[owner] = riding
            }
            if !step.isQuiet {
                for item in acts { item.act.jolt(owner, by: step) }
            }
        }
        for index in acts.indices {
            let rate = acts[index].act.updatesPerSecond
            // A tick that comes a little early still counts.
            guard rate > 0, now >= acts[index].due - 0.4 / Double(rate) else { continue }
            acts[index].due = now + 1 / Double(rate)
            acts[index].act.advance(at: now)
        }
        // Those that were on their way out and have now gone are let go. Here, after they have
        // been woken, because one that has gone asks for no more waking.
        acts.removeAll { $0.isLeaving && $0.act.isFinished }
    }

    /// Takes everything away, as when the weather is switched off.
    func clear() {
        for item in acts { item.act.clear() }
        acts.removeAll { $0.isLeaving }
        CALayer.withoutAnimation {
            for anchor in anchors.values { anchor.removeFromSuperlayer() }
        }
        anchors.removeAll()
        followed.removeAll()
        ridden.removeAll()
    }

    /// Debugging and postcards: draws everything where it is at this instant.
    func debugDraw(in context: CGContext) {
        LayerPainter.draw(layer, in: context)
    }

    var debugSummary: String {
        acts.map(\.act.debugSummary).filter { !$0.isEmpty }.joined(separator: " ")
    }

    // MARK: - Footprints

    /// Marks in the snow where a penguin has walked.
    /// - Parameters:
    ///   - spots: Where the middle of each mark is, in scene coordinates.
    func addFootprints(on owner: Surface.Owner, at spots: [CGPoint], small: Bool) {
        guard !spots.isEmpty, let anchor = anchor(for: owner), let surface = surface(of: owner) else { return }
        // Inside the layer that rides the edge, so they are given by how far along it they are.
        let origin = CGPoint(x: surface.originX, y: surface.y)
        tracks.add(
            spots.map { CGPoint(x: $0.x - origin.x, y: $0.y - origin.y) },
            in: anchor, owner: owner, small: small, at: clock.now
        )
    }
}

/// The marks a penguin's feet leave in the snow. They fill in again after a little while.
@MainActor
final class Footprints: SideAct {
    private struct Mark {
        let layer: CALayer
        let owner: Surface.Owner
        let goes: CFTimeInterval
    }

    private var marks: [Mark] = []
    private let picture = Artwork.footprint()
    /// Seconds a mark lasts, and the most there are at once.
    private static let lifetime: CFTimeInterval = 18
    private static let limit = 220

    var isEmpty: Bool { marks.isEmpty }
    var count: Int { marks.count }
    /// They fade by themselves, and need only be taken away afterwards.
    var updatesPerSecond: Int { marks.isEmpty ? 0 : 1 }
    var debugSummary: String { marks.isEmpty ? "" : "tracks=\(marks.count)" }

    func advance(at now: CFTimeInterval) { sweep(at: now) }
    func clear() { removeAll() }

    func add(_ spots: [CGPoint], in anchor: CALayer, owner: Surface.Owner, small: Bool, at now: CFTimeInterval) {
        let size = Artwork.footprintSize
        let scale: CGFloat = small ? 0.62 : 1
        CALayer.withoutAnimation {
            for (index, spot) in spots.enumerated() {
                let mark = CALayer()
                mark.actions = CALayer.noImplicitAnimations
                mark.contents = picture
                mark.bounds = CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale)
                // One foot a little nearer than the other.
                mark.position = CGPoint(x: spot.x, y: spot.y + (index % 2 == 0 ? -0.4 : 0.5) * scale)
                // Gone once it has faded, until it is swept away.
                mark.opacity = 0
                let fade = CAKeyframeAnimation(keyPath: "opacity")
                fade.values = [0, 1, 1, 0]
                fade.keyTimes = [0, 0.03, 0.55, 1]
                fade.duration = Self.lifetime
                fade.beginTime = now
                mark.add(fade, forKey: "fade")
                anchor.addSublayer(mark)
                marks.append(Mark(layer: mark, owner: owner, goes: now + Self.lifetime))
            }
            while marks.count > Self.limit {
                marks.removeFirst().layer.removeFromSuperlayer()
            }
        }
    }

    /// Takes away the marks that have filled in.
    func sweep(at now: CFTimeInterval) {
        guard let first = marks.first, first.goes <= now else { return }
        CALayer.withoutAnimation {
            for mark in marks where mark.goes <= now { mark.layer.removeFromSuperlayer() }
        }
        marks.removeAll { $0.goes <= now }
    }

    /// The edge they were on has gone, and its layer with it.
    func forget(_ owner: Surface.Owner) {
        marks.removeAll { $0.owner == owner }
    }

    /// Takes away the marks that are no longer anywhere: `isThere` says whether an edge can
    /// still be seen that far along it.
    func keep(where isThere: (Surface.Owner, CGFloat) -> Bool) {
        var lost = false
        CALayer.withoutAnimation {
            for mark in marks where !isThere(mark.owner, mark.layer.position.x) {
                mark.layer.removeFromSuperlayer()
                lost = true
            }
        }
        if lost { marks.removeAll { $0.layer.superlayer == nil } }
    }

    func removeAll() {
        CALayer.withoutAnimation {
            for mark in marks { mark.layer.removeFromSuperlayer() }
        }
        marks.removeAll()
    }
}
