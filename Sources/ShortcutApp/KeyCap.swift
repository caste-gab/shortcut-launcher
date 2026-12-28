import AppKit
import SceneKit
import simd

/// Where a key is, how it is turned, and how large it is.
struct KeyPose {
    var place = SIMD3<Double>(0, 0, 0)
    var turn = simd_quatd(angle: 0, axis: [0, 0, 1])
    var size = 1.0
}

/// A key in three dimensions, black and low as those of a MacBook, with its shadow on the desk and a light under it.
@MainActor
final class KeyCap {
    let outline: KeyOutline
    let depth: Double
    /// It changes with the language of the keyboard.
    private(set) var legend: MacKeyboard.Legend
    private(set) var letter: String
    /// Half of its size.
    var half: SIMD2<Double> { outline.half }
    /// As the space bar, which cannot lie anywhere.
    var isLong: Bool { half.x > half.y * 1.8 }
    /// Its place in the scale: a keyboard can be played.
    var note = 0
    let node = SCNNode()
    let shadow: SCNNode
    private let light: SCNNode
    private let face = SCNMaterial()
    private let letters: SCNNode?

    /// Set by the desk for each picture.
    var pose = KeyPose() { didSet { place() } }
    /// From 0 to 1, how far it is pressed. It is moved by a spring.
    private(set) var dip = 0.0
    private var speed = 0.0
    var isDown = false
    /// The color it keeps while it is chosen.
    var color: CapsuleColor? { didSet { if color != oldValue { paint() } } }
    private var flash = CapsuleColor.sky
    var fades = 1.0 { didSet { node.opacity = fades; place() } }

    /// How large it is on the screen, when it can be seen.
    var shownSize: Double { fades * pose.size }

    init(_ legend: MacKeyboard.Legend, named name: String, outline: KeyOutline, depth: Double, isLarge: Bool = false) {
        self.legend = legend
        letter = name
        self.outline = outline
        self.depth = depth
        face.lightingModel = .physicallyBased
        face.roughness.contents = 0.6
        face.metalness.contents = 0
        face.clearCoat.contents = 0.16
        face.clearCoatRoughness.contents = 0.34
        face.diffuse.mipFilter = .linear
        face.diffuse.maxAnisotropy = 8
        face.emission.mipFilter = .linear
        face.emission.maxAnisotropy = 8
        let geometry = KeyShape.cap(outline, depth: depth), half = outline.half
        geometry.materials = [face]
        node.geometry = geometry
        shadow = KeyShape.plane(KeyPicture.shadow(outline), width: 2 * (half.x + half.y), height: 4 * half.y)
        shadow.renderingOrder = -10
        light = KeyShape.plane(KeyPicture.glow, width: 2 * half.x + 4 * half.y, height: 6 * half.y)
        light.geometry?.firstMaterial?.blendMode = .add
        light.renderingOrder = -5
        light.opacity = 0
        shadow.addChildNode(light)
        light.position.z = 0.002
        // The letters of the two large keys fade while they become a capsule.
        letters = isLarge ? KeyShape.plane(KeyPicture.face(legend, outline, fill: nil, ink: .white, isLarge: true), width: 2 * half.x, height: 2 * half.y) : nil
        if let letters {
            letters.position.z = depth / 2 + 0.01
            node.addChildNode(letters)
        }
        paint()
    }

    func write(_ legend: MacKeyboard.Legend, named name: String) {
        self.legend = legend
        letter = name
        paint()
    }

    func press(_ isDown: Bool, color: CapsuleColor? = nil) {
        if let color { flash = color }
        self.isDown = isDown
    }

    var lettersOpacity: Double {
        get { letters.map { Double($0.opacity) } ?? 1 }
        set { letters?.opacity = newValue }
    }

    /// Lets it go from one shape to the other, from 0 to 1. Both have the same number of points.
    func morph(to outline: KeyOutline, depth: Double) {
        let morpher = SCNMorpher()
        morpher.targets = [KeyShape.cap(outline, depth: depth)]
        node.morpher = morpher
    }

    func step(_ time: Double) {
        // A stiff spring, that goes a little too far when it is let go.
        let target = isDown ? 1.0 : 0
        for _ in 0..<4 {
            speed += ((target - dip) * 900 - speed * (isDown ? 46 : 26)) * time / 4
            dip += speed * time / 4
        }
    }

    private func paint() {
        let isLight = color != nil, legend = letters == nil ? legend : .blank
        let ink: NSColor = isLight ? KeyPicture.black : .white
        face.diffuse.contents = KeyPicture.face(legend, outline, fill: color?.nsColor ?? KeyPicture.black, ink: ink)
        // A colored key is lit from the inside, a black one only in its letter.
        face.emission.contents = letters == nil ? KeyPicture.face(legend, outline, fill: color?.nsColor ?? .black, ink: ink) : NSColor.black
        face.emission.intensity = isLight ? 0.3 : 0.5
    }

    /// Puts it on the desk as it is now.
    func place() {
        let lift = max(0, pose.place.z - depth / 2 * pose.size)
        node.simdPosition = SIMD3<Float>(pose.place) - SIMD3<Float>(0, 0, Float(dip * depth * 0.7 * pose.size))
        node.simdOrientation = simd_quatf(ix: Float(pose.turn.imag.x), iy: Float(pose.turn.imag.y), iz: Float(pose.turn.imag.z), r: Float(pose.turn.real))
        node.simdScale = SIMD3(repeating: Float(pose.size))
        // The higher the key, the wider and lighter its shadow.
        shadow.simdPosition = SIMD3<Float>(Float(pose.place.x + lift * 0.2), Float(pose.place.y - lift * 0.3), 0.004)
        let flat = pose.turn.act([1, 0, 0])
        shadow.eulerAngles.z = atan2(flat.y, flat.x)
        let width = pose.size * (1 + lift * 0.09)
        shadow.simdScale = SIMD3(Float(width), Float(width), 1)
        shadow.opacity = max(0, min(1, 0.9 / (1 + lift * 0.5))) * fades * min(1, pose.size * 1.4)
        light.opacity = max(0, min(1, dip * 1.1 + (color == nil ? 0 : 0.45))) * fades * max(0, 1 - lift * 0.45)
        light.geometry?.firstMaterial?.multiply.contents = (color ?? flash).nsColor
    }
}

extension CapsuleColor {
    var nsColor: NSColor { NSColor(srgbRed: parts[0], green: parts[1], blue: parts[2], alpha: 1) }
}

/// The edge of a key, seen from above: some corners, with straight lines between them.
struct KeyOutline: Hashable {
    private struct Corner: Hashable {
        /// The middle of its arc.
        let middle: SIMD2<Double>
        /// Where the arc starts, in quarters of a turn.
        let start: Double
        /// It turns to the other side, as in the middle of an L.
        var isInner = false
    }

    let half: SIMD2<Double>
    let radius: Double
    private let corners: [Corner]
    /// The whole edge can be seen from here.
    private let heart: SIMD2<Double>
    private static let steps = 9

    init(half: SIMD2<Double>, radius: Double) {
        let radius = min(radius, half.x, half.y), x = half.x - radius, y = half.y - radius
        self.half = half
        self.radius = radius
        corners = [Corner(middle: [x, y], start: 0), Corner(middle: [-x, y], start: 1), Corner(middle: [-x, -y], start: 2), Corner(middle: [x, -y], start: 3)]
        heart = [0, 0]
    }

    /// An L upside down: the lower part starts later, by `notch`, and the upper one is as high as `upper`.
    init(half: SIMD2<Double>, radius: Double, notch: Double, upper: Double) {
        let x = half.x - radius, y = half.y - radius, middle = half.y - upper
        self.half = half
        self.radius = radius
        corners = [
            Corner(middle: [x, y], start: 0), Corner(middle: [-x, y], start: 1), Corner(middle: [-x, middle + radius], start: 2),
            Corner(middle: [-half.x + notch - radius, middle - radius], start: 1, isInner: true),
            Corner(middle: [-x + notch, -y], start: 2), Corner(middle: [x, -y], start: 3)
        ]
        heart = [notch / 2, half.y - upper / 2]
    }

    /// The edge, closer to the middle by `inset`, or as small as `size`. With where each point looks.
    func points(inset: Double = 0, size: Double = 1) -> [(place: SIMD2<Double>, out: SIMD2<Double>)] {
        var points = corners.flatMap { corner in
            (0...Self.steps).map { step in
                let part = Double(step) / Double(Self.steps), angle = (corner.start + (corner.isInner ? -part : part)) * .pi / 2
                let away = SIMD2(cos(angle), sin(angle)), place = corner.middle + away * (corner.isInner ? radius + inset : max(0, radius - inset))
                return (place: heart + (place - heart) * size, out: corner.isInner ? -away : away)
            }
        }
        points.append(points[0])
        return points
    }

    func path(_ change: CGAffineTransform) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points().map { CGPoint(x: $0.place.x, y: $0.place.y) }, transform: change)
        path.closeSubpath()
        return path
    }
}

/// The shapes, made of points.
enum KeyShape {
    /// A low cap with soft edges and a flat face, a little hollow, as on the keyboard of a MacBook.
    static func cap(_ outline: KeyOutline, depth: Double) -> SCNGeometry {
        let bevel = min(0.55 * outline.radius, depth * 0.3), taper = min(0.12 * outline.radius, 0.03), hollow = 0.035 * outline.half.y, top = depth / 2, edge = taper + bevel
        // From the middle of the bottom to that of the face: how far from the edge or how small, how high, and where it looks.
        var profile: [(inset: Double, size: Double, height: Double, out: Double, up: Double)] = [
            (0.1 * outline.radius, 0, -top, 0, -1), (0.1 * outline.radius, 1, -top, 0, -1), (0.1 * outline.radius, 1, -top, 0.6, -0.8),
            (0, 1, -top + depth * 0.1, 1, 0), (taper, 1, top - bevel, 0.998, 0.06)
        ]
        for index in 0...6 {
            let angle = Double(index) / 6 * .pi / 2
            profile.append((taper + bevel * (1 - cos(angle)), 1, top - bevel + bevel * sin(angle), cos(angle), sin(angle)))
        }
        for index in 1...6 {
            let size = 1 - Double(index) / 6
            profile.append((edge, size, top - hollow * (1 - size * size), 0, 1))
        }
        var points: [SCNVector3] = [], normals: [SCNVector3] = [], places: [CGPoint] = [], corners: [Int32] = [], width: Int32 = 0
        for ring in profile {
            let length = (ring.out * ring.out + ring.up * ring.up).squareRoot(), edge = outline.points(inset: ring.inset, size: ring.size)
            width = Int32(edge.count)
            for point in edge {
                points.append(SCNVector3(point.place.x, point.place.y, ring.height))
                // The face looks a little to its middle, all around: following the edge it would be folded as an envelope.
                let isFace = ring.up == 1 && ring.out == 0
                let look = isFace ? simd_normalize(SIMD3(-0.045 * point.place.x / outline.half.x, -0.045 * point.place.y / outline.half.y, 1))
                    : SIMD3(point.out.x * ring.out, point.out.y * ring.out, ring.up) / length
                normals.append(SCNVector3(look.x, look.y, look.z))
                places.append(CGPoint(x: 0.5 + point.place.x / outline.half.x / 2, y: 0.5 - point.place.y / outline.half.y / 2))
            }
        }
        for ring in 0..<Int32(profile.count - 1) {
            for turn in 0..<width - 1 {
                let first = ring * width + turn, above = first + width
                corners += [first, first + 1, above, first + 1, above + 1, above]
            }
        }
        return SCNGeometry(
            sources: [SCNGeometrySource(vertices: points), SCNGeometrySource(normals: normals), SCNGeometrySource(textureCoordinates: places)],
            elements: [SCNGeometryElement(indices: corners, primitiveType: .triangles)]
        )
    }

    /// A flat picture, which gives no light and takes none.
    static func plane(_ picture: NSImage, width: Double, height: Double) -> SCNNode {
        let plane = SCNPlane(width: width, height: height)
        plane.firstMaterial?.lightingModel = .constant
        plane.firstMaterial?.diffuse.contents = picture
        plane.firstMaterial?.diffuse.mipFilter = .linear
        plane.firstMaterial?.writesToDepthBuffer = false
        plane.firstMaterial?.blendMode = .alpha
        return SCNNode(geometry: plane)
    }
}

/// The pictures on the keys and under them.
@MainActor
enum KeyPicture {
    static let black = NSColor(srgbRed: 0.035, green: 0.035, blue: 0.04, alpha: 1)
    private static var made: [String: NSImage] = [:]

    static func draw(_ size: CGSize, _ content: (CGContext) -> Void) -> NSImage {
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ), let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return NSImage(size: size) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        content(context.cgContext)
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: size)
        image.addRepresentation(bitmap)
        return image
    }

    private static func once(_ name: String, _ make: () -> NSImage) -> NSImage {
        if let image = made[name] { return image }
        let image = make()
        made[name] = image
        return image
    }

    /// Frees the pictures when the introduction ends.
    static func forget() { made = [:] }

    static func face(_ legend: MacKeyboard.Legend, _ outline: KeyOutline, fill: NSColor?, ink: NSColor, isLarge: Bool = false) -> NSImage {
        once("face-\(legend)-\(outline.hashValue)-\(fill?.description ?? "")-\(ink.description)") {
            // A row of keys is as high as an ordinary key, also for those that are lower or on two rows.
            let unit = isLarge ? 236.0 : 340, width = 2 * outline.half.x * unit, height = 2 * outline.half.y * unit
            return draw(CGSize(width: width, height: height)) { context in
                if let fill {
                    context.setFillColor(fill.cgColor)
                    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
                }
                write(legend, in: CGSize(width: width, height: height), line: isLarge ? height : 2 * KeyDesk.key.y * unit, ink: ink, context)
            }
        }
    }

    /// `line` is how high an ordinary key is.
    private static func write(_ legend: MacKeyboard.Legend, in size: CGSize, line: Double, ink: NSColor, _ context: CGContext) {
        /// `x` and `y` are the middle, unless it is put against a side.
        func text(_ text: String, _ height: Double, x: Double, y: Double, side: Double = 0, weight: NSFont.Weight = .medium) {
            let label = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: height * line, weight: weight), .foregroundColor: ink]), box = label.size()
            label.draw(at: CGPoint(x: x - box.width * (side + 1) / 2, y: y - box.height / 2))
        }
        func symbol(_ name: String, _ height: Double, x: Double, y: Double) {
            let look = NSImage.SymbolConfiguration(pointSize: height * line, weight: .medium).applying(.init(paletteColors: [ink]))
            guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(look) else { return }
            image.draw(in: CGRect(x: x - image.size.width / 2, y: y - image.size.height / 2, width: image.size.width, height: image.size.height))
        }
        let middle = size.width / 2, margin = 0.15 * line
        switch legend {
        case .letter(let letter): text(letter, 0.38, x: middle, y: size.height / 2)
        case .large(let words): text(words, words.count > 2 ? 0.2 : 0.34, x: middle, y: size.height / 2, weight: .semibold)
        case .pair(let above, let below):
            text(above, 0.27, x: middle, y: 0.7 * line)
            text(below, 0.27, x: middle, y: 0.31 * line)
        case .word(let word, let isRight):
            let isDrawing = word.count == 1
            text(word, isDrawing ? 0.32 : 0.19, x: isRight ? size.width - margin : margin, y: (isDrawing ? 0.28 : 0.24) * line, side: isRight ? 1 : -1)
        case .sign(let sign, let word, let isRight):
            text(sign, 0.27, x: isRight ? margin : size.width - margin, y: 0.72 * line, side: isRight ? -1 : 1)
            text(word, 0.185, x: isRight ? margin * 0.8 : size.width - margin * 0.8, y: 0.24 * line, side: isRight ? -1 : 1)
        case .function(let name, let word):
            symbol(name, 0.21, x: middle, y: 0.6 * line)
            text(word, 0.14, x: middle, y: 0.22 * line)
        case .arrow(let way): symbol("arrowtriangle.\(way).fill", 0.13, x: middle, y: size.height / 2)
        case .globe:
            text("fn", 0.2, x: size.width - margin, y: 0.72 * line, side: 1)
            symbol("globe", 0.2, x: margin + 0.11 * line, y: 0.26 * line)
        case .touchID:
            context.setStrokeColor(ink.withAlphaComponent(0.22).cgColor)
            context.setLineWidth(0.02 * line)
            context.strokeEllipse(in: CGRect(x: middle - 0.3 * line, y: 0.2 * line, width: 0.6 * line, height: 0.6 * line))
        case .blank: break
        }
    }

    /// Only the soft part: the shape that casts it is drawn outside the picture.
    static func shadow(_ outline: KeyOutline) -> NSImage {
        once("shadow-\(outline.hashValue)") {
            let half = outline.half, unit = 64 / half.y, width = 2 * (half.x + half.y) * unit, height = 4 * half.y * unit
            return draw(CGSize(width: width, height: height)) { context in
                context.setShadow(offset: CGSize(width: 5000, height: 0), blur: 40, color: NSColor.black.withAlphaComponent(0.85).cgColor)
                context.addPath(outline.path(CGAffineTransform(translationX: width / 2 - 5000, y: height / 2).scaledBy(x: unit, y: unit)))
                context.fillPath()
            }
        }
    }

    static var glow: NSImage {
        once("glow") {
            draw(CGSize(width: 256, height: 256)) { context in
                let colors = [NSColor.white, NSColor.white.withAlphaComponent(0.35), .clear].map(\.cgColor) as CFArray
                guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.45, 1]) else { return }
                context.drawRadialGradient(gradient, startCenter: CGPoint(x: 128, y: 128), startRadius: 0, endCenter: CGPoint(x: 128, y: 128), endRadius: 128, options: [])
            }
        }
    }

    /// The edge of a wave.
    static var ring: NSImage {
        once("ring") {
            draw(CGSize(width: 1024, height: 1024)) { context in
                context.setShadow(offset: .zero, blur: 34, color: NSColor.white.cgColor)
                context.setStrokeColor(NSColor.white.cgColor)
                context.setLineWidth(9)
                context.strokeEllipse(in: CGRect(x: 60, y: 60, width: 904, height: 904))
            }
        }
    }

    /// What the keys reflect: a dark room with soft lamps in the colors of the app.
    static var room: NSImage {
        once("room") {
            draw(CGSize(width: 1024, height: 512)) { context in
                context.setFillColor(NSColor(white: 0.02, alpha: 1).cgColor)
                context.fill(CGRect(x: 0, y: 0, width: 1024, height: 512))
                func lamp(_ color: NSColor, _ x: Double, _ y: Double, _ width: Double, _ height: Double, blur: Double) {
                    context.setShadow(offset: .zero, blur: blur, color: color.cgColor)
                    context.setFillColor(color.cgColor)
                    context.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerWidth: height / 2, cornerHeight: height / 2, transform: nil))
                    context.fillPath()
                }
                lamp(.white, 380, 400, 264, 46, blur: 50)
                lamp(.white, 0, 410, 120, 40, blur: 50)
                lamp(CapsuleColor.sky.nsColor, 40, 230, 190, 90, blur: 70)
                lamp(CapsuleColor.pink.nsColor, 790, 230, 190, 90, blur: 70)
                lamp(CapsuleColor.sun.nsColor, 270, 110, 150, 44, blur: 60)
                lamp(CapsuleColor.coral.nsColor, 600, 110, 150, 44, blur: 60)
                lamp(CapsuleColor.leaf.nsColor, 440, 40, 140, 30, blur: 50)
            }
        }
    }
}

extension NSFont {
    /// The wide letters of the introduction, close to those of the website.
    static func introduction(size: Double, weight: NSFont.Weight = .bold) -> NSFont {
        let font = NSFont.systemFont(ofSize: size, weight: weight)
        let traits: [NSFontDescriptor.TraitKey: Any] = [.width: 0.4, .weight: weight.rawValue]
        return NSFont(descriptor: font.fontDescriptor.addingAttributes([.traits: traits]), size: size) ?? font
    }
}
