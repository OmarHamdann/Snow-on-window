import AppKit
import SnowCore

/// The garden that comes up along the tops of the windows and the Dock after rain.
///
/// What grows where, and when, is `Garden`'s business. This puts a small picture on the screen
/// for each plant that is up, on the layer that rides along with its edge, and changes it when
/// the plant has grown a stage. Between those changes there is nothing to do: a plant that is
/// standing costs nothing.
@MainActor
final class GardenAct: SideAct {
    private unowned let show: Sideshow
    private var garden = Garden()
    private var weather = Garden.Weather.mild
    /// The picture of each plant that is up, by its place in its edge's bed.
    private var layers: [Surface.Owner: [Int: CALayer]] = [:]
    /// Those the frost has taken, until they have finished shrivelling.
    private var withering: [(layer: CALayer, goes: CFTimeInterval)] = []
    private var pictures: [Int: CGImage] = [:]
    private var last: CFTimeInterval
    private var generator = SystemRandomNumberGenerator()

    /// No more plants than this on one screen.
    private static let limit = 150
    /// An edge shorter than this is not worth planting.
    private static let leastEdge: CGFloat = 50

    init(show: Sideshow) {
        self.show = show
        last = show.now
    }

    /// Nothing while nothing can change: a garden that has grown, or dried out, or died, is left alone.
    var updatesPerSecond: Int {
        garden.isAtRest(in: weather) && withering.isEmpty ? 0 : 1
    }

    var isFinished: Bool { true }

    var debugSummary: String {
        guard garden.count > 0 else { return "" }
        return "garden=\(garden.upCount)/\(garden.count) full=\(garden.fullCount) wet=\(Int((garden.wetness * 100).rounded())) "
    }

    /// The weather has changed, and with it what the garden makes of it.
    func set(weather new: Garden.Weather) {
        guard new != weather else { return }
        // It may have been left alone for a long while, and none of that time counts.
        last = show.now
        weather = new
    }

    func advance(at now: CFTimeInterval) {
        let dt = min(max(now - last, 0), 3)
        last = now
        sweepWithered(at: now)
        layBeds()
        apply(garden.advance(by: dt, in: weather), at: now)
    }

    func surfacesDidChange() {
        layBeds()
        showOrHide()
    }

    func forget(_ owner: Surface.Owner) {
        garden.forget(owner)
        // The layer that rode with the edge has gone already, and these with it.
        layers[owner] = nil
    }

    func jolt(_ owner: Surface.Owner, by step: RestingLoad.Step) {
        let knocked = garden.shake(owner, force: max(step.slipSpeed, step.separation))
        guard !knocked.isEmpty else { return }
        Narrator.say("garden: shaken, slip \(Int(step.slipSpeed)) drop \(Int(step.separation)), \(knocked.count) knocked back")
        apply(knocked, at: show.now)
    }

    func clear() {
        CALayer.withoutAnimation {
            for byIndex in layers.values {
                for layer in byIndex.values { layer.removeFromSuperlayer() }
            }
            for item in withering { item.layer.removeFromSuperlayer() }
        }
        layers = [:]
        withering = []
        garden.clear()
    }

    func debugTrigger(_ name: String) -> Bool {
        switch name {
        case "garden":
            // Half a minute of rain, all at once.
            layBeds(whatever: true)
            for _ in 0..<30 { apply(garden.advance(by: 1, in: .wet), at: show.now) }
            return true
        case "garden-frost":
            for _ in 0..<12 { apply(garden.advance(by: 1, in: .cold), at: show.now) }
            return true
        default:
            return false
        }
    }

    // MARK: - Beds

    /// Plants every edge that has no bed yet, and the new part of one that has grown, once
    /// there is rain to bring anything up.
    private func layBeds(whatever: Bool = false) {
        guard whatever || weather == .wet || garden.wetness > 0 else { return }
        for surface in show.surfaces where surface.width >= Self.leastEdge {
            if case .ground = surface.owner { continue }
            let before = garden.beds[surface.owner]?.count ?? 0
            garden.lay(on: surface.owner, width: surface.width, room: Self.limit - garden.count, using: &generator)
            let after = garden.beds[surface.owner]?.count ?? 0
            guard after < before, var byIndex = layers[surface.owner] else { continue }
            // The edge has grown shorter, and what stood beyond its end has gone.
            CALayer.withoutAnimation {
                for (index, layer) in byIndex where index >= after {
                    layer.removeFromSuperlayer()
                    byIndex[index] = nil
                }
            }
            layers[surface.owner] = byIndex
        }
    }

    /// Whether a spot along an edge is where a plant can be seen standing: on a part of the
    /// edge that nothing covers, and not right under the menu bar.
    private func isShown(_ offset: CGFloat, on surface: Surface) -> Bool {
        guard surface.y <= show.size.height - show.topInset - 16 else { return false }
        let x = surface.originX + offset
        return surface.exposed.contains { x >= $0.lowerBound + 4 && x <= $0.upperBound - 4 }
    }

    /// Hides what a window has come in front of, and shows what is in the open again.
    private func showOrHide() {
        guard !layers.isEmpty else { return }
        CALayer.withoutAnimation {
            for (owner, byIndex) in layers {
                guard let plants = garden.beds[owner], let surface = show.surface(of: owner) else { continue }
                for (index, layer) in byIndex where index < plants.count {
                    let hidden = !isShown(plants[index].offset, on: surface)
                    if layer.isHidden != hidden { layer.isHidden = hidden }
                }
            }
        }
    }

    // MARK: - Pictures

    private func picture(of plant: Garden.Plant, stage: Int) -> CGImage? {
        // A shoot looks the same whatever it will be, but for the colour of a mushroom's cap.
        let variety = stage <= 1 && plant.kind != .mushroom ? 0 : plant.variety
        let key = plant.kind.rawValue * 100 + variety * 10 + stage
        if let image = pictures[key] { return image }
        let image = Artwork.plant(plant.kind, variety: variety, stage: stage)
        pictures[key] = image
        return image
    }

    private func apply(_ changes: [Garden.Change], at now: CFTimeInterval) {
        for change in changes {
            guard let plant = garden.beds[change.owner]?[change.index] else { continue }
            if change.to == 0 {
                wither(change.owner, change.index, at: now)
            } else {
                grow(plant, change, at: now)
            }
        }
    }

    /// Puts up the picture of the stage a plant has come to, growing out of the one before.
    private func grow(_ plant: Garden.Plant, _ change: Garden.Change, at now: CFTimeInterval) {
        guard let anchor = show.anchor(for: change.owner), let surface = show.surface(of: change.owner) else { return }
        let size = Artwork.plantSize(plant.kind, stage: change.to)
        let layer: CALayer
        if let standing = layers[change.owner]?[change.index] {
            layer = standing
        } else {
            layer = CALayer()
            layer.actions = CALayer.noImplicitAnimations
            layer.anchorPoint = CGPoint(x: 0.5, y: 0)
            // Behind whatever animal comes to stand in it.
            layer.zPosition = -6
            CALayer.withoutAnimation {
                layer.position = CGPoint(x: plant.offset, y: -0.6)
                layer.isHidden = !isShown(plant.offset, on: surface)
                anchor.addSublayer(layer)
            }
            layers[change.owner, default: [:]][change.index] = layer
        }
        CALayer.withoutAnimation {
            layer.contents = picture(of: plant, stage: change.to)
            layer.bounds = CGRect(origin: .zero, size: size)
        }
        let begins = layer.convertTime(CACurrentMediaTime(), from: nil)
        let slow = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 20)
        if change.to > change.from {
            // It comes up out of what it was: from nothing, or from the height it had.
            let was = change.from == 0 ? 0.1 : Artwork.plantSize(plant.kind, stage: change.from).height / size.height
            let rise = CABasicAnimation(keyPath: "transform.scale")
            rise.fromValue = min(was, 0.9)
            rise.toValue = 1
            rise.duration = change.from == 0 ? 1.2 : 1.8
            rise.beginTime = begins
            rise.timingFunction = CAMediaTimingFunction(name: .easeOut)
            rise.preferredFrameRateRange = slow
            layer.add(rise, forKey: "grow")
        } else {
            // Knocked flat: what is left springs up from the ground it was pressed into.
            let spring = CAKeyframeAnimation(keyPath: "transform.scale.y")
            spring.values = [0.2, 1.25, 1]
            spring.keyTimes = [0, 0.6, 1]
            spring.duration = 0.45
            spring.beginTime = begins
            spring.preferredFrameRateRange = slow
            layer.add(spring, forKey: "grow")
        }
    }

    /// The frost has it: it shrivels where it stands, and is gone.
    private func wither(_ owner: Surface.Owner, _ index: Int, at now: CFTimeInterval) {
        guard let layer = layers[owner]?[index] else { return }
        layers[owner]?[index] = nil
        let begins = layer.convertTime(CACurrentMediaTime(), from: nil)
        let lasts: CFTimeInterval = 2.4
        let sink = CABasicAnimation(keyPath: "transform.scale.y")
        sink.fromValue = 1
        sink.toValue = 0.25
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [1, 0.75, 0]
        fade.keyTimes = [0, 0.5, 1]
        let both = CAAnimationGroup()
        both.animations = [sink, fade]
        both.duration = lasts
        both.beginTime = begins
        both.timingFunction = CAMediaTimingFunction(name: .easeIn)
        both.fillMode = .forwards
        both.isRemovedOnCompletion = false
        both.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 20)
        layer.add(both, forKey: "wither")
        withering.append((layer, now + lasts + 0.1))
    }

    private func sweepWithered(at now: CFTimeInterval) {
        guard withering.contains(where: { $0.goes <= now }) else { return }
        CALayer.withoutAnimation {
            for item in withering where item.goes <= now { item.layer.removeFromSuperlayer() }
        }
        withering.removeAll { $0.goes <= now }
    }
}
