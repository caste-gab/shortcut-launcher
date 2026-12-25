import AppKit
import ShortcutConversion
import ShortcutCore
import SwiftUI
import UniformTypeIdentifiers

struct CircleConversionMenuView: View {
    @ObservedObject var model: ConversionMenuModel
    let onDismiss: () -> Void
    let layoutScale: CGFloat

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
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
                .frame(width: 380)
                .position(x: CircleMenuLayout.center.x, y: 458)
                .allowsHitTesting(false)
        }
        .frame(width: CircleMenuLayout.windowSize.width, height: CircleMenuLayout.windowSize.height)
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
                width: CircleMenuLayout.backdropDiameter,
                height: CircleMenuLayout.backdropDiameter
            )
            .modifier(FloatingCapsuleSurface(shape: Circle()))
            .scaleEffect(model.isPresented ? 1 : 0.55)
            .opacity(model.isPresented ? 1 : 0)
            .position(x: CircleMenuLayout.center.x, y: CircleMenuLayout.center.y)
            .allowsHitTesting(false)
    }

    private var centerPreview: some View {
        VStack(spacing: 6) {
            ZStack {
                if model.sourceURLs.count > 1 {
                    Image(systemName: "doc.on.doc.fill")
                        .font(.system(size: 42, weight: .regular))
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
            .frame(width: 64, height: 64)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .shadow(color: .black.opacity(0.22), radius: 6, x: 0, y: 3)

            Text(
                model.sourceURLs.count == 1
                    ? model.sourceURL.lastPathComponent
                    : tr("\(model.sourceURLs.count) file selezionati")
            )
                .font(.caption.weight(.medium))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 160)
        }
        .position(x: CircleMenuLayout.center.x, y: CircleMenuLayout.center.y)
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
            } else if model.destinations.isEmpty {
                Label(
                    model.errorMessage ?? tr("Nessuna conversione disponibile."),
                    systemImage: "exclamationmark.triangle.fill"
                )
                .foregroundStyle(CapsuleStyle.secondaryText)
                .multilineTextAlignment(.center)
                .lineLimit(2)
            } else if model.isConverting {
                VStack(spacing: 2) {
                    Text(tr("Conversione file \(model.currentFileIndex ?? 1) di \(model.sourceURLs.count)…"))
                    Text(tr("Premi Esc per annullare"))
                        .font(.caption2)
                        .foregroundStyle(CapsuleStyle.secondaryText)
                }
            } else if model.sourceURLs.count > 1, let summary = model.batchSummary {
                VStack(spacing: 3) {
                    Text(summary)
                    if !model.failureMessages.isEmpty {
                        Text(model.failureMessages.joined(separator: " · "))
                            .font(.caption2)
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
                Text(tr("Scegli un formato · Esc per chiudere"))
                    .foregroundStyle(CapsuleStyle.secondaryText)
            }
        }
        .font(.footnote.weight(.medium))
        .multilineTextAlignment(.center)
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .modifier(FloatingCapsuleSurface(shape: Capsule()))
    }
}

private struct CircleFormatRingView: View {
    @ObservedObject var model: ConversionMenuModel
    @ObservedObject var hover: CircleMenuHoverState
    let layoutScale: CGFloat

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    var body: some View {
        ZStack {
            if !model.isLoading && !model.destinations.isEmpty {
                ForEach(Array(model.destinations.enumerated()), id: \.element.id) { index, target in
                    let position = CircleMenuLayout.itemCenter(
                        index: index,
                        count: model.destinations.count
                    )
                    let isActive = model.isConverting
                        ? model.activeTarget == target
                        : hover.target == target
                    FormatConversionButton(
                        target: target,
                        isHighlighted: isActive,
                        isConverting: model.isConverting && isActive,
                        isDisabled: model.isConverting && !isActive,
                        progress: model.progress,
                        action: { model.choose(target) }
                    )
                    .position(
                        x: model.isPresented ? position.x : CircleMenuLayout.center.x,
                        y: model.isPresented ? position.y : CircleMenuLayout.center.y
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
        .frame(width: CircleMenuLayout.windowSize.width, height: CircleMenuLayout.windowSize.height)
        .background {
            PointerHoverTracker { location in
                updateHover(
                    at: location.map {
                        CGPoint(x: $0.x / layoutScale, y: $0.y / layoutScale)
                    }
                )
            }
        }
    }

    private func updateHover(at location: CGPoint?) {
        let target = location.flatMap { point -> ConversionTarget? in
            guard let index = CircleMenuLayout.itemIndex(
                at: point,
                count: model.destinations.count
            ) else { return nil }
            return model.destinations[index]
        }
        guard target != hover.target else { return }
        hover.target = target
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

private struct FormatConversionButton: View {
    let target: ConversionTarget
    let isHighlighted: Bool
    let isConverting: Bool
    let isDisabled: Bool
    let progress: ConversionProgress?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                iconImage
                    .resizable()
                    .interpolation(.high)
                    .frame(
                        width: CircleMenuLayout.iconSize,
                        height: CircleMenuLayout.iconSize
                    )
                    .scaleEffect(isHighlighted ? 1.12 : 1)
                    .shadow(color: .black.opacity(0.22), radius: 5, x: 0, y: 3)
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(.white, lineWidth: 2)
                            .padding(-4)
                            .opacity(isHighlighted ? 1 : 0)
                    }

                Group {
                    if isConverting {
                        if case .fraction(let value) = progress {
                            ProgressView(value: value)
                                .controlSize(.mini)
                                .frame(width: 44)
                        } else {
                            ProgressView()
                                .controlSize(.mini)
                        }
                    } else {
                        Text(target.fileExtension.uppercased())
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(isHighlighted ? CapsuleStyle.onWhite : .white)
                            .lineLimit(1)
                            .padding(.horizontal, 7)
                            .frame(height: 16)
                            .background(.white.opacity(isHighlighted ? 1 : 0), in: Capsule())
                    }
                }
                .frame(height: 14)
            }
            .animation(
                NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                    ? nil
                    : .easeInOut(duration: 0.15),
                value: isHighlighted
            )
            .tint(.white)
            .frame(
                width: CircleMenuLayout.itemSize.width,
                height: CircleMenuLayout.itemSize.height
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .accessibilityLabel(tr("Converti in \(target.fileExtension.uppercased())"))
        .accessibilityAddTraits(isHighlighted ? .isSelected : [])
    }

    private var iconImage: Image {
        if let cgImage = CircleMenuIcons.cgImage(for: target.fileExtension) {
            return Image(decorative: cgImage, scale: 1)
        }
        let type = UTType(filenameExtension: target.fileExtension) ?? .data
        return Image(nsImage: NSWorkspace.shared.icon(for: type))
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
