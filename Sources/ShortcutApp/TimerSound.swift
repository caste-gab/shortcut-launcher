import AppKit
import ShortcutCore
import UniformTypeIdentifiers

/// What a timer sounds like: one of the alert sounds of the Mac, by its name.
@MainActor
enum TimerSound {
    static let key = "timerSound"
    static let silent = ""
    private static let standard = "Glass"
    private static let shortestInterval: TimeInterval = 1.5

    /// Those of macOS, and those the user added for every app.
    private static let places = [
        URL(fileURLWithPath: "/System/Library/Sounds"),
        URL(fileURLWithPath: "/Library/Sounds"),
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Sounds")
    ]

    static func all(in places: [URL]? = nil) -> [String] {
        let names = (places ?? Self.places).flatMap { place in
            (try? FileManager.default.contentsOfDirectory(at: place, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        }
        .filter { NSSound.soundUnfilteredTypes.contains(UTType(filenameExtension: $0.pathExtension)?.identifier ?? "") }
        .map { $0.deletingPathExtension().lastPathComponent }
        return Set(names).sorted()
    }

    static func value(from defaults: UserDefaults) -> String {
        guard let name = defaults.string(forKey: key), name == silent || NSSound(named: name) != nil else { return standard }
        return name
    }

    static func title(_ name: String) -> String {
        name.isEmpty ? tr("Nessuna") : name
    }

    static func play(_ name: String) {
        guard let sound = NSSound(named: name) else { return }
        // Choosing the same sound again starts it from the beginning.
        sound.stop()
        sound.play()
    }

    /// How often a timer that has ended repeats it.
    static func interval(for name: String) -> TimeInterval {
        max(shortestInterval, (NSSound(named: name)?.duration ?? 0) + 0.4)
    }
}
