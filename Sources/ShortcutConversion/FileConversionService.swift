import Darwin
import Foundation
import ShortcutCore

public enum FileConversionError: LocalizedError {
    case sourceUnavailable
    case invalidTarget
    case unsupportedTarget
    case providerProducedNoOutput

    public var errorDescription: String? {
        switch self {
        case .sourceUnavailable:
            tr("Il file sorgente non è più disponibile o leggibile.")
        case .invalidTarget:
            tr("L’estensione di destinazione non è valida.")
        case .unsupportedTarget:
            tr("Questo formato di conversione non è disponibile.")
        case .providerProducedNoOutput:
            tr("La conversione non ha prodotto un file.")
        }
    }
}

public struct FileConversionService: Sendable {
    private let providers: [any ConversionProvider]

    public init(providers: [any ConversionProvider]) {
        self.providers = providers
    }

    public func isSourceAvailable(_ source: URL) -> Bool {
        Self.isUsableSource(source)
    }

    public func destinations(for source: URL) async -> [ConversionTarget] {
        Self.cleanupAbandonedTemporaryOutputs(in: source.deletingLastPathComponent())
        guard Self.isUsableSource(source) else { return [] }
        var targets = Set<ConversionTarget>()
        for provider in providers {
            targets.formUnion(await provider.destinations(for: source).filter(isValid))
        }
        return Array(targets)
            .sorted { $0.fileExtension < $1.fileExtension }
    }

    public func convert(
        _ source: URL,
        to target: ConversionTarget,
        progress: @escaping @Sendable (ConversionProgress) -> Void
    ) async throws -> URL {
        Self.cleanupAbandonedTemporaryOutputs(in: source.deletingLastPathComponent())
        guard Self.isUsableSource(source) else { throw FileConversionError.sourceUnavailable }
        guard isValid(target) else { throw FileConversionError.invalidTarget }
        var matchingProvider: (any ConversionProvider)?
        for provider in providers where await provider.destinations(for: source).contains(target) {
            matchingProvider = provider
            break
        }
        guard let provider = matchingProvider else {
            throw FileConversionError.unsupportedTarget
        }

        return try await Self.write(beside: source, suffix: "-converted", fileExtension: target.fileExtension) { output in
            try await provider.convert(source, to: target, outputURL: output, progress: progress)
        }
    }

    /// Gives `produce` a hidden place to write to, then moves the finished file next to the original with a
    /// free name. A failure or a cancellation leaves nothing behind.
    static func write(
        beside source: URL,
        suffix: String,
        fileExtension: String,
        produce: (URL) async throws -> Void
    ) async throws -> URL {
        try Task.checkCancellation()
        let processID = ProcessInfo.processInfo.processIdentifier
        let stagingDirectory = source.deletingLastPathComponent()
            .appendingPathComponent(
                ".shortcut-conversion-\(processID)-\(UUID().uuidString).partial",
                isDirectory: true
            )
        try FileManager.default.createDirectory(
            at: stagingDirectory,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: stagingDirectory) }
        let marker = Data("shortcut-conversion-v1\n\(processID)".utf8)
        try marker.write(to: stagingDirectory.appendingPathComponent(".shortcut-conversion-owner"))
        let temporaryURL = stagingDirectory.appendingPathComponent("output.partial")

        try await produce(temporaryURL)
        try Task.checkCancellation()
        guard isUsableSource(temporaryURL) else { throw FileConversionError.providerProducedNoOutput }

        let baseName = source.deletingPathExtension().lastPathComponent
        var index = 1
        while true {
            let number = index == 1 ? "" : "-\(index)"
            let outputURL = source.deletingLastPathComponent()
                .appendingPathComponent("\(baseName)\(suffix)\(number).\(fileExtension)")
            do {
                try FileManager.default.moveItem(at: temporaryURL, to: outputURL)
                return outputURL
            } catch {
                guard FileManager.default.fileExists(atPath: outputURL.path) else { throw error }
                index += 1
            }
        }
    }

    public static func cleanupAbandonedTemporaryOutputs(in directory: URL) {
        let fileManager = FileManager.default
        guard let entries = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey]
        ) else { return }

        for entry in entries {
            let name = entry.lastPathComponent
            guard name.hasPrefix(".shortcut-conversion-"),
                  name.hasSuffix(".partial"),
                  (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
                  let markerData = try? Data(contentsOf: entry.appendingPathComponent(".shortcut-conversion-owner")),
                  let marker = String(data: markerData, encoding: .utf8) else {
                continue
            }
            let fields = marker.split(separator: "\n")
            guard fields.count == 2,
                  fields[0] == "shortcut-conversion-v1",
                  let processID = Int32(fields[1]),
                  processID > 0,
                  processID != ProcessInfo.processInfo.processIdentifier,
                  !processIsRunning(processID) else {
                continue
            }
            try? fileManager.removeItem(at: entry)
        }
    }

    private static func processIsRunning(_ processID: Int32) -> Bool {
        Darwin.kill(processID, 0) == 0 || Darwin.errno == EPERM
    }

    private static func isUsableSource(_ url: URL) -> Bool {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return false }
        return attributes[.type] as? FileAttributeType == .typeRegular
            && FileManager.default.isReadableFile(atPath: url.path)
    }

    private func isValid(_ target: ConversionTarget) -> Bool {
        !target.fileExtension.isEmpty
            && target.fileExtension.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }
}
