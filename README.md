<p align="center">
  <img src="Sources/ClipletKit/Resources/AppIcon.png" width="92" alt="Cliplet app icon">
</p>

<h1 align="center">Cliplet</h1>

<p align="center">
  <strong>A native clipboard manager for macOS</strong><br>
  Press <kbd>⌥ V</kbd> to find something you copied earlier, then <kbd>↩</kbd> to paste it.<br>
  Your history stays on your Mac.
</p>

<p align="center">
  <a href="https://github.com/xgenya/cliplet/releases/latest"><strong>Download for Mac</strong></a> ·
  <a href="#installation">Installation</a> ·
  <a href="#shortcuts">Shortcuts</a> ·
  <a href="#privacy">Privacy</a> ·
  <a href="README.zh-CN.md">简体中文</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-26%2B-171717?logo=apple" alt="macOS 26 or later">
  <img src="https://img.shields.io/badge/Apple_Silicon-M1%2B-17666C" alt="Apple Silicon M1 or later">
  <a href="https://github.com/xgenya/cliplet/actions/workflows/ci.yml"><img src="https://github.com/xgenya/cliplet/actions/workflows/ci.yml/badge.svg" alt="macOS CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-17666C" alt="MIT License"></a>
</p>

![Cliplet history with a sunrise postcard selected, two pinned items, a color swatch and a group of files](assets/screenshots/en/history.webp)

## Installation

Cliplet runs on **Apple Silicon Macs with macOS 26 or later**. The download includes everything you need.

1. Download `Cliplet-<version>.zip` and `SHA256SUMS` from the [latest release](https://github.com/xgenya/cliplet/releases/latest). Keep the original filenames and save both files in the same folder.
2. Verify the ZIP in Terminal. If you saved both files in Downloads, run these commands.

   ```bash
   cd ~/Downloads
   shasum -a 256 -c SHA256SUMS
   ```

   Continue only if the matching ZIP shows `OK`. If verification fails, download both files again.
3. Unzip the archive, drag **Cliplet.app** into **Applications**, and open it. Cliplet lives in the menu bar and starts recording new copies when it launches.

> [!IMPORTANT]
> Releases use an **ad-hoc signature** and have no Apple notarization. If macOS can’t verify the developer on first launch, confirm that you trust the source and that the checksum matches. Then choose **System Settings → Privacy & Security → Open Anyway**. [Apple’s guide to opening apps safely](https://support.apple.com/en-us/102445)

**Automatic paste** needs permission under **System Settings → Privacy & Security → Accessibility**. If it stops working after an update, grant access again. You can always press <kbd>⌘ ↩</kbd> to copy a selection, then <kbd>⌘ V</kbd> to paste it yourself.

## Find what you copied

Open history with <kbd>⌥ V</kbd>, type a few letters, then use ↑ and ↓ to preview a match. Press <kbd>↩</kbd> to paste it into the app you were using. Cliplet groups entries by day and keeps pinned items at the top.

### Paste as plain text once

Select text, a link, an email address or a color. Hold <kbd>⇧</kbd> to reveal **Paste as Plain Text** in the footer. Click it or press <kbd>⇧ ↩</kbd> to strip formatting for this paste while keeping indentation and line breaks. The original entry and your preferences stay unchanged. With automatic paste off, the same shortcut copies plain text to the clipboard.

### Continuous Paste

Click **Continuous Paste** in the footer or press <kbd>⇧ ⌘ P</kbd>. The panel stays open after each paste and keeps its position, search and selection. Move the cursor in the destination app, then double-click another entry or press <kbd>⌥ V</kbd> to return to the panel and select with the keyboard. Closing the panel ends the session.

### Search inside images

In the example below, a search for `fuji` finds **Sunrise postcard** because the word appears in the picture. Cliplet uses Apple Vision to recognize text and QR codes on your Mac. Press <kbd>⌘ K</kbd> and choose **Copy Text from Image or QR** to reuse the text.

![In dark mode, a search for fuji finds the postcard and the Actions menu offers Copy Text from Image or QR](assets/screenshots/en/actions.webp)

### Filter by type

Use **All Types** or press <kbd>⌘ P</kbd> to cycle through text, links, emails, colors, images and files. Check the source app and copy time before pasting. Cliplet preserves RTF and HTML formatting for rich text. To remove formatting, turn on **Settings → Clipboard → Prefer Plain Text**.

| Files | Colors |
| :---: | :---: |
| ![Files filter showing three files copied together from Finder](assets/screenshots/en/files.webp) | ![Colors filter showing the selected coral swatch and its hex value](assets/screenshots/en/colors.webp) |
| Reveal a file in Finder with **⌘ O**. | Preview a swatch before pasting its hex value. |

## Shortcuts

Change the global shortcut in **Settings → General**. The other shortcuts work inside the history window.

| Shortcut | Action |
| --- | --- |
| `⌥ V` | Show or hide history |
| `↑` / `↓` | Select an entry |
| `↩` | Paste into the active app |
| `⇧ ↩` | Paste as plain text once |
| `⌘ ↩` | Copy without pasting |
| `⇧ ⌘ P` | Toggle Continuous Paste |
| `⌘ K` | Open or close Actions |
| `⌘ .` | Pin or unpin |
| `⌘ E` | Rename an entry |
| `⌘ O` | Open a link or reveal files in Finder |
| `⌘ P` | Cycle through content types |
| `⌃ X` | Delete the selection |
| `Esc` | Close Actions or dismiss history |

## Privacy

Cliplet stores history and attachments in `~/Library/Application Support/Cliplet/`. Clipboard content stays on your Mac. There’s no cloud sync or analytics. **History files are not separately encrypted.**

- **Exclude apps.** In **Settings → Privacy**, add apps whose copies you want to skip. Cliplet excludes Apple Passwords, Keychain Access, 1Password, Bitwarden and LastPass by default. It also skips supported sensitive clipboard markers.
- **Limit history.** In **Settings → History**, choose a retention period and an entry limit. Cliplet previews how many unpinned items it would remove before you confirm. Clearing history keeps pinned entries.

![Privacy settings showing automatic paste permission and a custom exclusion list with Notes, Passwords and Mail](assets/screenshots/en/settings.webp)

Cliplet estimates the source from the frontmost app. It may skip a copy during an app switch, and a background app can write to the clipboard without becoming active. **Pause recording** from the menu bar before copying sensitive information.

*Screenshots show the native app with sample data and custom settings. Adjust Liquid Glass contrast and the opening animation in Settings → General.*

<details>
<summary>Storage and troubleshooting</summary>

- Cliplet reads version 1 history from its current directory. The directory, `history.json`, `Payloads` and referenced attachments must not be symbolic links. If loading fails or IDs are duplicated, Cliplet preserves the file and blocks writes. Restart after correcting the issue.
- If a clipboard write fails, the panel stays open with an error message. For a damaged rich text attachment, try **Prefer Plain Text**.
- Exclusions match bundle IDs case-insensitively. Removing an exclusion skips any pending copy made while that app was excluded.

</details>

## Development

Cliplet uses SwiftUI, AppKit and Apple’s system frameworks, with no third-party Swift packages. Build from source with **Xcode 26+**, Swift 6.2+ and the command-line tools.

```bash
git clone https://github.com/xgenya/cliplet.git
cd cliplet
make app
open build/Cliplet.app
```

`make app` uses `SIGNING_IDENTITY` when set and defaults to ad-hoc signing. For development, `make run-dev-app` launches **Cliplet Dev** with its own identity and history directory.

<details>
<summary>Testing, previews and releases</summary>

| Command | Purpose |
| --- | --- |
| `make build` | Build the Debug executable |
| `make format` | Format the Swift sources |
| `make check` | Check formatting and repository conventions, then run regression tests |
| `make package-test` | Test clean packaging and launch after relocation |
| `make performance` | Measure performance in Release mode |
| `make run-app` / `make run-dev-app` | Build and launch the production or development app |
| `make release` | Verify a local release in `build/releases/<version>/` |

The built-in preview uses in-memory samples and leaves your clipboard and real history alone. Add `--settings-preview` to open Settings.

```bash
make dev-app
"build/Cliplet Dev.app/Contents/MacOS/Cliplet" --ui-preview --light
```

`make release` requires a clean checkout tagged with `v` followed by the value in `VERSION`. Pushing a matching tag runs [Publish Cliplet release](https://github.com/xgenya/cliplet/actions/workflows/release.yml). You can also select an existing tag manually. Actions publishes the app ZIP and `SHA256SUMS` and retains the debug symbols and build information separately.

</details>

Read the [contributing guide](CONTRIBUTING.md), [architecture notes](docs/ARCHITECTURE.md), [roadmap](docs/ROADMAP.md) and [changelog](CHANGELOG.md). When [reporting an issue](https://github.com/xgenya/cliplet/issues), include the macOS and Cliplet versions and steps to reproduce it with sample data. Keep personal clipboard content out of screenshots and logs.

Cliplet (拾片) began as a standalone take on Raycast’s clipboard history. It is an independent project with no affiliation to Raycast.

[MIT License](LICENSE) · © 2026 Cliplet contributors
