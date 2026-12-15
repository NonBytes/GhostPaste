import Testing
import Foundation
@testable import MaskData

@Test @MainActor func textMaskingRunsOffMainAndPublishesOnlyNewestInput() async throws {
    let session = TextMaskSession { input in
        #expect(!Thread.isMainThread)
        Thread.sleep(forTimeInterval: 0.03)
        return Masker.mask(input.source, custom: "", automatic: true)
    }
    let first = TextMaskInput(source: "first@example.com", custom: "", automatic: true, excluded: [], rules: [])
    let latest = TextMaskInput(source: "latest@example.com", custom: "", automatic: true, excluded: [], rules: [])
    session.update(first)
    try await Task.sleep(for: .milliseconds(10))
    session.update(latest)
    #expect(session.processing && !session.isCurrent(first) && !session.isCurrent(latest))
    for _ in 0..<300 {
        #expect(session.result.replacements.allSatisfy { $0.original != "first@example.com" })
        if !session.processing { break }
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(session.isCurrent(latest))
    #expect(session.result.replacements.first?.original == "latest@example.com")
    #expect(session.result.text == "[EMAIL_1]")
}

@Test @MainActor func textMaskingClearRejectsPendingOutput() async throws {
    let session = TextMaskSession { input in
        Thread.sleep(forTimeInterval: 0.02)
        return Masker.mask(input.source, custom: "")
    }
    let input = TextMaskInput(source: "demo@example.com", custom: "", automatic: true, excluded: [], rules: [])
    let empty = TextMaskInput(source: "", custom: "", automatic: true, excluded: [], rules: [])
    session.update(input)
    session.update(empty)
    for _ in 0..<300 {
        if session.isCurrent(empty) { break }
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(session.isCurrent(empty))
    #expect(session.result.text.isEmpty && session.result.replacements.isEmpty)
}
