import Foundation
import CoreGraphics
import CoreText
import Vision

// Serialize Accurate requests and retain the initialized Vision request between images.
actor OCRService {
    static let shared = OCRService()
    private var accurateRequest: VNRecognizeTextRequest?
    private var thai = false

    private func request() throws -> VNRecognizeTextRequest {
        if let accurateRequest { return accurateRequest }
        let (request, supportsThai) = try ImageRedaction.makeRequest(mode: .accurate)
        accurateRequest = request
        thai = supportsThai
        return request
    }

    func prepare() {
        guard accurateRequest == nil else { return }
        guard let context = CGContext(data: nil, width: 420, height: 90, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 420, height: 90))
        context.textPosition = CGPoint(x: 12, y: 30)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, 28, nil),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1)]
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: "RedactLens 1234567890", attributes: attrs)), context)
        guard let image = context.makeImage() else { return }
        do {
            let request = try request()
            _ = try ImageRedaction.perform(image, request: request, thai: thai)
        } catch {
            accurateRequest = nil
        }
    }

    private func accurate(_ image: CGImage) throws -> ([OCRLine], Bool) {
        let request = try request()
        do { return try ImageRedaction.perform(image, request: request, thai: thai) }
        catch {
            accurateRequest = nil
            throw error
        }
    }

    nonisolated func recognize(_ image: CGImage, mode: OCRMode) async throws -> ([OCRLine], Bool) {
        if mode == .accurate { return try await accurate(image) }
        return try await Task.detached(priority: .userInitiated) {
            try ImageRedaction.recognize(image, mode: mode)
        }.value
    }
}
