import AppKit
import ShortcutCore
import UniformTypeIdentifiers

private extension NSAttributedString.Key {
    /// On the marks of Markdown that are not shown.
    static let hiddenMark = NSAttributedString.Key("hiddenMark")
    /// The `MarkdownStyle` of a line with something drawn beside or behind its text.
    static let drawnStyle = NSAttributedString.Key("drawnStyle")
    static let picture = NSAttributedString.Key("picture")
}

/// The measures and colors of a Markdown text, at the size chosen for the capsules.
struct MarkdownLook: Equatable {
    var scale = CapsuleScale()
    /// White on the capsule, black on paper.
    var ink = NSColor.white
    /// For the marks of the lists and the links. White when the app is all dark.
    var accent = NSColor.white
    /// On something filled with the accent.
    var onAccent = NSColor.black

    static let paper = MarkdownLook(scale: CapsuleScale(value: 0.86), ink: .black, accent: .black, onAccent: .white)

    func ink(_ opacity: Double) -> NSColor { ink.withAlphaComponent(opacity) }
    var soft: NSColor { ink(CapsuleStyle.secondaryTextOpacity) }

    var fontSize: CGFloat { scale.font(14) }
    var font: NSFont { .systemFont(ofSize: fontSize) }
    var codeFont: NSFont { .monospacedSystemFont(ofSize: fontSize - 1, weight: .regular) }
    var step: CGFloat { scale(24) }
    var boxSize: CGFloat { scale(15) }

    func headingFont(_ level: Int) -> NSFont {
        .systemFont(ofSize: scale.font([26, 21, 17].dropFirst(level - 1).first ?? 14), weight: .bold)
    }

    /// Where the text of a line starts, after what is drawn beside it.
    func indent(of style: MarkdownStyle) -> CGFloat {
        switch style {
        case .bullet(let level), .number(_, let level), .task(_, let level): step * CGFloat(level + 1)
        case .quote: scale(16)
        case .codeBlock: scale(12)
        default: 0
        }
    }

    func paragraph(indent: CGFloat = 0, spacing: CGFloat = 0) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.paragraphSpacing = scale(spacing)
        style.lineSpacing = scale(4)
        style.firstLineHeadIndent = indent
        style.headIndent = indent
        style.tailIndent = indent > 0 ? -scale(8) : 0
        return style
    }

    /// As wide as the text at most, and never taller than what can be seen at once.
    func size(of picture: NSImage, in width: CGFloat) -> CGSize {
        let factor = min(1, width / picture.size.width, scale(320) / picture.size.height)
        return CGSize(width: (picture.size.width * factor).rounded(), height: (picture.size.height * factor).rounded())
    }

    var base: [NSAttributedString.Key: Any] {
        [.font: font, .foregroundColor: ink, .paragraphStyle: paragraph()]
    }
}

/// Does not show the hidden marks, and draws what they mean: bullets, boxes, bars, and the background of the code.
private final class MarkdownLayout: NSLayoutManager, NSLayoutManagerDelegate {
    var look = MarkdownLook()
    /// Nil until the user moves it.
    var cursor: Int?

    override init() {
        super.init()
        delegate = self
    }

    required init?(coder: NSCoder) { nil }

    func layoutManager(
        _ layoutManager: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
        properties: UnsafePointer<NSLayoutManager.GlyphProperty>, characterIndexes: UnsafePointer<Int>,
        font: NSFont, forGlyphRange glyphRange: NSRange
    ) -> Int {
        guard let textStorage, glyphRange.length > 0 else { return 0 }
        let characters = NSRange(
            location: characterIndexes[0], length: characterIndexes[glyphRange.length - 1] - characterIndexes[0] + 1
        )
        var hidden = IndexSet()
        textStorage.enumerateAttribute(.hiddenMark, in: characters) { value, range, _ in
            if value != nil { hidden.insert(integersIn: range.location..<NSMaxRange(range)) }
        }
        guard !hidden.isEmpty else { return 0 }
        // As control characters without a width, and not left out: an empty item still needs a line for the cursor.
        let changed = (0..<glyphRange.length).map { hidden.contains(characterIndexes[$0]) ? .controlCharacter : properties[$0] }
        setGlyphs(glyphs, properties: changed, characterIndexes: characterIndexes, font: font, forGlyphRange: glyphRange)
        return glyphRange.length
    }

    func layoutManager(
        _ layoutManager: NSLayoutManager, shouldUse action: NSLayoutManager.ControlCharacterAction, forControlCharacterAt index: Int
    ) -> NSLayoutManager.ControlCharacterAction {
        textStorage?.attribute(.hiddenMark, at: index, effectiveRange: nil) == nil ? action : .zeroAdvancement
    }

    /// The box of something to do, in the coordinates of the text.
    func box(ofLineAt location: Int, level: Int) -> CGRect {
        let glyph = glyphIndexForCharacter(at: location)
        let line = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let middle = line.minY + self.location(forGlyphAt: glyph).y - look.font.capHeight / 2
        return CGRect(
            x: line.minX + look.step * CGFloat(level) + look.scale(2), y: middle - look.boxSize / 2, width: look.boxSize, height: look.boxSize
        )
    }

    override func drawBackground(forGlyphRange glyphs: NSRange, at origin: CGPoint) {
        super.drawBackground(forGlyphRange: glyphs, at: origin)
        guard let textStorage, textStorage.length > 0 else { return }
        let visible = characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let whole = NSRange(location: 0, length: textStorage.length)
        var index = visible.location
        while index < NSMaxRange(visible) {
            var range = NSRange()
            // The whole part, also when only its end has to be drawn again.
            let style = textStorage.attribute(.drawnStyle, at: index, longestEffectiveRange: &range, in: whole) as? MarkdownStyle
            index = max(NSMaxRange(range), index + 1)
            if let style { draw(style, in: range, at: origin) }
        }
    }

    private func draw(_ style: MarkdownStyle, in range: NSRange, at origin: CGPoint) {
        switch style {
        case .bullet(let level):
            let box = box(ofLineAt: range.location, level: level).offsetBy(dx: origin.x, dy: origin.y)
            let size = look.scale(6)
            look.accent.setFill()
            let dot = NSBezierPath(ovalIn: CGRect(x: box.midX - size / 2, y: box.midY - size / 2, width: size, height: size))
            // The items inside other items have an empty dot.
            if level.isMultiple(of: 2) { dot.fill() } else { look.accent.setStroke(); dot.stroke() }
        case .number(let number, let level):
            let box = box(ofLineAt: range.location, level: level).offsetBy(dx: origin.x, dy: origin.y)
            let font = NSFont.monospacedDigitSystemFont(ofSize: look.fontSize, weight: .medium)
            let text = NSAttributedString(string: number, attributes: [.font: font, .foregroundColor: look.accent])
            let size = text.size()
            text.draw(at: CGPoint(x: box.minX + look.step - look.scale(7) - size.width, y: box.midY + font.capHeight / 2 - font.ascender))
        case .task(let isDone, let level):
            draw(box: box(ofLineAt: range.location, level: level).offsetBy(dx: origin.x, dy: origin.y), isDone: isDone)
        case .quote:
            look.ink(0.4).setFill()
            let lines = rect(of: range)
            // Without round ends, so the bars of the next lines join.
            CGRect(x: origin.x, y: lines.minY + origin.y, width: look.scale(3), height: lines.height).fill()
        case .codeBlock:
            look.ink(0.09).setFill()
            NSBezierPath(roundedRect: rect(of: range).offsetBy(dx: origin.x, dy: origin.y), xRadius: look.scale(10), yRadius: look.scale(10)).fill()
        case .rule:
            look.ink(0.3).setFill()
            let line = rect(of: range).offsetBy(dx: origin.x, dy: origin.y)
            CGRect(x: line.minX, y: line.midY.rounded(), width: line.width, height: 1).fill()
        case .image:
            guard let picture = textStorage?.attribute(.picture, at: range.location, effectiveRange: nil) as? NSImage else { return }
            let line = rect(of: range).offsetBy(dx: origin.x, dy: origin.y)
            let size = look.size(of: picture, in: line.width)
            let frame = CGRect(x: line.minX, y: line.minY + look.scale(6), width: size.width, height: size.height)
            let shape = NSBezierPath(roundedRect: frame, xRadius: look.scale(8), yRadius: look.scale(8))
            NSGraphicsContext.saveGraphicsState()
            shape.addClip()
            picture.draw(in: frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
            NSGraphicsContext.restoreGraphicsState()
            // The cursor has no place in a picture: a border says that it is the one Delete removes.
            if cursor == NSMaxRange(range) {
                look.accent.setStroke()
                shape.lineWidth = 2
                shape.stroke()
            }
        case .bold, .italic, .struck, .code, .link, .heading: break
        }
    }

    private func draw(box: CGRect, isDone: Bool) {
        let shape = NSBezierPath(roundedRect: box.insetBy(dx: 0.75, dy: 0.75), xRadius: look.scale(4), yRadius: look.scale(4))
        shape.lineWidth = 1.5
        guard isDone else {
            look.soft.setStroke()
            return shape.stroke()
        }
        look.accent.setFill()
        look.accent.setStroke()
        shape.fill()
        shape.stroke()
        let check = NSBezierPath()
        check.move(to: CGPoint(x: box.minX + box.width * 0.27, y: box.minY + box.height * 0.53))
        check.line(to: CGPoint(x: box.minX + box.width * 0.44, y: box.minY + box.height * 0.69))
        check.line(to: CGPoint(x: box.minX + box.width * 0.74, y: box.minY + box.height * 0.33))
        check.lineWidth = look.scale.value * 1.8
        check.lineCapStyle = .round
        check.lineJoinStyle = .round
        look.onAccent.setStroke()
        check.stroke()
    }

    private func rect(of characters: NSRange) -> CGRect {
        var union = CGRect.null
        enumerateLineFragments(forGlyphRange: glyphRange(forCharacterRange: characters, actualCharacterRange: nil)) { line, _, _, _, _ in
            union = union.union(line)
        }
        return union
    }
}

/// A Markdown text shown as it looks. The marks of a title, a list, or a quote are never seen; those around a
/// few words, such as the stars of the bold, come back while the cursor is there.
final class MarkdownTextView: NSTextView {
    var look = MarkdownLook() {
        didSet {
            guard look != oldValue else { return }
            markdownLayout.look = look
            applyStyles(isNew: true)
        }
    }

    /// Where the pictures of the note are.
    weak var pictures: NoteBook?

    private let markdownLayout: MarkdownLayout
    private var spans: [MarkdownSpan] = []
    /// The text of the spans. While the text changes they are about the old one.
    private var styledText: String?
    private var shownMarks: [NSRange] = []
    /// A note that has just been opened is only to read.
    private var hasMoved = false

    init() {
        let storage = NSTextStorage()
        markdownLayout = MarkdownLayout()
        let container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        storage.addLayoutManager(markdownLayout)
        markdownLayout.addTextContainer(container)
        super.init(frame: .zero, textContainer: container)
        ownedStorage = storage
        isRichText = false
        allowsUndo = true
        drawsBackground = false
        insertionPointColor = .white
        isVerticallyResizable = true
        autoresizingMask = .width
        maxSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        typingAttributes = look.base
        // They would change the marks of Markdown.
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isAutomaticDataDetectionEnabled = false
    }

    /// Nobody else keeps the storage, which the text view does not own.
    private var ownedStorage: NSTextStorage?

    required init?(coder: NSCoder) { nil }

    /// It appears when the user opens a note, to write in it.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
    }

    /// Shows another text, which cannot be undone.
    func show(_ text: String) {
        string = text
        undoManager?.removeAllActions()
        applyStyles(isNew: true)
        setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        hasMoved = false
        markdownLayout.cursor = nil
        applyStyles()
    }

    /// What the user sees, without the hidden marks.
    var shownText: String {
        guard let textStorage else { return "" }
        var shown = ""
        textStorage.enumerateAttribute(.hiddenMark, in: NSRange(location: 0, length: textStorage.length)) { value, range, _ in
            if value == nil { shown += (textStorage.string as NSString).substring(with: range) }
        }
        return shown
    }

    // MARK: Look

    override func didChangeText() {
        super.didChangeText()
        applyStyles()
        // The cursor may now be before a mark that has just been hidden.
        setSelectedRange(selectedRange())
    }

    private func applyStyles(isNew: Bool = false) {
        // The letters being composed have a look of their own.
        guard let textStorage, !hasMarkedText() else { return }
        let text = textStorage.string
        let isChanged = text != styledText
        if isChanged {
            spans = markdownSpans(in: text).filter { span in
                // The text of a picture that is not there stays in sight.
                guard case .image(let path) = span.style else { return true }
                return pictures?.picture(at: path) != nil
            }
            styledText = text
        }
        let shown = spans.flatMap { span in span.marks.filter { isShown($0, of: span) } }
        // The cursor moves much more often than it reaches a mark.
        guard isNew || isChanged || shown != shownMarks else { return }
        shownMarks = shown
        let styled = styled(text)
        let string = text as NSString
        textStorage.beginEditing()
        var start = 0
        while start < string.length {
            let line = string.lineRange(for: NSRange(location: start, length: 0))
            start = NSMaxRange(line)
            // Touching only the lines that change keeps a long note quick, and the others still.
            guard isNew || !textStorage.attributedSubstring(from: line).isEqual(to: styled.attributedSubstring(from: line)) else { continue }
            styled.enumerateAttributes(in: line) { attributes, range, _ in textStorage.setAttributes(attributes, range: range) }
        }
        textStorage.endEditing()
        typingAttributes = look.base
        needsDisplay = true
    }

    private func styled(_ text: String) -> NSAttributedString {
        let styled = NSMutableAttributedString(string: text, attributes: look.base)
        for span in spans {
            apply(span, to: styled)
            for mark in span.marks where mark.length > 0 {
                if isShown(mark, of: span) {
                    styled.addAttribute(.foregroundColor, value: look.ink(0.5), range: mark)
                    styled.removeAttribute(.strikethroughStyle, range: mark)
                } else {
                    styled.addAttribute(.hiddenMark, value: true, range: mark)
                    if span.style == .codeBlock {
                        // The two lines around the code become its margins.
                        let line = (text as NSString).lineRange(for: mark)
                        styled.addAttribute(.font, value: NSFont.systemFont(ofSize: look.scale(4)), range: line)
                    }
                }
            }
        }
        return styled
    }

    /// Whether the cursor, or all the chosen text, is where a mark has to be seen to be changed.
    private func isShown(_ mark: NSRange, of span: MarkdownSpan) -> Bool {
        guard !span.style.startsLine, hasMoved else { return false }
        let place = [.codeBlock, .rule].contains(span.style) ? mark : span.range
        let cursor = selectedRange()
        return cursor.location >= place.location && NSMaxRange(cursor) <= NSMaxRange(place)
    }

    private func apply(_ span: MarkdownSpan, to text: NSMutableAttributedString) {
        let line = (text.string as NSString).lineRange(for: span.range)
        func set(_ key: NSAttributedString.Key, _ value: Any) { text.addAttribute(key, value: value, range: span.range) }
        func changeFonts(_ change: (NSFont) -> NSFont) {
            text.enumerateAttribute(.font, in: span.range) { font, range, _ in
                if let font = font as? NSFont { text.addAttribute(.font, value: change(font), range: range) }
            }
        }
        switch span.style {
        case .heading(let level):
            text.addAttribute(.font, value: look.headingFont(level), range: line)
            text.addAttribute(.paragraphStyle, value: look.paragraph(spacing: 4), range: line)
        case .bold: changeFonts { NSFontManager.shared.convert($0, toHaveTrait: .boldFontMask) }
        case .italic: changeFonts { NSFontManager.shared.convert($0, toHaveTrait: .italicFontMask) }
        case .struck: set(.strikethroughStyle, NSUnderlineStyle.single.rawValue)
        case .code:
            changeFonts { .monospacedSystemFont(ofSize: $0.pointSize - 1, weight: .regular) }
            set(.backgroundColor, look.ink(0.12))
        case .link:
            set(.foregroundColor, look.accent)
            set(.underlineStyle, NSUnderlineStyle.single.rawValue)
        case .quote: set(.foregroundColor, look.soft)
        case .codeBlock: text.addAttribute(.font, value: look.codeFont, range: line)
        case .task(isDone: true, _):
            set(.foregroundColor, look.soft)
            set(.strikethroughStyle, NSUnderlineStyle.single.rawValue)
        case .image(let path):
            guard let picture = pictures?.picture(at: path) else { break }
            set(.picture, picture)
            let style = NSMutableParagraphStyle()
            style.minimumLineHeight = look.size(of: picture, in: textWidth).height + look.scale(12)
            style.maximumLineHeight = style.minimumLineHeight
            text.addAttribute(.paragraphStyle, value: style, range: line)
        case .task, .bullet, .number, .rule: break
        }
        let indent = look.indent(of: span.style)
        if indent > 0 { text.addAttribute(.paragraphStyle, value: look.paragraph(indent: indent), range: line) }
        let isDrawn = switch span.style {
        case .bold, .italic, .struck, .code, .link, .heading: false
        // While its marks are seen, the line is not drawn over them.
        case .rule: !isShown(span.range, of: span)
        case .quote, .codeBlock, .bullet, .number, .task, .image: true
        }
        if isDrawn { set(.drawnStyle, span.style) }
    }

    private var textWidth: CGFloat { max(1, frame.width - 2 * textContainerInset.width) }

    override func setFrameSize(_ size: NSSize) {
        let old = frame.width
        super.setFrameSize(size)
        // The pictures are as wide as the text.
        if frame.width != old, spans.contains(where: { if case .image = $0.style { true } else { false } }) { applyStyles(isNew: true) }
    }

    // MARK: Pictures

    /// Without them ⌘V would be off for a picture, and a dragged one refused.
    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] { super.readablePasteboardTypes + [.fileURL, .png, .tiff] }
    override var acceptableDragTypes: [NSPasteboard.PasteboardType] { super.acceptableDragTypes + [.fileURL, .png, .tiff] }

    override func paste(_ sender: Any?) {
        if !insertPictures(from: .general) { super.paste(sender) }
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let place = characterIndexForInsertion(at: convert(sender.draggingLocation, from: nil))
        guard !Self.pictures(on: sender.draggingPasteboard).isEmpty else { return super.performDragOperation(sender) }
        setSelectedRange(NSRange(location: place, length: 0))
        return insertPictures(from: sender.draggingPasteboard)
    }

    private static func pictures(on board: NSPasteboard) -> [NotePicture] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true, .urlReadingContentsConformToTypes: [UTType.image.identifier]
        ]
        let files = board.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
        guard files.isEmpty else { return files.map(NotePicture.file) }
        // Some apps copy their text also as a picture.
        guard board.string(forType: .string) == nil else { return [] }
        let png = board.data(forType: .png)
            ?? board.data(forType: .tiff).flatMap(NSBitmapImageRep.init)?.representation(using: .png, properties: [:])
        return png.map { [.png($0)] } ?? []
    }

    /// Each on a line of its own. False when there is no picture here.
    func insertPictures(from board: NSPasteboard) -> Bool {
        let lines = Self.pictures(on: board).compactMap { picture -> String? in
            guard let path = pictures?.addPicture(picture) else { return nil }
            let name = if case .file(let url) = picture { url.deletingPathExtension().lastPathComponent } else { "image" }
            return "![\(name.filter { !"[]\n".contains($0) })](\(path))"
        }
        guard !lines.isEmpty else { return false }
        let cursor = selectedRange()
        let text = string as NSString
        let line = text.lineRange(for: NSRange(location: cursor.location, length: 0))
        insertText((cursor.location > line.location ? "\n" : "") + lines.joined(separator: "\n") + "\n", replacementRange: cursor)
        return true
    }

    // MARK: Cursor

    /// The hidden mark at the start of the line with this place, such as the "- " of an item.
    private func startMark(at location: Int) -> NSRange? {
        guard styledText == string else { return nil }
        return spans.first { $0.style.startsLine && $0.range.location <= location && location <= NSMaxRange($0.range) }?.marks.first
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        var ranges = ranges
        if ranges.count == 1, let cursor = ranges.first?.rangeValue, cursor.length == 0,
           let mark = startMark(at: cursor.location), cursor.location < NSMaxRange(mark) {
            // The cursor cannot stop among characters that are not there: going back it leaves the line.
            let isGoingBack = selectedRange() == NSRange(location: NSMaxRange(mark), length: 0) && cursor.location == NSMaxRange(mark) - 1
            let place = isGoingBack && mark.location > 0 ? mark.location - 1 : NSMaxRange(mark)
            ranges = [NSValue(range: NSRange(location: place, length: 0))]
        }
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        hasMoved = true
        markdownLayout.cursor = selectedRange().length == 0 ? selectedRange().location : nil
        needsDisplay = true
        // The marks come and go with the cursor, but not under the pointer while it chooses.
        if !stillSelecting, styledText == string { applyStyles() }
    }

    // MARK: Writing

    override func insertNewline(_ sender: Any?) {
        let text = string as NSString
        let cursor = selectedRange()
        var end = 0, contentsEnd = 0, start = 0
        text.getLineStart(&start, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: cursor.location, length: 0))
        let before = NSRange(location: start, length: cursor.location - start)
        let after = NSRange(location: cursor.location, length: contentsEnd - cursor.location)
        let isInList = cursor.length == 0 && startMark(at: cursor.location) != nil
        switch isInList ? markdownReturn(before: text.substring(with: before), after: text.substring(with: after)) : nil {
        case .next(let mark): insertText("\n" + mark, replacementRange: cursor)
        case .end: insertText("", replacementRange: before)
        case nil: super.insertNewline(sender)
        }
    }

    /// At the start of a title or of an item, it becomes ordinary text.
    override func deleteBackward(_ sender: Any?) {
        let cursor = selectedRange()
        guard cursor.length == 0, let mark = startMark(at: cursor.location), mark.length > 0, cursor.location == NSMaxRange(mark) else {
            return super.deleteBackward(sender)
        }
        insertText("", replacementRange: mark)
    }

    /// In a list, moves the item inside the one above.
    override func insertTab(_ sender: Any?) {
        guard let mark = itemMark() else { return super.insertTab(sender) }
        moveItem(at: mark, removing: 0, adding: "  ")
    }

    override func insertBacktab(_ sender: Any?) {
        guard let mark = itemMark() else { return }
        let spaces = (string as NSString).substring(with: mark).prefix(2).prefix { $0 == " " }.count
        moveItem(at: mark, removing: spaces, adding: "")
    }

    private func itemMark() -> NSRange? {
        guard let mark = startMark(at: selectedRange().location) else { return nil }
        let style = spans.first { $0.marks.first == mark }?.style
        return switch style {
        case .bullet, .number, .task: mark
        default: nil
        }
    }

    private func moveItem(at mark: NSRange, removing count: Int, adding spaces: String) {
        let cursor = selectedRange()
        insertText(spaces, replacementRange: NSRange(location: mark.location, length: count))
        setSelectedRange(NSRange(location: max(mark.location, cursor.location + spaces.count - count), length: cursor.length))
    }

    // MARK: Pointer

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if clickBox(at: point) { return }
        if event.modifierFlags.contains(.command), let link = link(at: point) {
            NSWorkspace.shared.open(link)
            return
        }
        super.mouseDown(with: event)
    }

    /// Marks something as done, or to do again. False when there is no box here.
    func clickBox(at point: CGPoint) -> Bool {
        let point = CGPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        for span in spans {
            guard case .task(let isDone, let level) = span.style, let mark = span.marks.first,
                  markdownLayout.box(ofLineAt: mark.location, level: level).insetBy(dx: -4, dy: -4).contains(point) else { continue }
            let bracket = (string as NSString).range(of: "[", range: mark)
            let cursor = selectedRange()
            insertText(isDone ? " " : "x", replacementRange: NSRange(location: bracket.location + 1, length: 1))
            setSelectedRange(cursor)
            return true
        }
        return false
    }

    /// The middle of the box of a line, for the checks.
    func boxCenter(ofLineAt location: Int) -> CGPoint? {
        guard let span = spans.first(where: { $0.range.location == location }), case .task(_, let level) = span.style else { return nil }
        let box = markdownLayout.box(ofLineAt: location, level: level)
        return CGPoint(x: box.midX + textContainerOrigin.x, y: box.midY + textContainerOrigin.y)
    }

    private func link(at point: CGPoint) -> URL? {
        let index = characterIndexForInsertion(at: point)
        for span in spans {
            guard case .link(let address) = span.style, NSLocationInRange(index, span.range), let url = URL(string: address) else { continue }
            return ["http", "https", "mailto"].contains(url.scheme?.lowercased()) ? url : nil
        }
        return nil
    }
}
