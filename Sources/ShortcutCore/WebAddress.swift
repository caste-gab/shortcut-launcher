import Foundation

private let linkDetector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

/// The site the user wrote, such as apple.com or localhost:3000. Nil for any other text.
public func webAddress(in text: String) -> URL? {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty, text.count <= 2_000, !text.contains(where: \.isWhitespace) else { return nil }
    if isInThisNetwork(text) { return URL(string: "http://\(text)") }
    // macOS knows which names are sites: apple.com is one, README.md is a file.
    let whole = NSRange(text.startIndex..., in: text)
    guard let match = linkDetector?.firstMatch(in: text, range: whole), match.range == whole,
          let url = match.url, let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) else { return nil }
    guard scheme == "http", !text.contains("://") else { return url }
    // Nobody wrote how to reach it: macOS 14 and 15 would choose the way that is not secure.
    var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
    components?.scheme = "https"
    return components?.url
}

/// This Mac, a number such as 192.168.1.1, or a name such as printer.local, where secure connections are rare.
private func isInThisNetwork(_ text: String) -> Bool {
    let pattern = #/(?<host>localhost|[\w-]+\.local|\d{1,3}(\.\d{1,3}){3})(:\d{1,5})?([/?\#].*)?/#.ignoresCase()
    guard let host = text.wholeMatch(of: pattern)?.host else { return false }
    let parts = host.split(separator: ".").compactMap { Int($0) }
    return parts.count < 4 || parts.allSatisfy { $0 <= 255 }
}
