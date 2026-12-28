import AppKit
import Combine
import SceneKit
import ShortcutCore

/// Shows the introduction over the desktop of the user, below the menu bar, and gives it the time and the keys.
@MainActor
final class IntroductionCoordinator: NSObject {
    /// Above the Dock. The menu bar stays in sight: the introduction ends in it.
    private static let level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue - 1)

    private(set) var window: FloatingCapsulePanel?
    private var introduction: Introduction?
    private var link: CADisplayLink?
    private var lastFrame: CFTimeInterval?
    private var music: IntroductionMusic?
    private var watch: Task<Void, Never>?
    private var observers: Set<AnyCancellable> = []
    /// The checks have their own.
    var makeMusic: () -> IntroductionMusic = { IntroductionMusic() }
    var player = NowPlayingCenter.Player.mac
    var keyboard: (Bool) -> MacKeyboard = { .current(isEuropean: $0) }
    /// Told the time of every picture.
    var onFrame: ((CFTimeInterval) -> Void)?
    /// The screen is not the same anymore: things would be in the wrong place.
    var onScreenChange: () -> Void = {}

    var isOpen: Bool { introduction != nil }

    func show(_ introduction: Introduction, on screen: NSScreen) {
        guard window == nil else { return }
        self.introduction = introduction
        let window = FloatingCapsulePanel(contentRect: screen.frame)
        window.level = Self.level
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.acceptsMouseMovedEvents = true
        window.setFrame(screen.frame, display: false)
        let content = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
        content.wantsLayer = true
        let backdrop = Self.backdrop(content.bounds)
        let desk = Self.deskView(introduction.desk, content.bounds)
        let words = FloatingCapsuleHostingView(rootView: IntroductionView(introduction: introduction))
        words.sizingOptions = []
        words.frame = content.bounds
        for view in [backdrop, desk, words] {
            view.autoresizingMask = [.width, .height]
            content.addSubview(view)
        }
        window.contentView = content
        let music = makeMusic()
        self.music = music
        music.follow(introduction)
        giveWay(introduction)
        watchTheRoom()
        listen(to: window, introduction)
        send(introduction, from: words, in: content)
        self.window = window
        NSApplication.shared.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)

        // The desktop becomes the desk.
        backdrop.alphaValue = 0
        NSAnimationContext.runAnimationGroup {
            $0.duration = 0.9
            backdrop.animator().alphaValue = 1
        }
        // The first picture of each thing takes longer than the others: the time starts after them.
        let rehearsal = IntroductionRehearsal.view(for: introduction)
        Task { [weak self] in
            async let isLoaded: Void = music.load()
            // The desktop starts to change before.
            try? await Task.sleep(for: .seconds(0.05))
            content.addSubview(rehearsal, positioned: .below, relativeTo: backdrop)
            await desk.prepare([introduction.desk.scene])
            try? await Task.sleep(for: .seconds(0.05))
            rehearsal.removeFromSuperview()
            await isLoaded
            self?.begin(introduction, in: content)
        }
    }

    private func begin(_ introduction: Introduction, in content: NSView) {
        guard self.introduction === introduction else { return }
        music?.start()
        introduction.begin()
        let link = content.displayLink(target: self, selector: #selector(drawFrame(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func drawFrame(_ link: CADisplayLink) {
        introduction?.step(by: link.timestamp - (lastFrame ?? link.timestamp))
        lastFrame = link.timestamp
        onFrame?(link.timestamp)
    }

    /// The music does not play for an empty room: it stops when nobody touches the Mac for a while, and when the pictures
    /// stop because the screen is locked, asleep, or covered.
    private func watchTheRoom() {
        watch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(0.5))
                guard let self else { return }
                guard let lastFrame, let anything = CGEventType(rawValue: ~0) else { continue }
                let isAlone = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anything) > 90
                music?.isWatched = !isAlone && CACurrentMediaTime() - lastFrame < 0.5
            }
        }
    }

    /// The music is not heard over the voice that reads the screen, nor over what the user is listening to.
    private func giveWay(_ introduction: Introduction) {
        if NSWorkspace.shared.isVoiceOverEnabled { introduction.hasMusic = false }
        Task { [weak introduction, player] in
            if let answer = await player.read(), let item = try? NowPlaying.read(answer), item.isPlaying { introduction?.hasMusic = false }
        }
    }

    private func listen(to window: FloatingCapsulePanel, _ introduction: Introduction) {
        window.onKeyDown = { [weak introduction] in introduction?.keyDown($0) == true }
        window.onModifiersChange = { [weak introduction] in introduction?.hold($0) }
        window.onResignKey = { [weak introduction] in introduction?.loseKeyboard() }
        window.onOther = { [weak introduction, weak window] event in
            guard let introduction, let window else { return }
            if event.type == .keyUp { introduction.keyUp(event) }
            if event.type == .flagsChanged, event.keyCode == MacKeyboard.capsLock { introduction.capsLock() }
            if event.type == .mouseMoved {
                let point = event.locationInWindow, size = window.frame.size
                introduction.desk.pointer = SIMD2(point.x / size.width, point.y / size.height) * 2 - 1
            }
        }
        introduction.onTurn = { [weak window] in window?.focusTextField() }
        // Who goes to another app finds it in front, and the introduction behind it.
        let center = NotificationCenter.default
        observers = [
            center.publisher(for: NSApplication.didResignActiveNotification).sink { [weak self, weak window] _ in
                window?.level = .normal
                self?.music?.isInFront = false
            },
            center.publisher(for: NSApplication.didBecomeActiveNotification).sink { [weak self] _ in self?.raise() },
            center.publisher(for: NSApplication.didChangeScreenParametersNotification).sink { [weak self, screen = window.frame] _ in
                if !NSScreen.screens.contains(where: { $0.frame == screen }) { self?.onScreenChange() }
            },
            // The menu bar stays in sight, and with it the menu of the languages.
            DistributedNotificationCenter.default().publisher(for: MacKeyboard.changed).receive(on: DispatchQueue.main).sink { [weak self, weak introduction] _ in
                guard let self, let introduction else { return }
                introduction.change(to: keyboard(introduction.desk.layout.isEuropean))
            }
        ]
    }

    // MARK: The way to the icon

    /// At the end what is written goes to the menu bar. The pictures of it are moved by macOS, without drawing them again.
    private func send(_ introduction: Introduction, from words: NSView, in content: NSView) {
        guard Motion.isOn else { return }
        let layout = introduction.layout
        introduction.onLeaving = { [weak introduction, weak words, weak content] in
            guard let introduction, let words, let content else { return }
            // One picture for all of them: to take six, everything would stop for a quarter of a second.
            let all = layout.tiles.reduce(CGRect.null) { $0.union($1) }
            words.layer.map(Self.flatten)
            if let picture = Self.picture(of: words, in: all) {
                let scale = CGFloat(picture.width) / all.width
                for (index, tile) in layout.tiles.enumerated() {
                    let part = tile.offsetBy(dx: -all.minX, dy: -all.minY).applying(CGAffineTransform(scaleX: scale, y: scale))
                    Self.fly(picture.cropping(to: part), from: tile, to: introduction.icon, in: content, after: Double(index) * 0.045)
                }
            }
            for (index, color) in CapsuleColor.allCases.enumerated() {
                Self.wave(color, size: 3.4 * layout.unit, around: introduction.icon, in: content, after: 0.75 + Double(index) * 0.17)
            }
        }
        introduction.onSilence = { [weak introduction, weak words, weak content] in
            guard let introduction, let words, let content else { return }
            Self.fly(Self.picture(of: words, in: layout.words), from: layout.words, to: introduction.icon, in: content, after: 0)
        }
    }

    /// The shadows of the switches take longer than everything else in the picture, and nobody misses them in flight.
    private static func flatten(_ layer: CALayer) {
        if layer.shadowOpacity > 0 { layer.shadowOpacity = 0 }
        layer.sublayers?.forEach(flatten)
    }

    private static func picture(of view: NSView, in part: CGRect) -> CGImage? {
        guard let picture = view.bitmapImageRepForCachingDisplay(in: part) else { return nil }
        view.cacheDisplay(in: part, to: picture)
        return picture.cgImage
    }

    private static func fly(_ picture: CGImage?, from part: CGRect, to icon: CGPoint, in content: NSView, after delay: Double) {
        let height = content.bounds.height, start = CGPoint(x: part.midX, y: height - part.midY), end = CGPoint(x: icon.x, y: height - icon.y)
        let layer = CALayer()
        layer.bounds.size = part.size
        layer.contents = picture
        // First to the side, then up.
        let path = CGMutablePath()
        path.move(to: start)
        path.addQuadCurve(to: end, control: CGPoint(x: start.x + (end.x - start.x) * 0.8, y: start.y - height * 0.04))
        let way = CAKeyframeAnimation(keyPath: "position")
        way.path = path
        animate(layer, [way, frames("transform.scale", [1, 0.5, 0.03]), frames("opacity", [1, 1, 0], at: [0, 0.85, 1])], for: 0.62, after: delay, in: content) {
            CAMediaTimingFunction(controlPoints: 0.6, 0, 0.9, 0.6)
        }
    }

    private static func wave(_ color: CapsuleColor, size: CGFloat, around icon: CGPoint, in content: NSView, after delay: Double) {
        let layer = CAShapeLayer()
        layer.bounds.size = CGSize(width: size, height: size)
        layer.path = CGPath(ellipseIn: layer.bounds, transform: nil)
        layer.fillColor = nil
        layer.strokeColor = color.nsColor.cgColor
        layer.lineWidth = size * 0.015
        layer.position = CGPoint(x: icon.x, y: content.bounds.height - icon.y)
        animate(layer, [frames("transform.scale", [0.02, 1]), frames("opacity", [0, 1, 0], at: [0, 0.05, 1])], for: 0.9, after: delay, in: content) {
            CAMediaTimingFunction(name: .easeOut)
        }
    }

    private static func frames(_ key: String, _ values: [Double], at times: [NSNumber]? = nil) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: key)
        animation.values = values
        animation.keyTimes = times
        return animation
    }

    private static func animate(
        _ layer: CALayer, _ animations: [CAAnimation], for length: Double, after delay: Double, in content: NSView, pace: () -> CAMediaTimingFunction
    ) {
        let group = CAAnimationGroup()
        group.animations = animations
        group.duration = length
        group.timingFunction = pace()
        group.beginTime = CACurrentMediaTime() + delay
        group.fillMode = .both
        group.isRemovedOnCompletion = false
        layer.add(group, forKey: nil)
        layer.zPosition = 1
        content.layer?.addSublayer(layer)
    }

    /// Brings it back in front.
    func raise() {
        guard introduction != nil else { return }
        music?.isInFront = true
        window?.level = Self.level
        window?.makeKeyAndOrderFront(nil)
    }

    /// The desktop comes back.
    func close() {
        guard let window else { return }
        // It can be opened again before this one has disappeared.
        self.window = nil
        introduction = nil
        watch?.cancel()
        music?.close()
        music = nil
        observers = []
        link?.invalidate()
        link = nil
        lastFrame = nil
        window.ignoresMouseEvents = true
        window.onKeyDown = nil
        NSAnimationContext.runAnimationGroup {
            $0.duration = 0.4
            window.animator().alphaValue = 0
        } completionHandler: {
            Task { @MainActor in
                window.orderOut(nil)
                window.contentView = nil
                KeyPicture.forget()
            }
        }
    }

    /// The desktop, out of focus and darker.
    private static func backdrop(_ frame: CGRect) -> NSView {
        let blur = NSVisualEffectView(frame: frame)
        blur.material = .fullScreenUI
        blur.blendingMode = .behindWindow
        blur.state = .active
        let shade = NSView(frame: frame)
        shade.wantsLayer = true
        shade.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.42).cgColor
        shade.autoresizingMask = [.width, .height]
        blur.addSubview(shade)
        return blur
    }

    private static func deskView(_ desk: KeyDesk, _ frame: CGRect) -> SCNView {
        let view = SCNView(frame: frame)
        view.scene = desk.scene
        view.pointOfView = desk.camera
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 120
        view.setAccessibilityElement(false)
        return view
    }
}
