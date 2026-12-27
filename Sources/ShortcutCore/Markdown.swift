import Foundation

/// How a part of a Markdown text looks.
public enum MarkdownStyle: Hashable, Sendable {
    case bold, italic, struck, code
    case link(String)
    /// These are about whole lines.
    case heading(Int), quote, codeBlock, rule
    case bullet(level: Int), number(String, level: Int), task(isDone: Bool, level: Int)
    /// A file, from the folder of the note.
    case image(String)

    /// The start of a line that says what the line is, and is drawn in another way: a title, an item, a quote, or
    /// a whole picture.
    public var startsLine: Bool {
        switch self {
        case .heading, .quote, .bullet, .number, .task, .image: true
        case .bold, .italic, .struck, .code, .link, .codeBlock, .rule: false
        }
    }
}

public struct MarkdownSpan: Equatable, Sendable {
    public let style: MarkdownStyle
    public let range: NSRange
    /// The characters in it that say how it looks, and are not part of the text.
    public let marks: [NSRange]
}

/// What Return does in a list.
public enum MarkdownReturn: Equatable, Sendable {
    /// A new line that starts with this.
    case next(String)
    /// The empty item goes away.
    case end
}

private enum Pattern {
    static let heading = regex(#"^(#{1,6})[ \t]+"#)
    static let quote = regex(#"^[ \t]*>[ \t]?"#)
    static let rule = regex(#"^[ \t]*([-*_])(?:[ \t]*\1){2,}[ \t]*$"#)
    static let list = regex(#"^([ \t]*)([-*+]|\d{1,9}[.)])[ \t]+(?:\[([ xX])\][ \t]+)?"#)
    static let item = regex(#"^([ \t]*)([-*+>]|\d{1,9}[.)])([ \t]+)(\[[ xX]\][ \t]+)?(.*)$"#)
    static let code = regex(#"(`+)(?!`).+?(?<!`)\1(?!`)"#)
    static let image = regex(#"^[ \t]*!\[[^\]\n]*\]\((?![A-Za-z][\w+.-]*:)([^)\n]+)\)[ \t]*$"#)
    static let link = regex(#"\[([^\]\n]+)\]\(([^)\s]+)\)"#)
    static let address = regex(#"https?://[^\s<>)\]]+"#)
    private static let bothStyles = regex(#"(?<!\*)(\*\*\*)(?=[^\s*]).+?(?<=[^\s*])(\*\*\*)(?!\*)"#)
    static let paired: [(MarkdownStyle, NSRegularExpression)] = [
        (.bold, regex(#"(?<!\*)(\*\*)(?=[^\s*]).+?(?<=\S)(\*\*)(?!\*)"#)),
        (.bold, regex(#"(?<![\w_])(__)(?=[^\s_]).+?(?<=\S)(__)(?![\w_])"#)),
        (.struck, regex(#"(~~)(?=\S).+?(?<=\S)(~~)"#)),
        (.italic, regex(#"(?<![\w*])(\*)(?=[^\s*]).+?(?<=[^\s*])(\*)(?![\w*])"#)),
        (.italic, regex(#"(?<![\w_])(_)(?=[^\s_]).+?(?<=[^\s_])(_)(?![\w_])"#)),
        (.bold, bothStyles),
        (.italic, bothStyles)
    ]

    private static func regex(_ pattern: String) -> NSRegularExpression {
        // The patterns are written here: a wrong one is found by the first check.
        try! NSRegularExpression(pattern: pattern)
    }
}

/// The parts of a Markdown text that look different, in the order in which their styles add up.
public func markdownSpans(in text: String) -> [MarkdownSpan] {
    let string = text as NSString
    var spans: [MarkdownSpan] = []
    /// The first line of the block of code being read.
    var fence: NSRange?
    var start = 0
    while start < string.length {
        var end = 0, contentsEnd = 0
        string.getLineStart(nil, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: start, length: 0))
        let line = NSRange(location: start, length: contentsEnd - start)
        start = end
        let isFence = string.substring(with: line).drop { $0 == " " }.hasPrefix("```")
        if let first = fence {
            guard isFence else { continue }
            spans.append(MarkdownSpan(style: .codeBlock, range: NSUnionRange(first, line), marks: [first, line]))
            fence = nil
        } else if isFence {
            fence = line
        } else if line.length > 0 {
            appendSpans(ofLine: line, in: text, string, to: &spans)
        }
    }
    if let fence {
        // Not closed yet: the user is still writing it.
        spans.append(MarkdownSpan(style: .codeBlock, range: NSUnionRange(fence, NSRange(location: string.length, length: 0)), marks: [fence]))
    }
    return spans
}

private func appendSpans(ofLine line: NSRange, in text: String, _ string: NSString, to spans: inout [MarkdownSpan]) {
    func matches(_ regex: NSRegularExpression) -> [NSTextCheckingResult] { regex.matches(in: text, range: line) }
    func add(_ style: MarkdownStyle, _ range: NSRange, marks: [NSRange]) {
        spans.append(MarkdownSpan(style: style, range: range, marks: marks))
    }

    if matches(Pattern.rule).first != nil {
        return add(.rule, line, marks: [line])
    } else if let image = matches(Pattern.image).first {
        return add(.image(string.substring(with: image.range(at: 1))), line, marks: [line])
    } else if let heading = matches(Pattern.heading).first {
        add(.heading(heading.range(at: 1).length), line, marks: [heading.range])
    } else if let quote = matches(Pattern.quote).first {
        add(.quote, line, marks: [quote.range])
    } else if let list = matches(Pattern.list).first {
        let indentation = string.substring(with: list.range(at: 1)).reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
        let level = min(indentation / 2, 8)
        let mark = string.substring(with: list.range(at: 2))
        let box = list.range(at: 3)
        let style: MarkdownStyle = if box.location != NSNotFound {
            .task(isDone: string.substring(with: box) != " ", level: level)
        } else if mark.count > 1 {
            .number(mark, level: level)
        } else {
            .bullet(level: level)
        }
        add(style, line, marks: [list.range])
    }

    // What is in code, or in an address, is not read again.
    var taken: [NSRange] = []
    func isFree(_ range: NSRange) -> Bool { taken.allSatisfy { NSIntersectionRange($0, range).length == 0 } }
    for code in matches(Pattern.code) {
        let mark = code.range(at: 1).length
        add(.code, code.range, marks: [
            NSRange(location: code.range.location, length: mark), NSRange(location: NSMaxRange(code.range) - mark, length: mark)
        ])
        taken.append(code.range)
    }
    for link in matches(Pattern.link) where isFree(link.range) {
        let name = link.range(at: 1)
        let rest = NSRange(location: NSMaxRange(name), length: NSMaxRange(link.range) - NSMaxRange(name))
        add(.link(string.substring(with: link.range(at: 2))), link.range, marks: [NSRange(location: link.range.location, length: 1), rest])
        taken.append(rest)
    }
    for address in matches(Pattern.address) where isFree(address.range) {
        add(.link(string.substring(with: address.range)), address.range, marks: [])
        taken.append(address.range)
    }
    for (style, regex) in Pattern.paired {
        for match in matches(regex) where isFree(match.range(at: 1)) && isFree(match.range(at: 2)) {
            add(style, match.range, marks: [match.range(at: 1), match.range(at: 2)])
        }
    }
}

/// What Return does with the cursor between these two parts of a line. Nil when it is not in a list.
public func markdownReturn(before: String, after: String) -> MarkdownReturn? {
    let line = before as NSString
    guard let item = Pattern.item.firstMatch(in: before, range: NSRange(location: 0, length: line.length)) else { return nil }
    func part(_ index: Int) -> String {
        item.range(at: index).location == NSNotFound ? "" : line.substring(with: item.range(at: index))
    }
    let text = (part(5) + after).trimmingCharacters(in: .whitespaces)
    guard !text.isEmpty else { return .end }
    let mark = part(2)
    let next = Int(mark.dropLast()).map { "\($0 + 1)\(mark.suffix(1))" } ?? mark
    return .next(part(1) + next + part(3) + (part(4).isEmpty ? "" : "[ ] "))
}
