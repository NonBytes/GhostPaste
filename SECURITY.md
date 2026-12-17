# Security Policy

## Supported Versions

| Version | Supported |
| ------- | ------------------ |
| `0.7.x` | :white_check_mark: |
| `< 0.7.0` | :x: |

## Privacy & Security Architecture

- **100% Local Processing**: Text masking, Apple Vision OCR, image redaction, and PDF redaction run entirely in local process memory. No text, images, PDFs, or analytics leave your Mac.
- **Minimal Network Scope**: The only outbound network request is the optional GitHub Releases check (`https://api.github.com/repos/NonBytes/GhostPaste/releases/latest`) on launch and via **GhostPaste → Check for Updates…**.
- **Minimal macOS Permissions**:
  - **Global Hotkey** uses Carbon `RegisterEventHotKey`, requiring no Accessibility or Input Monitoring permissions.
  - **Launch at Login** uses `SMAppService.mainApp`.
- **Opt-In Local Storage**: Custom masking words and regex rules remain in memory unless **Save locally** is enabled (written atomically to `~/Library/Application Support/RedactLens/rules.json`).
- **Metadata Stripping**: Exported PNG images and redacted PDFs drop source image metadata before saving or copying.

## Known Limitations

- **Detection Accuracy**: Automated pattern matching and on-device OCR (`NLTagger` / Vision) can produce false positives or miss sensitive values. Always review masked output before sharing.
- **User-Supplied Regex**: Custom ICU regular expressions execute without a per-match timeout; avoid catastrophic backtracking patterns.
- **Code Signing**: Prebuilt GitHub Release binaries are ad-hoc signed (not Apple-notarized).

## Pre-Release Verification (`v0.7.0`)

Verified on `2026-12-17` prior to release:

- **Secret Scan**: `trufflehog 3.100.1` (`--no-verification --no-update`) across `Sources`, `Tests`, `scripts`, `Assets`, `README.md`, `CHANGELOG.md`, `SECURITY.md`, and `project.yml` — **0 verified secrets, 0 unverified secrets** (57 chunks, 379,630 bytes).
- **Binary Hygiene**: `strings` inspection of the stripped release executable (`dist/GhostPaste.app/Contents/MacOS/GhostPaste`) confirmed zero `/Users/` developer-home paths or personal identifiers.
- **Test Fixtures**: All 73 unit tests (`swift test`: 13 XCTest + 60 Swift Testing) use synthetic tokens, `example.com` reserved domains, and private-network IPs.

## Reporting a Vulnerability

Please **do not** include real customer data, production credentials, or active secrets in public GitHub issues.

- Report security issues privately via **GitHub Security Advisories** (`Security → Advisories → Report a vulnerability`) on [NonBytes/GhostPaste](https://github.com/NonBytes/GhostPaste/security), or open an issue using synthetic, reproducible examples.
