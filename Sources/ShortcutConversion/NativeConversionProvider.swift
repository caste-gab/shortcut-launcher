import AVFoundation
import AppKit
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

public struct NativeConversionProvider: ConversionProvider {
    private let providers: [any ConversionProvider] = [
        ImageIOConversionProvider(),
        AppKitDocumentConversionProvider(),
        MarkdownPDFConversionProvider(),
        AVFoundationConversionProvider()
    ]

    public init() {}

    public func destinations(for source: URL) async -> [ConversionTarget] {
        var targets = Set<ConversionTarget>()
        for provider in providers {
            targets.formUnion(await provider.destinations(for: source))
        }
        return Array(targets)
            .sorted { $0.fileExtension < $1.fileExtension }
    }

    public func convert(
        _ source: URL,
        to target: ConversionTarget,
        outputURL: URL,
        progress: @escaping @Sendable (ConversionProgress) -> Void
    ) async throws {
        var matchingProvider: (any ConversionProvider)?
        for provider in providers where await provider.destinations(for: source).contains(target) {
            matchingProvider = provider
            break
        }
        guard let provider = matchingProvider else {
            throw FileConversionError.unsupportedTarget
        }
        try await provider.convert(source, to: target, outputURL: outputURL, progress: progress)
    }
}

private struct ImageIOConversionProvider: ConversionProvider {
    private let commonImageExtensions: Set<String> = ["bmp", "gif", "heic", "jpeg", "png", "tiff"]

    func destinations(for source: URL) async -> [ConversionTarget] {
        guard let imageSource = CGImageSourceCreateWithURL(source as CFURL, nil),
              CGImageSourceGetCount(imageSource) == 1,
              let sourceType = CGImageSourceGetType(imageSource) as String? else {
            return []
        }

        return (CGImageDestinationCopyTypeIdentifiers() as? [String] ?? [])
            .filter { $0 != sourceType }
            .compactMap { UTType($0)?.preferredFilenameExtension }
            .filter(commonImageExtensions.contains)
            .map(ConversionTarget.init(fileExtension:))
    }

    func convert(
        _ source: URL,
        to target: ConversionTarget,
        outputURL: URL,
        progress: @escaping @Sendable (ConversionProgress) -> Void
    ) async throws {
        try Task.checkCancellation()
        guard let imageSource = CGImageSourceCreateWithURL(source as CFURL, nil),
              let image = uprightImage(from: imageSource),
              let targetType = UTType(filenameExtension: target.fileExtension),
              let destination = CGImageDestinationCreateWithURL(
                outputURL as CFURL,
                targetType.identifier as CFString,
                1,
                nil
              ) else {
            throw FileConversionError.unsupportedTarget
        }
        progress(.indeterminate)
        CGImageDestinationAddImage(destination, image, photoMetadata(from: imageSource) as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw FileConversionError.providerProducedNoOutput
        }
        try Task.checkCancellation()
        progress(.fraction(1))
    }

    /// Applies the orientation tag to the pixels, because GIF and BMP cannot store the tag.
    private func uprightImage(from imageSource: CGImageSource) -> CGImage? {
        guard let image = CGImageSourceCreateImageAtIndex(imageSource, 0, nil) else { return nil }
        let properties = CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any]
        let orientation = properties?[kCGImagePropertyOrientation] as? Int ?? 1
        guard orientation != 1 else { return image }
        return CGImageSourceCreateThumbnailAtIndex(imageSource, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(image.width, image.height)
        ] as CFDictionary)
    }

    /// Copies only the capture date and camera model. Listing what may pass keeps out location, names,
    /// comments, serial numbers, and any other private field a camera or editor adds.
    private func photoMetadata(from imageSource: CGImageSource) -> [CFString: Any] {
        let properties = CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any]
        func allowed(_ keys: [CFString], in dictionary: CFString) -> [CFString: Any] {
            let values = properties?[dictionary] as? [CFString: Any] ?? [:]
            return values.filter { keys.contains($0.key) }
        }
        return [
            kCGImagePropertyOrientation: 1,
            kCGImagePropertyExifDictionary: allowed(
                [kCGImagePropertyExifDateTimeOriginal, kCGImagePropertyExifDateTimeDigitized],
                in: kCGImagePropertyExifDictionary
            ),
            kCGImagePropertyTIFFDictionary: allowed(
                [kCGImagePropertyTIFFDateTime, kCGImagePropertyTIFFMake, kCGImagePropertyTIFFModel],
                in: kCGImagePropertyTIFFDictionary
            )
        ]
    }
}

private struct AppKitDocumentConversionProvider: ConversionProvider {
    private let documentTypes: [(String, NSAttributedString.DocumentType)] = [
        ("txt", .plain),
        ("rtf", .rtf),
        ("html", .html)
    ]

    func destinations(for source: URL) async -> [ConversionTarget] {
        if source.pathExtension.lowercased() == "pdf", PDFDocument(url: source)?.string != nil {
            return [ConversionTarget(fileExtension: "txt")]
        }
        guard let sourceType = documentType(for: source.pathExtension) else { return [] }
        return documentTypes.compactMap { ext, type in
            type == sourceType ? nil : ConversionTarget(fileExtension: ext)
        }
    }

    func convert(
        _ source: URL,
        to target: ConversionTarget,
        outputURL: URL,
        progress: @escaping @Sendable (ConversionProgress) -> Void
    ) async throws {
        try Task.checkCancellation()
        progress(.indeterminate)
        if source.pathExtension.lowercased() == "pdf", target.fileExtension == "txt",
           let text = PDFDocument(url: source)?.string {
            try Data(text.utf8).write(to: outputURL)
        } else {
            guard let sourceType = documentType(for: source.pathExtension),
                  let targetType = documentType(for: target.fileExtension) else {
                throw FileConversionError.unsupportedTarget
            }
            let attributed = try NSAttributedString(
                url: source,
                options: [.documentType: sourceType],
                documentAttributes: nil
            )
            let data = try attributed.data(
                from: NSRange(location: 0, length: attributed.length),
                documentAttributes: [.documentType: targetType]
            )
            try data.write(to: outputURL)
        }
        try Task.checkCancellation()
        progress(.fraction(1))
    }

    private func documentType(for fileExtension: String) -> NSAttributedString.DocumentType? {
        documentTypes.first { $0.0 == fileExtension.lowercased() }?.1
    }
}

private struct AVFoundationConversionProvider: ConversionProvider {
    private let presets = [
        AVAssetExportPresetAppleM4A,
        AVAssetExportPresetHighestQuality,
        AVAssetExportPresetMediumQuality
    ]

    func destinations(for source: URL) async -> [ConversionTarget] {
        let asset = AVURLAsset(url: source)
        guard (try? await asset.load(.isPlayable)) == true else { return [] }
        let sourceType = UTType(filenameExtension: source.pathExtension)?.identifier
        var targets = Set<ConversionTarget>()
        for preset in presets {
            guard let session = AVAssetExportSession(asset: asset, presetName: preset) else { continue }
            for fileType in session.supportedFileTypes {
                guard let identifier = UTType(fileType.rawValue),
                      identifier.identifier != sourceType,
                      let fileExtension = identifier.preferredFilenameExtension else {
                    continue
                }
                targets.insert(ConversionTarget(fileExtension: fileExtension))
            }
        }
        return targets.sorted { $0.fileExtension < $1.fileExtension }
    }

    func convert(
        _ source: URL,
        to target: ConversionTarget,
        outputURL: URL,
        progress: @escaping @Sendable (ConversionProgress) -> Void
    ) async throws {
        let asset = AVURLAsset(url: source)
        guard let typeIdentifier = UTType(filenameExtension: target.fileExtension)?.identifier else {
            throw FileConversionError.unsupportedTarget
        }
        let fileType = AVFileType(rawValue: typeIdentifier)
        guard let session = exportSession(for: asset, fileType: fileType) else {
            throw FileConversionError.unsupportedTarget
        }
        session.outputURL = outputURL
        session.outputFileType = fileType
        if try await !asset.loadTracks(withMediaType: .video).isEmpty {
            session.metadata = try await dateAndCamera(from: asset)
            // An empty list alone makes AVFoundation copy everything; the filter also cleans each track.
            session.metadataItemFilter = .forSharing()
        }
        session.exportAsynchronously {}

        while session.status == .unknown || session.status == .waiting || session.status == .exporting {
            if Task.isCancelled {
                session.cancelExport()
                throw CancellationError()
            }
            progress(.fraction(Double(session.progress)))
            do {
                try await Task.sleep(for: .milliseconds(100))
            } catch {
                session.cancelExport()
                throw error
            }
        }

        switch session.status {
        case .completed:
            progress(.fraction(1))
        case .cancelled:
            throw CancellationError()
        case .failed:
            if let error = session.error { throw error }
            throw FileConversionError.providerProducedNoOutput
        default:
            throw FileConversionError.providerProducedNoOutput
        }
    }

    /// Audio files keep their tags: title and artist are the content of a song, not data about the user.
    private func dateAndCamera(from asset: AVAsset) async throws -> [AVMetadataItem] {
        let allowed: Set<AVMetadataKey> = [.commonKeyCreationDate, .commonKeyMake, .commonKeyModel]
        return try await asset.load(.metadata).filter { item in
            item.commonKey.map(allowed.contains) ?? false
        }
    }

    private func exportSession(for asset: AVAsset, fileType: AVFileType) -> AVAssetExportSession? {
        for preset in presets {
            guard let session = AVAssetExportSession(asset: asset, presetName: preset),
                  session.supportedFileTypes.contains(fileType) else {
                continue
            }
            return session
        }
        return nil
    }
}
