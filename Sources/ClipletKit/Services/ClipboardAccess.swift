import AppKit
import ImageIO

enum ClipboardImage {
    /// A partial header can initialize NSImage without supplying any pixels.
    @MainActor
    static func decode(_ data: Data) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            CGImageSourceGetStatus(source) == .statusComplete,
            let image = CGImageSourceCreateImageAtIndex(
                source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary),
            CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete
        else { return nil }
        return NSImage(cgImage: image, size: .zero)
    }
}

/// Tests use either an in-memory implementation or a dedicated, uniquely named board.
protocol ClipboardAccess {
    var changeCount: Int { get }
    var items: [NSPasteboardItem]? { get }
    var types: [NSPasteboard.PasteboardType]? { get }
    func string(forType type: NSPasteboard.PasteboardType) -> String?
    func data(forType type: NSPasteboard.PasteboardType) -> Data?
    func fileURLs() -> [URL]
    func writeText(_ text: String, rtf: Data?, html: Data?, url: String?) -> Bool
    func writeImage(tiff: Data) -> Bool
    func writeFiles(_ urls: [URL]) -> Bool
}

struct SystemClipboard: ClipboardAccess {
    let pasteboard: NSPasteboard
    init(pasteboard: NSPasteboard = .general) { self.pasteboard = pasteboard }
    var changeCount: Int { pasteboard.changeCount }
    var items: [NSPasteboardItem]? { pasteboard.pasteboardItems }
    var types: [NSPasteboard.PasteboardType]? { pasteboard.types }
    func string(forType type: NSPasteboard.PasteboardType) -> String? { pasteboard.string(forType: type) }
    func data(forType type: NSPasteboard.PasteboardType) -> Data? { pasteboard.data(forType: type) }
    func fileURLs() -> [URL] {
        pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }
    func writeText(_ text: String, rtf: Data?, html: Data?, url: String?) -> Bool {
        let entry = NSPasteboardItem()
        guard entry.setString(text, forType: .string) else { return false }
        if let rtf, !entry.setData(rtf, forType: .rtf) { return false }
        if let html, !entry.setData(html, forType: .html) { return false }
        if let url, !entry.setString(url, forType: .URL) { return false }
        return replace(with: [entry])
    }

    func writeImage(tiff: Data) -> Bool {
        let entry = NSPasteboardItem()
        guard !tiff.isEmpty, entry.setData(tiff, forType: .tiff) else { return false }
        return replace(with: [entry])
    }

    func writeFiles(_ urls: [URL]) -> Bool {
        replace(with: urls as [NSURL])
    }

    private func replace(with objects: [NSPasteboardWriting]) -> Bool {
        pasteboard.clearContents()
        return pasteboard.writeObjects(objects)
    }
}
