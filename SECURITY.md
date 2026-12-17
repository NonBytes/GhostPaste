# Security and pre-publication review

## Privacy & Security Model (GhostPaste v0.7.0)

- **Offline-first processing**: All text masking, Apple Vision OCR, image redaction, and PDF redaction execute locally in process memory with zero analytics, telemetry, or cloud uploads.
- **Network scope**: The only outbound network call is the GitHub Releases version check (`https://api.github.com/repos/NonBytes/GhostPaste/releases/latest`), triggered on launch and via **GhostPaste → Check for Updates…**.
- **Minimal OS permissions**: Global Hotkey (`RegisterEventHotKey`) registers only the configured shortcut without requiring Accessibility or Input Monitoring permissions. **Launch at Login** uses `SMAppService.mainApp`.
- **Opt-in local storage**: Custom masking words and regex rules stay in memory unless **Save locally** is enabled (stored atomically in `~/Library/Application Support/RedactLens/rules.json`). Exported PNG/PDF outputs strip source metadata.

## Review for v0.7.0 (2026-12-17)

- Ran `trufflehog 3.100.1` (`--no-verification --no-update`) across `Sources`, `Tests`, `scripts`, `Assets`, `README.md`, `CHANGELOG.md`, `SECURITY.md`, and `project.yml`: **0 verified secrets, 0 unverified secrets** (57 chunks, 379,630 bytes).
- Inspected the stripped release binary (`dist/GhostPaste.app/Contents/MacOS/GhostPaste`) with `strings`: no `/Users/` developer-home paths or personal identifiers found.
- All 73 unit tests (`swift test`: 13 XCTest + 60 Swift Testing) use synthetic fixtures, reserved `example.com` domains, and private-network IPs.
- Known limitations remain: the masking engine has known false positives/negatives, user-supplied regular expressions have no execution timeout, and the release bundle is ad-hoc signed (not notarized).

## Review for v0.2.0 (2026-12-14)

Reviewed the publishable Swift source, tests, scripts, documentation, and artwork for embedded credentials, customer identifiers, and developer-specific paths. Test fixtures use synthetic values, reserved example domains, and private-network IPs. No screenshots, clipboard captures, customer exports, build caches, or local configuration files are included in the source repository.

TruffleHog 3.100.1 filesystem scan was run with credential verification and update checks disabled. The scan completed with zero verified or unverified secret findings. Its process-cleanup helper reported a sandbox process-list permission error; the scan itself completed. Manual searches supplemented this automated scan. No live credential verification was performed.

Removed a compile-time absolute source-path fallback from the app's icon loader before release. Packaging strips debug metadata using the Apple toolchain. The final executable was checked for developer-home paths, the local Git email, and the customer domain seen during development, with no matches. Git commits use the maintainer's GitHub noreply address. Build directories, local app bundles, environment files, common private-key formats, and export directories are excluded by `.gitignore`.

This is a source/asset disclosure review, not a comprehensive security audit or a guarantee that all sensitive data can be detected. The masking engine has known false positives and false negatives. User-supplied regular expressions have no execution timeout. The release app is ad-hoc signed, not notarized. See README privacy limitations before using it with sensitive text.

## Reporting a Vulnerability

Do not post real customer data or active secrets in public issues. Describe a problem with synthetic, reproducible examples.
