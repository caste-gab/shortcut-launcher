import Foundation
import AVFoundation
import AppKit
import ImageIO
import PDFKit
import ShortcutConversion
import UniformTypeIdentifiers

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fatalError("FAIL: \(message)") }
    print("PASS: \(message)")
}

@MainActor
func expectError(
    _ operation: () async throws -> Void,
    _ message: String
) async {
    do {
        try await operation()
        fatalError("FAIL: \(message)")
    } catch {
        print("PASS: \(message)")
    }
}

func appendUInt16(_ value: UInt16, to data: inout Data) {
    data.append(UInt8(value & 0xFF))
    data.append(UInt8(value >> 8))
}

func appendUInt32(_ value: UInt32, to data: inout Data) {
    appendUInt16(UInt16(value & 0xFFFF), to: &data)
    appendUInt16(UInt16(value >> 16), to: &data)
}

func writeSilentWAV(to url: URL) throws {
    let sampleCount = 800
    let payloadSize = sampleCount * 2
    var wav = Data("RIFF".utf8)
    appendUInt32(UInt32(36 + payloadSize), to: &wav)
    wav.append(Data("WAVEfmt ".utf8))
    appendUInt32(16, to: &wav)
    appendUInt16(1, to: &wav)
    appendUInt16(1, to: &wav)
    appendUInt32(8_000, to: &wav)
    appendUInt32(16_000, to: &wav)
    appendUInt16(2, to: &wav)
    appendUInt16(16, to: &wav)
    wav.append(Data("data".utf8))
    appendUInt32(UInt32(payloadSize), to: &wav)
    wav.append(Data(repeating: 0, count: payloadSize))
    try wav.write(to: url)
}

actor StartedState {
    private var started = false

    func markStarted() { started = true }
    func value() -> Bool { started }
}

final class ProgressRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [ConversionProgress] = []

    func append(_ value: ConversionProgress) {
        lock.lock()
        defer { lock.unlock() }
        stored.append(value)
    }

    var values: [ConversionProgress] {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }
}

struct FixtureProvider: ConversionProvider {
    enum Behavior {
        case succeed
        case failAfterWriting
        case waitAfterWriting
    }

    let target: ConversionTarget
    let behavior: Behavior
    private let started = StartedState()

    init(target: ConversionTarget, behavior: Behavior = .succeed) {
        self.target = target
        self.behavior = behavior
    }

    func destinations(for source: URL) async -> [ConversionTarget] {
        source.pathExtension == "md" ? [target] : []
    }

    func hasStarted() async -> Bool {
        await started.value()
    }

    func convert(
        _ source: URL,
        to target: ConversionTarget,
        outputURL: URL,
        progress: @escaping @Sendable (ConversionProgress) -> Void
    ) async throws {
        await started.markStarted()
        try Data("converted".utf8).write(to: outputURL)
        progress(.fraction(0.5))
        switch behavior {
        case .succeed:
            progress(.fraction(1))
        case .failAfterWriting:
            throw NSError(domain: "FixtureProvider", code: 1)
        case .waitAfterWriting:
            try await Task.sleep(for: .seconds(60))
        }
    }
}

struct DisplayedImage {
    let width: Int
    let height: Int
    let orientation: Int
    let captureDate: String?
    let cameraModel: String?
    let hasLocation: Bool
    let topIsRed: Bool
    let bottomIsBlue: Bool
}

/// Writes a 64x32 JPEG (red left half, blue right half) tagged like a phone photo taken in portrait:
/// orientation 6 means viewers show it as 32x64 with red on top.
func writeRotatedPhoto(to url: URL) {
    let context = CGContext(
        data: nil,
        width: 64,
        height: 32,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    )!
    context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
    context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
    context.fill(CGRect(x: 32, y: 0, width: 32, height: 32))
    let properties: [CFString: Any] = [
        kCGImagePropertyOrientation: 6,
        kCGImagePropertyExifDictionary: [
            kCGImagePropertyExifDateTimeOriginal: "2026:12:24 10:00:00",
            kCGImagePropertyExifCameraOwnerName: "Private-owner",
            kCGImagePropertyExifBodySerialNumber: "Private-body-serial",
            kCGImagePropertyExifLensSerialNumber: "Private-lens-serial",
            kCGImagePropertyExifUserComment: "Private-comment"
        ],
        kCGImagePropertyTIFFDictionary: [
            kCGImagePropertyTIFFMake: "Camera maker",
            kCGImagePropertyTIFFModel: "Camera model",
            kCGImagePropertyTIFFArtist: "Private-artist",
            kCGImagePropertyTIFFHostComputer: "Private-computer"
        ],
        kCGImagePropertyGPSDictionary: [
            kCGImagePropertyGPSLatitude: 45.0,
            kCGImagePropertyGPSLatitudeRef: "N"
        ]
    ]
    let destination = CGImageDestinationCreateWithURL(
        url as CFURL,
        UTType.jpeg.identifier as CFString,
        1,
        nil
    )!
    CGImageDestinationAddImage(destination, context.makeImage()!, properties as CFDictionary)
    precondition(CGImageDestinationFinalize(destination))
}

func readDisplayedImage(_ url: URL) -> DisplayedImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
        return nil
    }
    let bitmap = NSBitmapImageRep(cgImage: image)
    func color(atY y: Int) -> NSColor? {
        bitmap.colorAt(x: image.width / 2, y: y)?.usingColorSpace(.sRGB)
    }
    let top = color(atY: image.height / 8)
    let bottom = color(atY: image.height - 1 - image.height / 8)
    let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
    let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
    return DisplayedImage(
        width: image.width,
        height: image.height,
        orientation: properties[kCGImagePropertyOrientation] as? Int ?? 1,
        captureDate: exif?[kCGImagePropertyExifDateTimeOriginal] as? String,
        cameraModel: tiff?[kCGImagePropertyTIFFModel] as? String,
        hasLocation: properties[kCGImagePropertyGPSDictionary] != nil,
        topIsRed: (top?.redComponent ?? 0) > 0.7 && (top?.blueComponent ?? 1) < 0.3,
        bottomIsBlue: (bottom?.blueComponent ?? 0) > 0.7 && (bottom?.redComponent ?? 1) < 0.3
    )
}

func containsPrivateText(_ url: URL) throws -> Bool {
    try Data(contentsOf: url).range(of: Data("Private-".utf8)) != nil
}

/// Writes a one-second movie tagged like a phone video, on the file and on its track.
func writeTaggedVideo(to url: URL, includesDateAndModel: Bool) async throws {
    func item(_ identifier: AVMetadataIdentifier, _ value: String) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.identifier = identifier
        item.value = value as NSString
        item.dataType = kCMMetadataBaseDataType_UTF8 as String
        return item
    }
    let privateItems = [
        item(.quickTimeMetadataLocationISO6709, "+45.0000+009.0000/"),
        item(.quickTimeMetadataAuthor, "Private-author"),
        item(.quickTimeMetadataComment, "Private-comment")
    ]
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    writer.metadata = privateItems + (includesDateAndModel ? [
        item(.quickTimeMetadataCreationDate, "2026-12-24T10:00:00+0100"),
        item(.quickTimeMetadataModel, "Camera model")
    ] : [])
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: 320,
        AVVideoHeightKey: 240
    ])
    input.metadata = privateItems
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: 320,
        kCVPixelBufferHeightKey as String: 240
    ])
    writer.add(input)
    writer.startWriting()
    writer.startSession(atSourceTime: .zero)
    for frame in 0..<15 {
        while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
        adaptor.append(buffer!, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 15))
    }
    input.markAsFinished()
    await writer.finishWriting()
    precondition(writer.status == .completed)
}

/// Every metadata identifier stored on the file and on its tracks.
func metadataIdentifiers(of url: URL) async throws -> [String] {
    let asset = AVURLAsset(url: url)
    var items = try await asset.load(.metadata)
    for track in try await asset.load(.tracks) {
        items += try await track.load(.metadata)
    }
    return items.compactMap { $0.identifier?.rawValue }
}

@main
@MainActor
enum ShortcutConversionChecks {
    static func main() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let source = directory.appendingPathComponent("Notes.md")
        try Data("source".utf8).write(to: source)
        let target = ConversionTarget(fileExtension: "txt")
        let provider = FixtureProvider(target: target)
        let service = FileConversionService(providers: [provider])

        let unsupportedSource = directory.appendingPathComponent("Photo.png")
        try Data("unsupported source".utf8).write(to: unsupportedSource)
        let sourceTargets = await service.destinations(for: source)
        let unsupportedSourceTargets = await service.destinations(for: unsupportedSource)
        check(
            sourceTargets == [target] && unsupportedSourceTargets.isEmpty,
            "service lists only provider-supported source formats"
        )

        let firstCollision = directory.appendingPathComponent("Notes-converted.txt")
        let secondCollision = directory.appendingPathComponent("Notes-converted-2.txt")
        try Data("keep first".utf8).write(to: firstCollision)
        try Data("keep second".utf8).write(to: secondCollision)
        let progress = ProgressRecorder()
        let result = try await service.convert(source, to: target) { progress.append($0) }
        let resultData = try Data(contentsOf: result)
        let sourceData = try Data(contentsOf: source)
        let firstCollisionData = try Data(contentsOf: firstCollision)
        let secondCollisionData = try Data(contentsOf: secondCollision)
        check(result.lastPathComponent == "Notes-converted-3.txt", "conversion picks a free sibling output name")
        check(resultData == Data("converted".utf8), "conversion atomically promotes the completed output")
        check(sourceData == Data("source".utf8), "conversion preserves the source")
        check(firstCollisionData == Data("keep first".utf8), "conversion preserves the first existing output")
        check(secondCollisionData == Data("keep second".utf8), "conversion preserves the second existing output")
        check(progress.values == [.fraction(0.5), .fraction(1)], "service forwards determinate provider progress")

        let beforeFailure = try Set(FileManager.default.contentsOfDirectory(atPath: directory.path))
        let failingService = FileConversionService(providers: [
            FixtureProvider(target: target, behavior: .failAfterWriting)
        ])
        await expectError({
            _ = try await failingService.convert(source, to: target) { _ in }
        }, "provider failure is reported")
        let contentsAfterFailure = try Set(FileManager.default.contentsOfDirectory(atPath: directory.path))
        check(
            contentsAfterFailure == beforeFailure,
            "provider failure removes its partial output"
        )

        let waitingProvider = FixtureProvider(target: target, behavior: .waitAfterWriting)
        let waitingService = FileConversionService(providers: [waitingProvider])
        let cancelled = Task {
            try await waitingService.convert(source, to: target) { _ in }
        }
        while !(await waitingProvider.hasStarted()) { await Task.yield() }
        cancelled.cancel()
        do {
            _ = try await cancelled.value
            fatalError("FAIL: cancellation should throw")
        } catch is CancellationError {
            print("PASS: conversion cancellation is reported")
        }
        let contentsAfterCancellation = try Set(FileManager.default.contentsOfDirectory(atPath: directory.path))
        check(
            contentsAfterCancellation == beforeFailure,
            "cancellation removes its partial output"
        )

        let disappearingSource = directory.appendingPathComponent("Disappearing.md")
        try Data("source".utf8).write(to: disappearingSource)
        let disappearingTargets = await service.destinations(for: disappearingSource)
        check(
            disappearingTargets == [target],
            "a regular source initially has conversion targets"
        )
        try FileManager.default.removeItem(at: disappearingSource)
        let contentsBeforeMissingSourceConversion = try Set(
            FileManager.default.contentsOfDirectory(atPath: directory.path)
        )
        do {
            _ = try await service.convert(disappearingSource, to: target) { _ in }
            fatalError("FAIL: a removed source must not convert")
        } catch FileConversionError.sourceUnavailable {
            print("PASS: a removed source is reported as unavailable")
        } catch {
            fatalError("FAIL: a removed source reports the wrong error: \(error)")
        }
        let contentsAfterMissingSourceConversion = try Set(
            FileManager.default.contentsOfDirectory(atPath: directory.path)
        )
        check(
            contentsAfterMissingSourceConversion == contentsBeforeMissingSourceConversion,
            "a removed source creates no output"
        )

        let abandonedProcessID = Int32.max
        let abandonedDirectory = directory.appendingPathComponent(
            ".shortcut-conversion-\(abandonedProcessID)-abandoned.partial",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: abandonedDirectory, withIntermediateDirectories: false)
        try Data("shortcut-conversion-v1\n\(abandonedProcessID)".utf8)
            .write(to: abandonedDirectory.appendingPathComponent(".shortcut-conversion-owner"))
        try Data("partial".utf8).write(to: abandonedDirectory.appendingPathComponent("output.partial"))

        let activeProcessID = ProcessInfo.processInfo.processIdentifier
        let activeDirectory = directory.appendingPathComponent(
            ".shortcut-conversion-\(activeProcessID)-active.partial",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: activeDirectory, withIntermediateDirectories: false)
        try Data("shortcut-conversion-v1\n\(activeProcessID)".utf8)
            .write(to: activeDirectory.appendingPathComponent(".shortcut-conversion-owner"))
        try Data("partial".utf8).write(to: activeDirectory.appendingPathComponent("output.partial"))
        FileConversionService.cleanupAbandonedTemporaryOutputs(in: directory)
        check(
            !FileManager.default.fileExists(atPath: abandonedDirectory.path)
                && FileManager.default.fileExists(atPath: activeDirectory.path),
            "startup cleanup removes abandoned staging but preserves live conversions"
        )
        try FileManager.default.removeItem(at: activeDirectory)

        let nativeService = FileConversionService(providers: [NativeConversionProvider()])
        let image = directory.appendingPathComponent("Pixel.png")
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 2,
            pixelsHigh: 2,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        bitmap.setColor(NSColor(calibratedRed: 1, green: 0, blue: 0, alpha: 1), atX: 0, y: 0)
        try bitmap.representation(using: .png, properties: [:])!.write(to: image)
        let imageTargets = await nativeService.destinations(for: image)
        let expectedImageExtensions = Set(["bmp", "gif", "heic", "jpeg", "tiff"])
        check(
            Set(imageTargets.map(\.fileExtension)) == expectedImageExtensions,
            "ImageIO advertises only common verified image destinations"
        )
        for (extensionName, expectedType, label) in [
            ("tiff", UTType.tiff, "TIFF"),
            ("jpeg", UTType.jpeg, "JPEG"),
            ("gif", UTType.gif, "GIF"),
            ("heic", UTType.heic, "HEIC"),
            ("bmp", UTType.bmp, "BMP")
        ] {
            let target = ConversionTarget(fileExtension: extensionName)
            let convertedImage = try await nativeService.convert(image, to: target) { _ in }
            let convertedImageSource = CGImageSourceCreateWithURL(convertedImage as CFURL, nil)
            check(
                convertedImageSource.flatMap(CGImageSourceGetType) as String? == expectedType.identifier,
                "ImageIO converts PNG pixels to \(label)"
            )
        }

        let rotatedPhoto = directory.appendingPathComponent("Portrait.jpeg")
        writeRotatedPhoto(to: rotatedPhoto)
        for extensionName in ["png", "heic", "tiff", "gif", "bmp"] {
            let converted = try await nativeService.convert(
                rotatedPhoto,
                to: ConversionTarget(fileExtension: extensionName)
            ) { _ in }
            let displayed = readDisplayedImage(converted)
            check(
                displayed?.width == 32
                    && displayed?.height == 64
                    && displayed?.orientation == 1
                    && displayed?.topIsRed == true
                    && displayed?.bottomIsBlue == true,
                "a rotated photo stays upright when converted to \(extensionName.uppercased())"
            )
            if ["png", "heic", "tiff"].contains(extensionName) {
                check(
                    displayed?.captureDate == "2026:12:24 10:00:00",
                    "\(extensionName.uppercased()) output keeps the photo capture date"
                )
                check(
                    displayed?.cameraModel == "Camera model",
                    "\(extensionName.uppercased()) output keeps the camera model"
                )
            }
            check(
                displayed?.hasLocation == false,
                "\(extensionName.uppercased()) output does not include the photo location"
            )
            let photoLeaks = try containsPrivateText(converted)
            check(
                !photoLeaks,
                "\(extensionName.uppercased()) output has no names, comments, or serial numbers"
            )
        }

        let text = directory.appendingPathComponent("Greeting.txt")
        try Data("Hello native APIs".utf8).write(to: text)
        let rtfTarget = ConversionTarget(fileExtension: "rtf")
        let textTargets = await nativeService.destinations(for: text)
        check(
            textTargets.contains(rtfTarget),
            "AppKit advertises RTF for plain text"
        )
        let convertedText = try await nativeService.convert(text, to: rtfTarget) { _ in }
        let convertedTextContents = try String(contentsOf: convertedText, encoding: .utf8)
        check(
            convertedTextContents.contains("Hello native APIs"),
            "AppKit converts plain text to RTF"
        )

        let pdf = directory.appendingPathComponent("Reading.pdf")
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 80))
        textView.string = "PDF native text"
        try textView.dataWithPDF(inside: textView.bounds).write(to: pdf)
        check(PDFDocument(url: pdf)?.string?.contains("PDF native text") == true, "PDF fixture is readable")
        let pdfTargets = await nativeService.destinations(for: pdf)
        check(pdfTargets.contains(ConversionTarget(fileExtension: "txt")), "PDFKit advertises plain-text extraction")
        let extractedPDFText = try await nativeService.convert(
            pdf,
            to: ConversionTarget(fileExtension: "txt")
        ) { _ in }
        let extractedPDFContents = try String(contentsOf: extractedPDFText, encoding: .utf8)
        check(
            extractedPDFContents.contains("PDF native text"),
            "PDFKit extracts PDF text to plain text"
        )

        let audio = directory.appendingPathComponent("Silence.wav")
        try writeSilentWAV(to: audio)
        let m4aTarget = ConversionTarget(fileExtension: "m4a")
        let mediaTargets = await nativeService.destinations(for: audio)
        check(mediaTargets.contains(m4aTarget), "AVFoundation advertises M4A for a WAV asset")
        let convertedAudio = try await nativeService.convert(audio, to: m4aTarget) { _ in }
        let convertedAudioIsPlayable = try await AVURLAsset(url: convertedAudio).load(.isPlayable)
        check(
            convertedAudioIsPlayable,
            "AVFoundation converts WAV audio to M4A"
        )

        let markdownSource = directory.appendingPathComponent("Appunti.md")
        let markdownBody = """
        # Prova Markdown

        Testo con **grassetto**, *corsivo* e [un link](https://example.com).

        - Primo elemento
        - Secondo elemento

        ```swift
        let valore = 42
        ```
        """
        try Data(markdownBody.utf8).write(to: markdownSource)
        let pdfTarget = ConversionTarget(fileExtension: "pdf")
        let markdownTargets = await nativeService.destinations(for: markdownSource)
        check(
            markdownTargets == [pdfTarget],
            "Markdown advertises PDF as its only destination"
        )
        let markdownProgress = ProgressRecorder()
        let convertedMarkdown = try await nativeService.convert(
            markdownSource,
            to: pdfTarget
        ) { markdownProgress.append($0) }
        let markdownDocument = PDFDocument(url: convertedMarkdown)
        let markdownText = markdownDocument?.string ?? ""
        check(
            convertedMarkdown.lastPathComponent == "Appunti-converted.pdf"
                && markdownDocument?.pageCount == 1,
            "Markdown conversion creates a one-page sibling PDF"
        )
        check(
            markdownText.contains("Prova Markdown")
                && markdownText.contains("Testo con grassetto, corsivo e un link.")
                && markdownText.contains("Primo elemento")
                && markdownText.contains("Secondo elemento")
                && markdownText.contains("let valore = 42"),
            "Markdown conversion keeps headings, inline styles, lists, links, and code"
        )
        let markdownSourceData = try Data(contentsOf: markdownSource)
        check(
            markdownSourceData == Data(markdownBody.utf8),
            "Markdown conversion preserves the source"
        )
        check(
            markdownProgress.values.last == .fraction(1),
            "Markdown conversion reports completion progress"
        )

        let longMarkdown = directory.appendingPathComponent("Lungo.markdown")
        let paragraphs = (0..<140).map { index in
            String(
                repeating: "Paragrafo numero \(index) con testo sufficiente per riempire più righe del documento. ",
                count: 2
            )
        }
        let longMarkdownBody = "# Documento lungo\n\n" + paragraphs.joined(separator: "\n\n")
        try Data(longMarkdownBody.utf8).write(to: longMarkdown)
        let longPDF = try await nativeService.convert(longMarkdown, to: pdfTarget) { _ in }
        let longDocument = PDFDocument(url: longPDF)
        let longText = longDocument?.string ?? ""
        check(
            (longDocument?.pageCount ?? 0) > 1
                && longText.contains("Paragrafo numero 139"),
            "long Markdown paginates across multiple PDF pages"
        )

        let emptyMarkdown = directory.appendingPathComponent("Vuoto.md")
        try Data().write(to: emptyMarkdown)
        let emptyPDF = try await nativeService.convert(emptyMarkdown, to: pdfTarget) { _ in }
        let emptyDocument = PDFDocument(url: emptyPDF)
        check(
            emptyDocument?.pageCount == 1,
            "empty Markdown still produces a valid one-page PDF"
        )

        let malformedMarkdown = directory.appendingPathComponent("Rotto.md")
        let malformedBody = """
        # Testo semplice rotto

        Parola finale con [link non chiuso(https://example.com e **grassetto non chiuso
        """
        try Data(malformedBody.utf8).write(to: malformedMarkdown)
        let malformedPDF = try await nativeService.convert(malformedMarkdown, to: pdfTarget) { _ in }
        let malformedText = PDFDocument(url: malformedPDF)?.string ?? ""
        check(
            malformedText.contains("Testo semplice rotto")
                && malformedText.contains("Parola finale"),
            "malformed Markdown falls back to readable PDF text"
        )

        let layoutMarkdown = directory.appendingPathComponent("Layout.md")
        let deepList = (0..<30).map {
            String(repeating: "  ", count: $0) + "- Livello\($0 + 1)"
        }.joined(separator: "\n")
        let deepQuote = String(repeating: "> ", count: 40) + "CitazioneProfonda"
        let deepHeading = String(repeating: "> ", count: 40) + "# TitoloAnnidato"
        let layoutBody = """
        \(deepList)

        \(deepQuote)

        \(deepHeading)

        ParagrafoPrima

        ```
        codiceUno
        codiceDue

        codiceQuattro
        ```

        ParagrafoDopo
        """
        try Data(layoutBody.utf8).write(to: layoutMarkdown)
        let layoutPDF = try await nativeService.convert(layoutMarkdown, to: pdfTarget) { _ in }
        let layoutDocument = PDFDocument(url: layoutPDF)
        func selectionBounds(
            in document: PDFDocument?,
            _ needle: String
        ) -> (page: PDFPage, bounds: CGRect)? {
            guard let selection = document?.findString(needle, withOptions: []).first,
                  let page = selection.pages.first else {
                return nil
            }
            return (page, selection.bounds(for: page))
        }
        let deepListMatch = selectionBounds(in: layoutDocument, "Livello30")
        let deepQuoteMatch = selectionBounds(in: layoutDocument, "CitazioneProfonda")
        let deepHeadingMatch = selectionBounds(in: layoutDocument, "TitoloAnnidato")
        let contentMaxX = CGFloat(595.28 - 56 + 1)
        check(
            deepListMatch != nil
                && deepQuoteMatch != nil
                && deepHeadingMatch != nil
                && (deepListMatch?.bounds.maxX ?? .infinity) <= contentMaxX
                && (deepQuoteMatch?.bounds.maxX ?? .infinity) <= contentMaxX
                && (deepHeadingMatch?.bounds.maxX ?? .infinity) <= contentMaxX,
            "deeply nested lists, quotes, and headings clamp indentation inside page bounds"
        )

        let codeSpacingMarkdown = directory.appendingPathComponent("SpaziaturaCodice.md")
        let codeSpacingBody = """
        ParagrafoPrima

        ```
        codiceUno
        codiceDue

        codiceQuattro
        ```

        ParagrafoDopo
        """
        try Data(codeSpacingBody.utf8).write(to: codeSpacingMarkdown)
        let codeSpacingPDF = try await nativeService.convert(
            codeSpacingMarkdown,
            to: pdfTarget
        ) { _ in }
        let codeSpacingDocument = PDFDocument(url: codeSpacingPDF)
        let beforeCode = selectionBounds(in: codeSpacingDocument, "ParagrafoPrima")
        let codeOne = selectionBounds(in: codeSpacingDocument, "codiceUno")
        let codeTwo = selectionBounds(in: codeSpacingDocument, "codiceDue")
        let codeFour = selectionBounds(in: codeSpacingDocument, "codiceQuattro")
        let afterCode = selectionBounds(in: codeSpacingDocument, "ParagrafoDopo")
        let internalCodeStep = (codeOne?.bounds.minY ?? 0) - (codeTwo?.bounds.minY ?? 0)
        let gapThroughBlankLine = (codeTwo?.bounds.minY ?? 0) - (codeFour?.bounds.minY ?? 0)
        let gapBeforeCode = (beforeCode?.bounds.minY ?? 0) - (codeOne?.bounds.minY ?? 0)
        let gapAfterCode = (codeFour?.bounds.minY ?? 0) - (afterCode?.bounds.minY ?? 0)
        check(
            beforeCode != nil
                && codeOne != nil
                && codeTwo != nil
                && codeFour != nil
                && afterCode != nil
                && codeOne?.page === codeTwo?.page
                && codeTwo?.page === codeFour?.page
                && internalCodeStep > 10
                && internalCodeStep < 18
                && abs(gapThroughBlankLine - internalCodeStep * 2) < 2
                && gapBeforeCode > internalCodeStep
                && gapAfterCode > internalCodeStep,
            "code blocks omit paragraph spacing on internal newlines and keep it on outer edges"
        )

        let video = directory.appendingPathComponent("Clip.mov")
        try await writeTaggedVideo(to: video, includesDateAndModel: true)
        let untaggedVideo = directory.appendingPathComponent("Untagged.mov")
        try await writeTaggedVideo(to: untaggedVideo, includesDateAndModel: false)
        let sourceLeaks = try containsPrivateText(video)
        check(sourceLeaks, "the video fixture contains private metadata")
        for (name, source) in [("a video", video), ("a video without date or model", untaggedVideo)] {
            for extensionName in ["mp4", "m4v"] {
                let converted = try await nativeService.convert(
                    source,
                    to: ConversionTarget(fileExtension: extensionName)
                ) { _ in }
                let identifiers = try await metadataIdentifiers(of: converted)
                let videoLeaks = try containsPrivateText(converted)
                check(
                    !videoLeaks && !identifiers.contains {
                        let identifier = $0.lowercased()
                        return ["loc", "xyz", "aut", "cmt"].contains(where: identifier.contains)
                    },
                    "\(name) converted to \(extensionName.uppercased()) has no location, names, or comments"
                )
            }
        }
        let datedVideo = try await nativeService.convert(
            video,
            to: ConversionTarget(fileExtension: "mp4")
        ) { _ in }
        let keepsVideoDate = try Data(contentsOf: datedVideo).range(of: Data("2026-12-24T10:00:00".utf8)) != nil
        check(keepsVideoDate, "a converted video keeps its recording date")

        let archive = directory.appendingPathComponent("Bundle.zip")
        try Data("not an archive".utf8).write(to: archive)
        let archiveIsPlayable = try await AVURLAsset(url: archive).load(.isPlayable)
        let archiveTargets = await nativeService.destinations(for: archive)
        check(
            !archiveIsPlayable && archiveTargets.isEmpty,
            "common archives are rejected as non-media: playable=\(archiveIsPlayable), targets=\(archiveTargets)"
        )

        try await checkImageTools(in: directory)
    }

    /// Smaller images and one PDF from many.
    static func checkImageTools(in root: URL) async throws {
        let directory = root.appendingPathComponent("image-tools", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        func picture(_ name: String, _ width: Int, _ height: Int, _ type: UTType, isTransparent: Bool = false) throws -> URL {
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: (isTransparent ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue
            )!
            context.setFillColor(CGColor(srgbRed: 0, green: 0.6, blue: 0.2, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
            let url = directory.appendingPathComponent(name)
            let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(destination, context.makeImage()!, nil)
            precondition(CGImageDestinationFinalize(destination))
            return url
        }
        func pixels(_ url: URL) -> [Int]? { readDisplayedImage(url).map { [$0.width, $0.height] } }

        let photo = directory.appendingPathComponent("Vacanza.JPG")
        writeRotatedPhoto(to: photo)
        let original = try Data(contentsOf: photo)
        check(ImageTools.longestSide(of: photo) == 64, "the longest side of an image is known")
        let smaller = try await ImageTools.shrink(photo, longestSide: 32)
        let shown = readDisplayedImage(smaller)
        check(
            smaller.lastPathComponent == "Vacanza-32px.JPG" && shown?.width == 16 && shown?.height == 32
                && shown?.topIsRed == true && shown?.bottomIsBlue == true && shown?.orientation == 1,
            "a smaller copy keeps the shape, the direction, and the format of the photo"
        )
        let smallerIsClean = try !containsPrivateText(smaller)
        check(
            smallerIsClean && shown?.hasLocation == false && shown?.captureDate != nil && shown?.cameraModel == "Camera model",
            "the smaller copy keeps the date and the camera, without the location or names"
        )
        let untouched = try Data(contentsOf: photo) == original
        check(untouched, "the original does not change")
        let second = try await ImageTools.shrink(photo, longestSide: 32)
        check(second.lastPathComponent == "Vacanza-32px-2.JPG", "a second copy does not replace the first")
        await expectError({ _ = try await ImageTools.shrink(photo, longestSide: 64) }, "an image is never made larger")
        let logo = try picture("Logo.png", 400, 100, .png, isTransparent: true)
        let smallLogo = try await ImageTools.shrink(logo, longestSide: 200)
        let logoSource = CGImageSourceCreateWithURL(smallLogo as CFURL, nil)!
        let logoProperties = CGImageSourceCopyPropertiesAtIndex(logoSource, 0, nil) as? [CFString: Any]
        check(pixels(smallLogo) == [200, 50] && logoProperties?[kCGImagePropertyHasAlpha] as? Bool == true, "a transparent image stays transparent")

        let pages = [
            try picture("Pagina 10.png", 100, 200, .png), try picture("Pagina 2.png", 300, 100, .png),
            try picture("Pagina 1.heic", 200, 200, .heic), photo
        ]
        let steps = ProgressRecorder()
        let pdf = try await ImageTools.makePDF(from: pages) { steps.append($0) }
        let document = PDFDocument(url: pdf)
        let shapes = (0..<(document?.pageCount ?? 0)).compactMap { document?.page(at: $0)?.bounds(for: .mediaBox).size }
            .map { ($0.width / $0.height * 100).rounded() / 100 }
        check(
            pdf.lastPathComponent == "Pagina 1-converted.pdf" && shapes == [1, 3, 0.5, 0.5],
            "every image is a page of its own shape, ordered by name with 2 before 10 \(shapes)"
        )
        check(steps.values.last == .fraction(1) && steps.values.count == 4, "the progress follows the pages")
        /// What the photos stored in a file say about where, when, and with what they were taken.
        func photoTags(in url: URL) throws -> [String] {
            var data = try Data(contentsOf: url)
            var tags: [String] = []
            while let start = data.range(of: Data([0xFF, 0xD8, 0xFF])) {
                data = Data(data[start.lowerBound...])
                let source = CGImageSourceCreateWithData(data as CFData, nil)
                let properties = source.flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) } as? [CFString: Any] ?? [:]
                // macOS always writes the resolution, which says nothing about the photo.
                let camera = (properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]).keys.filter {
                    ![kCGImagePropertyTIFFResolutionUnit, kCGImagePropertyTIFFXResolution, kCGImagePropertyTIFFYResolution].contains($0)
                }
                tags.append(properties[kCGImagePropertyGPSDictionary] == nil && camera.isEmpty ? "clean" : "tagged")
                data = Data(data.dropFirst(3))
            }
            return tags
        }
        let (photoTagsBefore, photoTagsInside) = try (photoTags(in: photo), photoTags(in: pdf))
        let photoLeaks = try containsPrivateText(photo)
        let pdfIsClean = try !containsPrivateText(pdf)
        check(photoLeaks && photoTagsBefore == ["tagged"], "the photo has a location and names to lose \(photoTagsBefore)")
        check(
            pdfIsClean && photoTagsInside.count >= 2 && Set(photoTagsInside) == ["clean"]
                && document?.documentAttributes?.values.contains { "\($0)".contains(NSUserName()) } != true,
            "the photos in the PDF have no location or names, and the PDF does not name the user \(photoTagsInside)"
        )
        // Phones save portrait photos lying down, with a tag that says how to turn them.
        let portrait = directory.appendingPathComponent("Verticale.heic")
        let noise = CGContext(
            data: nil, width: 1600, height: 1200, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        var seed: UInt32 = 7
        for x in 0..<160 {
            for y in 0..<120 {
                seed = seed &* 1_664_525 &+ 1_013_904_223
                noise.setFillColor(CGColor(srgbRed: CGFloat(seed >> 24) / 255, green: CGFloat(x) / 160, blue: CGFloat(y) / 120, alpha: 1))
                noise.fill(CGRect(x: x * 10, y: y * 10, width: 10, height: 10))
            }
        }
        let portraitDestination = CGImageDestinationCreateWithURL(portrait as CFURL, UTType.heic.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(portraitDestination, noise.makeImage()!, [kCGImagePropertyOrientation: 6] as CFDictionary)
        precondition(CGImageDestinationFinalize(portraitDestination))
        let portraitPDF = try await ImageTools.makePDF(from: [portrait]) { _ in }
        let portraitPhotos = try photoTags(in: portraitPDF).count
        let portraitPage = PDFDocument(url: portraitPDF)?.page(at: 0)?.bounds(for: .mediaBox).size
        check(
            portraitPhotos >= 1 && (portraitPage?.height ?? 0) > (portraitPage?.width ?? 0),
            "a portrait photo of a phone stays compressed in the PDF, and upright \(portraitPhotos)"
        )

        let page = document?.page(at: 3)?.thumbnail(of: CGSize(width: 100, height: 200), for: .mediaBox)
        let bitmap = page?.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))
        let top = bitmap?.colorAt(x: bitmap!.pixelsWide / 2, y: bitmap!.pixelsHigh / 8)?.usingColorSpace(.sRGB)
        check((top?.redComponent ?? 0) > 0.7 && (top?.blueComponent ?? 1) < 0.3, "a rotated photo is upright in the PDF")

        let broken = directory.appendingPathComponent("Rotta.png")
        try Data("rotta".utf8).write(to: broken)
        check(ImageTools.longestSide(of: broken) == nil && ImageTools.longestSide(of: pdf) == nil, "a broken image and a PDF are not images")
        await expectError({ _ = try await ImageTools.makePDF(from: [logo, broken]) { _ in } }, "a broken image stops the PDF")
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0.hasPrefix(".shortcut") || $0 == "Logo-converted.pdf" }
        check(leftovers.isEmpty, "a PDF that fails leaves nothing behind")
    }
}
