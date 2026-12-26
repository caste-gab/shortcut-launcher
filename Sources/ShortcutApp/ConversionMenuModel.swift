import AppKit
import Combine
import Foundation
import ShortcutCore
import QuickLookThumbnailing
import ShortcutConversion

/// One of the choices around the files.
enum ConversionMenuItem: Hashable, Identifiable {
    case format(ConversionTarget)
    /// Opens the choice of the size, and goes back from it.
    case sizes, back
    case size(Int)
    /// One document with every image.
    case pdf

    var id: Self { self }
}

@MainActor
final class CircleMenuHoverState: ObservableObject {
    @Published var item: ConversionMenuItem?
}

@MainActor
final class ConversionMenuModel: ObservableObject {
    /// The pixels of the longest side, from a large screen to a small preview.
    private static let sizes = [2048, 1280, 640, 320, 160]

    let sourceURLs: [URL]
    var sourceURL: URL { sourceURLs[0] }
    let hoverState = CircleMenuHoverState()

    @Published private(set) var destinations: [ConversionTarget] = []
    /// The longest side of the largest image, or nil when the files are not all images.
    @Published private(set) var longestSide: Int?
    @Published private(set) var isChoosingSize = false
    @Published private(set) var activeItem: ConversionMenuItem?
    @Published private(set) var progress: ConversionProgress?
    @Published private(set) var isLoading = true
    @Published private(set) var isPresented = false
    @Published private(set) var sourceUnavailable = false
    @Published private(set) var isConverting = false
    @Published private(set) var resultURLs: [URL] = []
    @Published private(set) var processedCount = 0
    @Published private(set) var failureMessages: [String] = []
    @Published private(set) var batchSummary: String?
    @Published private(set) var currentFileIndex: Int?
    @Published private(set) var errorMessage: String?
    @Published private(set) var thumbnail: NSImage?

    var resultURL: URL? { resultURLs.last }
    var onConversionSucceeded: (() -> Void)?

    private let service: FileConversionService
    private var conversionTask: Task<Void, Never>?

    convenience init(
        sourceURL: URL,
        service: FileConversionService = FileConversionService(providers: [NativeConversionProvider()])
    ) {
        self.init(sourceURLs: [sourceURL], service: service)
    }

    init(
        sourceURLs: [URL],
        service: FileConversionService = FileConversionService(providers: [NativeConversionProvider()])
    ) {
        precondition(!sourceURLs.isEmpty, "A conversion menu needs at least one source file.")
        self.sourceURLs = sourceURLs
        self.service = service
        Task { [weak self] in
            guard let self else { return }
            var commonDestinations: Set<ConversionTarget>?
            for sourceURL in sourceURLs {
                let available = Set(await service.destinations(for: sourceURL))
                commonDestinations = commonDestinations.map { $0.intersection(available) } ?? available
            }
            destinations = (commonDestinations ?? []).sorted {
                $0.fileExtension < $1.fileExtension
            }
            let sides = await Task.detached(priority: .userInitiated) {
                sourceURLs.compactMap(ImageTools.longestSide)
            }.value
            if sides.count == sourceURLs.count { longestSide = sides.max() }
            isLoading = false
            if items.isEmpty {
                sourceUnavailable = sourceURLs.contains { !service.isSourceAvailable($0) }
                if sourceUnavailable {
                    errorMessage = FileConversionError.sourceUnavailable.localizedDescription
                } else if sourceURLs.count > 1 {
                    errorMessage = tr("Nessun formato comune è disponibile per tutti i file selezionati.")
                } else {
                    errorMessage = tr("Nessuna conversione disponibile per questo file.")
                }
            }
        }
    }

    func setPresented(_ value: Bool) {
        isPresented = value
    }

    /// The images have more choices than the other files: they can become smaller, or pages of one PDF.
    var items: [ConversionMenuItem] {
        if isChoosingSize { return sizes.map(ConversionMenuItem.size) + [.back] }
        var items = destinations.map(ConversionMenuItem.format)
        guard longestSide != nil else { return items }
        if !sizes.isEmpty { items.append(.sizes) }
        return items + [.pdf]
    }

    /// The three largest sizes that make at least one image smaller.
    private var sizes: [Int] { Array(Self.sizes.filter { $0 < longestSide ?? 0 }.prefix(3)) }

    func choose(_ target: ConversionTarget) {
        choose(.format(target))
    }

    func choose(_ item: ConversionMenuItem) {
        guard !isLoading, !isConverting, items.contains(item) else { return }
        let service = self.service
        switch item {
        case .sizes, .back:
            isChoosingSize = item == .sizes
            hoverState.item = nil
            forgetResults()
        case .format(let target):
            run(item, on: sourceURLs.map { [$0] }) { try await service.convert($0[0], to: target, progress: $1) }
        case .size(let side):
            run(item, on: sourceURLs.map { [$0] }) { urls, _ in try await ImageTools.shrink(urls[0], longestSide: side) }
        case .pdf:
            run(item, on: [sourceURLs]) { try await ImageTools.makePDF(from: $0, progress: $1) }
        }
    }

    private func forgetResults() {
        resultURLs = []
        processedCount = 0
        failureMessages = []
        batchSummary = nil
        currentFileIndex = nil
        errorMessage = nil
    }

    /// Makes one new file from each group of sources.
    private func run(
        _ item: ConversionMenuItem,
        on groups: [[URL]],
        operation: @escaping @Sendable ([URL], @escaping @Sendable (ConversionProgress) -> Void) async throws -> URL
    ) {
        activeItem = item
        progress = .indeterminate
        forgetResults()
        isConverting = true

        conversionTask = Task { [weak self] in
            var cancelled = false
            for (index, group) in groups.enumerated() {
                guard !Task.isCancelled else {
                    cancelled = true
                    break
                }
                guard let self else { return }
                currentFileIndex = index + 1
                progress = .indeterminate
                do {
                    let result = try await operation(group) { [weak self] value in
                        Task { @MainActor [weak self] in
                            guard let self, isConverting, currentFileIndex == index + 1 else { return }
                            if case .fraction(let fraction) = value {
                                let overall = (Double(index) + min(max(fraction, 0), 1))
                                    / Double(groups.count)
                                progress = .fraction(overall)
                            } else {
                                progress = .indeterminate
                            }
                        }
                    }
                    resultURLs.append(result)
                    processedCount += 1
                } catch is CancellationError {
                    cancelled = true
                    break
                } catch {
                    let name = group.count == 1 ? "\(group[0].lastPathComponent): " : ""
                    failureMessages.append(name + error.localizedDescription)
                    processedCount += 1
                }
            }

            guard let self else { return }
            isConverting = false
            conversionTask = nil
            if cancelled {
                progress = nil
                activeItem = nil
                batchSummary = item == .pdf
                    ? tr("Conversione annullata.")
                    : tr("Conversione annullata dopo \(processedCount) di \(groups.count) file.")
            } else {
                progress = resultURLs.isEmpty ? nil : .fraction(1)
                batchSummary = item == .pdf ? nil : summary(of: groups.count)
                errorMessage = resultURLs.isEmpty ? failureMessages.first : nil
                if !resultURLs.isEmpty {
                    onConversionSucceeded?()
                }
            }
        }
    }

    private func summary(of count: Int) -> String {
        if failureMessages.isEmpty { return tr("Convertiti \(resultURLs.count) di \(count) file.") }
        return resultURLs.isEmpty
            ? tr("Convertiti 0 di \(count) file.")
            : tr("Convertiti \(resultURLs.count) di \(count) file; \(failureMessages.count) non riusciti.")
    }

    func cancel() {
        conversionTask?.cancel()
    }

    func loadThumbnail() async {
        guard thumbnail == nil else { return }
        let request = QLThumbnailGenerator.Request(
            fileAt: sourceURL,
            size: CGSize(width: 132, height: 132),
            scale: NSScreen.main?.backingScaleFactor ?? 1,
            representationTypes: .all
        )
        if let representation = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
            thumbnail = representation.nsImage
        }
    }
}
