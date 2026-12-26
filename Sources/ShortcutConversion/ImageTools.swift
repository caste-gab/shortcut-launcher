import CoreGraphics
import Foundation
import ImageIO
import ShortcutCore
import UniformTypeIdentifiers

public enum ImageToolError: LocalizedError, Equatable {
    case alreadySmall
    case unreadable(String)

    public var errorDescription: String? {
        switch self {
        case .alreadySmall: tr("L’immagine è già più piccola di così.")
        case .unreadable(let name): tr("Non riesco a leggere \(name).")
        }
    }
}

/// What can be done with images besides changing their format. The originals are never touched, and the
/// new files keep only the date and the camera model, like the converted ones.
public enum ImageTools {
    /// The long side of an A4 page, in points.
    private static let pageSide: CGFloat = 842
    /// Formats that keep every pixel as it is. A PDF keeps them so too.
    private static let exactTypes = Set([UTType.png, .gif, .bmp, .tiff].map(\.identifier))

    /// The pixels of the longest side, or nil when the file is not a still image.
    public static func longestSide(of url: URL) -> Int? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) == 1,
              CGImageSourceGetType(source) as String? != UTType.pdf.identifier,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return max(width, height)
    }

    /// Saves a copy with the longest side of the given pixels, next to the original.
    public static func shrink(_ url: URL, longestSide side: Int) async throws -> URL {
        guard let current = longestSide(of: url),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let sourceType = CGImageSourceGetType(source) as String? else {
            throw ImageToolError.unreadable(url.lastPathComponent)
        }
        guard current > side else { throw ImageToolError.alreadySmall }
        try Task.checkCancellation()
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side
        ] as CFDictionary) else { throw ImageToolError.unreadable(url.lastPathComponent) }

        let type = writableType(for: sourceType, isTransparent: hasTransparency(source))
        let fileExtension = type.identifier == sourceType && !url.pathExtension.isEmpty
            ? url.pathExtension
            : type.preferredFilenameExtension ?? "jpeg"
        var properties = photoMetadata(from: source)
        properties[kCGImageDestinationLossyCompressionQuality] = 0.85
        return try await FileConversionService.write(beside: url, suffix: "-\(side)px", fileExtension: fileExtension) { output in
            guard let destination = CGImageDestinationCreateWithURL(
                output as CFURL, type.identifier as CFString, 1, nil
            ) else { throw FileConversionError.unsupportedTarget }
            CGImageDestinationAddImage(destination, image, properties as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { throw FileConversionError.providerProducedNoOutput }
        }
    }

    /// Puts every image on a page of its own, ordered by name as in the Finder: 2 comes before 10.
    public static func makePDF(
        from urls: [URL],
        progress: @escaping @Sendable (ConversionProgress) -> Void
    ) async throws -> URL {
        let ordered = urls.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
        guard let first = ordered.first else { throw FileConversionError.sourceUnavailable }
        return try await FileConversionService.write(beside: first, suffix: "-converted", fileExtension: "pdf") { output in
            guard let document = CGContext(output as CFURL, mediaBox: nil, nil) else {
                throw FileConversionError.unsupportedTarget
            }
            defer { document.closePDF() }
            for (index, url) in ordered.enumerated() {
                try Task.checkCancellation()
                // Large photos would otherwise stay in memory until the last page.
                try autoreleasepool { try addPage(with: url, to: document) }
                progress(.fraction(Double(index + 1) / Double(ordered.count)))
            }
        }
    }

    /// The page has the shape of the image, so no white edges appear around it.
    private static func addPage(with url: URL, to document: CGContext) throws {
        let image = try pageImage(from: url)
        let scale = pageSide / CGFloat(max(image.width, image.height))
        var page = CGRect(x: 0, y: 0, width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
        document.beginPage(mediaBox: &page)
        document.interpolationQuality = .high
        document.draw(image, in: page)
        document.endPage()
    }

    /// A photo is written again as a JPEG: the document stays small, and since macOS copies the JPEG as it
    /// is into the PDF, the place where the photo was taken must not be in it.
    private static func pageImage(from url: URL) throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = uprightImage(from: source) else {
            throw ImageToolError.unreadable(url.lastPathComponent)
        }
        let type = CGImageSourceGetType(source) as String? ?? ""
        guard !exactTypes.contains(type), !hasTransparency(source) else { return image }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            return image
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(destination), let provider = CGDataProvider(data: data) else { return image }
        return CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) ?? image
    }

    /// The format of the original when macOS can write it, or one that shows the image in the same way.
    private static func writableType(for sourceType: String, isTransparent: Bool) -> UTType {
        // Icons only exist in a few sizes.
        let icons = [UTType.icns.identifier, UTType.ico.identifier]
        let writable = CGImageDestinationCopyTypeIdentifiers() as? [String] ?? []
        if writable.contains(sourceType), !icons.contains(sourceType), let type = UTType(sourceType) { return type }
        return isTransparent ? .png : .jpeg
    }

    /// Asked to the file: macOS adds an empty transparency to a photo when it turns it upright.
    private static func hasTransparency(_ source: CGImageSource) -> Bool {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        return properties?[kCGImagePropertyHasAlpha] as? Bool ?? false
    }
}
