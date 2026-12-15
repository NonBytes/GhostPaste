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

@MainActor @Test func invalidImageShowsActionableError() {
    let session = ImageSession()
    session.load(Data("invalid image".utf8), custom: "", rules: [])
    #expect(session.notice?.isError == true)
    #expect(session.notice?.text.contains("40 MP") == true)
    #expect(session.image == nil)
}
