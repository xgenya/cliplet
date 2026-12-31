import AppKit
@preconcurrency import ApplicationServices
import Carbon
import Foundation
import Combine

/// The action is scoped to a single invocation. It never changes the user's preferences.
enum PasteAction: String {
    case paste, plainText, copy
}

enum PasteOutcome: Equatable {
    /// Written to the clipboard and pasted into the target application.
    case pasted
    /// Written to the clipboard only, because automatic paste is off or has no target.
    case copied
    /// Written to the clipboard; automatic paste needs Accessibility permission.
    case needsAccessibility
    case failed
}

@MainActor
protocol PasteTarget: AnyObject {
    var processIdentifier: pid_t { get }
    var isTerminated: Bool { get }
    var isFrontmostForPaste: Bool { get }
    func activateForPaste()
}

extension NSRunningApplication: PasteTarget {
    var isFrontmostForPaste: Bool {
        NSWorkspace.shared.frontmostApplication?.processIdentifier == processIdentifier
    }

    func activateForPaste() { activate() }
}

@MainActor
final class PasteService {
    weak var monitor: ClipboardMonitor?
    private let settings: AppSettings
    private let pasteboard: ClipboardAccess
    private let isTrusted: () -> Bool
    private let post: (CGEvent) -> Void

    init(
        settings: AppSettings = .shared, pasteboard: ClipboardAccess = SystemClipboard(),
        isTrusted: @escaping () -> Bool = { AXIsProcessTrusted() },
        post: @escaping (CGEvent) -> Void = { $0.post(tap: .cghidEventTap) }
    ) {
        self.settings = settings
        self.pasteboard = pasteboard
        self.isTrusted = isTrusted
        self.post = post
    }
    private struct PasteRequest {
        let id: UUID
        let application: any PasteTarget
        let clipboardChangeCount: Int
        let completion: (PasteOutcome) -> Void
    }

    private var activeRequest: PasteRequest?
    private var automaticPasteSubscription: AnyCancellable?

    private func observeSettings() {
        guard automaticPasteSubscription == nil else { return }
        automaticPasteSubscription = settings.$pasteAutomatically.sink { [weak self] enabled in
            if !enabled { self?.cancelPendingPaste() }
        }
    }

    func cancelPendingPaste() {
        let request = activeRequest
        activeRequest = nil
        request?.completion(.failed)
    }

    func applicationDidActivate(processIdentifier: pid_t?) {
        guard let request = activeRequest, request.application.processIdentifier != processIdentifier else { return }
        cancelPendingPaste()
    }

    func writeText(_ text: String) -> Bool {
        cancelPendingPaste()
        return verifyWrite(pasteboard.writeText(text, rtf: nil, html: nil, url: nil)) != nil
    }

    /// Returns the verified pasteboard version so a delayed paste cannot use a newer copy.
    func write(_ item: ClipboardItem, plainText: Bool = false) -> Int? {
        cancelPendingPaste()
        // Prepare and validate the entire representation before replacing the clipboard.
        let version: Int?
        do {
            switch item.kind {
            case .image:
                guard let data = try item.payloadData(for: "image"),
                    let tiff = ClipboardImage.decode(data)?.tiffRepresentation, !tiff.isEmpty
                else { return nil }
                version = pasteboard.writeImage(tiff: tiff)
            case .file:
                guard !item.fileURLs.isEmpty else { return nil }
                version = pasteboard.writeFiles(item.fileURLs)
            default:
                guard let text = item.text else { return nil }
                version = try pasteboard.writeText(
                    text, rtf: plainText ? nil : item.payloadData(for: "rtf"),
                    html: plainText ? nil : item.payloadData(for: "html"), url: plainText ? nil : item.urlString)
            }
        } catch { return nil }
        return verifyWrite(version)
    }

    private func verifyWrite(_ version: Int?) -> Int? {
        guard let version, pasteboard.changeCount == version else { return nil }
        monitor?.ignoreChange(version)
        return version
    }

    /// Never waits for permission: an untrusted process returns immediately with the
    /// content on the clipboard, so a later grant cannot trigger an unexpected paste.
    func paste(
        _ item: ClipboardItem, into application: (any PasteTarget)?, action: PasteAction = .paste,
        onWrite: (Bool) -> Void = { _ in },
        completion: @escaping (PasteOutcome) -> Void
    ) {
        // Shift-Return must never paste a file or an image's OCR text.
        guard action != .plainText || item.supportsPlainText else { completion(.failed); return }
        let version = write(item, plainText: action == .plainText || settings.preferPlainText)
        // The panel can dismiss after a verified write. A later focus change
        // cancels the keystroke without turning a successful copy into a write error.
        onWrite(version != nil)
        guard let version else { completion(.failed); return }
        guard action != .copy, settings.pasteAutomatically, let application else { completion(.copied); return }
        let trusted = isTrusted()
        guard pasteboard.changeCount == version else { completion(.failed); return }
        guard trusted else { completion(.needsAccessibility); return }
        observeSettings()
        let request = PasteRequest(
            id: UUID(), application: application, clipboardChangeCount: version, completion: completion)
        activeRequest = request
        performPaste(request)
    }

    private static let promptedKey = "hasRequestedAccessibilityPermission"

    static func hasPromptedForAccessibility(defaults: UserDefaults = AppEnvironment.current.defaults) -> Bool {
        defaults.bool(forKey: promptedKey)
    }

    /// The system prompt is what adds the app to the Accessibility list, so it is used
    /// once; later requests open the settings pane instead of showing a second dialog.
    static func requestAccessibility(defaults: UserDefaults = AppEnvironment.current.defaults) {
        guard !AXIsProcessTrusted() else { return }
        if hasPromptedForAccessibility(defaults: defaults) {
            if let url = URL(
                string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
            {
                NSWorkspace.shared.open(url)
            }
        } else {
            defaults.set(true, forKey: promptedKey)
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            AXIsProcessTrustedWithOptions(options)
        }
    }

    private func isRequestValid(_ request: PasteRequest) -> Bool {
        activeRequest?.id == request.id && settings.pasteAutomatically
            && !request.application.isTerminated && pasteboard.changeCount == request.clipboardChangeCount
    }

    private func finish(_ request: PasteRequest, succeeded: Bool) {
        guard activeRequest?.id == request.id else { return }
        activeRequest = nil
        request.completion(succeeded ? .pasted : .failed)
    }

    private func performPaste(_ request: PasteRequest) {
        guard isRequestValid(request) else { finish(request, succeeded: false); return }
        request.application.activateForPaste()
        deliverPaste(request, attempt: 0)
    }

    private func deliverPaste(_ request: PasteRequest, attempt: Int) {
        guard isRequestValid(request) else { finish(request, succeeded: false); return }
        if !request.application.isFrontmostForPaste {
            guard attempt < 12 else { finish(request, succeeded: false); return }
            // Allow time for the first activation without reclaiming focus from the user.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                self?.deliverPaste(request, attempt: attempt + 1)
            }
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self else { return }
            guard self.isRequestValid(request), self.isTrusted() else {
                self.finish(request, succeeded: false); return
            }
            let source = CGEventSource(stateID: .hidSystemState)
            let key = Self.commandKeyCode(for: "v") ?? CGKeyCode(kVK_ANSI_V)
            let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true)
            let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
            guard let down, let up else { self.finish(request, succeeded: false); return }
            down.flags = .maskCommand
            up.flags = .maskCommand
            guard request.application.isFrontmostForPaste, self.isRequestValid(request) else {
                self.finish(request, succeeded: false); return
            }
            self.post(down)
            self.post(up)
            self.finish(request, succeeded: true)
        }
    }

    /// Key code that produces `character` with Command held in the current layout.
    /// Layouts such as Dvorak move V; "⌘ QWERTY" variants only differ under Command.
    static func commandKeyCode(for character: String) -> CGKeyCode? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
            let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let layoutData = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        return layoutData.withUnsafeBytes { buffer -> CGKeyCode? in
            guard let layout = buffer.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            let modifiers = UInt32(cmdKey >> 8) & 0xFF
            for code in [UInt16(kVK_ANSI_V)] + Array(0..<128) {
                var deadKeys: UInt32 = 0
                var length = 0
                var characters = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(
                    layout, code, UInt16(kUCKeyActionDown), modifiers, UInt32(LMGetKbdType()),
                    OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeys, characters.count, &length, &characters)
                if status == noErr, String(utf16CodeUnits: characters, count: length).lowercased() == character {
                    return CGKeyCode(code)
                }
            }
            return nil
        }
    }
}
