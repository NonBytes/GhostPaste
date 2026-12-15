import Testing
import CoreGraphics
import Foundation
@testable import MaskData

private actor ControlledRecognition {
    private var requests: [Int: CheckedContinuation<([OCRLine], Bool), any Error>] = [:]

    func recognize(_ image: CGImage) async throws -> ([OCRLine], Bool) {
        try await withCheckedThrowingContinuation { requests[image.width] = $0 }
    }

    func pending(_ width: Int) -> Bool { requests[width] != nil }

    func finish(_ width: Int, email: String) {
        requests.removeValue(forKey: width)?.resume(returning: ([OCRLine(text: email,
            bounds: CGRect(x: 0.1, y: 0.3, width: 0.6, height: 0.2))], true))
    }

    func fail(_ width: Int) {
        requests.removeValue(forKey: width)?.resume(throwing: CocoaError(.fileReadCorruptFile))
    }
}

private func fixture(_ width: Int) -> Data {
    let context = CGContext(data: nil, width: width, height: 80, bitsPerComponent: 8,
        bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let image = context.makeImage()!
    // Render a small solid mask without invoking Vision or requiring a window.
    return ImageRedaction.png(image, boxes: [.init(label: "Manual", rect: CGRect(x: 0, y: 0, width: 0.01, height: 0.01))], placeholders: false)!
}

@MainActor private func eventually(_ condition: () async -> Bool) async -> Bool {
    for _ in 0..<300 {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return false
}

@MainActor @Test func clearingDuringOCRRejectsLateResults() async {
    let gate = ControlledRecognition()
    let session = ImageSession(recognize: { try await gate.recognize($0) })
    session.load(fixture(120), custom: "", rules: [])
    #expect(await eventually { await gate.pending(120) })
    session.clear()
    await gate.finish(120, email: "old@example.com")
    // Wait for the detached request's main-actor completion to be processed.
    try? await Task.sleep(for: .milliseconds(100))
    #expect(session.image == nil)
    #expect(session.renderedPreview == nil)
    #expect(session.boxes.isEmpty)
    #expect(!session.busy && !session.matching)
    #expect(session.ocrSeconds == nil)
    #expect(session.notice == nil)
}

@MainActor @Test func changingImagesRejectsPreviousOCRAndKeepsLatestMasks() async {
    let gate = ControlledRecognition()
    let session = ImageSession(recognize: { try await gate.recognize($0) })
    session.load(fixture(120), custom: "", rules: [])
    #expect(await eventually { await gate.pending(120) })
    session.load(fixture(160), custom: "", rules: [])
    #expect(await eventually { await gate.pending(160) })
    await gate.finish(160, email: "new@example.com")
    #expect(await eventually { !session.busy && !session.matching && session.boxes.count == 1 })
    await gate.finish(120, email: "old@example.com")
    try? await Task.sleep(for: .milliseconds(100))
    #expect(session.image?.width == 160)
    #expect(session.boxes.map(\.originalText) == ["new@example.com"])
    #expect(await eventually { session.renderedPreview?.width == 160 })
}

@MainActor @Test func OCRFailureShowsErrorAndClearDismissesIt() async {
    let gate = ControlledRecognition()
    let session = ImageSession(recognize: { try await gate.recognize($0) })
    session.load(fixture(120), custom: "", rules: [])
    #expect(await eventually { await gate.pending(120) })
    await gate.fail(120)
    #expect(await eventually { session.notice?.isError == true })
    #expect(session.notice?.text.contains("OCR failed") == true)
    #expect(!session.busy)
    session.clear()
    #expect(session.notice == nil)
}

@MainActor @Test func invalidImageShowsActionableError() async {
    let session = ImageSession()
    session.load(Data("invalid image".utf8), custom: "", rules: [])
    #expect(await eventually { !session.loading })
    #expect(session.notice?.isError == true)
    #expect(session.notice?.text.contains("40 MP") == true)
    #expect(session.image == nil)
}

private actor ControlledDecode {
    private var requests: [UInt8: CheckedContinuation<CGImage?, Never>] = [:]
    func decode(_ source: ImageInput) async -> CGImage? {
        guard case .data(let data) = source, let key = data?.first else { return nil }
        return await withCheckedContinuation { requests[key] = $0 }
    }
    func pending(_ key: UInt8) -> Bool { requests[key] != nil }
    func finish(_ key: UInt8, image: CGImage) { requests.removeValue(forKey: key)?.resume(returning: image) }
}

private actor ControlledEncoding {
    private var continuation: CheckedContinuation<Data?, Never>?
    var width: Int?
    var maskCount = 0
    func encode(_ image: CGImage, boxes: [RedactionBox]) async -> Data? {
        width = image.width
        maskCount = boxes.count
        return await withCheckedContinuation { continuation = $0 }
    }
    func pending() -> Bool { continuation != nil }
    func finish() { continuation?.resume(returning: Data([1, 2, 3])); continuation = nil }
}

@MainActor @Test func newestLoadWinsWhenDecodingCompletesOutOfOrder() async {
    let gate = ControlledDecode()
    let session = ImageSession(recognize: { _ in ([], true) }, decode: { await gate.decode($0) })
    session.load(Data([1]), custom: "", rules: [])
    #expect(await eventually { await gate.pending(1) })
    session.load(Data([2]), custom: "", rules: [])
    #expect(await eventually { await gate.pending(2) })
    await gate.finish(2, image: ImageRedaction.decode(fixture(160))!)
    #expect(await eventually { !session.loading && !session.busy && !session.matching })
    await gate.finish(1, image: ImageRedaction.decode(fixture(120))!)
    try? await Task.sleep(for: .milliseconds(50))
    #expect(session.image?.width == 160)
}

@MainActor @Test func clearCancelsPendingDecodeWithoutRestoringTheImage() async {
    let gate = ControlledDecode()
    let session = ImageSession(recognize: { _ in ([], true) }, decode: { await gate.decode($0) })
    session.load(Data([1]), custom: "", rules: [])
    #expect(await eventually { await gate.pending(1) })
    session.clear()
    await gate.finish(1, image: ImageRedaction.decode(fixture(120))!)
    try? await Task.sleep(for: .milliseconds(50))
    #expect(session.image == nil && session.renderedPreview == nil)
    #expect(!session.loading && !session.busy && session.notice == nil)
}

@MainActor @Test func editingMasksDuringEncodingDiscardsUnreviewedExport() async {
    let gate = ControlledEncoding()
    let session = ImageSession(encode: { image, boxes, _ in await gate.encode(image, boxes: boxes) })
    session.image = ImageRedaction.decode(fixture(120))!
    session.boxes = [.init(label: "Manual", rect: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2))]
    let export = Task { await session.prepareExport() }
    #expect(await eventually { await gate.pending() })
    #expect(session.exporting && !session.canExport)
    // The main actor remains available while encoding is deliberately suspended.
    session.zoom = 3
    session.boxes[0].rect.size.width = 0.4
    await gate.finish()
    #expect(await export.value == nil)
    #expect(!session.exporting && session.zoom == 3)
    #expect(session.notice?.text.contains("changed") == true)
}

@MainActor @Test func clearDuringEncodingDoesNotDeliverStalePNG() async {
    let gate = ControlledEncoding()
    let session = ImageSession(encode: { image, boxes, _ in await gate.encode(image, boxes: boxes) })
    session.image = ImageRedaction.decode(fixture(120))!
    session.boxes = [.init(label: "Manual", rect: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2))]
    let export = Task { await session.prepareExport() }
    #expect(await eventually { await gate.pending() })
    session.clear()
    await gate.finish()
    #expect(await export.value == nil)
    #expect(session.notice == nil && !session.exporting && session.image == nil)
}

@MainActor @Test func asyncExportProducesDecodablePNGWithOriginalDimensions() async {
    let session = ImageSession()
    session.image = ImageRedaction.decode(fixture(160))!
    session.boxes = [.init(label: "Manual", rect: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2))]
    let result = await session.prepareExport()
    #expect(result.flatMap(ImageRedaction.decode)?.width == 160)
    #expect(result.flatMap(ImageRedaction.decode)?.height == 80)
    #expect(!session.exporting)
}
