import AppKit
import PDFKit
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

    @MainActor
    func testAppPreferencesUndoLastQuickMaskRestoresClipboard() {
        let pb = NSPasteboard.withUniqueName()
        defer { pb.releaseGlobally() }

        let prefs = AppPreferences()
        prefs.automatic = true
        prefs.custom = ""
        prefs.regexRules = []

        let original = "Send to bob@example.com"
        pb.clearContents()
        pb.setString(original, forType: .string)

        XCTAssertEqual(prefs.maskClipboard(pasteboard: pb), 1)
        XCTAssertTrue(prefs.canUndoQuickMask)
        XCTAssertEqual(pb.string(forType: .string), "Send to [EMAIL_1]")

        XCTAssertTrue(prefs.undoLastQuickMask(pasteboard: pb))
        XCTAssertFalse(prefs.canUndoQuickMask)
        XCTAssertEqual(pb.string(forType: .string), original)
        XCTAssertNil(prefs.lastQuickMaskCount)
    }

    func testQuickMaskHotkeyOptionsHaveModifiersWhenEnabled() {
        XCTAssertEqual(QuickMaskHotkey.off.modifiers, 0)
        for option in QuickMaskHotkey.allCases where option != .off {
            XCTAssertNotEqual(option.modifiers, 0)
            XCTAssertFalse(option.title.isEmpty)
        }
    }

    func testRulesProfileExportImportAndMerge() throws {
        let rules = [
            RegexRule(name: "TOKEN", pattern: "tok_[a-z0-9]+", isEnabled: true)
        ]
        let data = try RulesStore.exportProfileData(custom: "Alpha\nBeta", rules: rules)
        let imported = try RulesStore.importProfile(from: data)
        XCTAssertEqual(imported.customWords, ["Alpha", "Beta"])
        XCTAssertEqual(imported.regexRules.count, 1)
        XCTAssertEqual(imported.regexRules.first?.name, "TOKEN")

        let merged = RulesStore.mergeRegexRules(
            existing: rules,
            imported: [
                RegexRule(name: "TOKEN", pattern: "tok_[a-z0-9]+", isEnabled: false),
                RegexRule(name: "KEY", pattern: "key_[0-9]+", isEnabled: true)
            ]
        )
        XCTAssertEqual(merged.count, 2)
        XCTAssertEqual(merged.map(\.name), ["TOKEN", "KEY"])
    }

    func testPDFRedactionRendersPagesAndExportsPDF() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("RedactLens-PDFTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let imageSize = NSSize(width: 200, height: 120)
        let pageImage = NSImage(size: imageSize)
        pageImage.lockFocus()
        NSColor.white.setFill()
        NSRect(origin: .zero, size: imageSize).fill()
        pageImage.unlockFocus()

        let doc = PDFDocument()
        for idx in 0..<2 {
            let page = try XCTUnwrap(PDFPage(image: pageImage))
            doc.insert(page, at: idx)
        }
        let sourcePDF = tempDir.appendingPathComponent("sample.pdf")
        XCTAssertTrue(doc.write(to: sourcePDF))

        let pagesDir = tempDir.appendingPathComponent("pages", isDirectory: true)
        try FileManager.default.createDirectory(at: pagesDir, withIntermediateDirectories: true)
        let rendered = PDFRedaction.renderPages(from: sourcePDF, into: pagesDir, scale: 1.0)
        XCTAssertEqual(rendered.count, 2)

        let pngDataList = try rendered.map { try Data(contentsOf: $0) }
        let exportedPDF = tempDir.appendingPathComponent("exported.pdf")
        XCTAssertTrue(PDFRedaction.exportPDF(from: pngDataList, to: exportedPDF))
        let reloaded = try XCTUnwrap(PDFDocument(url: exportedPDF))
        XCTAssertEqual(reloaded.pageCount, 2)

        let compactPDF = tempDir.appendingPathComponent("compact.pdf")
        XCTAssertTrue(PDFRedaction.exportPDF(from: pngDataList, scale: 0.5, to: compactPDF))
        let compactDoc = try XCTUnwrap(PDFDocument(url: compactPDF))
        XCTAssertEqual(compactDoc.pageCount, 2)
        let firstBounds = try XCTUnwrap(compactDoc.page(at: 0)?.bounds(for: .mediaBox))
        XCTAssertEqual(firstBounds.width, 100, accuracy: 1)
        XCTAssertEqual(firstBounds.height, 60, accuracy: 1)
    }

    @MainActor
    func testAppPreferencesEnablingLaunchAtLoginHidesDockIcon() {
        let prevLaunch = UserDefaults.standard.bool(forKey: "launchAtLogin")
        let prevHide = UserDefaults.standard.bool(forKey: "hideDockIcon")
        defer {
            UserDefaults.standard.set(prevLaunch, forKey: "launchAtLogin")
            UserDefaults.standard.set(prevHide, forKey: "hideDockIcon")
        }
        UserDefaults.standard.set(false, forKey: "launchAtLogin")
        UserDefaults.standard.set(false, forKey: "hideDockIcon")

        let prefs = AppPreferences()
        XCTAssertFalse(prefs.hideDockIcon)
        prefs.launchAtLogin = true
        XCTAssertTrue(prefs.hideDockIcon)
        prefs.launchAtLogin = false
    }

    @MainActor
    func testAppPreferencesMaskClipboardImageMasksAndUndoes() async throws {
        let size = NSSize(width: 600, height: 140)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.white.setFill()
        NSRect(origin: .zero, size: size).fill()
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 28, weight: .medium),
            .foregroundColor: NSColor.black
        ]
        NSString(string: "Email: alice@example.com").draw(at: NSPoint(x: 40, y: 50), withAttributes: attrs)
        image.unlockFocus()

        let tiff = try XCTUnwrap(image.tiffRepresentation)
        let rep = try XCTUnwrap(NSBitmapImageRep(data: tiff))
        let originalPNG = try XCTUnwrap(rep.representation(using: .png, properties: [:]))

        let pb = NSPasteboard.withUniqueName()
        defer { pb.releaseGlobally() }
        pb.clearContents()
        pb.setData(originalPNG, forType: .png)

        let prefs = AppPreferences()
        prefs.automatic = true
        prefs.custom = ""
        prefs.regexRules = []

        let count = await prefs.maskClipboardImage(data: originalPNG, type: .png, pasteboard: pb)
        XCTAssertEqual(count, 1)
        XCTAssertTrue(prefs.canUndoQuickMask)
        let maskedPNG = try XCTUnwrap(pb.data(forType: .png))
        XCTAssertNotEqual(maskedPNG, originalPNG)

        XCTAssertTrue(prefs.undoLastQuickMask(pasteboard: pb))
        XCTAssertFalse(prefs.canUndoQuickMask)
        XCTAssertEqual(pb.data(forType: .png), originalPNG)
    }

    func testPDFResolutionOptionsReturnExpectedScales() {
        XCTAssertEqual(PDFResolutionOption.original.scale, 1.0)
        XCTAssertEqual(PDFResolutionOption.balanced.scale, 0.75)
        XCTAssertEqual(PDFResolutionOption.compact.scale, 0.5)
        XCTAssertEqual(PDFResolutionOption.allCases.count, 3)
    }

    @MainActor
    func testAppPreferencesPersistSettingsOptions() {
        let prevHUD = UserDefaults.standard.object(forKey: "showQuickMaskHUD")
        let prevRes = UserDefaults.standard.object(forKey: "defaultPDFResolution")
        let prevSuffix = UserDefaults.standard.object(forKey: "defaultExportSuffix")
        let prevShowHotkey = UserDefaults.standard.object(forKey: "showWindowHotkey")
        defer {
            if let prevHUD { UserDefaults.standard.set(prevHUD, forKey: "showQuickMaskHUD") }
            else { UserDefaults.standard.removeObject(forKey: "showQuickMaskHUD") }
            if let prevRes { UserDefaults.standard.set(prevRes, forKey: "defaultPDFResolution") }
            else { UserDefaults.standard.removeObject(forKey: "defaultPDFResolution") }
            if let prevSuffix { UserDefaults.standard.set(prevSuffix, forKey: "defaultExportSuffix") }
            else { UserDefaults.standard.removeObject(forKey: "defaultExportSuffix") }
            if let prevShowHotkey { UserDefaults.standard.set(prevShowHotkey, forKey: "showWindowHotkey") }
            else { UserDefaults.standard.removeObject(forKey: "showWindowHotkey") }
            GlobalHotKeyManager.shared.unregister(id: 3)
        }

        let prefs = AppPreferences()
        prefs.showQuickMaskHUD = false
        prefs.defaultPDFResolution = .compact
        prefs.defaultExportSuffix = "_masked"
        prefs.showWindowHotkey = .cmdOptionG

        let reloaded = AppPreferences()
        XCTAssertFalse(reloaded.showQuickMaskHUD)
        XCTAssertEqual(reloaded.defaultPDFResolution, .compact)
        XCTAssertEqual(reloaded.defaultExportSuffix, "_masked")
        XCTAssertEqual(reloaded.showWindowHotkey, .cmdOptionG)
    }

    @MainActor
    func testAppDelegateCancelsTerminateUnlessAllowed() async {
        let prevAllow = RedactLensAppDelegate.allowQuit
        let prevHide = RedactLensAppDelegate.hideDockWhenClosed
        let prevPrompt = RedactLensAppDelegate.presentClosePrompt
        defer {
            RedactLensAppDelegate.allowQuit = prevAllow
            RedactLensAppDelegate.hideDockWhenClosed = prevHide
            RedactLensAppDelegate.presentClosePrompt = prevPrompt
        }

        var promptCount = 0
        RedactLensAppDelegate.presentClosePrompt = { promptCount += 1 }

        let delegate = RedactLensAppDelegate()
        RedactLensAppDelegate.hideDockWhenClosed = false
        RedactLensAppDelegate.allowQuit = false
        XCTAssertEqual(delegate.applicationShouldTerminate(NSApplication.shared), .terminateCancel)
        await Task.yield()
        XCTAssertEqual(promptCount, 1)

        RedactLensAppDelegate.allowQuit = true
        XCTAssertEqual(delegate.applicationShouldTerminate(NSApplication.shared), .terminateNow)
        await Task.yield()
        XCTAssertEqual(promptCount, 1)
    }

    func testUnmaskReplyRestoresPlaceholdersInSinglePassWithoutDoubleSubstitution() {
        let mappings = [
            UnmaskMapping(placeholder: "[EMAIL_1]", original: "alice+[EMAIL_2]@example.com"),
            UnmaskMapping(placeholder: "[EMAIL_2]", original: "bob@example.com"),
            UnmaskMapping(placeholder: "[SECRET_1]", original: "sk-live-999")
        ]
        let reply = "User [EMAIL_1] uses [SECRET_1]. Repeat: [SECRET_1]."
        let restored = Masker.unmaskReply(reply, using: mappings)
        XCTAssertEqual(restored.text, "User alice+[EMAIL_2]@example.com uses sk-live-999. Repeat: sk-live-999.")
        XCTAssertEqual(restored.restoredCount, 3)
        XCTAssertEqual(restored.restoredPlaceholders, ["[EMAIL_1]", "[SECRET_1]"])
    }

    func testUnmaskReplyHandlesLongestMatchAndEmptyMappings() {
        let mappings = [
            UnmaskMapping(placeholder: "[SECRET_1]", original: "first"),
            UnmaskMapping(placeholder: "[SECRET_10]", original: "tenth")
        ]
        let restored = Masker.unmaskReply("A=[SECRET_10] B=[SECRET_1]", using: mappings)
        XCTAssertEqual(restored.text, "A=tenth B=first")
        XCTAssertEqual(restored.restoredCount, 2)

        let empty = Masker.unmaskReply("Hello [SECRET_1]", using: [])
        XCTAssertEqual(empty.text, "Hello [SECRET_1]")
        XCTAssertEqual(empty.restoredCount, 0)
    }

    @MainActor
    func testAppPreferencesUnmaskClipboardReplyRestoresAndSupportsUndo() {
        let pb = NSPasteboard.withUniqueName()
        defer { pb.releaseGlobally() }

        let prefs = AppPreferences()
        pb.clearContents()
        pb.setString("Contact alice@example.com on https://admin.example.com/login", forType: .string)
        let maskedCount = prefs.maskClipboard(pasteboard: pb, showHUD: false)
        XCTAssertEqual(maskedCount, 2)
        XCTAssertEqual(prefs.lastUnmaskMappings.count, 2)

        let aiReply = "curl -u [EMAIL_1] [URL_1]"
        pb.clearContents()
        pb.setString(aiReply, forType: .string)

        let restoredCount = prefs.unmaskClipboardReply(pasteboard: pb, showHUD: false)
        XCTAssertEqual(restoredCount, 2)
        XCTAssertEqual(pb.string(forType: .string), "curl -u alice@example.com https://admin.example.com/login")

        XCTAssertTrue(prefs.undoLastQuickMask(pasteboard: pb))
        XCTAssertEqual(pb.string(forType: .string), aiReply)
    }

    func testMaskerSynchronizesPlaceholdersWithReservedMappings() {
        let reserved = [
            "[EMAIL_1]": "alice@example.com"
        ]
        let result = Masker.mask(
            "Same: alice@example.com New: bob@example.com",
            custom: "",
            reservedPlaceholders: reserved
        )
        XCTAssertEqual(result.text, "Same: [EMAIL_1] New: [EMAIL_2]")
    }

    func testRedactionBoxSynchronizedLabelsAvoidsCollisionsAndReusesMatches() {
        let boxes = [
            RedactionBox(label: "EMAIL", rect: .zero, originalText: "bob@example.com"),
            RedactionBox(label: "EMAIL", rect: .zero, originalText: "alice@example.com"),
            RedactionBox(label: "Manual", rect: .zero, originalText: "")
        ]
        let synced = RedactionBox.synchronizedLabels(
            for: boxes,
            reservedPlaceholders: ["[EMAIL_1]": "alice@example.com"]
        )
        XCTAssertEqual(synced[0].resolvedLabel, "[EMAIL_2]")
        XCTAssertEqual(synced[1].resolvedLabel, "[EMAIL_1]")
        XCTAssertEqual(synced[2].resolvedLabel, "[Manual_1]")
    }

    func testUnmaskProfileExportAndImportRoundTripsAndDeduplicates() throws {
        let mappings = [
            UnmaskMapping(placeholder: "[IP_1]", original: "10.0.0.1", source: "Text"),
            UnmaskMapping(placeholder: "[SECRET_1]", original: "sk-123", source: "Image")
        ]
        let data = try RulesStore.exportUnmaskData(mappings: mappings)
        let imported = try RulesStore.importUnmaskMappings(from: data)
        XCTAssertEqual(imported, mappings)

        let rawJSON = """
        {
          "version": 1,
          "mappings": [
            { "placeholder": "[EMAIL_1]", "original": "a@example.com" },
            { "placeholder": "[EMAIL_1]", "original": "dup@example.com" },
            { "placeholder": "", "original": "ignored" }
          ]
        }
        """.data(using: .utf8)!
        let cleaned = try RulesStore.importUnmaskMappings(from: rawJSON)
        XCTAssertEqual(cleaned, [UnmaskMapping(placeholder: "[EMAIL_1]", original: "a@example.com", source: "Imported")])
    }

    func testProjectStoreSaveListLoadAndDeleteRoundTrips() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("GhostPaste-ProjectTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("Ticket4821.ghostpaste")
        let suiteName = "GhostPaste-ProjectTest-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let sampleBox = SavedRedactionBox(box: RedactionBox(
            label: "IP",
            rect: CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.1),
            enabled: true,
            originalText: "10.0.0.1",
            resolvedLabel: "[IP_1]"
        ))
        let project = GhostPasteProject(
            name: "Ticket 4821",
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            textSource: "Contact alice@example.com",
            excludedIDs: ["EMAIL:alice@example.com"],
            customWords: "InternalCodename",
            regexRules: [RegexRule(name: "UUID", pattern: #"[0-9a-f]{8}"#)],
            unmaskMappings: [UnmaskMapping(placeholder: "[IP_1]", original: "10.0.0.1", source: "Image")],
            imagePNGData: Data([0x89, 0x50, 0x4E, 0x47]),
            imageBoxes: [sampleBox],
            maskStyleRaw: MaskStyle.solid.rawValue
        )

        try ProjectStore.save(project, to: fileURL)
        let recents = ProjectStore.recordRecent(project, url: fileURL, defaults: defaults)
        XCTAssertEqual(recents.count, 1)
        XCTAssertEqual(recents[0].id, project.id)
        XCTAssertEqual(recents[0].name, "Ticket 4821")
        XCTAssertEqual(recents[0].url, fileURL)

        let loaded = try ProjectStore.load(from: fileURL)
        XCTAssertEqual(loaded, project)

        let exported = try ProjectStore.exportData(project)
        XCTAssertTrue(exported.starts(with: Data("GPZ1".utf8)))
        let imported = try ProjectStore.importProject(from: exported)
        XCTAssertEqual(imported, project)

        let remaining = ProjectStore.removeRecent(url: fileURL, defaults: defaults)
        XCTAssertTrue(remaining.isEmpty)
    }

    @MainActor
    func testImageSessionRestoreRestoresImageBoxesAndStyle() throws {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 80, pixelsHigh: 40,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )!
        let cgImage = try XCTUnwrap(rep.cgImage)
        let png = try XCTUnwrap(ProjectStore.pngData(from: cgImage))

        let session = ImageSession()
        let box = RedactionBox(label: "IP", rect: CGRect(x: 0.1, y: 0.1, width: 0.4, height: 0.3), originalText: "10.0.0.1", resolvedLabel: "[IP_3]")
        session.restore(imageData: png, boxes: [box], style: .blur)

        XCTAssertNotNil(session.image)
        XCTAssertEqual(session.maskStyle, .blur)
        XCTAssertEqual(session.boxes.count, 1)
        XCTAssertEqual(session.boxes[0].resolvedLabel, "[IP_3]")
    }
}
