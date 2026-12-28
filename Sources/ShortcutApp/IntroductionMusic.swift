import AudioToolbox
import AVFAudio
import Combine
import os
import QuartzCore

/// The pieces of the music, one after the other in a single file. They are written by scripts/make-music.swift.
enum MusicPiece: CaseIterable {
    /// Before the two keys are pressed, and from that moment on.
    case waiting, song
    /// Everything goes to the icon, and arrives.
    case rise, arrival
    /// A note of the keyboard, for each octave.
    case low, middle, high
    /// A key that touches the desk: two small ones and a large one.
    case tap, tock, thump

    /// In seconds.
    var place: Range<Double> {
        switch self {
        case .waiting: 0..<20.1
        case .song: 21..<77.35
        case .rise: 78..<81
        case .arrival: 81.5..<87
        case .low: 87.5..<89.9
        case .middle: 90..<92.4
        case .high: 92.5..<94.9
        case .tap: 95..<95.4
        case .tock: 95.5..<95.9
        case .thump: 96..<96.8
        }
    }

    /// The part that starts again, for as long as it is needed.
    var repeated: Range<Double>? {
        switch self {
        case .waiting: 0..<20
        // Sixteen bars, when nothing is left of what was heard only once.
        case .song: 37.25..<77.25
        default: nil
        }
    }
}

/// Puts the pieces together. It knows nothing of the speakers, so the checks can listen to it in silence.
final class MusicMixer: Sendable {
    static let rate = 48_000.0

    /// A volume that changes slowly.
    private struct Volume {
        var value: Float
        var target: Float
        /// For each sample.
        var speed: Float = 0

        mutating func go(to target: Double, over seconds: Double) {
            self.target = Float(target)
            if seconds <= 0 { value = self.target }
            speed = abs(self.target - value) / Float(max(seconds, 0.001) * MusicMixer.rate)
        }

        mutating func move(_ samples: Double = 1) {
            guard value != target else { return }
            value = value < target ? min(value + speed * Float(samples), target) : max(value - speed * Float(samples), target)
        }
    }

    private struct Voice {
        let piece: MusicPiece
        /// How many samples of the file for each one that is played: more than one is a higher note.
        let speed: Double
        let left: Float
        let right: Float
        var volume: Volume
        /// In samples of the file.
        var position: Double
        /// When it was asked, until it is heard. If the speakers wake up later than the patience allows, its start is lost.
        var asked: Double?
        var patience = 0.15

        var isOver: Bool { position >= piece.place.upperBound * MusicMixer.rate || (volume.value == 0 && volume.target == 0) }

        mutating func move(_ samples: Double) {
            position += samples * speed
            if let part = piece.repeated, position >= part.upperBound * MusicMixer.rate {
                let length = (part.upperBound - part.lowerBound) * MusicMixer.rate
                position -= length * ((position - part.upperBound * MusicMixer.rate) / length).rounded(.down) + length
            }
        }
    }

    private struct State {
        var file: AVAudioPCMBuffer?
        var voices: [Voice] = []
        var volume = Volume(value: 1, target: 1)
    }

    /// The speakers have a thread of their own.
    private let state = OSAllocatedUnfairLock(uncheckedState: State())

    func load(_ url: URL) throws {
        let file = try AVAudioFile(forReading: url)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else { return }
        try file.read(into: buffer)
        guard buffer.format.sampleRate == Self.rate, buffer.format.channelCount == 2, buffer.floatChannelData != nil else { throw CocoaError(.fileReadCorruptFile) }
        state.withLockUnchecked { $0.file = buffer }
    }

    /// `side` goes from -1, on the left, to 1.
    func play(_ piece: MusicPiece, at time: Double, volume: Double = 1, rise: Double = 0, side: Double = 0, speed: Double = 1) {
        let angle = (min(max(side, -1), 1) + 1) * .pi / 4
        var level = Volume(value: 0, target: 0)
        level.go(to: volume, over: rise)
        let voice = Voice(
            piece: piece, speed: speed, left: Float(2.0.squareRoot() * cos(angle)), right: Float(2.0.squareRoot() * sin(angle)),
            volume: level, position: piece.place.lowerBound * Self.rate, asked: time
        )
        state.withLockUnchecked { $0.voices.append(voice) }
    }

    /// Where a piece is, in seconds from its start.
    func position(of piece: MusicPiece) -> Double? {
        state.withLockUnchecked { state in
            state.voices.first { $0.piece == piece }.map { $0.position / Self.rate - piece.place.lowerBound }
        }
    }

    /// Moves it where it has to be at that time, unless it is already there.
    func put(_ piece: MusicPiece, to seconds: Double, at time: Double) {
        state.withLockUnchecked { state in
            guard let index = state.voices.firstIndex(where: { $0.piece == piece }) else { return }
            var voice = state.voices[index]
            let old = voice.position
            voice.position = piece.place.lowerBound * Self.rate
            voice.move(seconds * Self.rate / voice.speed)
            guard abs(voice.position - old) > 0.05 * Self.rate || voice.asked != nil else { return }
            voice.asked = time
            voice.patience = 0
            state.voices[index] = voice
        }
    }

    /// At zero it ends.
    func fade(_ piece: MusicPiece, to volume: Double, over seconds: Double) {
        state.withLockUnchecked { state in
            for index in state.voices.indices where state.voices[index].piece == piece { state.voices[index].volume.go(to: volume, over: seconds) }
        }
    }

    /// The volume of everything.
    func fade(to volume: Double, over seconds: Double) {
        state.withLockUnchecked { $0.volume.go(to: volume, over: seconds) }
    }

    func stop() {
        state.withLockUnchecked { $0.voices = [] }
    }

    var playing: [MusicPiece] { state.withLockUnchecked { $0.voices.map(\.piece) } }

    /// The next `count` samples, the first of which was asked at `time`.
    func render(_ count: Int, at time: Double, left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>) {
        left.update(repeating: 0, count: count)
        right.update(repeating: 0, count: count)
        state.withLockUnchecked { state in
            guard let file = state.file, let sides = file.floatChannelData else { return }
            let last = Int(file.frameLength) - 1
            for index in state.voices.indices {
                if let asked = state.voices[index].asked, time - asked > state.voices[index].patience {
                    state.voices[index].move((time - asked) * Self.rate)
                    state.voices[index].volume.move((time - asked) * Self.rate)
                }
                state.voices[index].asked = nil
                Self.add(&state.voices[index], from: sides, last: last, to: left, right, count)
            }
            state.voices.removeAll(where: \.isOver)
            for index in 0..<count {
                state.volume.move()
                left[index] = Self.soft(left[index] * state.volume.value)
                right[index] = Self.soft(right[index] * state.volume.value)
            }
        }
    }

    private static func add(
        _ voice: inout Voice, from sides: UnsafePointer<UnsafeMutablePointer<Float>>, last: Int, to left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ count: Int
    ) {
        for index in 0..<count {
            guard !voice.isOver else { return }
            let whole = Int(voice.position), part = Float(voice.position - Double(whole))
            guard whole < last else { return }
            voice.volume.move()
            left[index] += (sides[0][whole] * (1 - part) + sides[0][whole + 1] * part) * voice.left * voice.volume.value
            right[index] += (sides[1][whole] * (1 - part) + sides[1][whole + 1] * part) * voice.right * voice.volume.value
            voice.move(1)
        }
    }

    /// Many sounds together are pressed, and never cut.
    private static func soft(_ value: Float) -> Float {
        abs(value) < 0.7 ? value : (value < 0 ? -1 : 1) * (0.7 + 0.3 * tanh((abs(value) - 0.7) / 0.3))
    }

    var length: Double { state.withLockUnchecked { Double($0.file?.frameLength ?? 0) / Self.rate } }

    /// A part of the file as it is, on the left.
    func samples(from start: Double, for seconds: Double) -> [Float] {
        state.withLockUnchecked { state in
            guard let file = state.file, let sides = file.floatChannelData else { return [] }
            let first = min(Int((start * Self.rate).rounded()), Int(file.frameLength)), end = min(first + Int((seconds * Self.rate).rounded()), Int(file.frameLength))
            return (first..<end).map { sides[0][$0] }
        }
    }
}

/// The speakers of the Mac, or whatever the user listens with. They can take a second to wake up: never on the main thread.
private final class Speaker: @unchecked Sendable {
    private let mixer: MusicMixer
    private let queue = DispatchQueue(label: "introduction.speaker", qos: .userInitiated)
    /// Used only in the queue.
    private var unit: AudioUnit?

    init(_ mixer: MusicMixer) {
        self.mixer = mixer
    }

    deinit {
        guard let unit else { return }
        AudioOutputUnitStop(unit)
        AudioUnitUninitialize(unit)
        AudioComponentInstanceDispose(unit)
    }

    func start() {
        queue.async { [self] in
            if unit == nil { unit = makeUnit() }
            if let unit { AudioOutputUnitStart(unit) }
        }
    }

    func stop() {
        queue.async { [self] in
            if let unit { AudioOutputUnitStop(unit) }
        }
    }

    /// Nil on a Mac without speakers. It follows the user from the speakers to the headphones by itself.
    private func makeUnit() -> AudioUnit? {
        var description = AudioComponentDescription(
            componentType: kAudioUnitType_Output, componentSubType: kAudioUnitSubType_DefaultOutput,
            componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0
        )
        var instance: AudioUnit?
        guard let component = AudioComponentFindNext(nil, &description), AudioComponentInstanceNew(component, &instance) == noErr, let unit = instance else { return nil }
        var format = AudioStreamBasicDescription(
            mSampleRate: MusicMixer.rate, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0
        )
        var source = AURenderCallbackStruct(
            inputProc: { mixer, _, _, _, count, buffers in
                guard let buffers = UnsafeMutableAudioBufferListPointer(buffers), buffers.count == 2,
                      let left = buffers[0].mData?.assumingMemoryBound(to: Float.self), let right = buffers[1].mData?.assumingMemoryBound(to: Float.self)
                else { return noErr }
                Unmanaged<MusicMixer>.fromOpaque(mixer).takeUnretainedValue().render(Int(count), at: CACurrentMediaTime(), left: left, right: right)
                return noErr
            },
            inputProcRefCon: Unmanaged.passUnretained(mixer).toOpaque()
        )
        guard AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &format, UInt32(MemoryLayout.size(ofValue: format))) == noErr,
              AudioUnitSetProperty(unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &source, UInt32(MemoryLayout.size(ofValue: source))) == noErr,
              AudioUnitInitialize(unit) == noErr
        else {
            AudioComponentInstanceDispose(unit)
            return nil
        }
        return unit
    }
}

/// The music of the introduction, which follows what happens in it. The keys play too: those that fall, those that the
/// capsule writes, and those of the user.
@MainActor
final class IntroductionMusic {
    let mixer = MusicMixer()
    private let speaker: Speaker?
    private let file: URL?
    private let loudness: Double
    private weak var introduction: Introduction?
    private var stage = Introduction.Stage.arrival
    /// When the song started, on the time of the introduction.
    private var startedAt: Double?
    private var following: Set<AnyCancellable> = []
    private var rest: Task<Void, Never>?
    var clock: () -> Double = CACurrentMediaTime

    var isOn = true { didSet { if isOn != oldValue { update() } } }
    var isInFront = true { didSet { if isInFront != oldValue { update() } } }
    /// Somebody is at the Mac, and the pictures move.
    var isWatched = true { didSet { if isWatched != oldValue { update() } } }

    /// Without the file, or without speakers, the introduction is silent.
    init(file: URL? = Bundle.main.url(forResource: "introduction", withExtension: "m4a"), loudness: Double = 1, hasSpeaker: Bool = true) {
        self.file = file
        self.loudness = loudness
        speaker = hasSpeaker ? Speaker(mixer) : nil
    }

    /// It takes as long as some pictures.
    func load() async {
        guard let file else { return }
        await Task.detached(priority: .userInitiated) { [mixer] in try? mixer.load(file) }.value
    }

    func follow(_ introduction: Introduction) {
        self.introduction = introduction
        introduction.desk.onSound = { [weak self] in self?.play($0) }
        following = [
            introduction.$stage.dropFirst().removeDuplicates().sink { [weak self] in self?.enter($0) },
            introduction.$hasMusic.sink { [weak self] in self?.isOn = $0 }
        ]
        update()
    }

    func start() {
        mixer.play(.waiting, at: clock(), rise: 1.6)
    }

    private var isHeard: Bool { isOn && isInFront && isWatched }

    private func update() {
        mixer.fade(to: isHeard ? loudness : 0, over: 0.5)
        rest?.cancel()
        if isHeard {
            // The introduction may have gone on without it, or have waited.
            if let introduction, let startedAt { mixer.put(.song, to: introduction.now - startedAt, at: clock()) }
            speaker?.start()
            return
        }
        // While the speakers are awake, so is the Mac.
        rest = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { self?.speaker?.stop() }
        }
    }

    private func enter(_ new: Introduction.Stage) {
        let old = stage
        stage = new
        switch new {
        case .opening:
            startedAt = introduction?.now
            mixer.play(.song, at: clock())
            mixer.fade(.waiting, to: 0, over: 0.9)
        // Lower, to leave room for the notes of who writes.
        case .turn: mixer.fade(.song, to: 0.7, over: 1)
        case .choice: mixer.fade(.song, to: 0.85, over: 1)
        case .leaving:
            mixer.fade(.song, to: 0, over: 1.4)
            if introduction?.desk.isCalm == false { mixer.play(.rise, at: clock()) }
        case .over where old == .leaving:
            mixer.fade(.song, to: 0, over: 0.1)
            mixer.fade(.rise, to: 0, over: 0.3)
            mixer.play(.arrival, at: clock())
        case .over:
            for piece in MusicPiece.allCases { mixer.fade(piece, to: 0, over: 0.5) }
        case .arrival, .press, .examples: break
        }
    }

    /// The five notes that go well with everything in the song, from the lowest. The first one of the keyboard is an A.
    static func pitch(_ note: Int) -> Int {
        let octave = Int((Double(note) / 5).rounded(.down))
        return 57 + 12 * octave + [0, 2, 5, 7, 9][note - 5 * octave]
    }

    private func play(_ sound: KeyDesk.Sound) {
        switch sound {
        case .touch(let side, let strength, let isLarge):
            // No two keys sound the same.
            let change = (side * 7.3 + strength * 3.1).truncatingRemainder(dividingBy: 1)
            mixer.play(
                isLarge ? .thump : change > 0 ? .tap : .tock, at: clock(), volume: (isLarge ? 0.9 : 0.3) * strength, side: side * 0.7, speed: 1 + 0.16 * change
            )
        case .note(let note, let side, let strength):
            let pitch = Self.pitch(note), sample = pitch < 63 ? MusicPiece.low : pitch < 75 ? .middle : .high
            let written = sample == .low ? 57 : sample == .middle ? 69 : 81
            mixer.play(sample, at: clock(), volume: 0.3 * strength, side: side * 0.5, speed: pow(2, Double(pitch - written) / 12))
        }
    }

    /// The window is closing. The last chord goes on for a while without it.
    func close() {
        following = []
        if stage != .over { enter(.over) }
        rest?.cancel()
        let limit = clock() + (isHeard ? 7 : 0)
        rest = Task { [self] in
            // Without anybody who hears it, it would never end.
            while !mixer.playing.isEmpty, clock() < limit { try? await Task.sleep(for: .seconds(0.5)) }
            speaker?.stop()
            rest = nil
        }
    }
}
