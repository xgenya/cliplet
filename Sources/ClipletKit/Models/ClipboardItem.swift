import CryptoKit
import Foundation

enum ClipboardKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case text, link, email, color, image, file

    var id: String { rawValue }

}

struct ClipboardItem: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var createdAt: Date
    var lastUsedAt: Date
    var kind: ClipboardKind
    var text: String?
    var rtfData: Data?
    var htmlData: Data?
    var imageData: Data?
    var fileURLs: [URL]
    var sourceBundleIdentifier: String?
    var sourceApplicationName: String?
    var isPinned: Bool
    var useCount: Int
    var contentHash: String
    var customName: String?
    var payloadReferences: [String: String]? = nil
    // Nil is an older or newly captured image whose recognition has not finished.
    var recognitionCompleted: Bool? = nil
    // Runtime location is injected by the repository, never trusted from JSON.
    var payloadDirectory: URL? = nil

    enum CodingKeys: String, CodingKey {
        case id, createdAt, lastUsedAt, kind, text, rtfData, htmlData, imageData, fileURLs
        case sourceBundleIdentifier, sourceApplicationName, isPinned, useCount, contentHash, customName
        case payloadReferences, recognitionCompleted
    }

    var linkURL: URL? {
        // Older entries with an email address in the query were classified as email.
        guard kind == .link || kind == .email else { return nil }
        return text?.normalizedForClipboard.webURL
    }

    var searchableText: String {
        ([customName, text, sourceApplicationName] + fileURLs.map(\.path)).compactMap { $0 }.joined(separator: " ")
    }

    static func hash(parts: [Data]) -> String {
        var hasher = SHA256()
        parts.forEach { hasher.update(data: $0) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

extension String {
    var normalizedForClipboard: String {
        replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var detectedClipboardKind: ClipboardKind {
        let value = normalizedForClipboard
        if value.hexColorRGBA != nil { return .color }
        if value.webURL != nil { return .link }
        if value.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, options: .regularExpression) != nil { return .email }
        return .text
    }

    fileprivate var webURL: URL? {
        guard prefix(4).lowercased() == "http", let url = URL(string: self),
            let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
            let host = url.host, !host.isEmpty
        else { return nil }
        return url
    }

    /// Expand #RGB, #RGBA, #RRGGBB and #RRGGBBAA to one RGBA value for classification and display.
    var hexColorRGBA: UInt32? {
        guard first == "#" else { return nil }
        let digits = dropFirst()
        guard [3, 4, 6, 8].contains(digits.utf8.count), digits.allSatisfy(\.isHexDigit) else { return nil }
        let expanded = digits.count <= 4 ? digits.map { "\($0)\($0)" }.joined() : String(digits)
        return UInt32(expanded.count == 6 ? expanded + "ff" : expanded, radix: 16)
    }
}
