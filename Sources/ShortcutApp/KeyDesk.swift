import AppKit
import SceneKit
import simd

/// The desk of the introduction, seen from above: keys fall on it, jump, and make a keyboard as that of a MacBook, which types by itself.
/// Every movement depends only on the time, so it is the same at any speed and can be checked one picture at a time.
@MainActor
final class KeyDesk {
    static let sight = 34.0
    /// Where the keyboard starts, below what is written.
    static let keyboardTop = 0.0
    /// From one key to the next one, and half of an ordinary key.
    private static let pitch = 0.715
    static let key = SIMD2(0.315, 0.315)
    private static let depth = 0.15
    /// How many keys fall in sight. The others are behind the edges of the screen until the keyboard is made.
    private static let loose = 46

    let scene = SCNScene()
    let camera = SCNNode()
    /// The two keys that the user presses.
    let option: KeyCap
    let space: KeyCap
    /// Without falls, waves, and turns: things only appear and disappear.
    let isCalm: Bool
    private(set) var layout: MacKeyboard
    private(set) var keyboard: [KeyCap] = []
    private var homes: [SIMD3<Double>] = []
    private var codes: [UInt16: KeyCap] = [:]
    private var flights: [ObjectIdentifier: Flight] = [:]
    private var waves: [(node: SCNNode, start: Double)] = []
    private var releases: [(time: Double, key: KeyCap)] = []
    private var repaints: [(time: Double, key: KeyCap)] = []
    private var rewrites: [(time: Double, cap: KeyCap, key: MacKeyboard.Key)] = []
    private let wash = KeyShape.plane(KeyPicture.glow, width: 24, height: 15)
    private(set) var now = 0.0
    /// Half of what is in sight. A unit is a tenth of the height of an ordinary screen.
    let half: SIMD2<Double>
    /// Where the pointer is, from -1 to 1, to look at the keys a little from its side.
    var pointer = SIMD2<Double>(0, 0)
    private var look = SIMD2<Double>(0, 0)
    /// How much the eye follows the pointer.
    private var sway: Track
    /// How far from the vertical the eye is, in degrees.
    private var tilt: Track
    private var glow = Track(from: 0, to: 0)
    private var slide = Track(from: 0, to: 0)
    private var floats = false
    /// When the two large keys were pressed.
    private var struckAt: Double?
    var onSound: (Sound) -> Void = { _ in }
    private var sounds: [(time: Double, sound: Sound)] = []

    /// What can be heard. `side` goes from -1, on the left, to 1, and `strength` up to 1.
    enum Sound {
        /// A key touches the desk.
        case touch(side: Double, strength: Double, isLarge: Bool)
        /// A key of the keyboard. The notes go up from the left to the right, and from a row to the one above.
        case note(Int, side: Double, strength: Double)
    }

    var distance: Double { half.y / tan(Self.sight * .pi / 360) }
    /// How much lower the keyboard is than usual.
    var room: Double { slide.to }

    /// A way through the air. `path` goes from 0 to 1.
    private struct Flight {
        let start: Double
        let length: Double
        /// It disappears from a place and appears in the other one.
        var isFade = false
        let path: (Double) -> KeyPose
    }

    /// A number that goes slowly to another one.
    private struct Track {
        var from: Double
        var to: Double
        var start = 0.0
        var length = 1.0
        func value(at time: Double) -> Double { from + (to - from) * Ease.inOut((time - start) / length) }

        mutating func go(to value: Double, at time: Double, for length: Double) {
            self = Track(from: self.value(at: time), to: value, start: time, length: length)
        }
    }

    enum Ease {
        static func clamp(_ part: Double) -> Double { min(max(part, 0), 1) }
        static func out(_ part: Double) -> Double { 1 - pow(1 - clamp(part), 4) }
        static func inOut(_ part: Double) -> Double { let part = clamp(part); return part * part * part * (part * (part * 6 - 15) + 10) }
        /// Arrives, goes a little too far, and comes back.
        static func spring(_ part: Double) -> Double { part >= 1 ? 1 : 1 - exp(-6.5 * max(part, 0)) * cos(9 * max(part, 0)) }
    }

    /// `modifiers` and `name` are written on the two large keys.
    init(modifiers: String, name: String, layout: MacKeyboard, half: SIMD2<Double>, isCalm: Bool) {
        self.half = half
        self.layout = layout
        self.isCalm = isCalm
        sway = Track(from: isCalm ? 0 : 1, to: isCalm ? 0 : 1)
        tilt = Track(from: isCalm ? 0 : 15, to: isCalm ? 0 : 15)
        let sign = layout.keys.compactMap { if case .sign(modifiers, _, false) = $0.legend { $0.legend } else { nil } }.first
        option = KeyCap(sign ?? .large(modifiers), named: modifiers, outline: KeyOutline(half: [1.1, 1.1], radius: 0.27), depth: 0.6, isLarge: true)
        space = KeyCap(.large(name), named: name, outline: KeyOutline(half: [3.6, 1.1], radius: 0.27), depth: 0.6, isLarge: true)
        scene.background.contents = NSColor.clear
        scene.lightingEnvironment.contents = KeyPicture.room
        scene.lightingEnvironment.intensity = 2.4
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = Self.sight
        camera.camera?.zNear = 0.2
        camera.camera?.zFar = 100
        scene.rootNode.addChildNode(camera)
        let lamp = SCNNode()
        lamp.light = SCNLight()
        lamp.light?.type = .directional
        lamp.light?.intensity = 450
        lamp.position = SCNVector3(-6, 9, 14)
        lamp.look(at: SCNVector3(0, 0, 0), up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 0, -1))
        scene.rootNode.addChildNode(lamp)
        // Drawn now: when the wave starts there is no time.
        _ = KeyPicture.ring
        wash.geometry?.firstMaterial?.blendMode = .add
        wash.renderingOrder = -20
        // Below the words, which stay on the dark part.
        wash.position = SCNVector3(0, -1.3, 0.001)
        wash.opacity = 0
        scene.rootNode.addChildNode(wash)

        for key in layout.keys {
            // The space between the keys is the same for all of them.
            let half = key.size * Self.pitch / 2 - (SIMD2(1, 1) * Self.pitch / 2 - Self.key), radius = min(0.085, half.y * 0.6)
            let outline = key.isTall
                ? KeyOutline(half: half, radius: radius, notch: MacKeyboard.notch * Self.pitch, upper: 2 * Self.key.y)
                : KeyOutline(half: half, radius: radius)
            let cap = KeyCap(key.legend, named: key.name, outline: outline, depth: Self.depth)
            cap.note = note(of: key)
            keyboard.append(cap)
            homes.append([(key.place.x - MacKeyboard.size.x / 2) * Self.pitch, Self.keyboardTop - 0.1 - key.place.y * Self.pitch, Self.depth / 2])
            if let code = key.code { codes[code] = cap }
        }
        for key in keyboard + [option, space] {
            // Behind who is looking.
            key.pose = KeyPose(place: [0, 0, 80])
            if isCalm { key.fades = 0 }
            scene.rootNode.addChildNode(key.shadow)
            scene.rootNode.addChildNode(key.node)
        }
        step(to: 0)
    }

    /// From the left to the right, and from a row to the one above. The space bar is the lowest one.
    private func note(of key: MacKeyboard.Key) -> Int {
        let row = Int(key.place.y)
        if row == 5 { return key.legend == .blank ? -3 : key.place.x < 7 ? Int(key.place.x) - 3 : Int(key.place.x) - 11 }
        // The first letter of each row, which is not under that of the row above.
        return min(max(Int((key.place.x - 2 + 0.25 * Double(3 - min(row, 3))).rounded()) + (4 - row) * 2, -1), 15)
    }

    // MARK: Time

    func step(to time: Double) {
        let passed = min(max(time - now, 0), 0.05)
        now = time
        for (time, key) in releases where time <= now { key.press(false) }
        releases.removeAll { $0.time <= now }
        for (time, key) in repaints where time <= now { key.color = nil }
        repaints.removeAll { $0.time <= now }
        for (time, cap, key) in rewrites where time <= now { cap.write(key.legend, named: key.name) }
        rewrites.removeAll { $0.time <= now }
        for (time, sound) in sounds where time <= now { onSound(sound) }
        sounds.removeAll { $0.time <= now }
        for key in keyboard + [option, space] {
            key.step(passed)
            guard let flight = flights[ObjectIdentifier(key)] else {
                key.place()
                continue
            }
            let part = Ease.clamp((now - flight.start) / flight.length)
            var pose = flight.path(part)
            if flight.isFade { key.fades = part < 0.5 ? min(key.fades, 1 - 2 * part) : 2 * part - 1 }
            if key !== option, key !== space { pose.place.y -= slide.value(at: now) }
            if floats, !isCalm, key === option || key === space {
                let phase = key === option ? 0 : 1.3
                pose.place.z += sin(now * 1.5 + phase) * 0.07
                pose.turn = simd_quatd(angle: sin(now * 1.1 + phase) * 0.022, axis: [1, 0, 0]) * pose.turn
            }
            key.pose = pose
        }
        for wave in waves {
            let part = (now - wave.start) / 1.15, size = max(0.01, Ease.out(part) * 3.4 * half.x)
            wave.node.opacity = part <= 0 || part >= 1 ? 0 : 0.95 * pow(1 - part, 1.4)
            wave.node.scale = SCNVector3(size, size, 1)
        }
        if let last = waves.last, now > last.start + 1.2 {
            waves.forEach { $0.node.removeFromParentNode() }
            waves = []
        }
        wash.opacity = glow.value(at: now)
        look += (pointer * sway.value(at: now) - look) * min(1, passed * 4)
        let angle = (tilt.value(at: now) + look.y * -2.2) * .pi / 180, side = look.x * 0.045
        let away = distance * shake
        camera.position = SCNVector3(sin(side) * away, -sin(angle) * away, cos(angle) * cos(side) * away)
        camera.look(at: SCNVector3(0, 0, 0), up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 0, -1))
    }

    /// Where the eye sees a point, in units from the middle of the screen, when it is not moved by the pointer.
    func seen(_ point: SIMD3<Double>) -> SIMD2<Double> {
        let angle = tilt.value(at: now) * .pi / 180, away = distance - point.z * cos(angle) + point.y * sin(angle)
        return SIMD2(point.x, point.y * cos(angle) + point.z * sin(angle)) * distance / away
    }

    /// The other way: which point of the desk is seen there.
    private func onDesk(_ seen: SIMD2<Double>, height: Double) -> SIMD2<Double> {
        let angle = tilt.value(at: now) * .pi / 180
        let y = (seen.y * (distance - height * cos(angle)) - distance * height * sin(angle)) / (distance * cos(angle) - seen.y * sin(angle))
        return SIMD2(seen.x * (distance - height * cos(angle) + y * sin(angle)) / distance, y)
    }

    private func fly(_ key: KeyCap, after delay: Double, for length: Double, _ path: @escaping (Double) -> KeyPose) {
        var before = key.pose
        if key !== option, key !== space { before.place.y += slide.value(at: now) }
        flights[ObjectIdentifier(key)] = isCalm
            ? Flight(start: now, length: 0.5, isFade: true) { $0 < 0.5 ? before : path(1) }
            : Flight(start: now + delay, length: length) { $0 <= 0 ? before : path($0) }
    }

    /// What will be heard when a key has finished its way. The keys that do not move are silent.
    private func hear(_ sound: Sound, after delay: Double) {
        if !isCalm { sounds.append((now + delay, sound)) }
    }

    private func side(_ x: Double) -> Double { min(max(x / half.x, -1), 1) }

    private func play(_ key: KeyCap) {
        onSound(.note(key.note, side: side(key.pose.place.x), strength: 1))
    }

    /// Lights the desk with a color.
    func shine(_ color: CapsuleColor?) {
        if let color { wash.geometry?.firstMaterial?.multiply.contents = color.nsColor }
        glow.go(to: color == nil ? 0 : 0.26, at: now, for: 0.6)
    }

    /// The eye is shaken by the two keys that hit the desk, for less than half a second.
    private var shake: Double {
        guard let struckAt, now < struckAt + 0.6 else { return 1 }
        let passed = now - struckAt
        return 1 - 0.05 * exp(-7 * passed) * sin(18 * passed)
    }

    // MARK: Scenes

    /// Somebody empties a box of keys on the desk. They come from behind who is looking, and leave free what is needed,
    /// given as it is on the screen: the middle and half of the size of each part.
    func pour(leaving busy: [(middle: SIMD2<Double>, half: SIMD2<Double>)]) {
        var chance = Chance(seed: 7)
        // The long one needs room on its sides too.
        let long = SIMD2(-half.x + 2.5, -half.y + 0.7)
        // Where the two large ones will be, up to the words.
        let busy = busy + [(SIMD2(0.1, 0.9), SIMD2(5.55, 2.6)), (long, SIMD2(2.05, 0.4))]
        var free: [SIMD2<Double>] = []
        for attempt in 0..<20_000 where free.count < Self.loose {
            // Some are cut by the edge of the screen, as on a desk that goes on.
            let seen = SIMD2(chance.next(-half.x - 0.1, half.x + 0.1), chance.next(-half.y - 0.05, half.y - 0.2)), point = onDesk(seen, height: Self.depth / 2)
            let closest = max(0.9, 1.15 - Double(attempt) / 40_000)
            let isFree = busy.allSatisfy { abs(seen.x - $0.middle.x) > $0.half.x + 0.46 || abs(seen.y - $0.middle.y) > $0.half.y + 0.46 }
            if isFree, free.allSatisfy({ simd_distance($0, point) > closest }) { free.append(point) }
        }
        // The ordinary ones, in any order: the others would lie on each other.
        var ordinary = keyboard.indices.filter { keyboard[$0].half == Self.key }
        for index in ordinary.indices.dropLast() { ordinary.swapAt(index, Int(chance.next(Double(index), Double(ordinary.count) - 0.001))) }
        let seen = Dictionary(uniqueKeysWithValues: zip(ordinary, free))
        for (index, key) in keyboard.enumerated() {
            // Behind the edges, all around.
            let angle = Double(index) / Double(keyboard.count) * 2 * .pi, away = SIMD2(cos(angle) * (half.x * 1.45 + 2), sin(angle) * (half.y * 1.45 + 2))
            let point = seen[index] ?? (key.legend == .blank ? onDesk(long, height: Self.depth / 2) : away)
            // Some have a color, which they lose with the wave.
            key.color = index % 5 == 2 ? CapsuleColor.allCases[index / 5 % CapsuleColor.allCases.count] : nil
            drop(key, at: point, after: chance.next(0, 0.75), turned: chance.next(-0.9, 0.9), isHeard: seen[index] != nil || key.legend == .blank, chance: &chance)
        }
        drop(option, at: [-3.9, -0.7], after: 0.62, turned: 0.35, isHeard: true, chance: &chance)
        drop(space, at: [1.6, 0], after: 0.8, turned: -0.16, isHeard: true, chance: &chance)
    }

    /// Falls, bounces three times, and lies down.
    private func drop(_ key: KeyCap, at point: SIMD2<Double>, after delay: Double, turned angle: Double, isHeard: Bool, chance: inout Chance) {
        let rest = key.depth / 2, top = distance + 4.7, gravity = 58.0, first = (2 * (top - rest) / gravity).squareRoot()
        let angle = isCalm ? 0 : key.isLong && key !== space ? angle * 0.1 : angle
        var hits = [first], speeds: [Double] = [], speed = gravity * first
        for _ in 0..<3 {
            speed *= key.isLong ? 0.24 : 0.3
            speeds.append(speed)
            hits.append((hits.last ?? 0) + 2 * speed / gravity)
        }
        let length = max(1.9, first + 1), from = point * 0.42 + SIMD2(chance.next(-1.6, 1.6), chance.next(-1.2, 1.2))
        let axis = simd_normalize(SIMD3(chance.next(-1, 1), chance.next(-1, 1), 0.2)), spin = chance.next(3.5, 8), lean = chance.next(0.25, 0.5)
        let isLarge = key === option || key === space
        for (hit, strength) in isHeard ? [(hits[0], isLarge ? 1 : 0.55 + 0.45 * abs(axis.x)), (hits[1], 0.22)] : [] {
            hear(.touch(side: side(point.x), strength: strength, isLarge: isLarge), after: delay + hit)
        }
        fly(key, after: delay, for: length) { part in
            guard part < 1 else { return KeyPose(place: [point.x, point.y, rest], turn: simd_quatd(angle: angle, axis: [0, 0, 1])) }
            let time = part * length
            var height = rest
            if time < first {
                height = top - gravity * time * time / 2
            } else {
                for index in 0..<3 where time >= hits[index] && time < hits[index + 1] {
                    let passed = time - hits[index]
                    height = rest + speeds[index] * passed - gravity * passed * passed / 2
                }
            }
            let slide = Ease.out(time / (first + 0.35)), wobble = time < first ? lean + spin * (1 - time / first) : lean * exp(-7 * (time - first)) * cos(19 * (time - first))
            let flat = simd_quatd(angle: angle * slide, axis: [0, 0, 1])
            return KeyPose(place: [from.x + (point.x - from.x) * slide, from.y + (point.y - from.y) * slide, height + abs(sin(wobble)) * key.half.y * 0.5], turn: simd_quatd(angle: wobble, axis: axis) * flat)
        }
    }

    /// The two large keys rise and come side by side.
    func gather() {
        floats = true
        for (key, x, delay) in [(option, -3.72, 0.0), (space, 1.42, 0.09)] {
            let from = key.pose
            fly(key, after: delay, for: 1.15) { part in
                let way = Ease.spring(part)
                return KeyPose(place: from.place + (SIMD3(x, -0.4, 1.25) - from.place) * way, turn: simd_slerp(from.turn, simd_quatd(angle: 0, axis: [0, 0, 1]), Ease.out(part)))
            }
        }
    }

    /// A small jump of a key that waits to be pressed too.
    func hop(_ key: KeyCap) {
        guard !isCalm, let flight = flights[ObjectIdentifier(key)] else { return }
        let rest = flight.path(1)
        fly(key, after: 0, for: 0.55) { part in
            let up = sin(part * .pi)
            return KeyPose(place: rest.place + SIMD3(0, 0, up * 0.8), turn: simd_quatd(angle: sin(part * .pi * 4) * (1 - part) * 0.14, axis: [0, 0, 1]) * rest.turn)
        }
    }

    /// Both are down: a wave runs over the desk, and every key jumps when it passes.
    func burst() {
        floats = false
        let middle = SIMD2(-0.4, -0.4)
        if !isCalm {
            struckAt = now
            for (index, color) in [CapsuleColor.sky, .pink, .sun, .coral, .leaf].enumerated() {
                let ring = KeyShape.plane(KeyPicture.ring, width: 1, height: 1)
                ring.geometry?.firstMaterial?.blendMode = .add
                ring.geometry?.firstMaterial?.multiply.contents = color.nsColor
                ring.position = SCNVector3(middle.x, middle.y, 0.03 + Double(index) * 0.001)
                ring.opacity = 0
                ring.renderingOrder = -3
                scene.rootNode.addChildNode(ring)
                waves.append((ring, now + Double(index) * 0.07))
            }
        }
        var chance = Chance(seed: 3)
        for (key, home) in zip(keyboard, homes) {
            let from = key.pose, away = simd_distance(SIMD2(from.place.x, from.place.y), middle)
            // At the top of its jump, where it turns, a colored key becomes black.
            repaints.append((now + (isCalm ? 0.25 : away * 0.032 + 0.8), key))
            let height = chance.next(4.5, 8), axis = simd_normalize(SIMD3(chance.next(-1, 1), chance.next(-1, 1), chance.next(-0.4, 0.4))), turns = Double(Int(chance.next(1, 3))) * 2 * .pi
            let length = 1.75 + chance.next(0, 0.3)
            hear(.touch(side: side(home.x), strength: 0.38, isLarge: false), after: away * 0.032 + length * 0.93)
            // Up with the wave, still for a moment, and down in its place of the keyboard.
            fly(key, after: away * 0.032, for: length) { part in
                let slide = Ease.inOut((part - 0.12) / 0.76), air = min(part / 0.93, 1), up = 4 * air * (1 - air) * height
                let settle = part > 0.93 ? sin((part - 0.93) / 0.07 * .pi) * 0.12 : 0
                let flat = simd_slerp(from.turn, simd_quatd(angle: 0, axis: [0, 0, 1]), slide)
                return KeyPose(place: from.place + (home - from.place) * slide + SIMD3(0, 0, up + settle), turn: simd_quatd(angle: turns * Ease.inOut(part / 0.93), axis: axis) * flat)
            }
        }
    }

    /// The two large keys become one capsule: the round one goes in the end of the other, where its icon will be.
    /// The capsule and its icon are given as they are seen on the screen.
    func merge(into middle: SIMD2<Double>, size: SIMD2<Double>, icon: SIMD2<Double>, for length: Double) {
        guard !isCalm else {
            for key in [option, space] { fly(key, after: 0, for: length) { _ in KeyPose(place: [0, 0, 80]) } }
            return
        }
        tilt.go(to: 0, at: now, for: length * 0.8)
        sway.go(to: 0, at: now, for: length * 0.4)
        // What is closer to the eye looks larger.
        let height = 1.2, near = (distance - height) / distance, radius = size.y / 2 * near
        space.morph(to: KeyOutline(half: [size.x / 2 * near, radius], radius: radius), depth: 0.2)
        option.morph(to: KeyOutline(half: SIMD2(1, 1) * radius * 0.62, radius: radius * 0.62), depth: 0.2)
        let targets = [(space, middle, 0.0, 0.0), (option, icon, 0.12, 0.9)]
        for (key, target, lift, jump) in targets {
            let from = key.pose
            fly(key, after: 0, for: length) { part in
                // It arrives early, and has the time to swell and to take its size.
                let way = Ease.inOut(part / 0.78), swell = part > 0.7 ? sin((part - 0.7) / 0.3 * .pi) * 0.09 : 0
                key.node.morpher?.setWeight(way, forTargetAt: 0)
                key.lettersOpacity = 1 - Ease.clamp(part * 3)
                return KeyPose(
                    place: from.place + (SIMD3(target.x * near, target.y * near, height + lift) - from.place) * way + SIMD3(0, 0, sin(way * .pi) * jump),
                    turn: simd_slerp(from.turn, simd_quatd(angle: 0, axis: [0, 0, 1]), way), size: 1 + swell
                )
            }
        }
    }

    /// The real capsule of the app is in their place now.
    func hideLargeKeys() {
        guard !isCalm else { return }
        option.fades = 0
        space.fades = 0
        tilt.go(to: 20, at: now, for: 1.4)
        sway.go(to: 1, at: now, for: 1.4)
    }

    // MARK: The keyboard

    /// Presses one of the two large keys, or lets it go.
    func push(_ key: KeyCap, _ isDown: Bool, color: CapsuleColor) {
        if isDown, !key.isDown { onSound(.touch(side: side(key.pose.place.x), strength: 0.5, isLarge: true)) }
        key.press(isDown, color: color)
    }

    /// Writes a character, also with the help of Shift.
    func type(_ character: String, color: CapsuleColor) {
        guard let way = layout.way(to: character) else { return }
        if way.needsShift { tap(MacKeyboard.shift[0], color: color, isHeard: false) }
        tap(way.code, color: color)
    }

    /// Presses a key for a moment.
    func tap(_ code: UInt16, color: CapsuleColor = .leaf, for length: Double = 0.085, isHeard: Bool = true) {
        guard let key = codes[code] else { return }
        if isHeard { play(key) }
        key.press(true, color: color)
        releases.removeAll { $0.key === key }
        releases.append((now + length, key))
    }

    /// Keeps it down as long as the real one.
    func hold(_ code: UInt16, _ isDown: Bool, color: CapsuleColor = .leaf) {
        guard let key = codes[code] else { return }
        // macOS repeats a key that stays down.
        if isDown, !key.isDown { play(key) }
        releases.removeAll { $0.key === key }
        // Too quick to be seen otherwise.
        if isDown { key.press(true, color: color) } else { releases.append((now + 0.05, key)) }
    }

    /// The two keys of a modifier. A MacBook does not have all of them on the right: the left one moves in its place.
    func hold(_ codes: [UInt16], left: Bool, right: Bool) {
        let hasRight = self.codes[codes[1]] != nil
        hold(codes[0], left || right && !hasRight)
        if hasRight { hold(codes[1], right) }
    }

    /// The keys that are still down come up.
    func letGo() {
        releases = []
        for key in keyboard { key.press(false) }
    }

    /// Keeps lit the keys of the chosen shortcuts.
    func light(_ chosen: [UInt16: CapsuleColor]) {
        for (code, key) in codes { key.color = chosen[code] }
    }

    /// The keyboard speaks another language: the keys that change turn over, one after the other, and show their new letter.
    func change(to new: MacKeyboard) {
        guard new.isEuropean == layout.isEuropean else { return }
        layout = new
        rewrites = []
        for (index, (cap, key)) in zip(keyboard, new.keys).enumerated() where cap.legend != key.legend {
            // Those that are in the air have something else to do.
            guard !isCalm, struckAt != nil, let flight = flights[ObjectIdentifier(cap)], now >= flight.start + flight.length else {
                cap.write(key.legend, named: key.name)
                continue
            }
            let rest = flight.path(1), delay = (homes[index].x / 5 + 1) * 0.16 - homes[index].y * 0.02
            // On its side the letter cannot be seen: there it changes.
            rewrites.append((now + delay + 0.13, cap, key))
            fly(cap, after: delay, for: 0.52) { part in
                let way = Ease.inOut(part)
                return KeyPose(place: rest.place + SIMD3(0, 0, sin(part * .pi) * 0.9), turn: simd_quatd(angle: part >= 1 ? 0 : way * 2 * .pi, axis: [1, 0, 0]) * rest.turn)
            }
        }
    }

    /// The keyboard goes down for what needs its place, and comes back.
    func makeRoom(_ units: Double) {
        slide.go(to: units, at: now, for: isCalm ? 0.001 : 0.5)
    }

    /// Everything is drawn in one point of the screen, as water in a drain. Gives how long it takes.
    func leave(to point: SIMD2<Double>) -> Double {
        shine(nil)
        rewrites.forEach { $0.cap.write($0.key.legend, named: $0.key.name) }
        rewrites = []
        tilt.go(to: 0, at: now, for: 0.9)
        sway.go(to: 0, at: now, for: 0.4)
        var chance = Chance(seed: 11)
        let order = keyboard.sorted { simd_distance(SIMD2($0.pose.place.x, $0.pose.place.y), point) < simd_distance(SIMD2($1.pose.place.x, $1.pose.place.y), point) }
        let froms = order.map(\.pose)
        slide = Track(from: 0, to: 0)
        // The last chord knows when they are all there: more keys, less time from one to the next.
        let pause = 0.924 / Double(order.count)
        for (index, key) in order.enumerated() {
            let from = froms[index], bend = chance.next(1.2, 3.2), axis = simd_normalize(SIMD3(chance.next(-1, 1), chance.next(-1, 1), 0.6)), side = SIMD2(point.y - from.place.y, from.place.x - point.x)
            let across = simd_length(side) > 0 ? simd_normalize(side) * bend : [0, 0]
            key.pose = from
            // They enter it one after the other, up the scale.
            let note = index * 16 / order.count
            if index == 0 || note != (index - 1) * 16 / order.count {
                hear(.note(note, side: self.side(point.x), strength: 0.4 + 0.5 * Double(index) / Double(order.count)), after: Double(index) * pause + 0.82)
            }
            fly(key, after: Double(index) * pause, for: 0.82) { part in
                let way = part * part * (2.2 - 1.2 * part), arc = sin(way * .pi)
                return KeyPose(
                    place: [from.place.x + (point.x - from.place.x) * way + across.x * arc, from.place.y + (point.y - from.place.y) * way + across.y * arc, from.place.z * (1 - way) + arc * 3.2],
                    turn: simd_quatd(angle: way * 9, axis: axis) * from.turn, size: part >= 1 ? 0.0001 : max(0.05, 1 - way * 0.96)
                )
            }
        }
        return isCalm ? 0.5 : Double(order.count) * pause + 0.82
    }
}

/// The same numbers every time, so the keys always fall well.
private struct Chance {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }

    mutating func next(_ low: Double, _ high: Double) -> Double {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return low + (high - low) * Double(state % 1_000_003) / 1_000_003
    }
}
