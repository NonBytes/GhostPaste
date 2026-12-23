# GhostPaste

<img src="Assets/readme-preview.png" alt="GhostPaste Image mode" width="900">

<details>
<summary>Text mode preview</summary>

<img src="Assets/readme-text-preview.png" alt="GhostPaste Text mode" width="900">

</details>

Offline macOS SwiftUI app to mask customer data and secrets in text, screenshots, and PDFs before sharing with an AI agent.

## Features

- **Text, Image & Unmask tabs** — Side-by-side original and masked views with synchronized scroll, line numbers, **Find** (`⌘F`) & **Jump to Line** (`⌘L`), sidebar search filters, inline placeholder renaming (double-click + `Enter`), `Auto Name`, and **Unmask** (unresolved `[PLACEHOLDER]` warnings, click-card-to-reveal, `.json` mapping import/export).
- **Encrypted Projects (`.ghostpaste`)** — Save and reopen multi-day work as LZFSE-compressed files with optional **AES-GCM password encryption** (with hold-to-reveal eye toggle), double-click to open from Finder, **Recent Projects**, auto-save, and **Add Clipboard to Project** in the Menu Bar.
- **Built-in & multi-line detection** — Emails, Thai phones, 13-digit Thai IDs (checksum), IPv4/IPv6, URLs, bare domains, quote-preserving credentials (`.ini`/`.env`/JSON/YAML/SQL), JWTs, API keys, private-key blocks, wrapped multi-line secrets, and optional on-device name/org detection (`NLTagger` + Thai hospital/org patterns).
- **Local AI Assist (100% on-device, optional)** — Enable **Qwen2.5-0.5B** in **Settings** for an **AI Assist** button in both **Text** and **Image** (via OCR) to catch missed values and suggest clearer placeholder names.
  > **Privacy:** AI Assist runs **100% locally on your Mac**—no text, screenshots, or OCR data ever leave your device.
- **Custom rules & OCR/PDF redaction** — Word lists (`.txt`), ICU regex presets + JSON profiles, Apple Vision OCR (English/Thai), `Placeholder` / `Solid black` / `Blur` / `Pixelate` styles, manual drag/resize boxes, multi-image & multi-page `.pdf` export.
- **Menu Bar Quick Mask** — Mask clipboard text or images via Menu Bar (`eye.slash.circle`) or **Global Hotkey** (default `⌃⌥M`), with **Unmask Clipboard Reply** and **Undo Last Quick Mask**.
- **Offline-first** — Zero analytics or telemetry; network is only used if you download the optional local AI model or check GitHub Releases for updates.

## Download

Grab the latest **Apple Silicon** (`macOS 14+`) ZIP from [Releases](https://github.com/NonBytes/GhostPaste/releases), or install via Homebrew:

```sh
brew install --cask https://raw.githubusercontent.com/NonBytes/GhostPaste/main/Casks/ghostpaste.rb
```

> Prebuilt releases are ad-hoc signed; approve once in **System Settings → Privacy & Security** if Gatekeeper prompts.

## Quick Usage

- **Text:** Paste, drop, or **Open File** → review/filter cards (double-click to rename, `⌘F` Find, `⌘L` Jump to Line) → **Copy for AI** (`⇧⌘C`) or **Copy Original**.
- **Image / PDF:** Paste (`⌘V`), drop, or open (`⌘O`) → click boxes to edit/delete, left-drag to add manual masks, right-drag or `Space`+drag to pan, scroll to zoom → **Copy for AI**, **Export PNG**, or **Export PDF…**.
- **Unmask & Projects:** Paste the AI reply in **Unmask**, click any mapping card to highlight it in **Restored output**, and **Copy restored** (`⇧⌘C`). Use the **Project** menu to save `.ghostpaste` files (with optional password).
- **Quick Mask:** Copy text/image → press `⌃⌥M` → paste masked content → use **Unmask Clipboard Reply** (`⌃⌥U`) or **Undo Last Quick Mask** from the Menu Bar. Press `⌃⌥⇧G` anytime to bring GhostPaste back up from the background.

## Extending Languages

- **In-app:** Add names/terms in **Manage masking words** (`.txt`) or **Regex Rules** (ICU syntax, exportable as `.json`).
- **In code:** Update `Masker.rules` in [`Sources/MaskData/Masker.swift`](Sources/MaskData/Masker.swift), append BCP-47 OCR languages in `OCRService.makeRequest()` ([`Sources/MaskData/ImageRedaction.swift`](Sources/MaskData/ImageRedaction.swift)), and add tests in [`Tests/MaskDataTests/`](Tests/MaskDataTests/).

## Build & Test

Requires Xcode (**Swift 6.0+**), macOS 14+, and `xcodegen` (if regenerating `MaskData.xcodeproj`).

```sh
swift test                                # run unit tests (--disable-sandbox if needed)
zsh scripts/build-app.sh                  # build ad-hoc signed dist/GhostPaste.app
zsh scripts/build-app.sh --install        # build, install to /Applications, and launch
open MaskData.xcodeproj                   # or build & run in Xcode (⌘R / ⌘U)
```

For Intel Macs (`x86_64`), build natively on an Intel Mac with `zsh scripts/build-app.sh`, or cross-compile from Apple Silicon with `swift build -c release --arch x86_64 --disable-sandbox`.

See [CHANGELOG.md](CHANGELOG.md) for release notes and [SECURITY.md](SECURITY.md) for security review scope.
