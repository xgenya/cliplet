import AppKit

/// Parse each representation once for both text fallback and link-aware deduplication.
struct ClipboardRichText {
    private let rtf: NSAttributedString?
    private let html: XMLDocument?

    init(rtf: Data?, html: Data?) {
        self.rtf = rtf.flatMap { NSAttributedString(rtf: $0, documentAttributes: nil) }
        self.html = html.flatMap(Self.htmlDocument)
    }

    var rtfText: String? { rtf?.string.nonBlankClipboardText }
    var htmlText: String? { html?.rootElement()?.stringValue?.normalizedForClipboard.nonBlankClipboardText }

    /// Formatting can change without changing the entry, but an embedded destination
    /// is part of the content even when the visible label stays the same.
    func contentHash(_ normalized: String, url: String?) -> String {
        var targets: [String] = []
        if let url { targets.append(url.normalizedForClipboard) }
        if let links = try? html?.nodes(forXPath: "//a/@href") {
            targets.append(contentsOf: links.compactMap(\.stringValue))
        }
        if let text = rtf {
            text.enumerateAttribute(.link, in: NSRange(location: 0, length: text.length)) { value, _, _ in
                if let destination = value as? URL {
                    targets.append(destination.absoluteString)
                } else if let destination = value as? String {
                    targets.append(destination)
                }
            }
        }
        var content = Data(normalized.utf8)
        // Some apps declare the same destination in URL, RTF and HTML.
        var seen: Set<String> = ["", normalized]
        for target in targets where seen.insert(target).inserted {
            // 0xff never appears in UTF-8. Separate adjacent links unambiguously.
            content.append(0xff)
            content.append(contentsOf: target.utf8)
        }
        return ClipboardItem.hash(parts: [content])
    }

    /// Parse locally without rendering the HTML or loading linked resources.
    private static func htmlDocument(_ data: Data) -> XMLDocument? {
        guard let source = String(data: data, encoding: .utf8),
            let document = try? XMLDocument(
                xmlString: source, options: [.documentTidyHTML, .nodeLoadExternalEntitiesNever]),
            let hidden = try? document.nodes(forXPath: "//script | //style | //head | //template")
        else { return nil }
        for node in hidden.reversed() { node.detach() }
        return document
    }
}

extension String {
    var nonBlankClipboardText: String? {
        rangeOfCharacter(from: .whitespacesAndNewlines.inverted) == nil ? nil : self
    }
}
