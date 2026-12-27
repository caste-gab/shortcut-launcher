import Foundation

/// What the Mac is playing, in any app: a song, a podcast, or a video.
public struct NowPlaying: Equatable, Sendable {
    /// The name of the app, and what macOS knows it by.
    public let application: String
    public let bundleIdentifier: String?
    public let title: String
    /// The artist and the album, or the app when there are none.
    public let detail: String?
    public var isPlaying: Bool
    /// Nil for what has no end, such as a radio.
    public let duration: TimeInterval?
    private var elapsed: TimeInterval
    /// When `elapsed` was right.
    private var date: Date
    private let rate: Double

    private struct Answer: Decodable {
        let nothing: Bool?
        let app, name, title, artist, album: String?
        let playing: Bool?
        let duration, elapsed, time, rate: Double?
    }

    /// Reads the answer of the Mac. Nil when nothing is playing.
    public static func read(_ data: Data) throws -> NowPlaying? {
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        return answer.nothing == true ? nil : NowPlaying(answer)
    }

    private init?(_ answer: Answer) {
        func text(_ value: String?) -> String? {
            let value = value?.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
            return value?.isEmpty == false ? value : nil
        }
        application = text(answer.name) ?? ""
        bundleIdentifier = text(answer.app)
        let words = [text(answer.artist), text(answer.album)].compactMap { $0 }.joined(separator: " · ")
        if let title = text(answer.title) {
            self.title = title
            detail = text(words) ?? text(answer.name)
        } else {
            guard !application.isEmpty else { return nil }
            title = application
            detail = text(words)
        }
        isPlaying = answer.playing ?? false
        duration = answer.duration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        elapsed = answer.elapsed ?? 0
        date = answer.time.map(Date.init(timeIntervalSince1970:)) ?? Date()
        rate = answer.rate.flatMap { $0 > 0 ? $0 : nil } ?? 1
    }

    /// Nil when it has no end.
    public func position(at now: Date) -> TimeInterval? {
        guard let duration else { return nil }
        let passed = isPlaying ? max(0, now.timeIntervalSince(date)) * rate : 0
        return min(max(0, elapsed + passed), duration)
    }

    /// The same, from another point.
    public func moved(to position: TimeInterval, at now: Date) -> NowPlaying {
        var moved = self
        moved.elapsed = position
        moved.date = now
        return moved
    }

    /// The same, in pause or playing again.
    public func toggled(at now: Date) -> NowPlaying {
        var toggled = position(at: now).map { moved(to: $0, at: now) } ?? self
        toggled.isPlaying.toggle()
        return toggled
    }
}

/// The word that shows what is playing, in English, Italian, or Spanish.
public enum MusicRequest {
    private static let words = ["music", "musica"]

    public static func matches(_ text: String) -> Bool {
        words.contains(plain(text))
    }

    /// Whether the word is being written.
    public static func isStarting(_ text: String) -> Bool {
        let text = plain(text)
        return text.count >= 3 && words.contains { $0.hasPrefix(text) }
    }

    private static func plain(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
