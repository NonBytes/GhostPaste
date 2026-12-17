# GhostPaste

<img src="Assets/readme-preview.png" alt="GhostPaste Image mode" width="900">

<details>
<summary>Text mode preview</summary>

<img src="Assets/readme-text-preview.png" alt="GhostPaste Text mode" width="900">

</details>

Offline macOS SwiftUI app to mask customer data and secrets in text, screenshots, and PDFs before sharing with an AI agent.

## Features

- **Text, Image & Unmask tabs** — side-by-side original and masked preview (with proportional scroll sync, synchronized line numbers, and blank-line alignment for collapsed multi-line masks in Text mode), **Find** (`⌘F` with `1/N` match counter) & **Jump to Line** (`⌘L`) popovers, color-matched grouped cards with sidebar search filters across all three tabs, inline placeholder renaming (double-click & `Enter`), `Auto Name` from surrounding config keys, `Open File`, `Copy Original`, table search/filter, undo/redo, and an **Unmask** tab with unresolved `[PLACEHOLDER]` warnings, click-card-to-reveal in restored output, and **Import… / Export…** `.json` mappings.
- **Projects (`.ghostpaste`)** — save and reopen multi-day work (text, masked image + boxes, rules, and accumulated placeholder mappings) as LZFSE-compressed `.ghostpaste` files at any location you choose, with optional auto-save, quick switching via **Recent Projects**, and **Add Clipboard to Project** in the Menu Bar.
- **Built-in & multi-line detection** — emails, Thai phone numbers, 13-digit Thai National IDs (with checksum validation), long numbers, IPv4/IPv6, URLs, bare domains, quote-preserving value-only credentials across `.ini`/`.env`/JSON/YAML/SQL (`PASSWORD=...`, `"password": "..."`), JWTs, API keys, private-key blocks, optional on-device name/org detection (`NLTagger` + Thai hospital/organization patterns like `โรงพยาบาล…`, `บริษัท…`), and wrapped secrets/URLs across line breaks (per-line boxes in Image mode keep surrounding text visible).
- **Local AI Assist (100% on-device, optional)** — enable **Qwen2.5-0.5B** in **Settings** to get an **AI Assist** button in both **Text** and **Image** (via OCR text) modes that scans for missed sensitive values and suggests clearer placeholder names.
  > **Privacy:** AI Assist runs **100% locally on your Mac**—no text, screenshots, or OCR data ever leave your device or get sent to any external AI/cloud service.
- **Custom words, regex presets & JSON profiles** — exact-match word lists (`.txt`/`.text`), ICU regex rules with one-click presets (`CONFIG_ENV`, `CREDIT_CARD`, `UUID`, `BANK_ACCT`), **Import / Export Rules Profile (`.json`)**, and opt-in local persistence (`Save locally`).
- **On-device OCR, PDF redaction & mask styles** — Apple Vision Accurate OCR (English/Thai, 2x upscaling for screenshots `<= 1600 px`), `Placeholder` / `Solid black` / `Blur` / `Pixelate` styles, click-to-select with move and corner-resize handles, multi-image & multi-page `.pdf` queues (**Export All…**, **Copy All**, **Export PDF…**), and multi-file Drag & Drop onto the window or Dock icon.
- **Menu Bar Quick Mask** — mask **text or images** directly in your clipboard from the Menu Bar (`eye.slash.circle`) or a configurable **Global Hotkey** (`⌃⌥M`, `⌃⇧M`, `⌥⇧M`, `⌘⌥M`), with **Undo Last Quick Mask**.
- **Offline-first** — all redaction, OCR, `NLTagger`, and optional `Qwen2.5-0.5B` AI Assist inference stay 100% local with zero analytics or external data transmission. Network access is only used if you explicitly download the optional local AI model in Settings or check GitHub Releases for app updates (or manually via **GhostPaste → Check for Updates…**).

## Download

Grab the latest **Apple Silicon** (`macOS 14+`) ZIP from [Releases](https://github.com/NonBytes/GhostPaste/releases), unzip, and move `GhostPaste.app` to Applications (or install via the bundled Homebrew Cask at [`Casks/ghostpaste.rb`](Casks/ghostpaste.rb)).

> Prebuilt releases are ad-hoc signed (not notarized); approve once in **System Settings → Privacy & Security** if Gatekeeper prompts.

## Usage

### Text mode
1. Paste, drop, or **Open File** in the original field (supports wrapped secrets/URLs across newlines, synchronized line numbers, **Find** `⌘F`, and **Jump to Line** `⌘L`).
2. Review or filter detected cards (double-click any placeholder to rename inline, toggle `Auto Name` or `Detect names & orgs (on-device)`), select text to **Add to custom mask**, or click **AI Assist** (optional local `Qwen2.5-0.5B`) to catch missed values.
3. Copy masked text (`⇧⌘C` / **Copy for AI** or **Copy Original**), then **Clear data** when finished.

### Image & PDF mode
1. Paste (`⌘V`), drop onto the window or Dock icon, **Add Image**, or open (`⌘O`) one or more images or `.pdf` files.
2. Review or filter auto-detected boxes: click a mask (or its card/sub-card) to select, press `Delete` to remove, drag to move or resize via corner handles, left-drag empty space to draw a manual mask, right-drag or `Space`+drag to pan, scroll to zoom, toggle **Auto Name**, or click **AI Assist** (when enabled in Settings) to scan OCR text locally with `Qwen2.5-0.5B`.
3. Choose `Placeholder`, `Solid black`, `Blur`, or `Pixelate`, then **Copy for AI** (`⇧⌘C`), **Export PNG**, **Export All…**, **Copy All**, or **Export PDF…**.

### Unmask tab & Projects
1. Placeholders stay synchronized across **Text** and **Image** (and across pasted snippets until **Clear data** or **New Project**) so distinct values never collide.
2. Switch to **Unmask** at the top, paste the AI's reply, check for any orange unresolved `[PLACEHOLDER]` warnings, click any card in **Active mappings** (with search filter) to jump to it in **Restored output**, and **Copy restored** (`⇧⌘C`).
3. Use the **Project** menu in the header to **Save Project…** (`.ghostpaste` compressed file), switch via **Recent Projects**, or click **Add Clipboard to Project** in the Menu Bar while a project is open.

### Menu Bar Quick Mask
1. Copy text or an image (e.g. a screenshot) to your clipboard.
2. Press the **Global Hotkey** (default `⌃⌥M`) or click **Mask Clipboard** in the top-right Menu Bar icon (Quick Mask stays isolated from your active Project).
3. Use **Unmask Clipboard Reply** to restore placeholders in a clipboard reply, or **Undo Last Quick Mask** to restore the previous clipboard text or image.

> **Note:** Enabling **Detect names & orgs (on-device)** detects Thai hospitals and organizations (`โรงพยาบาล…`, `บริษัท…`, etc.) as well as Latin names/orgs. For personal Thai names or custom terms, add them via **Custom words** or **Regex Rules**, or use **Local AI Assist (`Qwen2.5-0.5B`)**—everything runs 100% locally on your Mac and never sends data outside.

## Adding Support for Your Language

GhostPaste ships with English + Thai OCR and Thai phone/ID patterns out of the box, and you can extend it for any language or region:

### Without editing code (in-app)
- Add local names, company names, or addresses via **Manage masking words** (or import a `.txt` word list).
- Add regional phone numbers, national IDs, or tax IDs via **Regex Rules** (ICU syntax) and share/back them up with **Actions → Export Rules Profile…** (`.json`).

### In code (fork or PR)
1. **Detection patterns ([`Sources/MaskData/Masker.swift`](Sources/MaskData/Masker.swift))** — Add or update `PHONE`, `ID`, or custom category patterns in `Masker.rules` (using ICU regex). Note that `NLTagger` name/org detection works best for Latin-script languages; non-Latin names are better covered with Custom words or Regex Rules.
2. **Image OCR languages ([`Sources/MaskData/ImageRedaction.swift`](Sources/MaskData/ImageRedaction.swift))** — In `OCRService.makeRequest()`, append your BCP-47 language code (for example `"ja-JP"`, `"ko-KR"`, `"zh-Hans"`, `"de-DE"`) if present in `request.supportedRecognitionLanguages()`. Keep `automaticallyDetectsLanguage = true` for mixed-script screenshots.
3. **UI translation** — UI labels in `Sources/MaskData/` are currently English strings; add a `Localizable.xcstrings` String Catalog if you want to localize menus and buttons.
4. **Tests ([`Tests/MaskDataTests/`](Tests/MaskDataTests/))** — Add test cases with synthetic phone/ID samples for your locale and run `swift test` to verify there are no false-positive regressions.

## Roadmap

Implemented in `v1.1.0`:

- **Detection & Format Support**
  - [x] Thai National ID checksum validation (13-digit checksum to reduce false positives on generic numeric IDs)
  - [x] Value-only secret masking for JSON, YAML, and SQL dumps (preserving field/column keys)
- **Text & Unmask UX**
  - [x] Find (`⌘F`) and Jump to Line (`⌘L`) in Text mode
  - [x] Unresolved placeholder warning in **Unmask** when an AI reply contains unknown or typoed `[PLACEHOLDER]` tokens
- **Image Mode UX**
  - [x] Quick **Auto Name** toggle pill in Image mode
  - [x] `Delete` / `Backspace` shortcut to remove selected mask boxes and `Space`+drag to pan
- **CI & Distribution**
  - [x] GitHub Actions workflow to run `swift test` on PRs and tags
  - [x] Homebrew Cask (`brew install --cask ghostpaste`)

## Build & Test

Requires Xcode (**Swift 6.0+**), macOS 14+, and `xcodegen` (only if regenerating `MaskData.xcodeproj`).

```sh
swift test                    # run unit tests (--disable-sandbox if needed)
zsh scripts/build-app.sh      # build ad-hoc signed dist/GhostPaste.app
open MaskData.xcodeproj       # or build & run in Xcode (⌘R / ⌘U)
```

### Building for Intel Macs (`x86_64`)

Prebuilt releases target Apple Silicon (`arm64`) only. To run GhostPaste on an Intel Mac (`macOS 14+`):

- **On an Intel Mac:** run `zsh scripts/build-app.sh` directly (builds natively for `x86_64`).
- **Using Xcode (`MaskData.xcodeproj`):** run `open MaskData.xcodeproj`, select **My Mac** (on Intel) or **Any Mac (Apple Silicon, Intel)** as the run destination (or set `ARCHS=x86_64` via `xcodebuild -project MaskData.xcodeproj -scheme GhostPaste -arch x86_64 build`).
- **Cross-compiling from Apple Silicon:**

```sh
zsh scripts/build-app.sh
swift build -c release --arch x86_64 --disable-sandbox
cp .build/x86_64-apple-macosx/release/MaskData dist/GhostPaste.app/Contents/MacOS/GhostPaste
codesign --force --deep --sign - dist/GhostPaste.app
```

See [CHANGELOG.md](CHANGELOG.md) for release notes and [SECURITY.md](SECURITY.md) for security review scope.
