# RedactLens

<img src="Assets/RedactLens.png" alt="RedactLens icon" width="128" height="128">

A native macOS app to mask customer information and secrets before pasting text or screenshots into an AI agent. Built with SwiftUI.

## Screenshot redaction

Choose Image and paste a screenshot (⌘V), drop a local file, or use Open image (⌘O). Apple Vision runs on-device. The app prepares Accurate OCR in the background at launch. Selecting an image immediately may still require waiting for preparation. Accurate mode includes Thai when supported by macOS. Fast (English) is an optional mode for English screenshots. After switching modes, press Rescan to run a fresh measurement. OCR time includes queue and setup, excludes masking and preview generation, and labels reused results as Cached. Matching OCR lines are covered in black using built-in detection plus your custom words and regex rules. Image mode always runs built-in detection. Rescan resets automatic toggles and retains manual boxes.

Placeholders are enabled by default to show category labels on opaque masks colored to match the redaction cards. Click the area-count badge to open a table with per-row, selected-row and bulk masking controls. Select an area with its Select button to adjust its position and size. Undo/Redo restores area edits. Placeholder numbering follows region order. Check the preview at higher zoom. Use the large image canvas in the main window. Toggle Show original to compare with the source. Turn it off to edit masks. Left-drag to draw masks and right-drag to pan a zoomed image. Check names, Thai text, codes and secrets split across lines manually. Language availability depends on macOS. The first frame of still images up to 40 MP and 16,384 pixels per side is supported.

Enable at least one mask, choose Copy for AI or Export PNG, then answer Yes in the review confirmation to continue. No or Esc cancels. The app renders a fresh opaque bitmap without copying source metadata. Clear image removes the current image and clears its last copy if the clipboard is unchanged. Clipboard managers may retain earlier copies.

## Features

- Side-by-side original text and colored masking preview.
- Cards showing original values, placeholders, and occurrence counts.
- Per-value Mask switches: keep selected values unchanged when needed.
- Built-in detection for email, Thai phone numbers, ID-shaped and long numbers, IPv4/IPv6, URLs, bare domains, common credentials, JWTs, selected API-key formats, and private-key blocks.
- Custom exact-match words with add, edit, delete, and text-file import/export.
- Custom regex rules with validation, sample testing, and enable/disable switches.
- Local processing, with no network requests or analytics from the app.

## Download

Download the ZIP from [Releases](https://github.com/NonBytes/RedactLens/releases), unzip it, and move `RedactLens.app` to Applications.

The current prebuilt release targets **Apple Silicon** and requires **macOS 14 or later**. It is ad-hoc signed, not Developer ID signed or notarized; macOS may require approval in System Settings → Privacy & Security. You can also build from source below.

## Run in Xcode

Open `MaskData.xcodeproj`, select **RedactLens** and **My Mac**, then press **⌘R** to run or **⌘U** to test. Local builds use ad hoc signing.

The project is included. Only maintainers regenerating it need XcodeGen. When adding files or changing the version, update `project.yml` as needed and run `xcodegen generate` from the repository root. Keep both version settings aligned with `VERSION`.

## Build from source

Requires Xcode / its Swift toolchain with **Swift 6.0+**, Python 3, and macOS command-line tools (`sips`, `codesign`, and `zsh`). No third-party Swift packages are required.

```sh
git clone https://github.com/NonBytes/RedactLens.git
cd RedactLens
zsh scripts/build-app.sh
open dist/RedactLens.app
```

For development, run `swift run` from the repository root. The internal Swift package/executable target is named `MaskData`; the packaged app is named RedactLens. Builds target the host architecture.

```sh
swift test
```

If nested sandboxing prevents SwiftPM from running in an agent environment, use `swift test --disable-sandbox`.

## Usage

1. Paste text using the clipboard button or enter it in the original-text field.
2. Review the preview and detected-value cards. Each card uses the same color as its generated placeholder. Repeated values share a placeholder within their category.
3. Toggle Mask off for any value you want to preserve. That original value will appear in both the preview and copied output.
4. Copy the preview text into your AI agent. Copying produces plain text.
5. Clear the session when finished. This clears source text, custom words, and per-value exclusions, and clears the clipboard if it still contains this session's last copied output. Regex-rule definitions remain available until the app closes.

### Custom words

Open **Manage masking words**. Add a customer name, company, address, account number, or other exact value. Matching is case sensitive. Changes apply immediately.

Import UTF-8 or BOM-marked UTF-16 `.txt` / `.text` files, one value per line, up to 2 MB per file. Empty lines and duplicates are skipped. Export saves the full word list as UTF-8 text for later import. **Exported files contain original sensitive values**, not placeholders. Lists are not automatically saved across launches.

### Regex rules

Open **Regex Rules**. Add a unique name using ASCII letters, digits, and underscores, starting with a letter (maximum 30 characters). Enter an ICU regular expression and test it with sample text before saving.

Example name: `CUSTOMER`

```regex
\bCUST-\d{6}\b
```

This masks `CUST-123456` as `[REGEX_CUSTOMER_1]`. Use `(?i)` for case-insensitive matching. Rules replace the full match, not individual capture groups; zero-length matches are ignored.

Enabled custom rules run in table order before exact-match words and built-in detection. They work even when automatic built-in detection is off. Rules are session-only and are not included in word-list exports. Complex patterns can be slow on large input; the current matcher has no execution timeout.

## Privacy and limitations

- Text, replacement mappings, and rule definitions are held in process memory; the app does not automatically save them.
- File import reads only selected files. Export writes only when requested, to the selected destination.
- The system clipboard can be read by clipboard managers or shared through Universal Clipboard. Clearing the app cannot erase copies retained elsewhere.
- Pattern matching can miss sensitive data or redact harmless text. Names, addresses, unusual secrets, and single-label hostnames may need custom words or regex rules. Bare-domain detection can also match filenames such as `report.txt`.
- Colors and placeholders are for review, not encryption. Always review the preview before sending it to another service.
- System file dialogs and OS-generated error details follow macOS language settings.

## Release

Version is tracked in `VERSION`. To build a release archive:

```sh
zsh scripts/build-app.sh
ditto -c -k --sequesterRsrc --keepParent dist/RedactLens.app dist/RedactLens-0.3.0-macos-arm64.zip
```

See [CHANGELOG.md](CHANGELOG.md) for release notes and [SECURITY.md](SECURITY.md) for the pre-publication review scope.
