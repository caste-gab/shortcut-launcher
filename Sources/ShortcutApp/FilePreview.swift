import AppKit
import PDFKit
import Quartz
import ShortcutCore
import SwiftUI
import UniformTypeIdentifiers

/// What is in the search capsule while the user looks at a file: the file, under a line with the way back.
struct FilePreviewView: View {
    @Environment(\.capsuleScale) private var scale
    let file: FoundFile
    let openKeys: String
    let leadingInset: CGFloat
    let back: () -> Void
    let open: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: scale(10)) {
                Button(action: back) { CapsuleChip(systemImage: "chevron.left", color: .sun) }
                    .buttonStyle(.plain)
                    .help(tr("Torna ai risultati"))
                    .accessibilityLabel(tr("Torna ai risultati"))
                CapsuleLabel(title: file.name, detail: file.folder == FileIndex.homeName ? tr("Cartella utente") : file.folder)
                Button(tr("Apri"), action: open)
                    .buttonStyle(CapsuleButtonStyle())
                    .help(tr("Apri nella sua app \(openKeys)"))
                EscButton(help: tr("Torna ai risultati"), action: back)
            }
            .padding(.leading, leadingInset)
            .padding(.trailing, scale(12))
            .frame(height: scale(CapsuleStyle.height))
            FileContent(url: file.url)
                .clipShape(RoundedRectangle(cornerRadius: scale(14), style: .circular))
                .padding([.horizontal, .bottom], scale(10))
                .padding(.top, scale(2))
        }
    }
}

/// Says that Esc goes back, and does the same with a click.
struct EscButton: View {
    let help: String
    let action: () -> Void

    var body: some View {
        Button("Esc", action: action)
            .buttonStyle(CapsuleButtonStyle())
            .help(help)
            .accessibilityLabel(help)
    }
}

/// macOS draws the previews of PDFs and pictures in another program, which does not feel the scrolling while the
/// app is not the active one, and the capsule leaves the active one where it is. So the app draws these itself.
struct FileContent: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> FileContentView { FileContentView() }

    func updateNSView(_ view: FileContentView, context: Context) { view.show(url) }

    static func dismantleNSView(_ view: FileContentView, coordinator: ()) { view.clear() }
}

final class FileContentView: NSView {
    private var url: URL?
    private var content: NSView?
    private var loading: Task<Void, Never>?

    func show(_ url: URL) {
        guard url != self.url else { return }
        clear()
        self.url = url
        let type = UTType(filenameExtension: url.pathExtension)
        if type?.conforms(to: .pdf) == true, let document = PDFDocument(url: url), !document.isLocked, document.pageCount > 0 {
            put(PreviewScrollView(PagesView(document)))
        } else if type?.conforms(to: .image) == true, type?.conforms(to: .gif) != true, type?.conforms(to: .svg) != true {
            let view = PictureView()
            put(PreviewScrollView(view))
            loading = Task { [weak view] in
                // A large photo takes a moment.
                let picture = await Task.detached(priority: .userInitiated) { PictureView.read(url) }.value
                if !Task.isCancelled { view?.show(picture) }
            }
        } else {
            let view: QLPreviewView = QLPreviewView(frame: bounds, style: .normal)
            view.autostarts = false
            view.shouldCloseWithWindow = false
            view.previewItem = url as NSURL
            put(view)
        }
    }

    func clear() {
        loading?.cancel()
        (content as? QLPreviewView)?.close()
        content?.removeFromSuperview()
        content = nil
        url = nil
    }

    private func put(_ view: NSView) {
        view.frame = bounds
        view.autoresizingMask = [.width, .height]
        addSubview(view)
        content = view
    }

    /// One page down or up. False when there is nothing more to see.
    @discardableResult
    func scrollPage(isUp: Bool) -> Bool {
        guard let scroll = Self.scrollView(in: self), let document = scroll.documentView else { return false }
        let clip = scroll.contentView
        // A little of what was seen stays in sight.
        let step = clip.bounds.height * 0.9 * (isUp == document.isFlipped ? -1 : 1)
        var next = clip.bounds
        next.origin.y += step
        next = clip.constrainBoundsRect(next)
        guard abs(next.minY - clip.bounds.minY) > 0.5 else { return false }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Motion.isOn ? 0.18 : 0
            clip.animator().setBoundsOrigin(next.origin)
        }
        scroll.reflectScrolledClipView(clip)
        return true
    }

    static func scrollView(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        return view.subviews.lazy.compactMap(scrollView(in:)).first
    }
}

/// Something as wide as the capsule, and as tall as it needs.
private protocol PreviewContent: NSView {
    func height(for size: CGSize) -> CGFloat
}

private final class PreviewScrollView: NSScrollView {
    init(_ content: some PreviewContent) {
        super.init(frame: .zero)
        drawsBackground = false
        hasVerticalScroller = true
        autohidesScrollers = true
        super.scrollerStyle = .overlay
        documentView = content
    }

    required init?(coder: NSCoder) { nil }

    /// macOS gives back the wide bar to who keeps it always in sight, and it would push the content to one side.
    override var scrollerStyle: NSScroller.Style {
        get { .overlay }
        set { super.scrollerStyle = .overlay }
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        fit()
    }

    func fit() {
        guard let content = documentView as? any PreviewContent else { return }
        content.setFrameSize(CGSize(width: contentView.bounds.width, height: max(1, content.height(for: contentView.bounds.size))))
        content.needsDisplay = true
    }
}

/// The pages of a PDF, one under the other.
private final class PagesView: NSView, PreviewContent {
    private static let gap: CGFloat = 8

    private let document: PDFDocument
    /// Drawing a scanned page again at every movement would be slow.
    private let drawn = NSCache<NSNumber, NSImage>()

    init(_ document: PDFDocument) {
        self.document = document
        super.init(frame: .zero)
        drawn.countLimit = 6
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    private func size(of page: PDFPage) -> CGSize {
        let size = page.bounds(for: .cropBox).size
        return page.rotation % 180 == 0 ? size : CGSize(width: size.height, height: size.width)
    }

    /// Where each page is, when the view is this wide.
    private func frames(width: CGFloat) -> [CGRect] {
        var top: CGFloat = 0
        return (0..<document.pageCount).map { index in
            let size = document.page(at: index).map(size) ?? .zero
            let frame = CGRect(x: 0, y: top, width: width, height: size.width > 0 ? (size.height * width / size.width).rounded() : 0)
            top = frame.maxY + Self.gap
            return frame
        }
    }

    func height(for size: CGSize) -> CGFloat { frames(width: size.width).last?.maxY ?? 0 }

    override func setFrameSize(_ size: NSSize) {
        if size.width != frame.width { drawn.removeAllObjects() }
        super.setFrameSize(size)
    }

    override func draw(_ dirtyRect: NSRect) {
        for (index, frame) in frames(width: bounds.width).enumerated() where frame.intersects(dirtyRect) {
            image(ofPage: index, size: frame.size)?.draw(in: frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
    }

    private func image(ofPage index: Int, size: CGSize) -> NSImage? {
        if let known = drawn.object(forKey: index as NSNumber) { return known }
        guard let page = document.page(at: index), size.width > 0, size.height > 0 else { return nil }
        // Two dots for each point, less for a page as long as a roll of paper.
        let scale = min(2, 16_000 / size.height)
        guard let context = CGContext(
            data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        context.setFillColor(.white)
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        let zoom = CGFloat(context.width) / self.size(of: page).width
        context.scaleBy(x: zoom, y: zoom)
        page.draw(with: .cropBox, to: context)
        guard let picture = context.makeImage() else { return nil }
        let image = NSImage(cgImage: picture, size: size)
        drawn.setObject(image, forKey: index as NSNumber)
        return image
    }
}

/// A whole picture, or one as wide as the capsule when it is so tall that it would be too small to see.
private final class PictureView: NSImageView, PreviewContent {
    init() {
        super.init(frame: .zero)
        imageScaling = .scaleProportionallyDown
        imageAlignment = .alignCenter
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    nonisolated static func read(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            // Enough for a very long picture of a web page.
            kCGImageSourceThumbnailMaxPixelSize: 12_000
        ] as CFDictionary)
    }

    func show(_ picture: CGImage?) {
        image = picture.map { NSImage(cgImage: $0, size: CGSize(width: $0.width, height: $0.height)) }
        (enclosingScrollView as? PreviewScrollView)?.fit()
        scroll(.zero)
    }

    func height(for size: CGSize) -> CGFloat {
        guard let picture = image?.size, picture.width > 0 else { return size.height }
        let height = picture.height * min(size.width, picture.width) / picture.width
        return height > size.height * 1.6 ? height : size.height
    }
}
