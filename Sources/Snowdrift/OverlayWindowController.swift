import AppKit
import QuartzCore
import SnowCore

/// A window that can never take focus or be dragged by the system onto another screen.
private final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

/// Owns the transparent, click-through window that covers one screen, and the weather drawn in it.
@MainActor
final class OverlayWindowController {
    let geometry: ScreenGeometry
    /// Called when this overlay starts or stops running.
    var onRenderingChange: (() -> Void)?
    /// True while the weather is moving: the plan says run, and the overlay can be seen.
    private(set) var isRendering = false

    private let screen: NSScreen
    private let window: OverlayWindow
    private let view: NSView
    private let host = CALayer()
    /// Where the Dock is on this screen, as far as that can be worked out.
    private var dock: DockGeometry?
    private var ploughsAutomatically = true
    private var sleigh: CALayer?
    private var sleighTimer: Timer?
    private var effect: EffectEngine
    private var kind: EffectKind
    private var plan = RunPlan(pauseReason: .switchedOff)
    private var userIntensity = 1.0
    private var particleLimit = 700
    private var lastWindows: [WindowInfo] = []
    private var isOrderedIn = false
    private var skyIsEmpty = true
    private var occlusionObserver: NSObjectProtocol?
    /// Wakes the effect a few times a second. The motion in between is animated by the system.
    private var timer: Timer?
    private var updateRate = 0
    private var updates = 0
    private var rainbow: CALayer?
    private var rainbowTimer: Timer?

    /// macOS reports whether any part of a window can be seen. That report is how the overlay knows
    /// it is behind a full-screen app, on a locked screen, or on a sleeping display. It is trusted only
    /// after it has said "visible" once, so a system that never reports visibility cannot stop the weather.
    private var hasBeenSeen = false
    /// Testing aid: keep running even when the overlay cannot be seen.
    private let ignoresVisibility: Bool

    private static let rainbowDuration: TimeInterval = 18
    private static let sleighDuration: TimeInterval = 13

    init(screen: NSScreen, kind: EffectKind, hidesFromScreenCapture: Bool, ignoresVisibility: Bool = false) {
        self.ignoresVisibility = ignoresVisibility
        self.kind = kind
        self.screen = screen
        geometry = ScreenGeometry(screen: screen)
        let size = screen.frame.size
        effect = EffectFactory.make(kind, size: size)

        window = OverlayWindow(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.setFrame(screen.frame, display: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.animationBehavior = .none
        window.isExcludedFromWindowsMenu = true
        window.hidesOnDeactivate = false

        // Every click, scroll and drag goes straight through to whatever is underneath.
        window.ignoresMouseEvents = true

        // Just above the Dock, so the weather can cover windows and the Dock, but below the
        // menu bar and pop-up menus, which stay clear.
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)

        // On every Space; hidden while Mission Control is showing; never in the window cycle.
        // Leaving out .fullScreenAuxiliary keeps it off full-screen apps.
        window.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]

        window.sharingType = hidesFromScreenCapture ? .none : .readOnly

        // A plain view whose only content is the weather's layers. Nothing is drawn behind them,
        // so everything else stays see-through.
        view = NSView(frame: NSRect(origin: .zero, size: size))
        view.autoresizingMask = [.width, .height]
        host.isOpaque = false
        host.actions = CALayer.noImplicitAnimations
        view.layer = host
        view.wantsLayer = true
        window.contentView = view

        dock = Self.findDock(on: screen, geometry: geometry)
        installEffect()

        occlusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateRendering() }
        }
    }

    var debugSummary: String {
        let seen = window.occlusionState.contains(.visible)
        let dockNote = dock.map {
            "dock=\(Int($0.surface.lowerBound))...\(Int($0.surface.upperBound)) clear=\(Int($0.keepClear.lowerBound))...\(Int($0.keepClear.upperBound))"
        } ?? "dock=none"
        return "\(kind.rawValue): \(effect.debugSummary) running=\(isRendering) seen=\(seen) trusted=\(hasBeenSeen) "
            + "updates=\(updates) at \(updateRate)/s \(dockNote)"
    }

    var debugDeviation: CGFloat { effect.debugDeviation }

    // MARK: - Weather

    /// Sets which weather this screen shows and how much of it.
    func setWeather(kind newKind: EffectKind, intensity: Double, wind: Double) {
        userIntensity = intensity
        if newKind != kind {
            kind = newKind
            effect.layer.removeFromSuperlayer()
            effect = EffectFactory.make(newKind, size: view.bounds.size)
            installEffect()
            skyIsEmpty = true
            if plan.isRunning, isOrderedIn {
                effect.prewarm()
                skyIsEmpty = false
            }
            if timer != nil { startTimer() }
        }
        // Setting these does real work in the effect, so only when they have changed.
        if effect.wind != wind { effect.wind = wind }
        let combined = plan.intensity * intensity
        if effect.intensity != combined { effect.intensity = combined }
    }

    /// Puts a newly made effect into the window and tells it what it needs to know.
    private func installEffect() {
        effect.contentsScale = window.backingScaleFactor
        effect.particleLimit = particleLimit
        effect.framesPerSecond = plan.framesPerSecond
        effect.intensity = plan.intensity * userIntensity
        (effect as? WinterExtras)?.ploughsAutomatically = ploughsAutomatically
        // Nothing moves unless the overlay is running.
        effect.setPaused(!isRendering)
        host.addSublayer(effect.layer)
        pushWindows()
    }

    func setParticleLimit(_ limit: Int) {
        particleLimit = limit
        effect.particleLimit = limit
    }

    // MARK: - The Dock

    private static func findDock(on screen: NSScreen, geometry: ScreenGeometry) -> DockGeometry? {
        DockReader.describe(on: screen).flatMap { DockEstimator.geometry(for: $0, screen: geometry.displayFrame) }
    }

    var hasDock: Bool { dock != nil }

    /// Looks again at where the Dock is. It grows and shrinks as apps open and close.
    func refreshDock() {
        let found = Self.findDock(on: screen, geometry: geometry)
        guard found != dock else { return }
        dock = found
        pushWindows()
    }

    // MARK: - Winter extras

    func setPloughsAutomatically(_ automatic: Bool) {
        ploughsAutomatically = automatic
        (effect as? WinterExtras)?.ploughsAutomatically = automatic
    }

    @discardableResult
    func sendSnowplough() -> Bool {
        guard isRendering else { return false }
        return (effect as? WinterExtras)?.sendSnowplough() ?? false
    }

    /// Throws a snowball at a spot on this screen.
    /// - Parameter point: The spot in AppKit screen coordinates, as a mouse position is reported.
    /// - Returns: Whether the spot is on this screen and a snowball was thrown.
    @discardableResult
    func throwSnowball(atScreenPoint point: CGPoint) -> Bool {
        guard isRendering, geometry.frame.contains(point), let winter = effect as? WinterExtras else { return false }
        winter.throwSnowball(at: CGPoint(x: point.x - geometry.frame.minX, y: point.y - geometry.frame.minY))
        return true
    }

    /// Sends a sleigh across the sky. Returns false if it is not snowing here or one is already passing.
    @discardableResult
    func flySleigh() -> Bool {
        guard isRendering, kind == .snow, sleigh == nil, let image = Artwork.sleigh() else { return false }
        let size = Artwork.sleighSize
        let bounds = view.bounds
        let flyingRight = Bool.random()

        let picture = CALayer()
        picture.actions = CALayer.noImplicitAnimations
        picture.contents = image
        picture.bounds = CGRect(origin: .zero, size: size)
        // The picture faces right; flying left it is mirrored.
        if !flyingRight { picture.setAffineTransform(CGAffineTransform(scaleX: -1, y: 1)) }

        // A long, shallow arc across the upper part of the screen, from beyond one side to beyond the other.
        let startX = flyingRight ? -size.width : bounds.width + size.width
        let endX = flyingRight ? bounds.width + size.width : -size.width
        let start = CGPoint(x: startX, y: bounds.height * .random(in: 0.56...0.70))
        let end = CGPoint(x: endX, y: bounds.height * .random(in: 0.62...0.80))
        let path = CGMutablePath()
        path.move(to: start)
        path.addQuadCurve(to: end, control: CGPoint(x: bounds.midX, y: bounds.height * 0.98))
        picture.position = end
        // In front of the weather.
        host.addSublayer(picture)

        let fly = CAKeyframeAnimation(keyPath: "position")
        fly.path = path
        fly.calculationMode = .paced
        fly.duration = Self.sleighDuration
        picture.add(fly, forKey: "fly")

        let bob = CABasicAnimation(keyPath: "transform.translation.y")
        bob.fromValue = -3
        bob.toValue = 3
        bob.duration = 0.7
        bob.autoreverses = true
        bob.repeatCount = .infinity
        bob.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        picture.add(bob, forKey: "bob")
        sleigh = picture

        let timer = Timer(timeInterval: Self.sleighDuration + 0.2, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.sleigh?.removeFromSuperlayer()
                self?.sleigh = nil
                self?.sleighTimer = nil
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        sleighTimer = timer
        return true
    }

    /// Shows a rainbow for a little while, as the rain stops.
    func showRainbow() {
        guard isOrderedIn else { return }
        rainbow?.removeFromSuperlayer()
        rainbowTimer?.invalidate()

        let arc = CALayer()
        arc.actions = CALayer.noImplicitAnimations
        arc.contents = Artwork.rainbow()
        let width = view.bounds.width * 0.86
        arc.frame = CGRect(x: (view.bounds.width - width) / 2, y: 0, width: width, height: width / 2)
        arc.opacity = 0
        // Behind the weather, so whatever falls next passes in front of it.
        host.insertSublayer(arc, at: 0)

        let appear = CAKeyframeAnimation(keyPath: "opacity")
        appear.values = [0, 0.8, 0.8, 0]
        appear.keyTimes = [0, 0.17, 0.68, 1]
        appear.duration = Self.rainbowDuration
        arc.add(appear, forKey: "rainbow")
        rainbow = arc

        let timer = Timer(timeInterval: Self.rainbowDuration + 0.2, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.rainbow?.removeFromSuperlayer()
                self.rainbow = nil
                self.rainbowTimer = nil
                // If the weather was switched off meanwhile, the overlay can now go.
                self.apply(self.plan)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        rainbowTimer = timer
    }

    // MARK: - Run state

    /// Puts the plan into effect on this screen: show or hide the overlay, set its pace and density.
    func apply(_ newPlan: RunPlan) {
        plan = newPlan
        effect.framesPerSecond = newPlan.framesPerSecond
        let combined = newPlan.intensity * userIntensity
        if effect.intensity != combined { effect.intensity = combined }

        if newPlan.hidesOverlay {
            // A rainbow is allowed to finish before the overlay leaves the screen.
            if isOrderedIn, rainbow == nil {
                window.orderOut(nil)
                isOrderedIn = false
            }
            // Switching off clears the sky, so switching back on starts fresh.
            if newPlan.pauseReason == .switchedOff, !skyIsEmpty {
                effect.reset()
                skyIsEmpty = true
            }
        } else {
            if newPlan.isRunning, skyIsEmpty {
                effect.prewarm()
                skyIsEmpty = false
            }
            if !isOrderedIn {
                window.orderFrontRegardless()
                isOrderedIn = true
            }
        }
        updateRendering()
        if timer != nil, updateRate != desiredUpdateRate { startTimer() }
    }

    private var desiredUpdateRate: Int {
        max(1, min(plan.updatesPerSecond, effect.updatesPerSecond))
    }

    private func updateRendering() {
        let seen = window.occlusionState.contains(.visible)
        if seen { hasBeenSeen = true }
        let hidden = hasBeenSeen && !seen && !ignoresVisibility

        let shouldRender = plan.isRunning && isOrderedIn && !hidden
        guard shouldRender != isRendering else { return }
        isRendering = shouldRender

        // Pausing freezes everything where it is; resuming carries on from the same instant.
        effect.setPaused(!shouldRender)
        if shouldRender {
            startTimer()
        } else {
            timer?.invalidate()
            timer = nil
        }
        onRenderingChange?()
    }

    private func startTimer() {
        timer?.invalidate()
        updateRate = desiredUpdateRate
        let interval = 1.0 / Double(updateRate)
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.updates += 1
                self.effect.advance()
            }
        }
        timer.tolerance = interval * 0.1
        // .common keeps the weather going while a menu is open or a window is being dragged.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func close() {
        if let occlusionObserver {
            NotificationCenter.default.removeObserver(occlusionObserver)
            self.occlusionObserver = nil
        }
        onRenderingChange = nil
        timer?.invalidate()
        timer = nil
        rainbowTimer?.invalidate()
        rainbowTimer = nil
        sleighTimer?.invalidate()
        sleighTimer = nil
        window.orderOut(nil)
        window.close()
    }

    func setHidesFromScreenCapture(_ hides: Bool) {
        window.sharingType = hides ? .none : .readOnly
    }

    // MARK: - Windows

    /// Recomputes this screen's surfaces from the tracked windows and hands them to the effect.
    ///
    /// - Parameter velocities: Window speeds in global display coordinates (y down), points per second.
    func windowsDidChange(_ windows: [WindowInfo], velocities: [WindowID: CGVector]) {
        lastWindows = windows
        pushWindows(velocities: velocities)
    }

    private func pushWindows(velocities: [WindowID: CGVector] = [:]) {
        let options = SurfaceOptions(topInset: geometry.topInset, dock: dock)
        let surfaces = SurfaceComputer
            .surfaces(for: lastWindows, screen: geometry.displayFrame, options: options)
            .map { $0.inScene(of: geometry.displayFrame) }

        var sceneVelocities: [Surface.Owner: CGVector] = [:]
        for (id, velocity) in velocities {
            // Scene y points up, display y points down.
            sceneVelocities[.window(id)] = CGVector(dx: velocity.dx, dy: -velocity.dy)
        }
        effect.surfacesDidChange(surfaces, velocities: sceneVelocities)
    }

    // MARK: - Debugging

    /// Debugging only: draws the overlay's layers, where they are at this instant, into an image.
    /// It draws this app's own weather and nothing else; nothing is captured from the screen.
    func renderSnapshot() -> CGImage? {
        let scale = window.backingScaleFactor
        let width = Int(view.bounds.width * scale)
        let height = Int(view.bounds.height * scale)
        guard width > 0, height > 0, let context = CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        context.scaleBy(x: scale, y: scale)
        CATransaction.flush()
        if let rainbow, let image = Artwork.rainbow() {
            context.setAlpha(CGFloat((rainbow.presentation() ?? rainbow).opacity))
            context.draw(image, in: rainbow.frame)
            context.setAlpha(1)
        }
        effect.debugDraw(in: context)
        if let sleigh, let image = Artwork.sleigh() {
            let shown = sleigh.presentation() ?? sleigh
            let size = Artwork.sleighSize
            context.saveGState()
            context.translateBy(x: shown.position.x, y: shown.position.y)
            if sleigh.affineTransform().a < 0 { context.scaleBy(x: -1, y: 1) }
            context.draw(image, in: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height))
            context.restoreGState()
        }
        return context.makeImage()
    }
}
