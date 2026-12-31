# Changelog

## Unreleased

### Added

- Hold Shift and click the paste button or press Shift-Return to paste plain text once. With automatic
  paste off, the same action copies plain text. The original entry and default formatting are preserved.
- Continuous Paste keeps the panel open across copies, pastes and app switches. Toggle it in the footer
  or with Shift-Command-P. Closing the panel ends the session.

### Changed

- Updating an entry's usage count preserves the current search results and date groups.
- Settings now uses a compact macOS sidebar, grouped controls and a selectable list of excluded apps.
  Press Command-F to search for settings in Chinese or English and Return to open the first match.

## 0.1.0 — 2026-12-31

### Added

- Isolated development identity, settings and history directory.
- Strict concurrency checks, formatting checks and MIT license.
- A versioned history fixture, interruption recovery tests and performance measurements.
- Clean packaging and launch checks on macOS 26.
- GitHub Releases with an ad-hoc signed ZIP and SHA-256 checksum. Actions archives the debug symbols separately.

### Changed

- Large histories now search in parallel while preserving the displayed order.
- Cliplet requires macOS 26 or later and reads only version 1 history from its current data directory.
  Older directories and unversioned files are left untouched.
- The retention period and entry limit take effect together on Apply. Cliplet asks before deleting entries
  when you change these settings or unpin an entry.
- Image recognition uses accurate mode for simplified Chinese and English and preserves repeated lines.
- History saves are serialized and flushed before normal termination.
- History metadata is versioned; images and rich text are stored as separate payloads.
- Background recognition loads queued images one at a time. Retention runs independently of capture.
- Application code moved into the `ClipletKit` library target; the package uses the Swift 6 language mode.
- A missing payload file no longer blocks the whole history; only the affected content is dropped.
- Without Accessibility permission, pasting copies immediately and explains how to paste or grant access,
  instead of waiting up to 60 seconds and pasting later.
- The search field is focused by the first typed character instead of on open, so the system
  input-method indicator no longer flashes over the panel.

### Fixed

- App exclusions ignore bundle ID capitalization. Removing an exclusion skips pending copies from that app.
- Invalid saved preferences fall back to the default app exclusions and history limits.
- History storage rejects symbolic links and skips directories when removing unused attachments.
- Failed clipboard writes keep the panel open and show a message. An empty type filter shows “No Results”.
- HTML tables keep column breaks and empty cells in plain text. Older multiline notes leave the Links filter.
- Pasting a rotated or mirrored TIFF preserves its orientation and point dimensions.
- An inaccessible attachment directory now stops history loading and protects the saved history from replacement.
- Resuming recording skips copies made while recording was paused, even between polls.
- If the clipboard changes during a read, Cliplet checks the new copy's privacy markers on the next poll.
- Cliplet checks for a pending copy before opening the panel and skips ambiguous copies across app exclusions.
- Automatic paste verifies the original write, requests focus once and cancels if another app becomes active.
- Holding Command-Period no longer unpins multiple entries. Actions close when their target disappears.
- Recording a shortcut stops when the settings window loses focus.
- History limits keep the latest copies after a clock correction. Copying similar text preserves pinned indentation.
- Multiline text no longer opens as one URL. Rich text keeps link positions, repeated targets and relative addresses.
- Searches match Windows line endings and single embedded link destinations. Plain text preserves HTML list breaks.
- Pasting high-resolution images preserves their original point size.
- Holding Control-X no longer deletes multiple entries. Deleting an entry selects a nearby result.
- The panel leaves candidate selection to the input method, and the pause menu tracks changes in Settings.
- Cliplet verifies attachments when reading them and can repair damaged copies on recapture.
- A missing attachment no longer blocks later saves. Cleanup failures are retried separately from saving.
- Duplicate history IDs block writes. Link destinations participate in deduplication and survive copy and paste.
- Clipboard reads recheck privacy markers and retry a delayed representation once.
- The panel ignores extra modifiers on Control-X and keeps keyboard selection aligned with the visible list.
- Invalid image data no longer replaces the clipboard, and multiple HTML items keep all their text.
- App exclusions accept Windows line endings. Web links with email parameters and short RGBA colors are recognized.
- Cliplet captures RTF, HTML and URLs without a plain-text copy and falls back to TIFF for invalid PNG data.
- Prefer Plain Text no longer pastes recognized text in place of an image.
- Global shortcuts require Command, Option or Control; Shift alone is rejected.
- Automatic paste uses the V key of the current keyboard layout.
- A failed shortcut change reverts the stored shortcut to the one still active.
- Text and file entries with equal content hashes are no longer merged.

## Versioning

`VERSION` is the authoritative application version. Move the relevant Unreleased
entries into a dated version section before creating the matching `vMAJOR.MINOR.PATCH`
tag. No downloadable release is implied by the initial version value.
