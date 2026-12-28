import Carbon
import Foundation
import simd

/// The keyboard of a MacBook, as that of the user: where each key is, how large, and what is written on it.
struct MacKeyboard {
    enum Legend: Hashable {
        case letter(String)
        /// What is written with Shift, above, and without it.
        case pair(String, String)
        /// In the corner that is closer to the edge of the keyboard.
        case word(String, isRight: Bool)
        /// A modifier: its symbol above its name.
        case sign(String, String, isRight: Bool)
        /// A function key: a symbol of macOS above its name.
        case function(String, String)
        case arrow(String)
        case globe, touchID, blank
        /// In the middle, as large as it fits.
        case large(String)
    }

    struct Key {
        /// The number that macOS gives to it. Touch ID has none.
        var code: UInt16?
        var legend: Legend
        /// The middle, from the left and from the top. The unit is an ordinary key with the space around it.
        var place: SIMD2<Double>
        var size = SIMD2(1.0, 1.0)
        /// The Return of the European keyboards is on two rows, and narrower on the lower one.
        var isTall = false

        /// What it is called: for a modifier its symbol, for the space bar nothing.
        var name: String {
            switch legend {
            case .letter(let text), .pair(_, let text), .word(let text, _), .sign(let text, _, _), .function(_, let text), .arrow(let text), .large(let text): text
            case .globe: "fn"
            case .touchID: "Touch ID"
            case .blank: ""
            }
        }
    }

    /// How large it is, in keys.
    static let size = SIMD2(14.5, 6.0)
    /// The part that is missing from the lower half of the tall Return.
    static let notch = 0.25
    /// The keys that are on both sides: first the left one.
    static let command: [UInt16] = [55, 54], option: [UInt16] = [58, 61], control: [UInt16] = [59, 62], shift: [UInt16] = [56, 60]
    static let function: UInt16 = 63, capsLock: UInt16 = 57

    let keys: [Key]
    let isEuropean: Bool
    /// How each character is written.
    private let ways: [String: (code: UInt16, needsShift: Bool)]

    /// `write` tells what a key writes, without and with Shift. `latin` is the same for who writes in other letters: macOS
    /// uses it for the shortcuts, and it is not shown on the keys.
    init(isEuropean: Bool, write: (UInt16, Bool) -> String, latin: ((UInt16, Bool) -> String)? = nil) {
        var keys: [Key] = [], ways: [String: (UInt16, Bool)] = [:], codes: [UInt16] = []
        func add(_ row: Int, _ items: [(code: UInt16?, width: Double, legend: Legend)], from start: Double = 0) {
            var x = start
            for item in items {
                keys.append(Key(code: item.code, legend: item.legend, place: [x + item.width / 2, Double(row) + 0.5], size: [item.width, 1]))
                x += item.width
            }
        }
        func written(_ written: [UInt16]) -> [(code: UInt16?, width: Double, legend: Legend)] {
            codes += written
            return written.map { code in
                let plain = write(code, false), shifted = write(code, true)
                // The first key that writes something is the one to show.
                for (text, needsShift) in [(plain, false), (shifted, true)] where ways[text] == nil { ways[text] = (code, needsShift) }
                let isLetter = plain.first?.isLetter == true && plain.uppercased() == shifted
                return (code, 1, isLetter ? .letter(shifted) : .pair(shifted, plain))
            }
        }
        // In Europe the names of these keys are drawings.
        func word(_ name: String, _ drawing: String, isRight: Bool = false) -> Legend { .word(isEuropean ? drawing : name, isRight: isRight) }
        let functions = zip(
            [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111] as [UInt16],
            ["sun.min", "sun.max", "rectangle.3.group", "magnifyingglass", "mic", "moon", "backward", "playpause", "forward", "speaker", "speaker.wave.1", "speaker.wave.3"]
        )
        add(0, [(53, 1.5, .word("esc", isRight: false))] + functions.enumerated().map { ($1.0, 1, .function($1.1, "F\($0 + 1)")) } + [(nil, 1, .touchID)])
        add(1, written([isEuropean ? 10 : 50, 18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 27, 24]) + [(51, 1.5, word("delete", "⌫", isRight: true))])
        add(2, [(48, 1.5, word("tab", "⇥"))] + written([12, 13, 14, 15, 17, 16, 32, 34, 31, 35, 33, 30] + (isEuropean ? [] : [42])))
        add(3, [(Self.capsLock, 1.75, word("caps lock", "⇪"))] + written([0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39] + (isEuropean ? [42] : [])))
        if isEuropean {
            keys.append(Key(code: 36, legend: .word("⏎", isRight: true), place: [14, 3], size: [1, 2], isTall: true))
        } else {
            add(3, [(36, 1.75, .word("return", isRight: true))], from: 12.75)
        }
        let letters: [UInt16] = [6, 7, 8, 9, 11, 45, 46, 43, 47, 44]
        add(4, [(56, isEuropean ? 1.25 : 2.25, word("shift", "⇧"))] + written(isEuropean ? [50] + letters : letters) + [(60, 2.25, word("shift", "⇧", isRight: true))])
        add(5, [
            (Self.function, 1, .globe), (59, 1, .sign("⌃", "control", isRight: false)), (58, 1, .sign("⌥", "option", isRight: false)),
            (55, 1.25, .sign("⌘", "command", isRight: false)), (49, 5, .blank), (54, 1.25, .sign("⌘", "command", isRight: true)), (61, 1, .sign("⌥", "option", isRight: true))
        ])
        for (code, symbol, x, y) in [(123, "left", 12, 5.75), (126, "up", 13, 5.25), (125, "down", 13, 5.75), (124, "right", 14, 5.75)] as [(UInt16, String, Double, Double)] {
            keys.append(Key(code: code, legend: .arrow(symbol), place: [x, y], size: [1, 0.5]))
        }
        ways[" "] = (49, false)
        for code in latin == nil ? [] : codes {
            for needsShift in [false, true] {
                if let text = latin?(code, needsShift), ways[text] == nil { ways[text] = (code, needsShift) }
            }
        }
        self.keys = keys
        self.isEuropean = isEuropean
        self.ways = ways
    }

    func way(to write: String) -> (code: UInt16, needsShift: Bool)? {
        ways[write] ?? ways[write.folding(options: .diacriticInsensitive, locale: nil)]
    }

    /// What a key writes, as in the name of a shortcut. Nil for those that write nothing.
    func letter(on code: UInt16) -> String? {
        guard let key = keys.first(where: { $0.code == code }) else { return nil }
        return switch key.legend {
        case .letter(let letter): letter
        case .pair(_, let below): below.uppercased()
        default: nil
        }
    }

    /// The one in front of the user, in the language that it has now. The shape does not depend on the language.
    static func current(isEuropean: Bool? = nil) -> MacKeyboard {
        let kind = Int16(LMGetKbdType())
        return MacKeyboard(
            isEuropean: isEuropean ?? (KBGetLayoutType(kind) == PhysicalKeyboardLayoutType(kKeyboardISO)), source: TISCopyCurrentKeyboardLayoutInputSource().takeRetainedValue(),
            latin: TISCopyCurrentASCIICapableKeyboardLayoutInputSource().takeRetainedValue(), kind: kind
        )
    }

    /// Told when the user chooses another language for the keyboard, in any app.
    static let changed = Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String)

    /// One of those that macOS knows, as "com.apple.keylayout.US".
    init?(named name: String, latin: String = "com.apple.keylayout.US", isEuropean: Bool) {
        func source(_ name: String) -> TISInputSource? {
            (TISCreateInputSourceList([kTISPropertyInputSourceID as String: name] as CFDictionary, true)?.takeRetainedValue() as? [TISInputSource])?.first
        }
        guard let main = source(name), let latin = source(latin) else { return nil }
        self.init(isEuropean: isEuropean, source: main, latin: latin, kind: isEuropean ? 41 : 40)
    }

    private init(isEuropean: Bool, source: TISInputSource, latin: TISInputSource, kind: Int16) {
        self.init(isEuropean: isEuropean, write: Self.writer(source, kind: kind), latin: Self.writer(latin, kind: kind))
    }

    private static func writer(_ source: TISInputSource, kind: Int16) -> (UInt16, Bool) -> String {
        let layout = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData).map { Unmanaged<CFData>.fromOpaque($0).takeUnretainedValue() as Data }
        return { code, isShifted in
            layout?.withUnsafeBytes { bytes in
                guard let start = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return "" }
                var dead: UInt32 = 0, count = 0, characters = [UniChar](repeating: 0, count: 4)
                UCKeyTranslate(
                    start, code, UInt16(kUCKeyActionDisplay), isShifted ? UInt32(shiftKey >> 8) : 0, UInt32(kind),
                    OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, characters.count, &count, &characters
                )
                return String(utf16CodeUnits: characters, count: count)
            } ?? ""
        }
    }
}
