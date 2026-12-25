import AppKit
import CoreGraphics
import CoreText
import Foundation

struct MarkdownPDFConversionProvider: ConversionProvider {
    private static let sourceExtensions: Set<String> = ["md", "markdown"]
    private static let pageRect = CGRect(x: 0, y: 0, width: 595.28, height: 841.89)
    private static let pageMargin: CGFloat = 56
    private static let bodyFontSize: CGFloat = 11
    private static let headingSizes: [CGFloat] = [24, 20, 16, 14, 12, 11]
    private static let quoteIndent: CGFloat = 14
    private static let listIndentStep: CGFloat = 18
    private static let maxIndent: CGFloat = 240
    private static let codeIndent: CGFloat = 12
    private static let codeFontSize: CGFloat = 10

    func destinations(for source: URL) async -> [ConversionTarget] {
        guard Self.sourceExtensions.contains(source.pathExtension.lowercased()) else { return [] }
        return [ConversionTarget(fileExtension: "pdf")]
    }

    func convert(
        _ source: URL,
        to target: ConversionTarget,
        outputURL: URL,
        progress: @escaping @Sendable (ConversionProgress) -> Void
    ) async throws {
        guard Self.sourceExtensions.contains(source.pathExtension.lowercased()),
              target.fileExtension == "pdf" else {
            throw FileConversionError.unsupportedTarget
        }
        try Task.checkCancellation()
        let renderTask = Task.detached(priority: .userInitiated) {
            try Self.render(source: source, outputURL: outputURL, progress: progress)
        }
        try await withTaskCancellationHandler {
            try await renderTask.value
        } onCancel: {
            renderTask.cancel()
        }
    }

    private static func render(
        source: URL,
        outputURL: URL,
        progress: @escaping @Sendable (ConversionProgress) -> Void
    ) throws {
        try Task.checkCancellation()
        progress(.indeterminate)
        let markdown = try String(contentsOf: source, encoding: .utf8)
        let attributed = parseMarkdown(markdown)
        let content = makeContent(from: parseBlocks(from: attributed))
        let framesetter = CTFramesetterCreateWithAttributedString(content as CFAttributedString)
        let contentRect = pageRect.insetBy(dx: pageMargin, dy: pageMargin)
        let path = CGPath(rect: contentRect, transform: nil)
        let frames = paginate(framesetter: framesetter, path: path, contentLength: content.length)
        let pageCount = max(frames.count, 1)

        let fileManager = FileManager.default
        var succeeded = false
        defer {
            if !succeeded { try? fileManager.removeItem(at: outputURL) }
        }
        guard let consumer = CGDataConsumer(url: outputURL as CFURL) else {
            throw FileConversionError.providerProducedNoOutput
        }
        var mediaBox = pageRect
        guard let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            throw FileConversionError.providerProducedNoOutput
        }
        var closed = false
        defer {
            if !closed { context.closePDF() }
        }

        for pageIndex in 0..<pageCount {
            try Task.checkCancellation()
            context.beginPDFPage(nil)
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(pageRect)
            if pageIndex < frames.count {
                CTFrameDraw(frames[pageIndex], context)
            }
            context.endPDFPage()
            progress(.fraction(Double(pageIndex + 1) / Double(pageCount)))
        }
        context.closePDF()
        closed = true
        succeeded = true
    }

    private static func parseMarkdown(_ markdown: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            allowsExtendedAttributes: false,
            interpretedSyntax: .full,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        if let parsed = try? AttributedString(markdown: markdown, options: options) {
            return parsed
        }
        return AttributedString(markdown)
    }

    private static func paginate(
        framesetter: CTFramesetter,
        path: CGPath,
        contentLength: Int
    ) -> [CTFrame] {
        guard contentLength > 0 else { return [] }
        var frames: [CTFrame] = []
        var offset = 0
        while offset < contentLength {
            let frame = CTFramesetterCreateFrame(
                framesetter,
                CFRange(location: offset, length: 0),
                path,
                nil
            )
            let visible = CTFrameGetVisibleStringRange(frame)
            guard visible.length > 0 else { break }
            let nextOffset = visible.location + visible.length
            guard nextOffset > offset else { break }
            frames.append(frame)
            offset = nextOffset
        }
        return frames
    }

    // MARK: - Markdown model

    private struct StyledRun {
        var text: String
        var inline: InlinePresentationIntent
        var isLink: Bool
    }

    private struct MarkdownTableRow {
        var cells: [[StyledRun]]
        var isHeader: Bool
    }

    private enum BlockKind {
        case text(listDepth: Int, marker: String?, quoteDepth: Int)
        case heading(level: Int, quoteDepth: Int)
        case codeBlock
        case thematicBreak
        case table(rows: [MarkdownTableRow])
    }

    private struct MarkdownBlock {
        var kind: BlockKind
        var runs: [StyledRun]
    }

    private struct TableRunInfo {
        var tableID: Int
        var rowID: Int
        var isHeader: Bool
        var cellID: Int
    }

    private struct ListInfo {
        var depth: Int
        var ordinal: Int
        var isOrdered: Bool
    }

    private static func parseBlocks(from attributed: AttributedString) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var activeBlock: MarkdownBlock?
        var activeKey: Int?
        var hasActiveKey = false
        var tableAccumulator = TableAccumulator()

        func flushActiveBlock() {
            if let activeBlock {
                blocks.append(activeBlock)
            }
            activeBlock = nil
            activeKey = nil
            hasActiveKey = false
        }

        for run in attributed.runs {
            let styledRun = StyledRun(
                text: String(attributed.characters[run.range]),
                inline: run.inlinePresentationIntent ?? [],
                isLink: run.link != nil
            )
            let components = run.presentationIntent?.components ?? []

            if let tableInfo = tableRunInfo(from: components) {
                flushActiveBlock()
                tableAccumulator.add(styledRun, info: tableInfo, into: &blocks)
                continue
            }

            tableAccumulator.flush(into: &blocks)
            let identity = components.first?.identity
            if activeBlock != nil, hasActiveKey == (identity != nil), activeKey == identity {
                activeBlock?.runs.append(styledRun)
            } else {
                flushActiveBlock()
                activeBlock = MarkdownBlock(kind: blockKind(from: components), runs: [styledRun])
                activeKey = identity
                hasActiveKey = identity != nil
            }
        }

        tableAccumulator.flush(into: &blocks)
        flushActiveBlock()
        return blocks
    }

    private static func tableRunInfo(
        from components: [PresentationIntent.IntentType]
    ) -> TableRunInfo? {
        guard let table = components.last(where: {
                  if case .table = $0.kind { return true } else { return false }
              }),
              let rowIndex = components.firstIndex(where: {
                  switch $0.kind {
                  case .tableHeaderRow, .tableRow: return true
                  default: return false
                  }
              }),
              let cell = components.first(where: {
                  if case .tableCell = $0.kind { return true } else { return false }
              }) else {
            return nil
        }
        let isHeader: Bool
        if case .tableHeaderRow = components[rowIndex].kind {
            isHeader = true
        } else {
            isHeader = false
        }
        return TableRunInfo(
            tableID: table.identity,
            rowID: components[rowIndex].identity,
            isHeader: isHeader,
            cellID: cell.identity
        )
    }

    private static func blockKind(
        from components: [PresentationIntent.IntentType]
    ) -> BlockKind {
        let quoteDepth = components.reduce(0) { count, component in
            if case .blockQuote = component.kind { return count + 1 }
            return count
        }
        guard let first = components.first else {
            return .text(listDepth: 0, marker: nil, quoteDepth: 0)
        }
        switch first.kind {
        case .header(let level):
            return .heading(level: level, quoteDepth: quoteDepth)
        case .codeBlock:
            return .codeBlock
        case .thematicBreak:
            return .thematicBreak
        case .paragraph:
            if let list = listInfo(from: components) {
                let marker = list.isOrdered ? "\(list.ordinal)." : "•"
                return .text(listDepth: list.depth, marker: marker, quoteDepth: quoteDepth)
            }
            return .text(listDepth: 0, marker: nil, quoteDepth: quoteDepth)
        default:
            return .text(listDepth: 0, marker: nil, quoteDepth: quoteDepth)
        }
    }

    private static func listInfo(
        from components: [PresentationIntent.IntentType]
    ) -> ListInfo? {
        guard let itemIndex = components.firstIndex(where: {
                  if case .listItem = $0.kind { return true } else { return false }
              }),
              case .listItem(let ordinal) = components[itemIndex].kind else {
            return nil
        }
        let depth = components.reduce(0) { count, component in
            if case .listItem = component.kind { return count + 1 }
            return count
        }
        var isOrdered = false
        if itemIndex + 1 < components.count {
            if case .orderedList = components[itemIndex + 1].kind {
                isOrdered = true
            }
        }
        return ListInfo(depth: depth, ordinal: ordinal, isOrdered: isOrdered)
    }

    private struct TableAccumulator {
        private var tableID: Int?
        private var rowID: Int?
        private var rowIsHeader = false
        private var cellID: Int?
        private var cellRuns: [StyledRun] = []
        private var rowCells: [[StyledRun]] = []
        private var rows: [MarkdownTableRow] = []

        mutating func add(
            _ run: StyledRun,
            info: TableRunInfo,
            into blocks: inout [MarkdownBlock]
        ) {
            if tableID != info.tableID {
                flush(into: &blocks)
                tableID = info.tableID
            }
            if rowID != info.rowID {
                finishRow()
                rowID = info.rowID
                rowIsHeader = info.isHeader
            }
            if cellID != info.cellID {
                finishCell()
                cellID = info.cellID
                cellRuns = [run]
            } else {
                cellRuns.append(run)
            }
        }

        mutating func flush(into blocks: inout [MarkdownBlock]) {
            finishRow()
            if !rows.isEmpty {
                blocks.append(MarkdownBlock(kind: .table(rows: rows), runs: []))
            }
            tableID = nil
            rows = []
            rowCells = []
            cellRuns = []
            cellID = nil
        }

        private mutating func finishCell() {
            guard cellID != nil else { return }
            rowCells.append(cellRuns)
            cellRuns = []
            cellID = nil
        }

        private mutating func finishRow() {
            guard rowID != nil else { return }
            finishCell()
            rows.append(MarkdownTableRow(cells: rowCells, isHeader: rowIsHeader))
            rowCells = []
            rowID = nil
        }
    }

    // MARK: - Attributed layout

    private struct Typography {
        var fontSize: CGFloat
        var bold = false
        var italic = false
        var monospaced = false
        var color: CGColor
        var paragraphStyle: NSParagraphStyle
    }

    private static var textColor: CGColor { CGColor(gray: 0.08, alpha: 1) }
    private static var quoteColor: CGColor { CGColor(gray: 0.35, alpha: 1) }
    private static var linkColor: CGColor { CGColor(red: 0.05, green: 0.30, blue: 0.75, alpha: 1) }
    private static var foregroundColorKey: NSAttributedString.Key {
        NSAttributedString.Key(kCTForegroundColorAttributeName as String)
    }
    private static var underlineStyleKey: NSAttributedString.Key {
        NSAttributedString.Key(kCTUnderlineStyleAttributeName as String)
    }

    private static func makeContent(from blocks: [MarkdownBlock]) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for (index, block) in blocks.enumerated() {
            let trailingAttributes = append(block, to: result, isFirstBlock: index == 0)
            if index < blocks.count - 1 {
                result.append(NSAttributedString(string: "\n", attributes: trailingAttributes))
            }
        }
        return result
    }

    private static func append(
        _ block: MarkdownBlock,
        to result: NSMutableAttributedString,
        isFirstBlock: Bool
    ) -> [NSAttributedString.Key: Any] {
        switch block.kind {
        case .text(let listDepth, let marker, let quoteDepth):
            let baseIndent = min(
                CGFloat(quoteDepth) * quoteIndent + CGFloat(max(0, listDepth - 1)) * listIndentStep,
                maxIndent
            )
            let color = quoteDepth > 0 ? quoteColor : textColor
            let bodyFont = font(
                size: bodyFontSize,
                bold: false,
                italic: false,
                monospaced: false
            )
            let markerText = marker.map { $0 + " " }
            let hangingIndent = markerText.map {
                textWidth($0, font: bodyFont)
            } ?? 0
            let style = paragraphStyle(
                lineSpacing: 3,
                paragraphSpacing: marker == nil ? 6 : 4,
                firstLineHeadIndent: baseIndent,
                headIndent: min(baseIndent + hangingIndent, maxIndent)
            )
            let typography = Typography(
                fontSize: bodyFontSize,
                color: color,
                paragraphStyle: style
            )
            if let markerText {
                result.append(
                    NSAttributedString(
                        string: markerText,
                        attributes: plainAttributes(for: typography)
                    )
                )
            }
            append(block.runs, to: result, typography: typography)
            return plainAttributes(for: typography)

        case .heading(let level, let quoteDepth):
            let clampedLevel = min(max(level, 1), headingSizes.count)
            let size = headingSizes[clampedLevel - 1]
            let color = quoteDepth > 0 ? quoteColor : textColor
            let indent = min(CGFloat(quoteDepth) * quoteIndent, maxIndent)
            let style = paragraphStyle(
                lineSpacing: 1,
                paragraphSpacing: 6,
                paragraphSpacingBefore: isFirstBlock ? 0 : 10,
                firstLineHeadIndent: indent,
                headIndent: indent
            )
            let typography = Typography(
                fontSize: size,
                bold: true,
                color: color,
                paragraphStyle: style
            )
            append(block.runs, to: result, typography: typography)
            return plainAttributes(for: typography)

        case .codeBlock:
            var rawText = block.runs.map(\.text).joined()
            while rawText.hasSuffix("\n") { rawText.removeLast() }
            let lines = rawText.split(separator: "\n", omittingEmptySubsequences: false)
            var trailingAttributes: [NSAttributedString.Key: Any] = [:]
            for (lineIndex, line) in lines.enumerated() {
                let isLastLine = lineIndex == lines.count - 1
                let style = paragraphStyle(
                    lineSpacing: 2,
                    paragraphSpacing: isLastLine ? 8 : 0,
                    paragraphSpacingBefore: lineIndex == 0 && !isFirstBlock ? 4 : 0,
                    firstLineHeadIndent: codeIndent,
                    headIndent: codeIndent,
                    lineBreakMode: .byCharWrapping
                )
                let typography = Typography(
                    fontSize: codeFontSize,
                    monospaced: true,
                    color: textColor,
                    paragraphStyle: style
                )
                trailingAttributes = plainAttributes(for: typography)
                result.append(
                    NSAttributedString(string: String(line), attributes: trailingAttributes)
                )
                if !isLastLine {
                    result.append(
                        NSAttributedString(string: "\n", attributes: trailingAttributes)
                    )
                }
            }
            return trailingAttributes

        case .thematicBreak:
            let style = paragraphStyle(
                lineSpacing: 2,
                paragraphSpacing: 6,
                paragraphSpacingBefore: isFirstBlock ? 0 : 4,
                alignment: .center
            )
            let typography = Typography(
                fontSize: 12,
                color: quoteColor,
                paragraphStyle: style
            )
            let text = block.runs.map(\.text).joined()
            result.append(
                NSAttributedString(
                    string: text,
                    attributes: plainAttributes(for: typography)
                )
            )
            return plainAttributes(for: typography)

        case .table(let rows):
            let tableFontSize: CGFloat = 10.5
            var trailingAttributes: [NSAttributedString.Key: Any] = [:]
            for (rowIndex, row) in rows.enumerated() {
                let isLastRow = rowIndex == rows.count - 1
                let style = paragraphStyle(
                    lineSpacing: 2,
                    paragraphSpacing: isLastRow ? 6 : 2,
                    paragraphSpacingBefore: rowIndex == 0 && !isFirstBlock ? 4 : 0
                )
                let typography = Typography(
                    fontSize: tableFontSize,
                    bold: row.isHeader,
                    color: textColor,
                    paragraphStyle: style
                )
                for (cellIndex, cellRuns) in row.cells.enumerated() {
                    if cellIndex > 0 {
                        let separator = StyledRun(
                            text: " | ",
                            inline: [],
                            isLink: false
                        )
                        result.append(
                            NSAttributedString(
                                string: separator.text,
                                attributes: attributes(for: separator, typography: typography)
                            )
                        )
                    }
                    append(cellRuns, to: result, typography: typography)
                }
                trailingAttributes = plainAttributes(for: typography)
                if !isLastRow {
                    result.append(
                        NSAttributedString(string: "\n", attributes: trailingAttributes)
                    )
                }
            }
            return trailingAttributes
        }
    }

    private static func append(
        _ runs: [StyledRun],
        to result: NSMutableAttributedString,
        typography: Typography
    ) {
        for run in runs {
            result.append(
                NSAttributedString(
                    string: run.text,
                    attributes: attributes(for: run, typography: typography)
                )
            )
        }
    }

    private static func attributes(
        for run: StyledRun,
        typography: Typography
    ) -> [NSAttributedString.Key: Any] {
        let isStrong = run.inline.contains(.stronglyEmphasized)
        let isEmphasized = run.inline.contains(.emphasized)
        let isInlineCode = run.inline.contains(.code)
        let bold = typography.bold || isStrong
        let italic = typography.italic || isEmphasized
        let monospaced = typography.monospaced || isInlineCode
        let size = isInlineCode && !typography.monospaced
            ? max(8, typography.fontSize - 1)
            : typography.fontSize
        var result: [NSAttributedString.Key: Any] = [
            .font: font(
                size: size,
                bold: bold,
                italic: italic && !monospaced,
                monospaced: monospaced
            ),
            .paragraphStyle: typography.paragraphStyle,
            foregroundColorKey: run.isLink ? linkColor : typography.color
        ]
        if run.isLink {
            result[underlineStyleKey] = NSNumber(value: CTUnderlineStyle.single.rawValue)
        }
        return result
    }

    private static func plainAttributes(
        for typography: Typography
    ) -> [NSAttributedString.Key: Any] {
        [
            .font: font(
                size: typography.fontSize,
                bold: typography.bold,
                italic: typography.italic,
                monospaced: typography.monospaced
            ),
            .paragraphStyle: typography.paragraphStyle,
            foregroundColorKey: typography.color
        ]
    }

    private static func paragraphStyle(
        lineSpacing: CGFloat,
        paragraphSpacing: CGFloat,
        paragraphSpacingBefore: CGFloat = 0,
        firstLineHeadIndent: CGFloat = 0,
        headIndent: CGFloat = 0,
        alignment: NSTextAlignment = .left,
        lineBreakMode: NSLineBreakMode = .byWordWrapping
    ) -> NSMutableParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineBreakMode = lineBreakMode
        style.lineSpacing = lineSpacing
        style.paragraphSpacing = paragraphSpacing
        style.paragraphSpacingBefore = paragraphSpacingBefore
        style.firstLineHeadIndent = firstLineHeadIndent
        style.headIndent = headIndent
        return style
    }

    private static func font(
        size: CGFloat,
        bold: Bool,
        italic: Bool,
        monospaced: Bool
    ) -> NSFont {
        if monospaced {
            return NSFont.monospacedSystemFont(
                ofSize: size,
                weight: bold ? .bold : .regular
            )
        }
        let base = NSFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
        guard italic else { return base }
        var traits: NSFontDescriptor.SymbolicTraits = [.italic]
        if bold { traits.insert(.bold) }
        let descriptor = base.fontDescriptor.withSymbolicTraits(traits)
        return NSFont(descriptor: descriptor, size: size) ?? base
    }

    private static func textWidth(_ string: String, font: NSFont) -> CGFloat {
        let attributed = NSAttributedString(string: string, attributes: [.font: font])
        let line = CTLineCreateWithAttributedString(attributed)
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        return CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
    }
}
