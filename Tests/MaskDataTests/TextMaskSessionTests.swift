import Testing
import Foundation
@testable import MaskData

@Test @MainActor func textMaskingRunsOffMainAndPublishesOnlyNewestInput() async throws {
    let (firstStarted, firstStartedContinuation) = AsyncStream<Void>.makeStream()
    let releaseFirst = DispatchSemaphore(value: 0)
    let session = TextMaskSession { input in
        #expect(!Thread.isMainThread)
        if input.source == "first@example.com" {
            firstStartedContinuation.yield()
            firstStartedContinuation.finish()
            releaseFirst.wait()
        }
        return Masker.mask(input.source, custom: "", automatic: true)
    }
    let first = TextMaskInput(source: "first@example.com", custom: "", automatic: true, excluded: [], rules: [])
    let latest = TextMaskInput(source: "latest@example.com", custom: "", automatic: true, excluded: [], rules: [])
    session.update(first)
    for await _ in firstStarted { break }
    session.update(latest)
    #expect(session.processing && !session.isCurrent(first) && !session.isCurrent(latest))
    releaseFirst.signal()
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
    let (started, startedContinuation) = AsyncStream<Void>.makeStream()
    let release = DispatchSemaphore(value: 0)
    let session = TextMaskSession { input in
        if input.source == "demo@example.com" {
            startedContinuation.yield()
            startedContinuation.finish()
            release.wait()
        }
        return Masker.mask(input.source, custom: "")
    }
    let input = TextMaskInput(source: "demo@example.com", custom: "", automatic: true, excluded: [], rules: [])
    let empty = TextMaskInput(source: "", custom: "", automatic: true, excluded: [], rules: [])
    session.update(input)
    for await _ in started { break }
    session.update(empty)
    release.signal()
    for _ in 0..<300 {
        #expect(session.result.replacements.allSatisfy { $0.original != "demo@example.com" })
        if session.isCurrent(empty) { break }
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(session.isCurrent(empty))
    #expect(session.result.text.isEmpty && session.result.replacements.isEmpty)
}
