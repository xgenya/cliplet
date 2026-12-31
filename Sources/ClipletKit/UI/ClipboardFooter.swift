import AppKit
import SwiftUI

struct ClipboardFooter: View {
    @ObservedObject var viewState: ClipboardViewState
    @ObservedObject var settings: AppSettings
    let onPaste: (ClipboardItem, PasteAction) -> Void
    let onSettings: () -> Void

    var body: some View {
        let item = viewState.selectedItem
        HStack(spacing: 12) {
            status
            Divider().frame(height: 16)
            Toggle(isOn: $viewState.continuousPaste) {
                Label(
                    L10n.tr("Continuous Paste"),
                    systemImage: viewState.continuousPaste ? "repeat.circle.fill" : "repeat"
                )
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .foregroundStyle(viewState.continuousPaste ? Color.white : .primary)
                .background(
                    viewState.continuousPaste ? Color.accentColor : .clear,
                    in: RoundedRectangle(cornerRadius: 8))
            }
            .toggleStyle(.button)
            .buttonStyle(.plain)
            .help(L10n.tr("Keep the panel open after copying or pasting (⇧⌘P)"))
            Spacer(minLength: 4)
            PasteButton(item: item, settings: settings, onPaste: onPaste)
            Divider().frame(height: 16)
            Button {
                viewState.toggleActions()
            } label: {
                HStack(spacing: 8) {
                    Text(L10n.tr("Actions"))
                    KeyCap(value: "⌘")
                    KeyCap(value: "K")
                }
            }
            .buttonStyle(.plain)
            .disabled(item == nil)
            .help(L10n.tr("Actions (⌘K)"))
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                viewState.showActions ? Color.primary.opacity(0.08) : .clear,
                in: RoundedRectangle(cornerRadius: 10))
            if item == nil {
                Button(action: onSettings) { Image(systemName: "gearshape") }
                    .buttonStyle(.plain).help(L10n.tr("Settings…"))
            }
        }
        .font(.system(size: 12))
        .padding(.horizontal, 16)
        .frame(height: 42)
        .background(.primary.opacity(0.025))
    }

    @ViewBuilder private var status: some View {
        if viewState.writeFailed {
            let message = L10n.tr("Couldn’t copy this entry. Try again or choose another.")
            Label {
                Text(message)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            .onAppear { AccessibilityNotification.Announcement(message).post() }
        } else {
            Image(systemName: settings.isPaused ? "pause.circle.fill" : "clipboard")
                .foregroundStyle(settings.isPaused ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
            Text(L10n.tr("Clipboard History")).foregroundStyle(.secondary)
        }
    }
}

/// Modifier changes affect only this button, not the list or the preview.
private struct PasteButton: View {
    let item: ClipboardItem?
    @ObservedObject var settings: AppSettings
    let onPaste: (ClipboardItem, PasteAction) -> Void
    @Environment(\.appearsActive) private var active
    @State private var shiftHeld = false

    private func primaryAction(shift: Bool) -> PasteAction {
        shift && item?.supportsPlainText == true ? .plainText : .paste
    }

    var body: some View {
        let action = primaryAction(shift: shiftHeld)
        Button {
            guard let item else { return }
            // A click can arrive before SwiftUI has updated the label.
            let flags = NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags
            onPaste(item, primaryAction(shift: flags.panelModifiers == .shift))
        } label: {
            HStack(spacing: 8) {
                Text(action.title(automatic: settings.pasteAutomatically))
                if action == .plainText { KeyCap(value: "⇧") }
                KeyCap(value: "↵")
            }
        }
        .buttonStyle(.plain)
        .disabled(item == nil)
        .onModifierKeysChanged(mask: .all.subtracting([.capsLock, .numericPad])) { _, modifiers in
            shiftHeld = modifiers == .shift
        }
        .onChange(of: active, initial: true) { _, active in
            // The key can be released while another app has focus.
            shiftHeld = active && NSEvent.modifierFlags.panelModifiers == .shift
        }
    }
}

private struct KeyCap: View {
    let value: String
    var body: some View {
        Text(value).font(.system(size: 11, weight: .medium, design: .monospaced))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 5).frame(height: 20)
            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 4))
            .overlay { RoundedRectangle(cornerRadius: 4).stroke(.primary.opacity(0.05)) }
            .accessibilityHidden(true)
    }
}
