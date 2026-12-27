import AppKit
import ShortcutCore

/// What is playing on the Mac, read only while somebody is looking at it.
@MainActor
final class NowPlayingCenter: ObservableObject {
    enum State: Equatable {
        case reading, nothing, unreadable
        case item(NowPlaying)
    }

    /// The numbers are the ones of macOS.
    enum Command: Int32 {
        case play = 0, pause = 1, next = 4, previous = 5
    }

    enum Direction { case next, previous }

    /// How the app talks to macOS.
    struct Player: Sendable {
        let read: @Sendable () async -> Data?
        let send: @MainActor @Sendable (Command) -> Void
        let seek: @MainActor @Sendable (TimeInterval) -> Void
    }

    @Published private(set) var state = State.reading
    private let player: Player
    private var loop: Task<Void, Never>?
    private var isNeeded: () -> Bool = { false }

    init(player: Player = .mac) {
        self.player = player
    }

    /// Reads now, then every second as long as it is needed.
    func start(while isNeeded: @escaping () -> Bool) {
        self.isNeeded = isNeeded
        guard loop == nil else { return }
        state = .reading
        read()
    }

    func stop() {
        loop?.cancel()
        loop = nil
    }

    func toggle() {
        guard case .item(let item) = state else { return }
        player.send(item.isPlaying ? .pause : .play)
        show(item.toggled(at: Date()))
    }

    func go(to direction: Direction) {
        guard case .item(let item) = state else { return }
        player.send(direction == .next ? .next : .previous)
        show(item)
    }

    func skip(by seconds: TimeInterval) {
        let now = Date()
        guard case .item(let item) = state, let duration = item.duration, let position = item.position(at: now) else { return }
        let place = min(max(0, position + seconds), duration)
        player.seek(place)
        show(item.moved(to: place, at: now))
    }

    /// Shows at once what a command does, and reads again when macOS has done it.
    private func show(_ item: NowPlaying) {
        state = .item(item)
        read(after: 0.4)
    }

    private func read(after delay: TimeInterval = 0) {
        loop?.cancel()
        loop = Task { [weak self, player] in
            try? await Task.sleep(for: .seconds(delay))
            while !Task.isCancelled {
                let answer = await player.read()
                guard !Task.isCancelled, let self else { return }
                guard isNeeded() else { return stop() }
                take(answer)
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func take(_ answer: Data?) {
        let new: State
        do {
            guard let answer else { throw CocoaError(.fileReadUnknown) }
            new = try NowPlaying.read(answer).map(State.item) ?? .nothing
        } catch {
            // One answer that is missing says nothing about what is on the screen.
            if case .item = state { return }
            new = .unreadable
        }
        if new != state { state = new }
    }
}

extension NowPlayingCenter.Player {
    static let mac = NowPlayingCenter.Player(
        read: { await Task.detached(priority: .userInitiated, operation: ask).value },
        send: { command in
            typealias Send = @convention(c) (Int32, NSDictionary?) -> Bool
            if let send = function("MRMediaRemoteSendCommand", as: Send.self) { _ = send(command.rawValue, nil) }
        },
        seek: { position in
            typealias Seek = @convention(c) (Double) -> Void
            function("MRMediaRemoteSetElapsedTime", as: Seek.self)?(position)
        }
    )

    /// Part of macOS, but not promised to the apps: when something is missing, the music is left alone.
    private static func function<Function>(_ name: String, as type: Function.Type) -> Function? {
        guard let library = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY),
              let symbol = dlsym(library, name) else { return nil }
        return unsafeBitCast(symbol, to: type)
    }

    @Sendable
    private static func ask() -> Data? {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", "-e", nowPlayingScript]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let id = process.processIdentifier
        let limit = DispatchWorkItem { kill(id, SIGTERM) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 3, execute: limit)
        let answer = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        limit.cancel()
        return process.terminationStatus == 0 ? answer : nil
    }
}
