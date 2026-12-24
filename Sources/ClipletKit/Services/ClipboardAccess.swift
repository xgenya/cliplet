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
        // CGImage only carries the pixel dimensions. Preserve the source's
        // logical size when AppKit generates a TIFF for the destination app.
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        var size = NSSize.zero
        if let properties,
            let x = properties[kCGImagePropertyDPIWidth] as? CGFloat, x.isFinite, x > 0,
            let y = properties[kCGImagePropertyDPIHeight] as? CGFloat, y.isFinite, y > 0
        {
            size = NSSize(width: CGFloat(image.width) * 72 / x, height: CGFloat(image.height) * 72 / y)
        }
        // ImageIO exposes unrotated pixels. AppKit applies the orientation when
        // reading the original bytes, but leaves the DPI axes unswapped.
        if let raw = properties?[kCGImagePropertyOrientation] as? UInt32,
            let orientation = CGImagePropertyOrientation(rawValue: raw), orientation != .up
        {
            guard let oriented = NSBitmapImageRep(data: data)?.cgImage else { return nil }
            switch orientation {
            case .left, .leftMirrored, .right, .rightMirrored:
                size = NSSize(width: size.height, height: size.width)
            default: break
            }
            return NSImage(cgImage: oriented, size: size)
        }
        return NSImage(cgImage: image, size: size)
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
    /// Writes return the change count acquired by this writer, or nil on failure.
    func writeText(_ text: String, rtf: Data?, html: Data?, url: String?) -> Int?
    func writeImage(tiff: Data) -> Int?
    func writeFiles(_ urls: [URL]) -> Int?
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
    func writeText(_ text: String, rtf: Data?, html: Data?, url: String?) -> Int? {
        let entry = NSPasteboardItem()
        guard entry.setString(text, forType: .string) else { return nil }
        if let rtf, !entry.setData(rtf, forType: .rtf) { return nil }
        if let html, !entry.setData(html, forType: .html) { return nil }
        if let url, !entry.setString(url, forType: .URL) { return nil }
        return replace(with: [entry])
    }

    func writeImage(tiff: Data) -> Int? {
        let entry = NSPasteboardItem()
        guard !tiff.isEmpty, entry.setData(tiff, forType: .tiff) else { return nil }
        return replace(with: [entry])
    }

    func writeFiles(_ urls: [URL]) -> Int? {
        replace(with: urls as [NSURL])
    }

    private func replace(with objects: [NSPasteboardWriting]) -> Int? {
        // Reading changeCount after writeObjects may already observe another owner.
        let version = pasteboard.clearContents()
        return pasteboard.writeObjects(objects) ? version : nil
    }
}
