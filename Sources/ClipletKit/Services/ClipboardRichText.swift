import AppKit

/// Share the extracted text and link ranges across capture, search and deduplication.
struct ClipboardRichText {
    private struct Link: Equatable {
        let range: NSRange
        let destination: String
    }

    let rtfText: String?
    let htmlText: String?
    private let mappings: [[Link]]

    init(rtf: Data?, html: Data?) {
        let attributed = rtf.flatMap { NSAttributedString(rtf: $0, documentAttributes: nil) }
        rtfText = attributed?.string.nonBlankClipboardText
        var rtfLinks: [Link] = []
        if let attributed {
            attributed.enumerateAttribute(.link, in: NSRange(location: 0, length: attributed.length)) {
                value, range, _ in
                if let destination = (value as? URL)?.absoluteString ?? value as? String {
                    rtfLinks.append(Link(range: range, destination: destination))
                }
            }
        }

        let parsed = html.flatMap(Self.parseHTML)
        htmlText = parsed?.text.nonBlankClipboardText
        let htmlLinks = parsed?.links ?? []
        rtfLinks = Self.normalizedLinks(rtfLinks, in: rtfText ?? "")
        // Collapse identical representations, never repeated destinations within a representation.
        mappings = (htmlLinks == rtfLinks ? [htmlLinks] : [htmlLinks, rtfLinks]).filter { !$0.isEmpty }
    }

    func embeddedWebAddress(for normalized: String) -> String? {
        guard mappings.count == 1, let links = mappings.first, links.count == 1, let link = links.first,
            link.range == NSRange(location: 0, length: normalized.utf16.count)
        else { return nil }
        return link.destination.webURL?.absoluteString
    }

    /// Map source offsets into the same trimmed, LF-only text used for identity.
    /// Links are in document order, so each CRLF pair only needs to be found once.
    private static func normalizedLinks(_ links: [Link], in text: String) -> [Link] {
        guard !links.isEmpty else { return [] }
        let source = text as NSString
        let visible = CharacterSet.whitespacesAndNewlines.inverted
        let start = source.rangeOfCharacter(from: visible).location
        guard start != NSNotFound else { return [] }
        let end = source.rangeOfCharacter(from: visible, options: .backwards).upperBound
        var removed = start
        var pair = source.range(of: "\r\n", options: .literal, range: NSRange(start..<end))
        func offset(_ position: Int) -> Int {
            let clipped = min(end, max(start, position))
            while pair.location != NSNotFound && pair.upperBound <= clipped {
                removed += 1
                pair = source.range(of: "\r\n", options: .literal, range: NSRange(pair.upperBound..<end))
            }
            return clipped - removed
        }
        return links.map { link in
            let lower = offset(link.range.location)
            let upper = offset(link.range.upperBound)
            return Link(range: NSRange(lower..<upper), destination: link.destination)
        }
    }

    func contentHash(_ normalized: String, url: String?) -> String {
        var content = Data(normalized.utf8)
        let whole = NSRange(location: 0, length: normalized.utf16.count)
        let explicit = url.map { [Link(range: whole, destination: $0.normalizedForClipboard)] } ?? []
        var representations = mappings
        if !explicit.isEmpty, !representations.contains(explicit) { representations.insert(explicit, at: 0) }
        for links in representations {
            if links == [Link(range: whole, destination: normalized)] { continue }
            // These two separators never appear in UTF-8. Preserve UTF-16 offsets across HTML and RTF.
            content.append(0xff)
            for link in links {
                content.append(0xfe)
                content.append(contentsOf: "\(link.range.location):\(link.range.length):\(link.destination)".utf8)
            }
        }
        return ClipboardItem.hash(parts: [content])
    }

    /// Walk the local document without rendering HTML or requesting any linked resources.
    private static func parseHTML(_ data: Data) -> (text: String, links: [Link])? {
        guard let source = String(data: data, encoding: .utf8),
            let document = try? XMLDocument(
                xmlString: source, options: [.documentTidyHTML, .nodeLoadExternalEntitiesNever]),
            var root = document.rootElement()
        else { return nil }
        let base = (try? document.nodes(forXPath: "//base/@href").first?.stringValue).flatMap { URL(string: $0) }
        // HTML Tidy can detach a block from its enclosing anchor. For a well-formed
        // fragment with an emptied anchor, preserve the original nesting instead.
        if let empty = try? document.nodes(forXPath: "//a[@href and not(node())]"), !empty.isEmpty,
            let fragment = try? XMLDocument(
                xmlString: "<body>\(source)</body>", options: [.nodePreserveWhitespace, .nodeLoadExternalEntitiesNever]),
            let original = fragment.rootElement()
        {
            root = original
        }
        func separateBlocks(in text: NSMutableString) {
            if text.length > 0 && !text.hasSuffix("\n") { text.append("\n") }
        }

        var hasTable = false
        func visit(_ node: XMLNode, into text: NSMutableString, links: inout [Link]) {
            if node.kind == .text {
                text.append(node.stringValue ?? "")
                return
            }
            guard let element = node as? XMLElement else { return }
            let block: Bool
            let name = element.localName?.lowercased()
            switch name {
            case "head", "script", "style", "template": return
            case "br":
                text.append("\n")
                return
            case "p", "li", "div", "pre", "blockquote", "tr", "h1", "h2", "h3", "h4", "h5", "h6": block = true
            default: block = false
            }
            if block { separateBlocks(in: text) }
            let start = text.length
            if name == "tr" {
                hasTable = true
                var firstCell = true
                for case let cell as XMLElement in element.children ?? [] {
                    guard let tag = cell.localName?.lowercased(), tag == "td" || tag == "th" else { continue }
                    if !firstCell { text.append("\t") }
                    firstCell = false
                    // Tidy adds whitespace inside cells. Trim each cell independently,
                    // then translate its link ranges into the tab-separated row.
                    let value = NSMutableString()
                    var cellLinks: [Link] = []
                    visit(cell, into: value, links: &cellLinks)
                    for link in normalizedLinks(cellLinks, in: value as String) {
                        var range = link.range
                        range.location += text.length
                        links.append(Link(range: range, destination: link.destination))
                    }
                    text.append((value as String).normalizedForClipboard)
                }
            } else {
                for child in element.children ?? [] { visit(child, into: text, links: &links) }
            }
            if name == "a",
                let href = element.attributes?.first(where: { $0.localName?.lowercased() == "href" })?.stringValue
            {
                let target = URL(string: href, relativeTo: base)?.absoluteString ?? href
                links.append(Link(range: NSRange(location: start, length: text.length - start), destination: target))
            }
            if block { separateBlocks(in: text) }
        }
        let text = NSMutableString()
        var links: [Link] = []
        visit(root, into: text, links: &links)
        // Outer tabs can represent empty columns in the first or last row.
        var trim = CharacterSet.whitespacesAndNewlines
        if hasTable { trim.remove(charactersIn: "\t") }
        let raw = text as String
        return (
            raw.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: trim),
            normalizedLinks(links, in: raw)
        )
    }
}

extension String {
    var nonBlankClipboardText: String? {
        rangeOfCharacter(from: .whitespacesAndNewlines.inverted) == nil ? nil : self
    }
}
