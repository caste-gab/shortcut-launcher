import AppKit
import Combine
import Foundation
import ShortcutCore
import QuickLookThumbnailing
import ShortcutConversion

@MainActor
final class CircleMenuHoverState: ObservableObject {
    @Published var target: ConversionTarget?
}

@MainActor
final class ConversionMenuModel: ObservableObject {
    let sourceURLs: [URL]
    var sourceURL: URL { sourceURLs[0] }
    let hoverState = CircleMenuHoverState()

    @Published private(set) var destinations: [ConversionTarget] = []
    @Published private(set) var activeTarget: ConversionTarget?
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
            isLoading = false
            if destinations.isEmpty {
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

    func choose(_ target: ConversionTarget) {
        guard !isLoading, !isConverting, destinations.contains(target) else { return }
        activeTarget = target
        progress = .indeterminate
        resultURLs = []
        processedCount = 0
        failureMessages = []
        batchSummary = nil
        currentFileIndex = nil
        errorMessage = nil
        isConverting = true
        let service = self.service
        let sourceURLs = self.sourceURLs

        conversionTask = Task { [weak self] in
            var cancelled = false
            for (index, sourceURL) in sourceURLs.enumerated() {
                guard !Task.isCancelled else {
                    cancelled = true
                    break
                }
                guard let self else { return }
                currentFileIndex = index + 1
                progress = .indeterminate
                do {
                    let result = try await service.convert(sourceURL, to: target) { [weak self] value in
                        Task { @MainActor [weak self] in
                            guard let self, isConverting, currentFileIndex == index + 1 else { return }
                            if case .fraction(let fraction) = value {
                                let overall = (Double(index) + min(max(fraction, 0), 1))
                                    / Double(sourceURLs.count)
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
                    failureMessages.append("\(sourceURL.lastPathComponent): \(error.localizedDescription)")
                    processedCount += 1
                }
            }

            guard let self else { return }
            isConverting = false
            conversionTask = nil
            if cancelled {
                progress = nil
                activeTarget = nil
                batchSummary = tr("Conversione annullata dopo \(processedCount) di \(sourceURLs.count) file.")
            } else {
                progress = resultURLs.isEmpty ? nil : .fraction(1)
                batchSummary = failureMessages.isEmpty
                    ? tr("Convertiti \(resultURLs.count) di \(sourceURLs.count) file.")
                    : resultURLs.isEmpty
                        ? tr("Convertiti 0 di \(sourceURLs.count) file.")
                        : tr("Convertiti \(resultURLs.count) di \(sourceURLs.count) file; \(failureMessages.count) non riusciti.")
                errorMessage = resultURLs.isEmpty ? failureMessages.first : nil
                if !resultURLs.isEmpty {
                    onConversionSucceeded?()
                }
            }
        }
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
