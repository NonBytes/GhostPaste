import Testing
import CoreGraphics
import Foundation
@testable import MaskData

@Test func rulesStoreRoundTripsAndClears() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("redactlens-rules-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let rules = [RegexRule(name: "REF", pattern: #"REF-\d+"#, isEnabled: true)]
    RulesStore.save(custom: "Alice\nBob", rules: rules, to: dir)
    let loaded = RulesStore.load(from: dir)
    #expect(loaded.custom == "Alice\nBob")
    #expect(loaded.rules.count == 1)
    #expect(loaded.rules[0].name == "REF")
    #expect(loaded.rules[0].pattern == #"REF-\d+"#)

    RulesStore.clear(in: dir)
    let afterClear = RulesStore.load(from: dir)
    #expect(afterClear.custom.isEmpty && afterClear.rules.isEmpty)
}

@Test func nlTaggerNameDetectionIsOptIn() {
    let sample = "Please contact John Smith from Microsoft tomorrow."
    let withoutNames = Masker.mask(sample, custom: "", automatic: true, detectNames: false)
    #expect(withoutNames.replacements.isEmpty)

    let withNames = Masker.mask(sample, custom: "", automatic: true, detectNames: true)
    #expect(withNames.text.contains("NAME_") || withNames.text.contains("ORG_"))
    #expect(!withNames.text.contains("John Smith"))
}

@Test func blurAndPixelateStylesRenderDistinctOpaqueImages() throws {
    let ctx = try #require(CGContext(data: nil, width: 120, height: 60, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    ctx.setFillColor(red: 0.9, green: 0.9, blue: 0.9, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: 120, height: 60))
    ctx.setFillColor(red: 0.1, green: 0.2, blue: 0.8, alpha: 1)
    ctx.fill(CGRect(x: 20, y: 15, width: 80, height: 30))
    let source = try #require(ctx.makeImage())
    let boxes = [RedactionBox(label: "EMAIL", rect: CGRect(x: 0.1, y: 0.2, width: 0.8, height: 0.6))]

    let blurPNG = try #require(ImageRedaction.png(source, boxes: boxes, style: .blur))
    let pixelPNG = try #require(ImageRedaction.png(source, boxes: boxes, style: .pixelate))
    let solidPNG = try #require(ImageRedaction.png(source, boxes: boxes, style: .solid))
    #expect(blurPNG != solidPNG)
    #expect(pixelPNG != solidPNG)
    #expect(blurPNG != pixelPNG)
    #expect(ImageRedaction.decode(blurPNG)?.width == 120)
    #expect(ImageRedaction.decode(pixelPNG)?.width == 120)
}

@MainActor @Test func imageSessionQueueNavigatesAndClears() async throws {
    let url1 = URL(fileURLWithPath: "/tmp/one.png")
    let url2 = URL(fileURLWithPath: "/tmp/two.png")
    let ctx = try #require(CGContext(data: nil, width: 80, height: 60, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    let img = try #require(ctx.makeImage())
    let session = ImageSession(recognize: { _ in [] }, decode: { _ in img })

    session.loadFiles([url1, url2], custom: "", rules: [])
    for _ in 0..<100 where session.loading { try await Task.sleep(for: .milliseconds(10)) }
    #expect(session.hasQueue && session.queueIndex == 0 && session.canGoNext && !session.canGoPrevious)

    session.nextImage(custom: "", rules: [], detectNames: false)
    for _ in 0..<100 where session.loading { try await Task.sleep(for: .milliseconds(10)) }
    #expect(session.queueIndex == 1 && session.canGoPrevious && !session.canGoNext)

    session.previousImage(custom: "", rules: [], detectNames: false)
    for _ in 0..<100 where session.loading { try await Task.sleep(for: .milliseconds(10)) }
    #expect(session.queueIndex == 0)

    session.clear()
    #expect(!session.hasQueue && session.queue.isEmpty && session.queueIndex == 0)
}

@MainActor @Test func updateCheckerDetectsNewerGitHubReleasesOnly() {
    #expect(UpdateChecker.isNewer("v0.5.2", than: "0.5.1"))
    #expect(UpdateChecker.isNewer("0.6.0", than: "0.5.1"))
    #expect(!UpdateChecker.isNewer("v0.5.1", than: "0.5.1"))
    #expect(!UpdateChecker.isNewer("v0.5.0", than: "0.5.1"))

    let newerJSON = Data(#"{"tag_name":"v0.6.0","html_url":"https://github.com/NonBytes/RedactLens/releases/tag/v0.6.0","draft":false,"prerelease":false}"#.utf8)
    let update = UpdateChecker.parseUpdate(from: newerJSON, currentVersion: "0.5.1")
    #expect(update?.version == "0.6.0")
    #expect(update?.url.absoluteString == "https://github.com/NonBytes/RedactLens/releases/tag/v0.6.0")

    let prereleaseJSON = Data(#"{"tag_name":"v0.6.0-rc1","html_url":"https://github.com/NonBytes/RedactLens/releases/tag/v0.6.0-rc1","draft":false,"prerelease":true}"#.utf8)
    #expect(UpdateChecker.parseUpdate(from: prereleaseJSON, currentVersion: "0.5.1") == nil)
}

@MainActor @Test func scrollSyncMapsProportionalOffsetsSafely() {
    #expect(ScrollSyncCoordinator.syncedY(sourceOffset: 0, sourceMax: 400, targetMax: 200) == 0)
    #expect(ScrollSyncCoordinator.syncedY(sourceOffset: 200, sourceMax: 400, targetMax: 200) == 100)
    #expect(ScrollSyncCoordinator.syncedY(sourceOffset: 400, sourceMax: 400, targetMax: 200) == 200)
    #expect(ScrollSyncCoordinator.syncedY(sourceOffset: 50, sourceMax: 0, targetMax: 200) == 0)
}

@Test func clampedTextSelectionsNeverReturnsEmptyArray() {
    let stale = [NSValue(range: NSRange(location: 25, length: 10))]
    let cleared = clampedTextSelections(stale, maxLength: 0)
    #expect(cleared.count == 1)
    #expect(cleared[0].rangeValue == NSRange(location: 0, length: 0))
}
