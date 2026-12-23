# Changelog

## 1.1.6 — 2026-12-23

- Add configurable global **Show Window Hotkey** (`ShowWindowHotkey`, default `⌃⌥⇧G`, options `Off`, `⌃⌥⇧G`, `⌃⌥G`, `⌃⇧G`, `⌥⇧G`, `⌘⌥G`) in **Settings → Menu Bar & Quick Mask** to bring GhostPaste back to the foreground when running in the background or minimized.
- Unify main window restoration in `RedactLensAppDelegate.showMainWindow()` (restores Dock activation policy, unhides, deminiaturizes, brings forward, or reopens the window) and show the active shortcut on the Menu Bar **Show GhostPaste** item.

## 1.1.5 — 2026-12-23

- Add optional bracketless placeholder mode (`Wrap placeholders with [ ]` toggle in **Settings → Detection & Rules**) across Text, Image, Unmask, and Quick Mask.
- Fix Xcode 26 / Swift 6 build compatibility for CI and CodeQL, prevent the modal quit prompt from blocking headless unit tests, make `TextMaskSessionTests` deterministic, and run GitHub Actions CI/Release workflows on `macos-latest` with explicit timeouts.

## 1.1.4 — 2026-12-18

- Fit the main window to the screen `visibleFrame` on launch.
- Show actionable error alerts when opening text or project files fails, and guide users when a `.ghostpaste` project file is opened via the Text **Open File** dialog.
- Add tag-triggered GitHub Release workflow and refresh README screenshots.

## 1.1.3 — 2026-12-18

- Switch to a single `Window` scene and fix Finder double-click / file-open handling.
- Add a custom `.ghostpaste` document icon (`GhostPasteDoc.icns`).

## 1.1.2 — 2026-12-18

- Use PBKDF2-HMAC-SHA256 for encrypted `.ghostpaste` project key derivation.
- Add an optional password field with a hold-to-reveal eye toggle directly inside project save and password dialogs.
- Register the `.ghostpaste` document type in `Info.plist` and skip `SMAppService` Login Item registration during unit tests.

## 1.1.1 — 2026-12-18

- Rebuild custom-regex masking output in one pass per rule instead of repeatedly copying the string for each match, while preserving placeholder numbering, Unicode text, exclusions, and rule priority.
- Reuse indexed placeholder mappings across Text masking and Image label allocation, preserving custom names and avoiding reserved-label collisions.
- Add five regression tests and a repeatable synthetic benchmark. On 5,000 email values, median masking time improved from 417.75 to 14.56 ms for custom regex and from 84.70 to 23.41 ms with reserved mappings (optimized Swift build, one warmup and five timed samples). These measurements exclude OCR and UI rendering.

## 0.8.0 — 2026-12-18

- Add **Unmask** top workspace tab (`UnmaskReplyView`) with side-by-side AI reply input and restored output, plus an alphabetically sorted **Active mappings** sidebar showing combined Text/Image placeholders, source badges, live `Matched` highlights, and **Import… / Export…** (`.json`).
- Synchronize and accumulate placeholder numbering across **Text** and **Image** modes (`Masker.nextPlaceholder`, `RedactionBox.resolvedLabel`, `ImageSession.syncReservedPlaceholders`, `MaskingNSTextView` paste commit) so distinct values never collide until **Clear data** or **New Project**.
- Add **Projects** (`.ghostpaste` LZFSE-compressed files) with user-chosen save paths, **Save / Save As / Open / Rename / Delete**, **Recent Projects** switcher in the header, and **Add Clipboard to Project** in the Menu Bar when a project is open.
- Isolate **Menu Bar Quick Mask** mappings (`Mask Clipboard` / `Unmask Clipboard Reply`) from active Project mappings, and add a 3-choice prompt (**Run in Background** / **Close App** / **Cancel**) when closing the window or pressing `⌘Q`.

## 0.7.0 — 2026-12-17

- Rebrand the app and repository from RedactLens to **GhostPaste** (`NonBytes/GhostPaste`) with a stealth indigo theme (`#574AF0` → `#1C174F`).
- Design a new fierce hooded phantom app icon (`Assets/GhostPaste.png`) and update README preview screenshots.
- Point in-app **UpdateChecker**, About dialog credits, and download links to `NonBytes/GhostPaste`.

## 0.6.1 — 2026-12-17

- Add a dedicated **Settings** window (`⌘,` / gear icon / Menu Bar → **Settings…**) with grouped sections for **Menu Bar & Quick Mask**, **Detection & Rules**, and **Export Defaults**.
- Add **Launch at Login** (`SMAppService`) and **Hide Dock icon when window is closed** so the Dock icon and menu bar remain visible while working and hide to the Menu Bar when windows are closed.
- Make `⌘Q` hide open windows into the Menu Bar (use Menu Bar → **Quit RedactLens** to exit).
- Add a floating non-activating **Quick Mask HUD** (`QuickMaskHUD`) after Quick Mask / Undo actions (toggleable in Settings).
- Add **PDF resolution** (`Original 100%`, `Balanced 75%`, `Compact 50%`) to **Export PDF…** and configurable **Filename suffix** to **Export All…**.

## 0.6.0 — 2026-12-17

- Add configurable **Global Hotkey** (`Off`, `⌃⌥M`, `⌃⇧M`, `⌥⇧M`, `⌘⌥M`) and **Undo Last Quick Mask** in the Menu Bar item, supporting both **Text** and **Image** (PNG/TIFF OCR + redaction) clipboard contents.
- Add **PDF Redaction**: open `.pdf` documents to render and redact pages sequentially in the queue, and export redacted pages back as a multi-page `.pdf` via **Export PDF…**.
- Add **Import / Export Rules Profile (`.json`)** under **Actions** to back up and share Custom Words and Regex Rules in a single file.
- Support **multi-file Drag & Drop** onto the Dock icon (including cold launch) and anywhere on the app window for images and PDFs.

## 0.5.7 — 2026-12-17

- Detect wrapped secrets and URLs across adjacent lines in Image mode (`OCRLine.areAdjacent`, `detectedBoxes`) with per-line redaction boxes so surrounding non-sensitive text stays unmasked, and across newlines in Text mode / Mask Clipboard (`Masker.extendedWrappedRange`).
- Unify placeholder colors across canvas, exported PNG, sidebar cards, and **Redaction areas** table (`RedactionBox.colorIndices(for:)`).
- Group repeated/wrapped image areas sharing the same placeholder into one parent card with per-area sub-cards, full-card click-to-select, selection icons (`circle` / `checkmark.circle.fill`), delete buttons for every card and sub-card, and full-pill capsule hit areas across both Text and Image sidebars.

## 0.5.6 — 2026-12-17

- Drag selected mask areas directly on the image canvas to move them, with improved real-time drag accuracy and text-mode undo/redo support.

## 0.5.5 — 2026-12-17

- Click a mask directly on the image canvas to select it, with four draggable corner handles to resize it in place (OCR-detected and manually drawn areas alike).
- Match the Image mask-style picker, Mask/Unmask all buttons, and word/regex editor dialogs to the app's standard button styling; keep the Text and Image sidebars the same width so headers stop wrapping.

## 0.5.4 — 2026-12-16

- Add one-click **Add preset** menu in **Regex Rules** (`CONFIG_ENV`, `CREDIT_CARD`, `UUID`, `BANK_ACCT`), plus full-row selection and **Delete selected** / `Delete` key support.
- Add **Search / Filter** bars (`SearchField`) to **Manage masking words**, **Detected values**, and **Redaction areas** tables.
- Add **Copy All** button for multi-image queues to copy all redacted PNG files to the clipboard in one step.
- Add **RedactLens** macOS menu bar item (`MenuBarExtra`) with **Mask Clipboard** using the active masking rules.

## 0.5.3 — 2026-12-16

- Add bidirectional proportional scroll sync (`Sync scroll` toggle) between **Original text** and **Text for AI**.
- Fix an AppKit `NSSelectionArray` crash when clicking **Clear data** while text was selected or the cursor was inside the editor.

## 0.5.2 — 2026-12-16

- Check GitHub Releases for newer versions on launch (silently) and via **RedactLens → Check for Updates…**, with a dismissible update banner and centered dialog linking directly to the latest GitHub Release.

## 0.5.1 — 2026-12-16

- Add right-click **Add to custom mask** on selected text in both **Original text** and **Text for AI** (keeping color highlights intact).
- Replace system switches with themed capsule pill toggles (`ThemeToggleStyle`), including compact eye pills in table `Mask` / `Enabled` columns.
- Fix table sheet sizing and prevent `Detected values` / `Unmask all` header wrapping.

## 0.5.0 — 2026-12-16

- Add opt-in local persistence (`Save locally`) for custom words and regex rules in Application Support.
- Add opt-in on-device name and organization detection (`NLTagger`) for both Text and Image modes.
- Add `Blur` and `Pixelate` mask styles alongside `Placeholder` and `Solid black`.
- Support multi-image queues (`<` / `>`, `Export All…`) and canvas keyboard shortcuts (`Delete` to remove selected manual area, `Esc` to deselect).
- Add `⌘C` shortcut and review confirmation to `Copy for AI` in both Text and Image modes.
- Allow clicking anywhere on a row in `Detected values` and `Redaction areas` tables to select it, and right-clicking to copy original text.

## 0.4.4 — 2026-12-16

- Upscale low-resolution screenshots (`<= 1600 px` max side) 2x before Vision OCR to improve recognition on small or thin Thai text.
- Share placeholder numbering across duplicate detected values in Image mode (matching Text mode) across preview/export rendering, sidebar cards, and the areas table.
- Tighten auto-detected mask padding (`6%` horizontal, `8%` vertical of matched text height) so small-text redaction boxes fit cleanly without covering neighboring text.

## 0.4.3 — 2026-12-16

- Precompile built-in masking and OCR token regular expressions, replace custom literal regex compilation with direct string replacement, and remove intermediate array allocations when counting matches.
- Remove unused OCR language-flag plumbing and legacy review state across `ImageRedaction`, `OCRService`, and `ImageSession`.
- Keep the Image sidebar OCR status row uncluttered during image loading and PNG preparation.

## 0.4.2 — 2026-12-16

- Move image-file reading, decoding, PNG rendering/encoding and file writing off the UI thread.
- Show image loading and PNG preparation progress; discard pending results after image/mask changes or Clear.

## 0.4.1 — 2026-12-16

- Detect mixed Thai and English automatically to avoid missing Thai lines when English has priority.
- Mask sensitive words in screenshots while retaining surrounding text; fall back to full-line masks when word geometry is incomplete.
- Show dismissible Image copy/export confirmations and errors.
- Keep sidebar card margins and spacing consistent, with room for the scrollbar.
- Constrain the embedded image canvas during window resizing.
- Prepare Accurate OCR behind a startup screen and remove the Fast/Accurate selector.
- Preserve Image paste, undo and redo shortcuts, and simplify OCR status labels.
- Add regression coverage for stale OCR results, image changes, error feedback and word geometry.

## 0.4.0 — 2026-12-16

- Add icons to the Fit, Undo, Redo and Rescan buttons in Image mode.
- Add keyboard shortcuts for the main actions in both Text and Image mode: paste, manage masking words, regex rules, copy for AI, fit to window, undo/redo, export PNG and rescan.
- Add an Actions menu to the menu bar for all of the above, so they can be clicked from the menu bar instead of recalled as shortcuts; items enable and disable to match whichever mode (Text or Image) is active.

## 0.3.3 — 2026-12-16 (Pre-release)

- Show colored image placeholders by default.
- Render image previews directly as bitmaps, without PNG encoding and decoding during editing.
- Match OCR text against masking rules off the UI thread, serialize matching and reject stale results.

## 0.3.2 — 2026-12-15 (Pre-release)

- Restore a single large image canvas with Show original and move the mode selector into the app header.
- Match image placeholder colors to the corresponding redaction cards.
- Add a redaction-area table with per-row, selected-row and bulk masking controls.
- Prepare and retain the Accurate OCR request between images. Cold-start latency may still occur.
- Compute Text masking off the main thread, retain results and discard outdated calculations.
- Serialize image-preview rendering and reuse table color/index lookups to reduce repeated UI work.
- Intermittent freezes remain under evaluation with real workloads. Synthetic Text data with 200 values passed a GUI table open/close check.

## 0.3.1 — 2026-12-15 (Pre-release)

- Add opaque placeholder overlays using the same renderer for preview and PNG export.
- Add Undo/Redo for area edits and percentage controls for moving and resizing selected areas.
- Align Image mode and redaction-area cards with the Text interface.
- Add a resizable expanded image editor with shared masks, zoom and right-drag panning.
- Replace the review checkbox with a Yes/No confirmation before image copy or export.
- Cache previews and OCR results to reduce repeated work during editing.
- Show OCR elapsed time and add an optional Fast English mode alongside Accurate recognition.
- Keep whole-line OCR coverage by default for review. Accurate OCR latency remains under investigation.

## 0.3.0 — 2026-12-15

- Add local screenshot OCR with Apple Vision, automatic line masks and manual black rectangles.
- Review original and masked images with zoom, toggle individual areas and copy or save a flattened PNG.

## 0.2.5 — 2026-12-15

- Classify Thai mobile numbers with 06, 08 or 09 prefixes and their +66 equivalents as PHONE, including common space and hyphen formats.
- Include an Xcode project and shared RedactLens scheme for running and testing on macOS.

## 0.2.4 — 2026-12-15

- Add a "Mask selected / Unmask selected" button to the detected-values table for bulk-toggling just the selected rows.
- Fix the detected-values table's column sizing: it now reflows correctly when resized, and opens at a size that fits the window instead of overflowing it.

## 0.2.3 — 2026-12-15

- Widen secret detection: compound keys like FORM_PASSWORD or AUTO_LOGIN_PASSWORD are now recognized, and versioned encrypted blobs (`v2:...`) are detected regardless of key name.
- Add a table view for detected values, opened from the count badge, with per-row and bulk Mask/Unmask controls and row selection matching the masking-words manager.
- Fix the "Delete selected" button wrapping to two lines in the masking-words manager.

## 0.2.2 — 2026-12-14

- Remove the Thai interface language; the app is now English-only.
- Add an expandable editor for the masked output, with a themed font-size slider and syntax-style highlighting of masked values.
- Add a "Mask all / Unmask all" control to the detected-values panel.
- Restyle the per-value Mask switch to match the app's pill-button design.

## 0.2.1 — 2026-12-14

- Rename the app and repository to RedactLens.
- New lens-and-redaction logo for the app, Dock, and Finder.
- Update documentation, export filenames, and release packaging.
- Keep the existing bundle identifier to preserve language preferences.

## 0.2.0 — 2026-12-14

First public release; bumps the initial local prototype from 0.1.0.

- PromptShield branding and macOS app icon.
- Native SwiftUI interface with Thai / English language selection.
- Built-in personal-data and secret masking, including bare domains.
- Colored placeholders and comparison cards with per-value Mask switches.
- Custom word manager with import/export.
- Custom regex-rule manager with validation and sample testing.
- Local app packaging and automated engine tests.
