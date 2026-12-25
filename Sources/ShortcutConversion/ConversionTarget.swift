import Foundation

public struct ConversionTarget: Identifiable, Hashable, Sendable {
    public let fileExtension: String
    public var id: String { fileExtension }

    public init(fileExtension: String) {
        self.fileExtension = fileExtension.lowercased()
    }
}

public enum ConversionProgress: Equatable, Sendable {
    case indeterminate
    case fraction(Double)
}

public protocol ConversionProvider: Sendable {
    func destinations(for source: URL) async -> [ConversionTarget]
    func convert(
        _ source: URL,
        to target: ConversionTarget,
        outputURL: URL,
        progress: @escaping @Sendable (ConversionProgress) -> Void
    ) async throws
}
