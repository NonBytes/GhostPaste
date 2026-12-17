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

## Reporting a Vulnerability

Do not post real customer data or active secrets in public issues. Describe a problem with synthetic, reproducible examples.
