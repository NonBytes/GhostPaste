import AppKit
import XCTest
@testable import MaskData

final class NewFeaturesTests: XCTestCase {
    func testRegexPresetsAreValidAndHaveUniqueKinds() {
        let presets = RegexRule.presets
        XCTAssertFalse(presets.isEmpty)
        let kinds = Set(presets.map(\.kind))
        XCTAssertEqual(kinds.count, presets.count)
        for preset in presets {
            XCTAssertTrue(preset.isEnabled)
            XCTAssertNil(preset.validationError, "Preset \(preset.name) has invalid regex: \(preset.pattern)")
        }
    }

    func testRegexPresetsMaskExpectedPatterns() {
        let input = "DB_HOST=db.internal.local\nUUID=550e8400-e29b-41d4-a716-446655440000"
        let result = Masker.mask(input, custom: "", automatic: false, regexRules: RegexRule.presets)
        XCTAssertEqual(result.text, "[REGEX_CONFIG_ENV_1]\nUUID=[REGEX_UUID_1]")
    }

    @MainActor
    func testAppPreferencesMaskClipboardMasksAndUpdatesCount() {
        let pb = NSPasteboard.withUniqueName()
        defer { pb.releaseGlobally() }

        let prefs = AppPreferences()
        prefs.automatic = true
        prefs.custom = "Acme Corp"
        prefs.regexRules = []

        pb.clearContents()
        pb.setString("Contact alice@example.com at Acme Corp", forType: .string)

        let count = prefs.maskClipboard(pasteboard: pb)
        XCTAssertEqual(count, 2)
        XCTAssertEqual(prefs.lastQuickMaskCount, 2)
        let masked = pb.string(forType: .string)
        XCTAssertEqual(masked, "Contact [EMAIL_1] at [CUSTOM_1]")
    }

    @MainActor
    func testAppPreferencesMaskClipboardHandlesEmptyPasteboard() {
        let pb = NSPasteboard.withUniqueName()
        defer { pb.releaseGlobally() }

        let prefs = AppPreferences()
        pb.clearContents()

        let count = prefs.maskClipboard(pasteboard: pb)
        XCTAssertNil(count)
        XCTAssertNil(prefs.lastQuickMaskCount)
    }
}
