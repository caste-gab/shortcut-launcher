import Accelerate
import AVFAudio
import Foundation

// Makes the music of the introduction from nothing: every sound is calculated here, without recordings or samples.
//
//   swiftc -O scripts/make-music.swift -o /tmp/make-music && /tmp/make-music Assets/introduction.m4a
//
// The pieces are one after the other in the file: `MusicPiece`, in the app, knows where. The time of the music is that
// of the pictures, so what is written here as "two beats after the keys" is also in Introduction.swift.

typealias Samples = [Float]

let rate = 48_000.0
/// 96 beats each minute: the two keys take two of them to become the capsule.
let beat = 0.625, step = beat / 4, bar = beat * 4

func hertz(_ note: Double) -> Double { 440 * pow(2, (note - 69) / 12) }
func count(_ seconds: Double) -> Int { Int((seconds * rate).rounded()) }

/// The same numbers every time.
struct Chance {
    private var state: UInt64
    init(_ seed: Int) {
        state = UInt64(seed + 1) &* 0x9E37_79B9_7F4A_7C15 | 1
        for _ in 0..<8 { _ = next() }
    }

    mutating func next(_ low: Double = -1, _ high: Double = 1) -> Double {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return low + (high - low) * Double(state >> 11) / Double(1 << 53)
    }
}

// MARK: Tools

struct Sound {
    var left: Samples
    var right: Samples

    init(_ seconds: Double) {
        left = Samples(repeating: 0, count: count(seconds))
        right = left
    }

    /// From -1, on the left, to 1.
    mutating func add(_ tone: Samples, at time: Double, _ gain: Double = 1, pan: Double = 0) {
        let start = count(time), angle = (pan + 1) * .pi / 4
        let toLeft = Float(gain * cos(angle) * 2.0.squareRoot()), toRight = Float(gain * sin(angle) * 2.0.squareRoot())
        for index in max(0, -start)..<max(max(0, -start), min(tone.count, left.count - start)) {
            left[start + index] += tone[index] * toLeft
            right[start + index] += tone[index] * toRight
        }
    }

    mutating func add(_ other: Sound, at time: Double = 0, _ gain: Double = 1) {
        let start = count(time), gain = Float(gain)
        for index in max(0, -start)..<max(max(0, -start), min(other.left.count, left.count - start)) {
            left[start + index] += other.left[index] * gain
            right[start + index] += other.right[index] * gain
        }
    }

    func each(_ change: (Samples) -> Samples) -> Sound {
        var sound = self
        sound.left = change(left)
        sound.right = change(right)
        return sound
    }

    func part(from start: Double, for length: Double) -> Sound {
        each { Samples($0[count(start)..<count(start) + count(length)]) }
    }
}

func tone(_ seconds: Double, _ value: (Double) -> Double) -> Samples {
    (0..<count(seconds)).map { Float(value(Double($0) / rate)) }
}

func shaped(_ sound: Samples, _ level: (Double) -> Double) -> Samples {
    sound.indices.map { sound[$0] * Float(level(Double($0) / rate)) }
}

/// Takes away the click of what ends too early.
func ended(_ sound: Samples, over seconds: Double) -> Samples {
    let total = Double(sound.count) / rate
    return shaped(sound) { time in
        let left = min(1, max(0, (total - time) / seconds))
        return left * left * (3 - 2 * left)
    }
}

func noise(_ seconds: Double, _ seed: Int) -> Samples {
    var chance = Chance(seed)
    return (0..<count(seconds)).map { _ in Float(chance.next()) }
}

enum Pass { case low, high, band }

/// A filter whose frequency can change with the time.
func filtered(_ sound: Samples, _ pass: Pass, sharpness: Double = 0.707, _ frequency: (Double) -> Double) -> Samples {
    var first = 0.0, second = 0.0, a1 = 0.0, a2 = 0.0, a3 = 0.0
    let damping = 1 / sharpness
    var output = sound
    for index in sound.indices {
        if index % 32 == 0 {
            let slope = tan(.pi * min(frequency(Double(index) / rate), rate * 0.45) / rate)
            a1 = 1 / (1 + slope * (slope + damping))
            a2 = slope * a1
            a3 = slope * a2
        }
        let input = Double(sound[index]), rest = input - second
        let band = a1 * first + a2 * rest, low = second + a2 * first + a3 * rest
        first = 2 * band - first
        second = 2 * low - second
        output[index] = Float(pass == .low ? low : pass == .band ? band * damping : input - damping * band - low)
    }
    return output
}

/// What a sound becomes in a room, given what the room answers to a single clap.
func convolved(_ sound: Samples, with room: Samples) -> Samples {
    let power = vDSP_Length(ceil(log2(Double(sound.count + room.count)))), size = 1 << Int(power)
    guard let setup = vDSP_create_fftsetup(power, FFTRadix(kFFTRadix2)) else { fatalError("No memory") }
    defer { vDSP_destroy_fftsetup(setup) }
    var real = sound + Samples(repeating: 0, count: size - sound.count), imaginary = Samples(repeating: 0, count: size)
    var roomReal = room + Samples(repeating: 0, count: size - room.count), roomImaginary = Samples(repeating: 0, count: size)
    real.withUnsafeMutableBufferPointer { real in
        imaginary.withUnsafeMutableBufferPointer { imaginary in
            roomReal.withUnsafeMutableBufferPointer { roomReal in
                roomImaginary.withUnsafeMutableBufferPointer { roomImaginary in
                    var sound = DSPSplitComplex(realp: real.baseAddress!, imagp: imaginary.baseAddress!)
                    var room = DSPSplitComplex(realp: roomReal.baseAddress!, imagp: roomImaginary.baseAddress!)
                    vDSP_fft_zip(setup, &sound, 1, power, FFTDirection(FFT_FORWARD))
                    vDSP_fft_zip(setup, &room, 1, power, FFTDirection(FFT_FORWARD))
                    vDSP_zvmul(&sound, 1, &room, 1, &sound, 1, vDSP_Length(size), 1)
                    vDSP_fft_zip(setup, &sound, 1, power, FFTDirection(FFT_INVERSE))
                }
            }
        }
    }
    return real.prefix(sound.count).map { $0 / Float(size) }
}

/// The answer of a large and soft room: noise that dies, the high sounds sooner than the low ones.
func room(_ seconds: Double, _ seed: Int) -> Samples {
    var tail = filtered(noise(seconds, seed), .low) { 9_500 * exp(-$0 / 0.6) + 1_000 }
    tail = filtered(tail, .high) { _ in 210 }
    tail = shaped(tail) { (1 - exp(-$0 / 0.02)) * exp(-6.9 * $0 / seconds) }
    var chance = Chance(seed + 100)
    for index in 0..<9 { tail[count(0.008 + 0.0072 * Double(index) + chance.next(0, 0.004))] += Float(chance.next(-1, 1) * 0.5) }
    // As loud as what enters it, where the notes are.
    let notes = filtered(filtered(tail, .high) { _ in 250 }, .low) { _ in 2_000 }
    let energy = (notes.reduce(0) { $0 + $1 * $1 } * Float(rate / 2 / 1_750)).squareRoot()
    return ended(tail.map { $0 / energy }, over: 0.2)
}

let rooms = (left: room(2.9, 1), right: room(2.9, 2)), smallRooms = (left: room(0.5, 3), right: room(0.5, 4))

func inRoom(_ sound: Sound, small: Bool = false) -> Sound {
    var wet = sound
    wet.left = convolved(sound.left, with: small ? smallRooms.left : rooms.left)
    wet.right = convolved(sound.right, with: small ? smallRooms.right : rooms.right)
    return wet
}

/// Echoes that go from one side to the other, each one softer and darker.
func echoes(of sound: Sound, every seconds: Double, again: Double) -> Sound {
    var answer = sound
    let delay = count(seconds), soft = 1 - exp(-2 * .pi * 3_200 / rate), deep = 1 - exp(-2 * .pi * 260 / rate)
    var lows = (0.0, 0.0), floors = (0.0, 0.0)
    for index in sound.left.indices {
        guard index >= delay else {
            answer.left[index] = 0
            answer.right[index] = 0
            continue
        }
        let input = Double(sound.left[index - delay] + sound.right[index - delay]) / 2
        lows.0 += (input + again * Double(answer.right[index - delay]) - lows.0) * soft
        lows.1 += (again * Double(answer.left[index - delay]) - lows.1) * soft
        floors.0 += (lows.0 - floors.0) * deep
        floors.1 += (lows.1 - floors.1) * deep
        answer.left[index] = Float(lows.0 - floors.0)
        answer.right[index] = Float(lows.1 - floors.1)
    }
    return answer
}

// MARK: Instruments

/// A bar of wood that is hit with something soft.
func mallet(_ note: Double, _ strength: Double) -> Samples {
    let frequency = hertz(note), long = pow(262 / frequency, 0.35)
    let overtones = [(1.0, 1.0, 0.36), (2.0, 0.07, 0.2), (3.93, 0.17 * strength, 0.07), (9.4, 0.045 * strength, 0.026)]
        .filter { frequency * $0.0 < 16_000 }
    let body = tone(1.9 * long) { time in
        overtones.reduce(0) { $0 + $1.1 * exp(-time / ($1.2 * long)) * sin(2 * .pi * frequency * $1.0 * time) }
    }
    return ended(body.map { $0 * Float(strength) }, over: 0.2)
}

/// A string that is plucked: its overtones start together, and the high ones die first.
func string(_ note: Double) -> Samples {
    let frequency = hertz(note), long = pow(262 / frequency, 0.4)
    let overtones: [(Double, Double, Double)] = (1...22).compactMap { index in
        let number = Double(index), high = number * frequency * (1 + 0.00022 * number * number).squareRoot()
        return high < 15_000 ? (high, abs(sin(.pi * number * 0.4)) / pow(number, 1.4), 0.9 * long / (1 + 0.5 * (number - 1))) : nil
    }
    var body = tone(2.4) { time in
        min(1, time / 0.0012) * overtones.reduce(0) { $0 + $1.1 * exp(-time / $1.2) * sin(2 * .pi * $1.0 * time) }
    }
    let nail = filtered(noise(0.02, Int(note)), .band, sharpness: 0.6) { _ in 2_800 }
    for index in nail.indices { body[index] += nail[index] * Float(0.22 * exp(-Double(index) / rate / 0.003)) }
    return body
}

/// The sound of the keys: wood and string together.
func key(_ note: Double) -> Samples {
    var sound = string(note).map { $0 * 0.6 }
    for (index, value) in mallet(note, 1).enumerated() where index < sound.count { sound[index] += value * 0.7 }
    return sound
}

/// A small bell with a warm body.
func bell(_ note: Double, _ strength: Double, ring: Double = 0.85) -> Sound {
    let frequency = hertz(note), overtone = frequency > 1_000 ? 5.0 : frequency > 500 ? 7.0 : 11.0
    func side(_ cents: Double) -> Samples {
        let turn = 2 * .pi * frequency * pow(2, cents / 1200)
        return ended(tone(ring * 3.6) { time in
            let shine = 0.26 * strength * exp(-time / 0.05) * sin(turn * overtone * time)
            let warmth = 0.62 * strength * exp(-time / 0.45) * sin(turn * time)
            return strength * (sin(turn * time + warmth + shine) * exp(-time / ring) + 0.16 * sin(2 * turn * time) * exp(-time / ring * 2.4))
        }, over: 0.3)
    }
    // The same in the middle, and a little out of tune at the sides.
    var sound = Sound(ring * 3.6)
    sound.add(side(0), at: 0, 0.74)
    sound.add(side(-4), at: 0, 0.3, pan: -1)
    sound.add(side(4), at: 0, 0.3, pan: 1)
    return sound
}

/// One turn of a wave with many overtones, those above `cutoff` softer and softer.
func wave(_ frequency: Double, cutoff: Double, _ seed: Int) -> Samples {
    var chance = Chance(seed), turn = [Double](repeating: 0, count: 2049)
    for overtone in 1...max(1, min(70, Int(11_000 / frequency))) {
        let part = Double(overtone) * frequency / cutoff, gain = 1 / Double(overtone) / (1 + part * part * part * part).squareRoot(), phase = chance.next(0, 2 * .pi)
        for index in turn.indices { turn[index] += gain * sin(2 * .pi * Double(overtone * index) / 2048 + phase) }
    }
    return turn.map { Float($0) }
}

/// A wide and slow chord. `opening` goes from 0, dark, to 1.
func pad(_ notes: [Double], for length: Double, attack: Double, release: Double, _ seed: Int, opening: (Double) -> Double) -> Sound {
    var sound = Sound(length + release)
    for (index, note) in notes.enumerated() {
        let frequency = hertz(note), dark = wave(frequency, cutoff: 430, seed * 7 + index), bright = wave(frequency, cutoff: 2_500, seed * 7 + index)
        // Many voices that are never still, as in an orchestra: a few of them would sound like an organ.
        for voice in 0..<6 {
            var chance = Chance(seed * 100 + index * 10 + voice), phase = chance.next(0, 2048)
            let cents = [-13, -7.5, -2.5, 2, 8, 12.5][voice] + chance.next(-1.5, 1.5), drift = 2 * .pi * chance.next(0.2, 0.7), start = chance.next(0, 6)
            let breath = 2 * .pi * chance.next(0.13, 0.42), pan = [-0.9, 0.5, -0.2, 0.25, -0.55, 0.9][voice] * (index % 2 == 0 ? 1 : -1), angle = (pan + 1) * .pi / 4
            var open: Float = 0, level: Float = 0, speed = 0.0
            for place in sound.left.indices {
                if place % 48 == 0 {
                    let time = Double(place) / rate
                    open = Float(min(1, max(0, opening(time))))
                    let rise = min(1, time / attack), fall = min(1, max(0, (length + release - time) / release))
                    level = Float(sin(rise * .pi / 2) * sin(fall * .pi / 2) * (1 + 0.38 * sin(breath * time + 2 * start)))
                    speed = frequency * pow(2, (cents + 3.5 * sin(drift * time + start)) / 1200) * 2048 / rate
                }
                let whole = Int(phase), part = Float(phase - Double(whole))
                let low = dark[whole] + (dark[whole + 1] - dark[whole]) * part, high = bright[whole] + (bright[whole + 1] - bright[whole]) * part
                let value = (low + (high - low) * open) * level
                sound.left[place] += value * Float(cos(angle))
                sound.right[place] += value * Float(sin(angle))
                phase += speed
                if phase >= 2048 { phase -= 2048 }
            }
        }
    }
    let gain = Float(1 / Double(notes.count * 4).squareRoot())
    return sound.each { $0.map { $0 * gain } }
}

func bass(_ note: Double, for length: Double, _ strength: Double) -> Samples {
    let frequency = hertz(note)
    var turn = 0.0
    return tone(length + 0.09) { time in
        turn += 2 * .pi * frequency * (1 + 0.05 * exp(-time / 0.012)) / rate
        let string = sin(turn) + 0.36 * sin(2 * turn + 0.4) + 0.13 * sin(3 * turn)
        let level = min(1, time / 0.006) * (0.6 + 0.4 * exp(-time / 0.2)) * min(1, max(0, (length + 0.09 - time) / 0.09))
        // Pushed a little, so it can be heard also from small speakers.
        return tanh(1.7 * strength * level * string) * 0.7
    }
}

func kick(_ strength: Double) -> Samples {
    var turn = 0.0
    let body = tone(0.5) { time in
        turn += 2 * .pi * (47 + 92 * exp(-time / 0.032)) / rate
        return strength * tanh(1.5 * sin(turn) * exp(-time / 0.15)) * 0.8
    }
    let skin = filtered(noise(0.02, 40), .low) { _ in 2_400 }
    return ended(body.indices.map { body[$0] + ($0 < skin.count ? skin[$0] * Float(0.22 * strength * exp(-Double($0) / rate / 0.003)) : 0) }, over: 0.05)
}

/// Two fingers.
func snap(_ strength: Double, _ seed: Int) -> Samples {
    let air = noise(0.25, seed)
    let low = filtered(air, .band, sharpness: 1.7) { _ in 1_650 }, high = filtered(air, .band, sharpness: 1.4) { _ in 3_300 }
    return ended(air.indices.map { index in
        let time = Double(index) / rate
        let fingers = [0, 0.011, 0.021].reduce(0.0) { $0 + (time >= $1 ? exp(-(time - $1) / 0.0035) : 0) } + (time > 0.021 ? 0.5 * exp(-(time - 0.021) / 0.045) : 0)
        return Float(strength * fingers) * (low[index] + 0.45 * high[index])
    }, over: 0.05)
}

func shaker(_ strength: Double, _ seed: Int) -> Samples {
    let grains = filtered(noise(0.12, seed), .band, sharpness: 0.8) { _ in 7_800 }
    return ended(shaped(grains) { strength * min(1, $0 / 0.011) * exp(-max(0, $0 - 0.011) / 0.024) }, over: 0.02)
}

/// A key that touches the desk. A larger one is lower and longer.
func tap(size: Double, _ seed: Int) -> Samples {
    var chance = Chance(seed)
    let parts = [(285.0, 0.026, 0.62), (610, 0.015, 0.5), (1_180, 0.008, 0.36), (2_250, 0.005, 0.2), (3_900, 0.0032, 0.08)].map {
        ($0.0 / size * chance.next(0.94, 1.06), $0.1 * size, $0.2)
    }
    let surface = filtered(noise(0.02, seed), .band, sharpness: 0.7) { _ in 2_000 / size }
    return ended(tone(0.16 * size) { time in
        parts.reduce(0) { $0 + $1.2 * exp(-time / $1.1) * sin(2 * .pi * $1.0 * time) }
            + (Int(time * rate) < surface.count ? Double(surface[Int(time * rate)]) * 0.5 * exp(-time / 0.002) : 0)
    }, over: 0.03)
}

/// Air that rises up to `peak`, and stops.
func riser(from low: Double, to high: Double, peak: Double, _ seed: Int) -> Sound {
    var sound = Sound(peak + 0.2)
    func side(_ seed: Int) -> Samples {
        let air = filtered(noise(peak + 0.2, seed), .band, sharpness: 1.1) { low * pow(high / low, min(1, $0 / peak)) }
        return shaped(air) { $0 < peak ? pow($0 / peak, 2.2) : exp(-($0 - peak) / 0.03) }
    }
    sound.left = side(seed)
    sound.right = side(seed + 1)
    return sound
}

/// The two large keys that hit the desk.
func blow(_ strength: Double) -> Samples {
    var turn = 0.0
    let deep = tone(2.2) { time in
        turn += 2 * .pi * (41 + 74 * exp(-time / 0.05)) / rate
        return tanh(1.8 * sin(turn) * exp(-time / 0.5)) * 0.75
    }
    let air = filtered(noise(2.2, 60), .low) { 160 + 1_100 * exp(-$0 / 0.12) }, key = tap(size: 2.4, 61), other = tap(size: 1.9, 62)
    return ended(deep.indices.map { index in
        let time = Double(index) / rate
        let keys = (index < key.count ? key[index] : 0) * 0.5 + (index >= 200 && index - 200 < other.count ? other[index - 200] : 0) * 0.35
        return Float(strength) * (deep[index] + air[index] * Float(0.5 * exp(-time / 0.22)) + keys)
    }, over: 0.4)
}

// MARK: The song

struct Chord {
    let bass: Double
    /// The note of the bass that leads to the next chord.
    let lead: Double
    let pad: [Double]
    /// Six notes, played on 1, 4, 7, 9, 12, 15 of the sixteen parts of a bar.
    let run: [Double]
}

/// D major. The high notes hardly move while the bass goes around them, and every note of the keys fits.
let chords = [
    Chord(bass: 38, lead: 37, pad: [57, 62, 64, 66], run: [62, 69, 76, 69, 74, 78]),
    Chord(bass: 35, lead: 33, pad: [54, 57, 62, 64], run: [59, 66, 74, 66, 71, 76]),
    Chord(bass: 31, lead: 31, pad: [55, 59, 62, 66], run: [55, 62, 71, 66, 69, 74]),
    Chord(bass: 33, lead: 40, pad: [57, 59, 62, 64], run: [57, 64, 71, 64, 69, 74]),
    Chord(bass: 42, lead: 42, pad: [57, 62, 64, 69], run: [54, 62, 69, 62, 74, 76]),
    Chord(bass: 43, lead: 42, pad: [55, 59, 62, 66], run: [55, 62, 69, 62, 71, 78]),
    Chord(bass: 40, lead: 35, pad: [55, 59, 62, 66], run: [52, 59, 67, 62, 66, 74]),
    Chord(bass: 33, lead: 37, pad: [55, 59, 62, 64], run: [57, 62, 67, 64, 71, 76])
]
let accents = [(0, 1.0), (3, 0.68), (6, 0.86), (8, 0.78), (11, 0.62), (14, 0.9)]

/// The bars from the fifth on are repeated: sixteen of them.
let firstRepeated = 4, repeated = 16

/// What the small bells sing, as bar, part of the bar, note, and how strong. Three quick notes, then a long one.
let melody: [(Int, Int, Double, Double)] = [
    (4, 8, 78, 0.62), (4, 11, 81, 0.7), (4, 14, 83, 0.74), (5, 0, 81, 0.86), (5, 6, 78, 0.7),
    (6, 8, 76, 0.62), (6, 11, 78, 0.68), (6, 14, 81, 0.72), (7, 0, 76, 0.84), (7, 6, 74, 0.68),
    (8, 8, 78, 0.64), (8, 11, 81, 0.72), (8, 14, 83, 0.78), (9, 0, 86, 0.9), (9, 6, 83, 0.72), (9, 10, 81, 0.7),
    (10, 8, 83, 0.66), (10, 11, 81, 0.68), (10, 14, 78, 0.68), (11, 0, 76, 0.84),
    // Then they rest, and only mark the time.
    (12, 0, 81, 0.5), (13, 0, 83, 0.5), (14, 0, 78, 0.5), (15, 0, 76, 0.5), (15, 8, 81, 0.46),
    (16, 8, 78, 0.64), (16, 11, 81, 0.72), (16, 14, 83, 0.78), (17, 0, 86, 0.9), (17, 6, 88, 0.72), (17, 10, 86, 0.66),
    (18, 8, 83, 0.66), (18, 11, 81, 0.68), (18, 14, 78, 0.68), (19, 0, 81, 0.84), (19, 10, 76, 0.6)
]

/// Goes down at every beat of the drum and comes back, so there is room for it.
func ducked(_ sound: Sound, at kicks: [Double], by depth: Double) -> Sound {
    var gain = Samples(repeating: 1, count: sound.left.count)
    let length = count(0.34)
    for kick in kicks {
        for index in 0..<length where count(kick) + index < gain.count {
            let part = Double(index) / Double(length), down = min(1, Double(index) / 240)
            gain[count(kick) + index] = min(gain[count(kick) + index], Float(1 - depth * down * (1 - part) * (1 - part)))
        }
    }
    return sound.each { side in side.indices.map { side[$0] * gain[$0] } }
}

/// The last touch, the same for every piece.
func finished(_ sound: Sound, _ level: Double = 1) -> Sound {
    sound.each { side in
        filtered(filtered(side, .high) { _ in 30 }, .low, sharpness: 0.6) { _ in 15_500 }.map { tanh($0 * Float(level) * 1.05) / 1.05 }
    }
}

/// While the two keys wait: chords without a rhythm, that ask for an answer. It repeats after 20 seconds.
func makeWaiting() -> Sound {
    let length = 20.0
    var dry = Sound(length * 2 + 4), wet = dry
    let places: [(bass: Double, pad: [Double])] = [(43, [55, 62, 66, 69, 74]), (45, [57, 62, 64, 69, 71]), (47, [57, 62, 66, 69, 74]), (43, [55, 59, 64, 69, 74])]
    let drops: [(Double, Double, Double)] = [
        (0, 78, 0.8), (3, 81, 0.6), (6.5, 86, 0.7), (8, 76, 0.7), (11, 83, 0.6), (14.5, 81, 0.66), (16, 78, 0.8), (19, 86, 0.6), (22.5, 88, 0.56), (24, 74, 0.76), (27, 81, 0.6), (29.5, 83, 0.6)
    ]
    let air = filtered(filtered(noise(length, 70), .low) { 700 + 420 * sin(2 * .pi * $0 / 10) }, .high) { _ in 260 }
    let otherAir = filtered(filtered(noise(length, 71), .low) { 700 - 420 * sin(2 * .pi * $0 / 10) }, .high) { _ in 260 }
    for turn in 0..<3 {
        let start = Double(turn) * length
        for (index, place) in places.enumerated() {
            let time = start + Double(index) * 5
            let chord = pad(place.pad, for: 5, attack: 1.7, release: 2, index + 10) { 0.24 + 0.34 * sin(.pi * min(1, $0 / 5)) }
            dry.add(chord, at: time, 0.046)
            wet.add(chord, at: time, 0.036)
            let deep = pad([place.bass], for: 5, attack: 1.4, release: 1.8, index + 20) { 0.12 + 0.1 * sin(.pi * min(1, $0 / 5)) }
            dry.add(deep, at: time, 0.026)
        }
        for (index, drop) in drops.enumerated() {
            let note = bell(drop.1, drop.2 * 0.7, ring: 1.4), side = [-0.5, 0.4, -0.2, 0.6][index % 4]
            for (sound, gain) in [(0, 0.022), (1, 0.05)] {
                if sound == 0 { dry.add(note, at: start + drop.0 * beat, gain) } else { wet.add(note.left, at: start + drop.0 * beat, gain, pan: side) }
            }
        }
        for (tone, side) in [(air, -1.0), (otherAir, 1.0)] { dry.add(tone, at: start, 0.009, pan: side) }
    }
    dry.add(inRoom(wet), 1)
    return finished(dry).part(from: length, for: length + 0.1)
}

/// From the moment when the two keys are down: a blow, the keys that become the capsule, and then the song.
func makeMain(_ hear: ((String, Sound) -> Void)? = nil) -> Sound {
    let opening = 2 * beat, bars = firstRepeated + repeated + 4
    let length = opening + Double(bars) * bar + 3
    typealias Take = (dry: Sound, room: Sound, echo: Sound)
    var scores: [String: [(inout Take) -> Void]] = [:]
    func play(_ name: String, _ sound: @autoclosure @escaping () -> Sound, at time: Double, _ gain: Double, room: Double = 0, echo: Double = 0) {
        scores[name, default: []].append { take in
            let sound = sound()
            take.dry.add(sound, at: time, gain)
            if room > 0 { take.room.add(sound, at: time, gain * room) }
            if echo > 0 { take.echo.add(sound, at: time, gain * echo) }
        }
    }
    func play(_ name: String, _ tone: @autoclosure @escaping () -> Samples, at time: Double, _ gain: Double, pan: Double = 0, room: Double = 0, echo: Double = 0) {
        func placed(_ tone: Samples) -> Sound {
            var sound = Sound(Double(tone.count) / rate)
            sound.add(tone, at: 0, pan: pan)
            return sound
        }
        play(name, placed(tone()), at: time, gain, room: room, echo: echo)
    }

    // The blow, and a small bell for each of the five waves on the desk.
    play("blow", blow(1), at: 0, 0.36, room: 0.14)
    for (index, note) in [74.0, 81, 86, 88, 93].enumerated() {
        play("bells", bell(note, 0.62 + 0.05 * Double(index), ring: 1.3), at: 0.1 + 0.07 * Double(index), 0.06, room: 0.8, echo: 0.3)
    }
    // A chord heard backwards, and air: they end where the capsule opens.
    var chord = Sound(1.6)
    for (index, note) in [62.0, 69, 74, 78, 81].enumerated() { chord.add(bell(note, 0.8), at: Double(index) * 0.012, 0.2) }
    let swell = inRoom(chord).part(from: 0, for: 0.95).each { Samples($0.reversed()) }
    play("rise", swell.each { shaped($0) { min(1, $0 / 0.3) } }, at: opening - 0.97, 0.4)
    play("rise", riser(from: 420, to: 6_500, peak: 0.92, 80), at: opening - 0.95, 0.085, room: 0.25)
    // It opens.
    for (index, note) in [62.0, 69, 74, 78, 81, 86].enumerated() {
        play("bells", bell(note, 0.85, ring: 1.6), at: opening + Double(index) * 0.016, 0.052, room: 0.6, echo: 0.35)
    }
    let fall = filtered(noise(1.4, 90), .low) { 6_500 * exp(-$0 / 0.3) + 300 }
    play("rise", shaped(fall) { exp(-$0 / 0.32) }, at: opening, 0.05, room: 0.5)

    // A bell when each example starts.
    for (time, notes) in [(4.0, [74.0, 86]), (8, [83, 86]), (14, [81, 88]), (20, [81, 86]), (28, [76, 83])] {
        for note in notes { play("bells", bell(note, 0.7, ring: 1.5), at: opening + time * beat, 0.034, room: 0.7, echo: 0.35) }
    }

    var kicks: [Double] = []
    for index in 0..<bars {
        let place = index < firstRepeated ? index : firstRepeated + (index - firstRepeated) % repeated
        let start = opening + Double(index) * bar, chord = chords[place % 8]
        let isQuiet = (12..<16).contains(place), isFull = place >= firstRepeated && !isQuiet
        var chance = Chance(1_000 + place)

        // The chords breathe with the music, and open more where it is full.
        let open = isQuiet ? 0.26 : place < 2 ? 0.36 + 0.08 * Double(place) : 0.55
        play("pad", pad(chord.pad, for: bar, attack: index == 0 ? 0.16 : 0.3, release: 0.9, place) { open + 0.12 * sin(.pi * min(1, $0 / bar)) }, at: start, 0.044, room: 0.55)

        // The drum.
        let drums = isQuiet ? (place == 15 ? [0, 10] : [0]) : place == 0 ? [0] : place % 2 == 0 ? [0, 10] : [0, 7, 10]
        for part in drums {
            let time = start + Double(part) * step
            kicks.append(time)
            play("kick", kick(part == 0 ? 1 : 0.8), at: time, isQuiet ? 0.13 : 0.22)
        }
        if isFull { for part in [4, 12] { play("snap", snap(0.95, place * 10 + part), at: start + Double(part) * step - 0.008, 0.4, pan: 0.12, room: 0.5) } }
        if place == 11 || place == 19 { for (part, strength) in [(14, 0.5), (15, 0.7)] { play("snap", snap(strength, place * 10 + part), at: start + Double(part) * step, 0.26, pan: 0.12, room: 0.6) } }
        if place > 0 {
            for part in 0..<16 where !isQuiet || part % 2 == 0 {
                let strength = [0.9, 0.36, 0.62, 0.4][part % 4] * chance.next(0.85, 1.1) * (place == 1 ? 0.6 : 1) * (isQuiet ? 0.6 : 1)
                play("shaker", shaker(strength, 3_000 + place * 16 + part), at: start + Double(part) * step + chance.next(-0.004, 0.004), 0.1, pan: -0.3, room: 0.12)
            }
        }
        // Small keys keep the time, between one beat and the other.
        if isFull {
            for part in [2, 6, 10, 13, 14] {
                play("keys", tap(size: chance.next(0.7, 0.86), 500 + (place * 5 + part) % 7), at: start + Double(part) * step + chance.next(-0.003, 0.003), 0.15 * (part == 13 ? 0.5 : 1) * chance.next(0.8, 1.1), pan: 0.42, room: 0.25)
            }
        }

        // The bass.
        let line: [(Int, Double, Double, Double)] = isQuiet || place == 0
            ? [(0, chord.bass, 14, 0.8)]
            : [(0, chord.bass, 5.4, 0.95), (6, chord.bass, 1.5, 0.55), (10, chord.bass + (place % 4 == 1 ? 12 : 0), 3.2, 0.8), (14, chord.lead, 1.7, 0.5)]
        for (part, note, long, strength) in line { play("bass", bass(note, for: long * step, strength), at: start + Double(part) * step, 0.14) }

        // The bars of wood.
        for (index, (part, strength)) in accents.enumerated() {
            let strength = strength * chance.next(0.88, 1.06) * (place == 0 ? 0.7 : 1)
            play("wood", mallet(chord.run[index], strength), at: start + Double(part) * step + chance.next(-0.003, 0.003), 0.145, pan: [-0.35, 0.1, 0.3, -0.15, 0.2, 0.4][index], room: 0.3, echo: 0.34)
        }
        for note in melody where note.0 == place {
            play("melody", bell(note.2, note.3), at: start + Double(note.1) * step, 0.075, room: 0.5, echo: 0.35)
        }
    }

    // All the instruments at the same time, each on its own.
    let names = scores.keys.sorted(), beats = kicks, lock = NSLock()
    var song = Sound(length)
    DispatchQueue.concurrentPerform(iterations: names.count) { index in
        let name = names[index]
        var take: Take = (Sound(length), Sound(length), Sound(length))
        for note in scores[name] ?? [] { note(&take) }
        let echo = echoes(of: take.echo, every: 3 * step, again: 0.42)
        take.dry.add(echo)
        take.room.add(echo, 0.35)
        take.dry.add(inRoom(take.room))
        let sound = name == "pad" || name == "wood" ? ducked(take.dry, at: beats, by: name == "pad" ? 0.42 : 0.16) : take.dry
        lock.withLock {
            song.add(sound)
            hear?(name, sound)
        }
    }
    return finished(song).part(from: 0, for: opening + Double(bars - 2) * bar + 0.1)
}

/// Everything goes to the icon: it rises with the keys, which are all there after 1.75 seconds, and waits.
func makeRise() -> Sound {
    var dry = Sound(3), wet = dry
    let peak = 1.75
    let chord = pad([57, 62, 64, 67, 71], for: 2.75, attack: 0.7, release: 0.2, 30) { $0 < peak ? 0.08 + 0.75 * pow($0 / peak, 2) : 0.83 * exp(-($0 - peak) / 0.25) + 0.12 }
    dry.add(chord.each { shaped($0) { $0 < peak ? 0.55 + 0.45 * $0 / peak : 0.5 + 0.5 * exp(-($0 - peak) / 0.3) } }, at: 0, 0.075)
    wet.add(chord, at: 0, 0.035)
    let air = riser(from: 380, to: 7_000, peak: peak, 95)
    dry.add(air, at: 0, 0.1)
    wet.add(air, at: 0, 0.05)
    dry.add(pad([33, 45], for: 2.75, attack: 0.5, release: 0.2, 31) { _ in 0.05 }, at: 0, 0.06)
    dry.add(inRoom(wet))
    return finished(dry.each { ended($0, over: 0.25) })
}

/// It is in its place.
func makeFinal() -> Sound {
    var dry = Sound(5.5), wet = dry, echo = dry
    dry.add(blow(0.7), at: 0, 0.24)
    dry.add(bass(38, for: 1.1, 0.8), at: 0, 0.1)
    let chord = pad([62, 66, 69, 76, 78], for: 0.6, attack: 0.2, release: 2.6, 40) { 0.5 * exp(-$0 / 1.4) + 0.2 }
    dry.add(chord, at: 0, 0.03)
    wet.add(chord, at: 0, 0.03)
    for (index, note) in [62.0, 69, 74, 78, 81, 86, 90].enumerated() {
        let time = Double(index) * 0.034, sound = bell(note, 0.9, ring: 1.7), pan = -0.6 + Double(index) * 0.2
        dry.add(sound, at: time, 0.028)
        wet.add(sound.left, at: time, 0.03, pan: pan)
        echo.add(sound, at: time, 0.012)
        dry.add(key(note), at: time, 0.065, pan: pan)
        wet.add(key(note), at: time, 0.045, pan: -pan)
    }
    dry.add(echoes(of: echo, every: 3 * step, again: 0.45))
    dry.add(inRoom(wet))
    return finished(dry.each { ended($0, over: 1.6) })
}

/// The sound of a key that is pressed, to be played faster or slower for the other notes.
func makeNote(_ note: Double) -> Sound {
    var dry = Sound(2.4), wet = dry
    dry.add(key(note), at: 0, 0.24)
    wet.add(key(note), at: 0, 0.1)
    dry.add(inRoom(wet))
    return finished(dry.each { ended($0, over: 0.9) })
}

func makeTap(size: Double, _ seed: Int, for seconds: Double) -> Sound {
    var dry = Sound(seconds), wet = dry
    dry.add(tap(size: size, seed), at: 0, 0.42)
    wet.add(tap(size: size, seed), at: 0, 0.16)
    dry.add(inRoom(wet, small: true))
    return finished(dry.each { ended($0, over: 0.12) })
}

// MARK: The file

func write(_ sound: Sound, to file: URL) throws {
    guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2),
          let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(sound.left.count)), let sides = buffer.floatChannelData
    else { return }
    buffer.frameLength = buffer.frameCapacity
    for index in sound.left.indices {
        sides[0][index] = sound.left[index]
        sides[1][index] = sound.right[index]
    }
    try? FileManager.default.removeItem(at: file)
    let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 24]
    try AVAudioFile(forWriting: file, settings: settings).write(from: buffer)
}

let arguments = CommandLine.arguments
guard arguments.count > 1 else {
    print("make-music FILE.m4a [folder for the single pieces]")
    exit(1)
}
/// Where each piece and each instrument is written too, to listen to them one at a time.
let folder = arguments.count > 2 ? URL(fileURLWithPath: arguments[2]) : nil
func keep(_ sound: Sound, as name: String) {
    if let folder { try? write(sound, to: folder.appendingPathComponent("\(name).wav")) }
}

var all = Sound(97)
let song = makeMain { keep($1, as: "main-\($0)") }
keep(song, as: "main")
all.add(song, at: 21)
let pieces: [(name: String, start: Double, sound: () -> Sound)] = [
    ("waiting", 0, makeWaiting),
    ("rise", 78, makeRise),
    ("final", 81.5, makeFinal),
    ("low", 87.5, { makeNote(57) }),
    ("middle", 90, { makeNote(69) }),
    ("high", 92.5, { makeNote(81) }),
    ("tap", 95, { makeTap(size: 1, 11, for: 0.4) }),
    ("tock", 95.5, { makeTap(size: 1.12, 12, for: 0.4) }),
    ("thump", 96, { makeTap(size: 2.3, 13, for: 0.8) })
]
let lock = NSLock()
DispatchQueue.concurrentPerform(iterations: pieces.count) { index in
    let piece = pieces[index], sound = piece.sound()
    keep(sound, as: piece.name)
    lock.withLock { all.add(sound, at: piece.start) }
}
let whole = FileManager.default.temporaryDirectory.appendingPathComponent("introduction.wav")
try write(all, to: whole)
let encoder = Process()
encoder.executableURL = URL(fileURLWithPath: "/usr/bin/afconvert")
encoder.arguments = ["-f", "m4af", "-d", "aac", "-b", "112000", "-q", "127", "-s", "2", whole.path, arguments[1]]
try encoder.run()
encoder.waitUntilExit()
try? FileManager.default.removeItem(at: whole)
exit(encoder.terminationStatus)
