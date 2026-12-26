import AppKit
import ShortcutConversion
import ShortcutCore
import SwiftUI
import UniformTypeIdentifiers

struct CircleConversionMenuView: View {
    @ObservedObject var model: ConversionMenuModel
    let onDismiss: () -> Void
    let layoutScale: CGFloat

    private var scale: CapsuleScale { CapsuleScale(value: layoutScale) }
    private var center: CGPoint { CircleMenuLayout.center.scaled(by: layoutScale) }

    private var reduceMotion: Bool {
        !Motion.isOn
    }

    var body: some View {
        ZStack {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    if !model.isConverting { onDismiss() }
                }

            backdrop
            centerPreview

            CircleFormatRingView(
                model: model,
                hover: model.hoverState,
                layoutScale: layoutScale
            )

            statusView
                .frame(width: scale(380))
                .position(x: center.x, y: 458 * layoutScale)
                .allowsHitTesting(false)
        }
        .frame(
            width: CircleMenuLayout.windowSize.width * layoutScale,
            height: CircleMenuLayout.windowSize.height * layoutScale
        )
        .environment(\.capsuleScale, scale)
        .onAppear {
            if reduceMotion {
                model.setPresented(true)
            } else {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.72)) {
                    model.setPresented(true)
                }
            }
        }
        .task(id: model.sourceURLs) {
            guard model.sourceURLs.count == 1 else { return }
            await model.loadThumbnail()
        }
    }

    private var backdrop: some View {
        Color.clear
            .frame(
                width: scale(CircleMenuLayout.backdropDiameter),
                height: scale(CircleMenuLayout.backdropDiameter)
            )
            .modifier(FloatingCapsuleSurface(shape: Circle()))
            .scaleEffect(model.isPresented ? 1 : 0.55)
            .opacity(model.isPresented ? 1 : 0)
            .position(center)
            .allowsHitTesting(false)
    }

    private var centerPreview: some View {
        VStack(spacing: scale(6)) {
            ZStack {
                if model.sourceURLs.count > 1 {
                    Image(systemName: "doc.on.doc.fill")
                        .font(.system(size: scale.font(42), weight: .regular))
                        .foregroundStyle(.white.opacity(0.9))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let thumbnail = model.thumbnail {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .scaledToFit()
                } else {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: model.sourceURL.path))
                        .resizable()
                        .scaledToFit()
                }

                if model.isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .padding(7)
                        .background(CapsuleStyle.glass, in: Circle())
                }
            }
            .frame(width: scale(64), height: scale(64))
            .clipShape(RoundedRectangle(cornerRadius: scale(14), style: .continuous))
            .shadow(color: .black.opacity(0.22), radius: 6, x: 0, y: 3)

            Text(
                model.sourceURLs.count == 1
                    ? model.sourceURL.lastPathComponent
                    : tr("\(model.sourceURLs.count) file selezionati")
            )
                .font(.system(size: scale.font(10), weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: scale(160))
        }
        .position(center)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            model.sourceURLs.count == 1
                ? tr("File sorgente \(model.sourceURL.lastPathComponent)")
                : tr("\(model.sourceURLs.count) file selezionati")
        )
    }

    @ViewBuilder
    private var statusView: some View {
        Group {
            if model.isLoading {
                Text(tr("Cerco i formati disponibili…"))
                    .foregroundStyle(CapsuleStyle.secondaryText)
            } else if model.items.isEmpty {
                Label(
                    model.errorMessage ?? tr("Nessuna conversione disponibile."),
                    systemImage: "exclamationmark.triangle.fill"
                )
                .foregroundStyle(CapsuleStyle.secondaryText)
                .multilineTextAlignment(.center)
                .lineLimit(2)
            } else if model.isConverting {
                VStack(spacing: 2) {
                    Text(
                        model.activeItem == .pdf
                            ? tr("Creo il PDF…")
                            : tr("Conversione file \(model.currentFileIndex ?? 1) di \(model.sourceURLs.count)…")
                    )
                    Text(tr("Premi Esc per annullare"))
                        .font(.system(size: scale.font(10)))
                        .foregroundStyle(CapsuleStyle.secondaryText)
                }
            } else if model.sourceURLs.count > 1, let summary = model.batchSummary {
                VStack(spacing: 3) {
                    Text(summary)
                    if !model.failureMessages.isEmpty {
                        Text(model.failureMessages.joined(separator: " · "))
                            .font(.system(size: scale.font(10)))
                            .lineLimit(3)
                    }
                }
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            } else if let resultURL = model.resultURL {
                Label(
                    tr("Salvato come \(resultURL.lastPathComponent)"),
                    systemImage: "checkmark.circle.fill"
                )
                .foregroundStyle(CapsuleStyle.secondaryText)
                .lineLimit(1)
                .truncationMode(.middle)
            } else if let errorMessage = model.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(CapsuleStyle.warning)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            } else if let summary = model.batchSummary {
                Text(summary)
                    .foregroundStyle(CapsuleStyle.secondaryText)
            } else {
                Text(
                    model.isChoosingSize
                        ? tr("Scegli il lato più lungo · Esc per chiudere")
                        : tr("Scegli un formato · Esc per chiudere")
                )
                    .foregroundStyle(CapsuleStyle.secondaryText)
            }
        }
        .font(.system(size: scale.font(10), weight: .medium))
        .multilineTextAlignment(.center)
        .foregroundStyle(.white)
        .padding(.horizontal, scale(16))
        .padding(.vertical, scale(8))
        // Continuous corners leave a stray vertical line at each end.
        .modifier(FloatingCapsuleSurface(shape: Capsule(style: .circular)))
    }
}

private struct CircleFormatRingView: View {
    @ObservedObject var model: ConversionMenuModel
    @ObservedObject var hover: CircleMenuHoverState
    let layoutScale: CGFloat

    private var reduceMotion: Bool {
        !Motion.isOn
    }

    var body: some View {
        ZStack {
            if !model.isLoading && !model.items.isEmpty {
                ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                    let position = CircleMenuLayout.itemCenter(
                        index: index,
                        count: model.items.count
                    ).scaled(by: layoutScale)
                    let center = CircleMenuLayout.center.scaled(by: layoutScale)
                    let isActive = model.isConverting
                        ? model.activeItem == item
                        : hover.item == item
                    ConversionItemButton(
                        item: item,
                        joinsFiles: model.sourceURLs.count > 1,
                        isHighlighted: isActive,
                        isConverting: model.isConverting && isActive,
                        isDisabled: model.isConverting && !isActive,
                        progress: model.progress,
                        action: { model.choose(item) }
                    )
                    .position(
                        x: model.isPresented ? position.x : center.x,
                        y: model.isPresented ? position.y : center.y
                    )
                    .scaleEffect(model.isPresented ? 1 : 0.25)
                    .opacity(model.isPresented ? 1 : 0)
                    .animation(
                        reduceMotion
                            ? nil
                            : .spring(response: 0.42, dampingFraction: 0.68)
                                .delay(Double(index) * 0.035),
                        value: model.isPresented
                    )
                }
            }
        }
        .frame(
            width: CircleMenuLayout.windowSize.width * layoutScale,
            height: CircleMenuLayout.windowSize.height * layoutScale
        )
        .background {
            PointerHoverTracker { location in
                updateHover(at: location.map { $0.scaled(by: 1 / layoutScale) })
            }
        }
    }

    private func updateHover(at location: CGPoint?) {
        let items = model.items
        let item = location.flatMap { point -> ConversionMenuItem? in
            CircleMenuLayout.itemIndex(at: point, count: items.count).map { items[$0] }
        }
        guard item != hover.item else { return }
        hover.item = item
    }
}

private struct PointerHoverTracker: NSViewRepresentable {
    let onMove: (CGPoint?) -> Void

    func makeNSView(context: Context) -> TrackingView {
        let view = TrackingView()
        view.onMove = onMove
        return view
    }

    func updateNSView(_ view: TrackingView, context: Context) {
        view.onMove = onMove
    }

    final class TrackingView: NSView {
        var onMove: ((CGPoint?) -> Void)?
        private var hoverTrackingArea: NSTrackingArea?

        override var isFlipped: Bool { true }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let hoverTrackingArea {
                removeTrackingArea(hoverTrackingArea)
            }
            let area = NSTrackingArea(
                rect: .zero,
                options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            hoverTrackingArea = area
        }

        override func mouseEntered(with event: NSEvent) {
            report(event)
        }

        override func mouseMoved(with event: NSEvent) {
            report(event)
        }

        override func mouseExited(with event: NSEvent) {
            onMove?(nil)
        }

        private func report(_ event: NSEvent) {
            onMove?(convert(event.locationInWindow, from: nil))
        }
    }
}

private struct ConversionItemButton: View {
    @Environment(\.capsuleScale) private var scale
    @AppStorage(AppLook.key) private var look = AppLook.initial
    let item: ConversionMenuItem
    /// Several images become one PDF, not one each.
    let joinsFiles: Bool
    let isHighlighted: Bool
    let isConverting: Bool
    let isDisabled: Bool
    let progress: ConversionProgress?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: scale(7)) {
                icon
                    .frame(
                        width: scale(CircleMenuLayout.iconSize),
                        height: scale(CircleMenuLayout.iconSize)
                    )
                    .scaleEffect(isHighlighted ? 1.12 : 1)
                    .shadow(color: .black.opacity(0.22), radius: 5, x: 0, y: 3)
                    .overlay {
                        RoundedRectangle(cornerRadius: scale(12), style: .continuous)
                            .stroke(.white, lineWidth: 2)
                            .padding(-scale(4))
                            .opacity(isHighlighted ? 1 : 0)
                    }

                Group {
                    if isConverting {
                        if case .fraction(let value) = progress {
                            ProgressView(value: value)
                                .controlSize(.mini)
                                .frame(width: scale(44))
                        } else {
                            ProgressView()
                                .controlSize(.mini)
                        }
                    } else {
                        Text(title)
                            .font(.system(size: scale.font(10), weight: .semibold))
                            .foregroundStyle(isHighlighted ? CapsuleStyle.onWhite : .white)
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, scale(7))
                            .frame(height: scale(16))
                            .background(.white.opacity(isHighlighted ? 1 : 0), in: Capsule())
                    }
                }
                .frame(height: scale(14))
            }
            .animation(
                !Motion.isOn
                    ? nil
                    : .easeInOut(duration: 0.15),
                value: isHighlighted
            )
            .tint(.white)
            .frame(
                width: scale(CircleMenuLayout.itemSize.width),
                height: scale(CircleMenuLayout.itemSize.height)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .accessibilityLabel(explanation)
        .accessibilityAddTraits(isHighlighted ? .isSelected : [])
    }

    private static let pdf = "pdf"

    private var title: String {
        switch item {
        case .format(let target): target.fileExtension.uppercased()
        case .sizes: tr("Riduci")
        case .size(let side): "\(side) px"
        case .pdf: joinsFiles ? tr("PDF unico") : Self.pdf.uppercased()
        case .back: tr("Indietro")
        }
    }

    private var explanation: String {
        switch item {
        case .format(let target): tr("Converti in \(target.fileExtension.uppercased())")
        case .sizes: tr("Rimpicciolisci")
        case .size(let side): tr("Rimpicciolisci a \(side) pixel")
        case .pdf: joinsFiles ? tr("Unisci in un PDF") : tr("Converti in \(Self.pdf.uppercased())")
        case .back: tr("Indietro")
        }
    }

    @ViewBuilder
    private var icon: some View {
        switch item {
        case .format(let target): fileIcon(target.fileExtension)
        case .pdf: fileIcon(Self.pdf)
        case .sizes: symbol("arrow.down.right.and.arrow.up.left", size: 19)
        case .size(let side): symbol("photo", size: Self.symbolSize(for: side))
        case .back: symbol("chevron.left", size: 19)
        }
    }

    /// The smaller the image, the smaller its symbol.
    private static func symbolSize(for side: Int) -> CGFloat {
        switch side {
        case 2000...: 26
        case 1000...: 22
        case 500...: 18
        case 200...: 15
        default: 12
        }
    }

    private func fileIcon(_ fileExtension: String) -> some View {
        let image = CircleMenuIcons.cgImage(for: fileExtension).map { Image(decorative: $0, scale: 1) }
            ?? Image(nsImage: NSWorkspace.shared.icon(for: UTType(filenameExtension: fileExtension) ?? .data))
        return image.resizable().interpolation(.high)
    }

    private func symbol(_ name: String, size: CGFloat) -> some View {
        Image(systemName: name)
            .font(.system(size: scale.font(size), weight: .medium))
            .foregroundStyle(look == .dark ? .white.opacity(0.92) : CapsuleStyle.onWhite)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(look == .dark ? .white.opacity(0.14) : CapsuleColor.coral.color, in: RoundedRectangle(cornerRadius: scale(12), style: .continuous))
    }
}

@MainActor
enum CircleMenuIcons {
    private static var cache: [String: CGImage] = [:]

    static func cgImage(for fileExtension: String) -> CGImage? {
        let key = fileExtension.lowercased()
        if let cached = cache[key] { return cached }

        let type = UTType(filenameExtension: key) ?? .data
        let source = NSWorkspace.shared.icon(for: type)
        // Pin to one high-res CGImage so SwiftUI cannot flip between 32px and detailed NSISIconImageRep variants during hover redraws.
        let pixelSize = 256
        var proposedRect = NSRect(x: 0, y: 0, width: pixelSize, height: pixelSize)
        if let direct = source.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil),
           direct.width >= 128,
           direct.height >= 128 {
            cache[key] = direct
            return direct
        }
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelSize,
            pixelsHigh: pixelSize,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ), let context = NSGraphicsContext(bitmapImageRep: rep) else {
            return nil
        }
        rep.size = NSSize(width: pixelSize, height: pixelSize)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        source.draw(
            in: NSRect(x: 0, y: 0, width: pixelSize, height: pixelSize),
            from: .zero,
            operation: .copy,
            fraction: 1
        )
        NSGraphicsContext.restoreGraphicsState()
        guard let rendered = rep.cgImage else { return nil }
        cache[key] = rendered
        return rendered
    }
}
