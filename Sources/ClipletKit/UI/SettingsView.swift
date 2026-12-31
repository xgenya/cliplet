import AppKit
import ApplicationServices
import Carbon
import Combine
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    let store: ClipboardStore
    let searchRequests: PassthroughSubject<Void, Never>
    @State private var navigation = SettingsNavigation()
    @State private var searchText = ""
    @FocusState private var searchFocused: Bool

    private var query: String { searchText.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var results: [SettingsTab.Match] {
        SettingsTab.matches(for: searchText, language: settings.language)
    }

    var body: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            sidebar
                .navigationTitle(L10n.tr("Settings"))
                .toolbar(removing: .sidebarToggle)
                .navigationSplitViewColumnWidth(232)
        } detail: {
            detail(for: navigation.current)
                .id(settings.language)
                .navigationTitle(navigation.current.title)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .navigationSplitViewStyle(.balanced)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    endSearch()
                    navigation.goBack()
                } label: {
                    Label(L10n.tr("Back"), systemImage: "chevron.backward")
                }
                .disabled(!navigation.canGoBack)
                .keyboardShortcut("[", modifiers: .command)
                .help(L10n.tr("Back"))
                Button {
                    endSearch()
                    navigation.goForward()
                } label: {
                    Label(L10n.tr("Forward"), systemImage: "chevron.forward")
                }
                .disabled(!navigation.canGoForward)
                .keyboardShortcut("]", modifiers: .command)
                .help(L10n.tr("Forward"))
            }
        }
        .searchable(text: $searchText, placement: .sidebar, prompt: Text(L10n.tr("Search")))
        .searchFocused($searchFocused)
        .onKeyPress(.return, phases: .down) { key in
            // The sidebar's native search field selects its text on Return.
            // Leave candidate confirmation to the input method.
            guard searchFocused, key.modifiers.isEmpty, !query.isEmpty, let first = results.first,
                (NSApp.keyWindow?.firstResponder as? NSTextInputClient)?.hasMarkedText() != true
            else { return .ignored }
            // Let the sidebar finish processing the key before replacing its filtered rows.
            DispatchQueue.main.async {
                navigation.select(first.tab)
                endSearch()
            }
            return .handled
        }
        .onReceive(searchRequests) { searchFocused = true }
        .environment(\.locale, L10n.locale)
    }

    private var sidebar: some View {
        let matches = results
        return List(
            selection: Binding<SettingsTab?>(
                get: { navigation.current },
                set: { if let tab = $0 { navigation.select(tab) } }
            )
        ) {
            ForEach(matches) { result in
                let tab = result.tab
                if tab == .about && query.isEmpty {
                    HStack(spacing: 4) {
                        AppBrandIcon(size: 44)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(AppBrand.name).font(.headline)
                            Text(L10n.tr("About Cliplet")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 3)
                    .tag(tab)
                } else {
                    HStack(spacing: 10) {
                        SettingsIcon(tab: tab)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tab.title)
                                .fontWeight(query.isEmpty && navigation.current == tab ? .semibold : .regular)
                            if let subtitle = result.subtitle {
                                Text(subtitle).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.leading, 2)
                    .padding(.vertical, 2)
                    .tag(tab)
                }
            }
            if matches.isEmpty {
                Text(L10n.tr("No Results")).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(.top, 12)
                    .selectionDisabled()
            }
        }
        .listStyle(.sidebar)
        .scrollEdgeEffectStyle(.soft, for: .all)
    }

    private func endSearch() {
        searchText = ""
        searchFocused = false
    }

    @ViewBuilder private func detail(for tab: SettingsTab) -> some View {
        switch tab {
        case .general: GeneralSettingsPane(settings: settings)
        case .clipboard: ClipboardSettingsPane(settings: settings)
        case .history: HistorySettingsPane(settings: settings, store: store)
        case .privacy: PrivacySettingsPane(settings: settings)
        case .about: AboutSettingsPane(version: appVersion)
        }
    }

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}

private struct SettingsIcon: View {
    let tab: SettingsTab

    private var symbol: String {
        switch tab {
        case .general: "gear"
        case .clipboard: "clipboard.fill"
        case .history: "clock.arrow.circlepath"
        case .privacy: "hand.raised.fill"
        case .about: "info.circle"
        }
    }

    private var tint: Color {
        switch tab {
        case .general: .gray
        case .clipboard: .blue
        case .history: .orange
        case .privacy: .indigo
        case .about: .blue
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        Image(systemName: symbol)
            .font(.system(size: tab == .general ? 15 : 13, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: 20, height: 20)
            .background(tint.gradient, in: shape)
            .overlay(shape.strokeBorder(.white.opacity(0.25), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.12), radius: 0.75, y: 0.5)
            .accessibilityHidden(true)
    }
}

private struct GeneralSettingsPane: View {
    @ObservedObject var settings: AppSettings
    @State private var animationReplay = 0

    var body: some View {
        Form {
            Section {
                Picker(L10n.tr("Language"), selection: $settings.language) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.title).tag(language)
                    }
                }
                .help(L10n.tr("Changes apply immediately."))
                Toggle(isOn: Binding(get: { settings.launchAtLogin }, set: { settings.setLaunchAtLogin($0) })) {
                    settingLabel(
                        L10n.tr("Launch at Login"),
                        description: L10n.tr("Keep clipboard history available after you sign in."))
                }
                LabeledContent {
                    HStack(spacing: 8) {
                        ShortcutRecorder(shortcut: $settings.globalHotkey)
                        Button {
                            settings.globalHotkey = .defaultValue
                        } label: {
                            Image(systemName: "arrow.counterclockwise")
                        }
                        .buttonStyle(.borderless)
                        .disabled(settings.globalHotkey == .defaultValue)
                        .help(L10n.tr("Restore Default Shortcut"))
                        .accessibilityLabel(L10n.tr("Restore Default Shortcut"))
                    }
                } label: {
                    settingLabel(
                        L10n.tr("Global Shortcut"),
                        description: L10n.tr("Click the shortcut, then press a key combination."))
                }
                if !settings.hotkeyRegistrationSucceeded {
                    Label(
                        L10n.tr("This shortcut is unavailable. Choose another combination."),
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(.orange)
                }
            }

            Section(L10n.tr("Panel")) {
                PanelGlassPreview(
                    look: PanelGlass.look(
                        legibility: settings.panelLegibility, unrestricted: settings.panelUnrestrictedGlass),
                    animation: settings.panelAnimation, replay: animationReplay)
                LabeledContent(L10n.tr("Liquid Glass")) {
                    Slider(value: $settings.panelLegibility, in: 0...1) {
                        Text(L10n.tr("Liquid Glass"))
                    } minimumValueLabel: {
                        Text(L10n.tr("Clear")).font(.callout)
                    } maximumValueLabel: {
                        Text(L10n.tr("Legible")).font(.callout)
                    }
                    .labelsHidden()
                    .frame(maxWidth: 280)
                    .help(L10n.tr("Choose between a clearer panel and more legible content."))
                }
                Toggle(isOn: $settings.panelUnrestrictedGlass) {
                    settingLabel(
                        L10n.tr("Unrestricted Adjustment"),
                        description: L10n.tr(
                            "Allows clearer and fully opaque settings. Content may be hard to read over busy backgrounds."
                        ))
                }
                LabeledContent {
                    HStack(spacing: 8) {
                        Picker(L10n.tr("Open Animation"), selection: $settings.panelAnimation) {
                            ForEach(PanelAnimation.offered) { animation in
                                Text(animation.title).tag(animation)
                            }
                        }
                        .labelsHidden()
                        Button {
                            animationReplay += 1
                        } label: {
                            Image(systemName: "play.circle")
                        }
                        .buttonStyle(.borderless)
                        .help(L10n.tr("Play Animation"))
                        .accessibilityLabel(L10n.tr("Play Animation"))
                    }
                } label: {
                    settingLabel(
                        L10n.tr("Open Animation"),
                        description: L10n.tr("Reduce Motion in Accessibility settings replaces movement with a fade."))
                }
                .onChange(of: settings.panelAnimation) { _, _ in animationReplay += 1 }
            }
        }
        .settingsFormStyle()
    }
}

/// A miniature panel over the current wallpaper, rendered with the same glass
/// and tint mapping as the real panel.
private struct PanelGlassPreview: View {
    let look: PanelGlass.Look
    let animation: PanelAnimation
    let replay: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var poseScaleX: CGFloat = 1
    @State private var poseScaleY: CGFloat = 1
    @State private var poseOffset: CGFloat = 0
    @State private var poseBlur: CGFloat = 0
    @State private var poseOpacity: Double = 1
    @State private var wallpaper: NSImage? = {
        guard let screen = NSScreen.main, let url = NSWorkspace.shared.desktopImageURL(for: screen) else {
            return nil
        }
        return NSImage(contentsOf: url)
    }()

    private static let panelSize = CGSize(width: 860, height: 560)
    private let samples: [(symbol: String, title: String)] = [
        ("text.alignleft", "Less, but better."),
        ("link", "https://developer.apple.com/design/"),
        ("paintpalette", "#E85D75"),
        ("text.alignleft", "Stay curious. Keep creating."),
        ("terminal", "swift build -c release"),
        ("envelope", "hello@example.com"),
    ]

    var body: some View {
        GeometryReader { proxy in
            let scale = min(
                (proxy.size.width - 48) / Self.panelSize.width, (proxy.size.height - 24) / Self.panelSize.height)
            ZStack {
                background
                // Laid out at the real panel size, then scaled, so proportions and
                // type weight match what the panel shows.
                panel
                    .frame(width: Self.panelSize.width, height: Self.panelSize.height)
                    .scaleEffect(x: poseScaleX, y: poseScaleY)
                    .offset(y: poseOffset)
                    .opacity(poseOpacity)
                    .scaleEffect(scale)
                    .frame(width: Self.panelSize.width * scale, height: Self.panelSize.height * scale)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .frame(height: 164)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(true)
        .onChange(of: replay) { _, _ in playEntrance() }
    }

    /// Replays the panel's entrance with the same spring and fade parameters.
    private func playEntrance() {
        let animation = reduceMotion && animation != .none ? PanelAnimation.fade : animation
        let entrance = animation.previewEntrance
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            poseScaleX = entrance.horizontal.scale
            poseScaleY = entrance.verticalSpring.scale
            poseOffset = entrance.offset
            poseBlur = reduceMotion ? 0 : entrance.blur
            poseOpacity = 0
        }
        // A separate turn commits the starting pose before it animates away;
        // without animation the panel simply reappears, as the real one does.
        DispatchQueue.main.asyncAfter(deadline: .now() + (animation == .none ? 0.25 : 0.05)) {
            guard animation != .none else { poseOpacity = 1; return }
            let horizontal = entrance.horizontal
            let vertical = entrance.verticalSpring
            withAnimation(.spring(response: horizontal.response, dampingFraction: horizontal.dampingFraction)) {
                poseScaleX = 1
                poseOffset = 0
            }
            withAnimation(.spring(response: vertical.response, dampingFraction: vertical.dampingFraction)) {
                poseScaleY = 1
            }
            withAnimation(.easeOut(duration: entrance.fadeDuration)) { poseOpacity = 1 }
            withAnimation(.easeOut(duration: entrance.blurDuration)) { poseBlur = 0 }
        }
    }

    private var panel: some View {
        let shape = RoundedRectangle(cornerRadius: OverlayPanel.cornerRadius, style: .continuous)
        return VStack(spacing: 0) {
            HStack {
                Text(L10n.tr("Search Clipboard History")).font(.system(size: 16)).foregroundStyle(.secondary)
                Spacer()
                Label(L10n.tr("All Types"), systemImage: "line.3.horizontal.decrease").font(.system(size: 13))
            }
            .padding(.horizontal, 16)
            .frame(height: 64)
            Divider()
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.tr("Today")).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                        .padding(.horizontal, 10).padding(.top, 12).padding(.bottom, 5)
                    ForEach(samples.indices, id: \.self) { index in
                        Label(samples[index].title, systemImage: samples[index].symbol)
                            .font(.system(size: 13)).lineLimit(1)
                            .padding(.horizontal, 10)
                            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                            .background(
                                index == 0 ? Color.primary.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 7)
                            )
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8)
                .frame(width: 380)
                Divider()
                Text(samples[0].title)
                    .font(.system(size: 13))
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            Divider()
            HStack(spacing: 12) {
                Image(systemName: "clipboard").foregroundStyle(.secondary)
                Text(L10n.tr("Clipboard History")).foregroundStyle(.secondary)
                Spacer()
                Text(L10n.tr("Paste to Active App"))
                Text(L10n.tr("Actions"))
            }
            .font(.system(size: 12))
            .padding(.horizontal, 16)
            .frame(height: 42)
        }
        .blur(radius: poseBlur)
        .background(Color(nsColor: .windowBackgroundColor).opacity(look.tint))
        .clipShape(shape)
        .background { Color.clear.glassEffect(look.clear ? .clear : .regular, in: shape) }
        .shadow(color: .black.opacity(0.22), radius: 24, y: 10)
    }

    @ViewBuilder private var background: some View {
        if let wallpaper {
            Image(nsImage: wallpaper).resizable().aspectRatio(contentMode: .fill)
                .frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
        } else {
            LinearGradient(colors: [.orange, .pink, .purple], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

private struct ShortcutRecorder: View {
    @Binding var shortcut: GlobalHotkey
    @StateObject private var recorder = ShortcutRecorderController()

    var body: some View {
        Button {
            recorder.toggle(in: NSApp.keyWindow) { shortcut = $0 }
        } label: {
            Text(recorder.isRecording ? L10n.tr("Press Shortcut…") : shortcut.displayString)
                .font(.body.monospaced())
                .frame(minWidth: 54)
        }
        .buttonStyle(.bordered)
        .tint(recorder.isRecording ? .accentColor : nil)
        .help(L10n.tr(recorder.isRecording ? "Press Escape to cancel." : "Click to record a shortcut."))
        .accessibilityLabel(L10n.tr("Global Shortcut"))
        .accessibilityValue(recorder.isRecording ? L10n.tr("Press Shortcut…") : shortcut.displayString)
        .onDisappear { recorder.stop() }
    }
}

@MainActor
final class ShortcutRecorderController: ObservableObject {
    @Published private(set) var isRecording = false
    private var monitor: Any?
    private var focusLoss: AnyCancellable?

    func toggle(in window: NSWindow?, onCapture: @escaping (GlobalHotkey) -> Void) {
        if isRecording {
            stop()
            return
        }
        guard let window, window.isKeyWindow else { return }
        isRecording = true
        let notifications = NotificationCenter.default
        focusLoss = notifications.publisher(for: NSWindow.didResignKeyNotification, object: window)
            .merge(with: notifications.publisher(for: NSApplication.didResignActiveNotification))
            .sink { [weak self] _ in self?.stop() }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak window] event in
            guard let self, let window, window.isKeyWindow, event.window === window else { return event }
            if event.keyCode == UInt16(kVK_Escape) {
                self.stop()
                return nil
            }
            guard let shortcut = GlobalHotkey(event: event) else {
                NSSound.beep()
                return nil
            }
            self.stop()
            onCapture(shortcut)
            return nil
        }
    }

    func stop() {
        focusLoss = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        isRecording = false
    }

    isolated deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
    }
}

private struct ClipboardSettingsPane: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { !settings.isPaused }, set: { settings.isPaused = !$0 })) {
                    settingLabel(
                        L10n.tr("Record Clipboard History"),
                        description: L10n.tr("Save supported clipboard content locally on this Mac."))
                }
            }

            Section {
                Toggle(isOn: $settings.pasteAutomatically) {
                    settingLabel(
                        L10n.tr("Paste to Active App"),
                        description: L10n.tr("Return to the previous app and paste the selected entry."))
                }
                Toggle(isOn: $settings.preferPlainText) {
                    settingLabel(
                        L10n.tr("Prefer Plain Text"),
                        description: L10n.tr("Remove rich formatting when pasting text entries."))
                }
            }
        }
        .settingsFormStyle()
    }
}

/// Keep both retention controls local until the combined policy has been approved.
@MainActor
struct HistoryLimitDraft {
    var days: Int
    var isUnlimited: Bool
    var text: String

    init(settings: AppSettings) {
        days = settings.retentionDays
        isUnlimited = settings.maximumItems == 0
        text = isUnlimited ? "" : String(settings.maximumItems)
    }

    var value: Int? {
        if isUnlimited { return 0 }
        guard let limit = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)), limit > 0 else { return nil }
        return limit
    }

    func hasChanges(from settings: AppSettings) -> Bool {
        days != settings.retentionDays || value != settings.maximumItems
    }

    func apply(to settings: AppSettings, items: [ClipboardItem], confirmedRemovals: Int = 0) -> Int {
        guard let limit = value, hasChanges(from: settings) else { return 0 }
        let retained = HistoryPolicy.retained(items, days: days, maximum: limit, now: Date())
        let removals = items.count - retained.count
        if removals > confirmedRemovals { return removals }
        if days != settings.retentionDays { settings.retentionDays = days }
        if limit != settings.maximumItems { settings.maximumItems = limit }
        return 0
    }
}

private struct HistorySettingsPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var store: ClipboardStore
    @State private var confirmClear = false
    @State private var limit: HistoryLimitDraft
    @State private var confirmLimit = false
    @State private var removalCount = 0

    init(settings: AppSettings, store: ClipboardStore) {
        self.settings = settings
        self.store = store
        _limit = State(initialValue: HistoryLimitDraft(settings: settings))
    }

    var body: some View {
        Form {
            Section(L10n.tr("Retention")) {
                Picker(L10n.tr("Keep History For"), selection: $limit.days) {
                    Text(L10n.tr("1 Day")).tag(1)
                    Text(L10n.tr("1 Week")).tag(7)
                    Text(L10n.tr("1 Month")).tag(30)
                    Text(L10n.tr("3 Months")).tag(90)
                    Text(L10n.tr("1 Year")).tag(365)
                }
                Toggle(isOn: $limit.isUnlimited) {
                    settingLabel(
                        L10n.tr("Unlimited Entries"),
                        description: L10n.tr("Keep every entry without a count limit.")
                    )
                }
                LabeledContent(L10n.tr("Maximum Entries")) {
                    HStack(spacing: 8) {
                        TextField("", text: $limit.text, prompt: Text("10000"))
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                            .frame(width: 110)
                            .onSubmit { applyLimit() }
                            .accessibilityLabel(L10n.tr("Maximum Entries"))
                        Text(L10n.tr("entries"))
                            .foregroundStyle(.secondary)
                    }
                }
                .disabled(limit.isUnlimited)
                if limit.hasChanges(from: settings) {
                    HStack {
                        Spacer()
                        Button(L10n.tr("Cancel")) { limit = HistoryLimitDraft(settings: settings) }
                        Button(L10n.tr("Apply")) { applyLimit() }
                            .buttonStyle(.borderedProminent)
                            .disabled(limit.value == nil)
                    }
                }
            }

            Section(L10n.tr("Storage")) {
                LabeledContent {
                    Button(L10n.tr("Clear History…"), role: .destructive) { confirmClear = true }
                } label: {
                    settingLabel(
                        L10n.tr("Unpinned Entries"),
                        description: L10n.tr("Pinned entries are preserved when clearing history."))
                }
            }
        }
        .settingsFormStyle()
        .alert(L10n.tr("Apply Retention Settings?"), isPresented: $confirmLimit) {
            Button(L10n.tr("Delete and Apply"), role: .destructive) {
                // Close this alert first. New copies can increase the number of removals.
                let approved = removalCount
                DispatchQueue.main.async { applyLimit(confirmedRemovals: approved) }
            }
            Button(L10n.tr("Cancel"), role: .cancel) {}
        } message: {
            Text(
                removalCount == 1
                    ? L10n.tr("This will permanently delete one unpinned entry.")
                    : L10n.format("This will permanently delete %d unpinned entries.", removalCount))
        }
        .confirmationDialog(L10n.tr("Clear Clipboard History?"), isPresented: $confirmClear) {
            Button(L10n.tr("Clear Unpinned History"), role: .destructive) { store.clearUnpinned() }
            Button(L10n.tr("Cancel"), role: .cancel) {}
        }
    }

    private func applyLimit(confirmedRemovals: Int = 0) {
        removalCount = limit.apply(to: settings, items: store.items, confirmedRemovals: confirmedRemovals)
        confirmLimit = removalCount > 0
    }
}

private struct PrivacySettingsPane: View {
    @ObservedObject var settings: AppSettings
    @State private var accessibilityGranted = AXIsProcessTrusted()

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    Button(L10n.tr("Open Accessibility Settings…")) {
                        PasteService.requestAccessibility()
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L10n.tr("Automatic Paste Permission"))
                        HStack(spacing: 4) {
                            Image(systemName: accessibilityGranted ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(accessibilityGranted ? Color.green : Color.secondary)
                                .accessibilityHidden(true)
                            Text(L10n.tr(accessibilityGranted ? "Allowed" : "Not Allowed"))
                                .foregroundStyle(.secondary)
                        }
                        .font(.callout)
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                Text(L10n.tr("Accessibility"))
            } footer: {
                Text(L10n.tr("Required only to send Command–V to another app."))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                ExcludedApplications(settings: settings)
            } header: {
                Text(L10n.tr("Excluded Applications"))
            } footer: {
                Text(
                    L10n.tr(
                        "Cliplet skips copies from these apps based on the active window. Pause recording for sensitive work."
                    )
                )
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                DisclosureGroup(L10n.tr("Advanced")) {
                    Text(L10n.tr("Enter one app bundle identifier per line."))
                        .font(.callout).foregroundStyle(.secondary)
                    TextEditor(text: $settings.excludedBundleIDsText)
                        .font(.body.monospaced())
                        .frame(minHeight: 144)
                        .accessibilityLabel(L10n.tr("Excluded application bundle identifiers"))
                }
            }
        }
        .settingsFormStyle()
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            accessibilityGranted = AXIsProcessTrusted()
        }
    }
}

private struct ExcludedApplications: View {
    @ObservedObject var settings: AppSettings
    @State private var selection: String?
    private let rowHeight: CGFloat = 36

    var body: some View {
        let identifiers = settings.excludedBundleIDs.sorted()
        VStack(spacing: 6) {
            if identifiers.isEmpty {
                Text(L10n.tr("No Excluded Applications"))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: rowHeight * 2)
            } else {
                List(identifiers, id: \.self, selection: $selection) { identifier in
                    applicationRow(identifier)
                        .frame(height: rowHeight)
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                }
                .accessibilityLabel(L10n.tr("Excluded Applications"))
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: rowHeight * CGFloat(min(identifiers.count, 6)))
            }
            Divider()
            HStack(spacing: 6) {
                Button(action: addApplications) {
                    Label(L10n.tr("Add Application…"), systemImage: "plus")
                        .frame(width: 22, height: 18)
                }
                .help(L10n.tr("Add Application…"))
                Divider().frame(height: 14)
                Button {
                    guard let selection else { return }
                    settings.excludedBundleIDsText = identifiers.filter { $0 != selection }.joined(separator: "\n")
                    self.selection = nil
                } label: {
                    Label(L10n.tr("Remove Exclusion"), systemImage: "minus")
                        .frame(width: 22, height: 18)
                }
                .help(L10n.tr("Remove Exclusion"))
                .disabled(selection == nil)
                Spacer()
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
        }
        .onChange(of: identifiers) { _, updated in
            if let selection, !updated.contains(selection) { self.selection = nil }
        }
    }

    private func applicationRow(_ identifier: String) -> some View {
        let name = applicationName(identifier)
        return HStack(spacing: 8) {
            WorkspaceIconView(source: .application(identifier), pixels: 64, fallback: "app.dashed")
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)
            Text(name)
                .truncationMode(.middle)
                .layoutPriority(1)
            Spacer()
            if name != identifier {
                Text(identifier).font(.callout).foregroundStyle(.secondary).truncationMode(.middle)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 6)
        .help(identifier)
        .accessibilityElement(children: .combine)
    }

    private func applicationName(_ identifier: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier) else {
            let knownNames = [
                "com.1password.1password": "1Password", "com.agilebits.onepassword7": "1Password 7",
                "com.bitwarden.desktop": "Bitwarden",
                "com.lastpass.LastPass": "LastPass",
            ]
            return knownNames[identifier] ?? identifier
        }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    private func addApplications() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.prompt = L10n.tr("Add")
        guard panel.runModal() == .OK else { return }
        let identifiers = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
        settings.excludedBundleIDsText = settings.excludedBundleIDs.union(identifiers).sorted().joined(separator: "\n")
    }
}

private struct AboutSettingsPane: View {
    let version: String

    var body: some View {
        Form {
            Section {
                VStack(spacing: 12) {
                    AppBrandIcon(size: 72)
                    Text(AppBrand.name).font(.title2.bold())
                    Text(L10n.tr("A private, native clipboard history for macOS."))
                        .foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 12)
            }
            Section {
                LabeledContent(L10n.tr("Version"), value: version)
                    .textSelection(.enabled)
            }
            Section {
                Label(L10n.tr("On-device Storage"), systemImage: "internaldrive")
                Label(L10n.tr("No Analytics"), systemImage: "hand.raised")
            } header: {
                Text(L10n.tr("Privacy"))
            } footer: {
                Text(
                    L10n.tr(
                        "Clipboard history stays on this Mac. The app does not upload clipboard content or analytics.")
                )
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .settingsFormStyle()
    }
}

private func settingLabel(_ title: String, description: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
        Text(title)
        Text(description).font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
    .accessibilityElement(children: .combine)
}

private extension View {
    func settingsFormStyle() -> some View {
        formStyle(.grouped)
            .toggleStyle(.switch)
            .pickerStyle(.menu)
            .scrollContentBackground(.hidden)
            // The grouped macOS form includes 20 pt above the first section.
            .contentMargins(.top, -8, for: .scrollContent)
            .scrollEdgeEffectStyle(.soft, for: .all)
    }
}
