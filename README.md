# RedactLens

<img src="Assets/RedactLens.png" alt="RedactLens icon" width="128" height="128">

Offline macOS SwiftUI app to mask customer data and secrets in text and screenshots before pasting into an AI agent.

## Features

- **Text & Image modes** — side-by-side original and masked preview, color-matched cards, and per-value/per-area Mask toggles.
- **Built-in detection** — emails, Thai phone numbers, ID/long numbers, IPv4/IPv6, URLs, bare domains, credentials, JWTs, API keys, private-key blocks, and optional on-device name/organization detection (`NLTagger`).
- **Custom words & regex** — case-sensitive exact-match lists (`.txt`/`.text` import/export) and ICU regex rules with sample testing, plus optional local persistence (`Save locally`).
- **On-device OCR & mask styles** — Apple Vision Accurate OCR with automatic English/Thai detection, 2x upscaling for small screenshots (`<= 1600 px`), `Placeholder` / `Solid black` / `Blur` / `Pixelate` styles, shared placeholder numbering, multi-image queue (`Export All…`), canvas shortcuts (`Delete`/`Esc`), and metadata-free PNG copy/export.
- **Offline-first** — all redaction stays in process memory with zero analytics; the app only checks GitHub Releases for newer versions (or manually via **RedactLens → Check for Updates…**).

## Download

Grab the latest **Apple Silicon** (`macOS 14+`) ZIP from [Releases](https://github.com/NonBytes/RedactLens/releases), unzip, and move `RedactLens.app` to Applications.

> Prebuilt releases are ad-hoc signed (not notarized); approve once in **System Settings → Privacy & Security** if Gatekeeper prompts.

## Usage

### Text mode
1. Paste or type text in the original field.
2. Review detected cards (repeated values share a placeholder per category) and toggle off any value you want to keep, or select any text and right-click **Add to custom mask**.
3. Copy masked text (`⌘C` or **Copy for AI**) for your AI agent, then **Clear** when finished.

### Image mode
1. Paste (`⌘V`), drop, or open (`⌘O`) one or more images (up to 40 MP / 16,384 px per side).
2. Review auto-detected boxes; left-drag to add manual masks, right-drag to pan, scroll to zoom, press `Delete` on a selected manual area to remove it, or click the area-count badge for the bulk table (right-click any row to copy original text).
3. Choose `Placeholder`, `Solid black`, `Blur`, or `Pixelate`, then **Copy for AI** (`⌘C`), **Export PNG**, or **Export All…**.

> **Note:** Thai names/places and text split across lines are not auto-detected—add them via **Custom words** or **Regex Rules**, and always review before sharing.

## Build & Test

Requires Xcode (**Swift 6.0+**), macOS 14+, and `xcodegen` (only if regenerating `MaskData.xcodeproj`).

```sh
swift test                    # run unit tests (--disable-sandbox if needed)
open MaskData.xcodeproj       # or build & run in Xcode (⌘R / ⌘U)
```

To package a release build:

```sh
xcodebuild -project MaskData.xcodeproj -scheme RedactLens \
  -configuration Release -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath .build/xc DEBUG_INFORMATION_FORMAT=dwarf build
```

See [CHANGELOG.md](CHANGELOG.md) for release notes and [SECURITY.md](SECURITY.md) for security review scope.
