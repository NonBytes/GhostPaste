# Security and pre-publication review

## Review for v0.2.0 (2026-12-14)

Reviewed the publishable Swift source, tests, scripts, documentation, and artwork for embedded credentials, customer identifiers, and developer-specific paths. Test fixtures use synthetic values, reserved example domains, and private-network IPs. No screenshots, clipboard captures, customer exports, build caches, or local configuration files are included in the source repository.

TruffleHog 3.100.1 filesystem scan was run with credential verification and update checks disabled. The scan completed with zero verified or unverified secret findings. Its process-cleanup helper reported a sandbox process-list permission error; the scan itself completed. Manual searches supplemented this automated scan. No live credential verification was performed.

Removed a compile-time absolute source-path fallback from the app's icon loader before release. Packaging strips debug metadata using the Apple toolchain. The final executable was checked for developer-home paths, the local Git email, and the customer domain seen during development, with no matches. Git commits use the maintainer's GitHub noreply address. Build directories, local app bundles, environment files, common private-key formats, and export directories are excluded by `.gitignore`.

This is a source/asset disclosure review, not a comprehensive security audit or a guarantee that all sensitive data can be detected. The masking engine has known false positives and false negatives. User-supplied regular expressions have no execution timeout. The release app is ad-hoc signed, not notarized. See README privacy limitations before using it with sensitive text.

Do not post real customer data or active secrets in public issues. Describe a problem with synthetic, reproducible examples.
