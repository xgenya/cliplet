import AppKit
import SwiftUI

enum ClipboardPanelFocus: Hashable {
    case history, actions
}

extension PasteAction {
    static func available(for item: ClipboardItem, automatic: Bool) -> [Self] {
        var result: [Self] = [automatic ? .paste : .copy]
        if item.supportsPlainText { result.append(.plainText) }
        if automatic { result.append(.copy) }
        return result
    }

    @MainActor func title(automatic: Bool) -> String {
        switch self {
        case .paste: L10n.tr(automatic ? "Paste to Active App" : "Copy to Clipboard")
        case .plainText: L10n.tr(automatic ? "Paste as Plain Text" : "Copy as Plain Text")
        case .copy: L10n.tr("Copy to Clipboard")
        }
    }

    var symbol: String {
        switch self {
        case .paste: "arrow.turn.down.left"
        case .plainText: "text.alignleft"
        case .copy: "doc.on.doc"
        }
    }

    var modifiers: EventModifiers {
        switch self {
        case .paste: []
        case .plainText: .shift
        case .copy: .command
        }
    }
}

struct ClipboardMenuAction: Identifiable {
    let id: String
    let title: String
    let symbol: String
    var key: KeyEquivalent?
    var modifiers: EventModifiers = []
    var startsGroup = false
    var destructive = false
    let perform: () -> Void

    var keys: [String] {
        guard let key else { return [] }
        var result: [String] = []
        if modifiers.contains(.control) { result.append("⌃") }
        if modifiers.contains(.shift) { result.append("⇧") }
        if modifiers.contains(.command) { result.append("⌘") }
        result.append(key == .return ? "↵" : key.character.uppercased())
        return result
    }
}

struct ClipboardActionsMenu: View {
    let actions: [ClipboardMenuAction]
    var focus: FocusState<ClipboardPanelFocus?>.Binding
    let consumeAction: () -> Bool
    @State private var selectedID: String?
    @State private var keyboardPointer: CGPoint?

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(actions) { action in
                            if action.startsGroup { Divider().padding(.vertical, 8) }
                            actionRow(action).id(action.id)
                        }
                    }
                    .padding(8)
                }
                .frame(height: min(440, CGFloat(actions.count * 40 + actions.count(where: \.startsGroup) * 17 + 16)))
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: selectedID) { _, id in
                    if let id { proxy.scrollTo(id) }
                }
            }
        }
        .focusable()
        .focusEffectDisabled()
        .focused(focus, equals: .actions)
        .onKeyPress(.return, phases: .down) { key in
            let modifiers = key.modifiers.subtracting([.capsLock, .numericPad])
            let action =
                modifiers.isEmpty
                ? actions.first { $0.id == selectedID }
                : actions.first { $0.key == .return && $0.modifiers == modifiers }
            if let action { invoke(action) }
            return .handled
        }
        .onKeyPress(.downArrow) {
            moveSelection(1); return .handled
        }
        .onKeyPress(.upArrow) {
            moveSelection(-1); return .handled
        }

        .onAppear { selectWithKeyboard(actions.first?.id) }
        .task {
            // Wait until the conditional overlay is in the focus tree.
            await Task.yield()
            guard !Task.isCancelled else { return }
            focus.wrappedValue = .actions
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.tr("Actions"))
    }

    @ViewBuilder private func actionRow(_ action: ClipboardMenuAction) -> some View {
        if let key = action.key, key != .return {
            button(action).keyboardShortcut(key, modifiers: action.modifiers)
        } else {
            button(action)
        }
    }

    private func button(_ action: ClipboardMenuAction) -> some View {
        Button {
            invoke(action)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: action.symbol)
                    .font(.system(size: 16))
                    .frame(width: 20)
                    .accessibilityHidden(true)
                Text(action.title).font(.system(size: 13)).lineLimit(2)
                Spacer(minLength: 8)
                HStack(spacing: 3) {
                    ForEach(Array(action.keys.enumerated()), id: \.offset) { _, key in
                        Text(key)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 23, minHeight: 23)
                            .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                    }
                }
                .accessibilityHidden(true)
            }
            .foregroundStyle(action.destructive ? Color.red : .primary)
            .padding(.horizontal, 10)
            .frame(height: 40)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                selectedID == action.id ? Color.primary.opacity(0.10) : .clear,
                in: RoundedRectangle(cornerRadius: 12)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onContinuousHover { phase in
            guard case .active = phase else { return }
            // Opening or scrolling the menu under a still pointer must not select a different command.
            if let origin = keyboardPointer {
                guard NSEvent.mouseLocation != origin else { return }
                keyboardPointer = nil
            }
            if selectedID != action.id { selectedID = action.id }
        }
        .accessibilityAddTraits(selectedID == action.id ? [.isSelected] : [])
    }

    private func moveSelection(_ offset: Int) {
        guard !actions.isEmpty else { return }
        let index = actions.firstIndex { $0.id == selectedID } ?? 0
        selectWithKeyboard(actions[min(max(index + offset, 0), actions.count - 1)].id)
    }

    private func selectWithKeyboard(_ id: String?) {
        keyboardPointer = NSEvent.mouseLocation
        selectedID = id
    }

    private func invoke(_ action: ClipboardMenuAction) {
        guard consumeAction() else { return }
        action.perform()
    }
}
