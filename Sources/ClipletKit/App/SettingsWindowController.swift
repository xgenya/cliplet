import AppKit
import Combine
import SwiftUI

@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private static var shared: SettingsWindowController?
    private static let defaultSize = NSSize(width: 744, height: 650)
    private static let frameName = "ClipletSettingsWindow.v4"

    private let searchRequests = PassthroughSubject<Void, Never>()

    // Only the settings window responds to Edit > Search Settings.
    @objc func findSettings(_ sender: Any?) {
        searchRequests.send()
    }

    static func show(settings: AppSettings, store: ClipboardStore) {
        if shared == nil { shared = SettingsWindowController(settings: settings, store: store) }
        shared?.showWindow(nil)
    }

    private init(settings: AppSettings, store: ClipboardStore) {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.defaultSize),
            styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        super.init(window: window)
        window.title = L10n.tr("Settings")
        window.titleVisibility = .visible
        window.toolbarStyle = .unified
        window.isMovableByWindowBackground = true
        window.delegate = self
        let view = SettingsView(settings: settings, store: store, searchRequests: searchRequests)
        window.contentViewController = NSHostingController(rootView: view)
        // Hosting initially adopts the root view's minimum size; restore the
        // reference proportions after installing the content controller.
        window.contentMinSize = NSSize(width: 700, height: 500)
        window.setContentSize(Self.defaultSize)
        if !UIPreview.enabled {
            window.setFrameAutosaveName(Self.frameName)
        }
        if UIPreview.enabled || !window.setFrameUsingName(Self.frameName) {
            window.center()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func showWindow(_ sender: Any?) {
        let wasVisible = window?.isVisible == true
        super.showWindow(sender)
        if !wasVisible { AppActivationPolicy.enter() }
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        AppActivationPolicy.leave()
        Self.shared = nil
    }
}
