import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision
import CoreText

struct RedactionBox: Identifiable, Equatable {
    let id = UUID()
    let label: String
    // Unit coordinates, origin at top left, independent of zoom.
    var rect: CGRect
    var enabled = true
    var originalText: String = ""

    static func detected(_ line: String, bounds: CGRect, custom: String, rules: [RegexRule]) -> Self? {
        let result = Masker.mask(line, custom: custom, regexRules: rules)
        guard !result.replacements.isEmpty else { return nil }
        // Cover the full observation. OCR character offsets can be inaccurate.
        let pad = bounds.height * 0.16
        let rect = CGRect(x: bounds.minX, y: 1 - bounds.maxY, width: bounds.width, height: bounds.height)
            .insetBy(dx: -pad, dy: -pad).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        return Self(label: result.counts.keys.sorted().joined(separator: " · "), rect: rect, originalText: line)
    }
}

struct OCRLine: Sendable {
    let text: String
    let bounds: CGRect
}

enum OCRMode: String, CaseIterable, Sendable {
    case accurate = "Accurate"
    case fast = "Fast (English)"
}

enum ImageRedaction {
    static func decode(_ data: Data) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any],
              let w = props[kCGImagePropertyPixelWidth as String] as? Int,
              let h = props[kCGImagePropertyPixelHeight as String] as? Int,
              w > 0, h > 0, max(w,h) <= 16384, w*h <= 40_000_000 else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: max(w,h)]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }

    static func scan(_ image: CGImage, custom: String, rules: [RegexRule]) throws -> ([RedactionBox], Bool) {
        let (lines, thai) = try recognize(image)
        return (lines.compactMap { RedactionBox.detected($0.text, bounds: $0.bounds, custom: custom, rules: rules) }, thai)
    }

    static func recognize(_ image: CGImage, mode: OCRMode = .accurate) throws -> ([OCRLine], Bool) {
        let (request, thai) = try makeRequest(mode: mode)
        return try perform(image, request: request, thai: thai)
    }

    static func makeRequest(mode: OCRMode) throws -> (VNRecognizeTextRequest, Bool) {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = mode == .fast ? .fast : .accurate
        request.usesLanguageCorrection = false
        let languages = try request.supportedRecognitionLanguages()
        let thai = mode == .accurate ? languages.first { $0.hasPrefix("th-") } : nil
        request.recognitionLanguages = ["en-US"]
        if let thai { request.recognitionLanguages.append(thai) }
        return (request, thai != nil)
    }

    static func perform(_ image: CGImage, request: VNRecognizeTextRequest, thai: Bool) throws -> ([OCRLine], Bool) {
        try VNImageRequestHandler(cgImage: image).perform([request])
        let lines = (request.results ?? []).compactMap { observation -> OCRLine? in
            guard let line = observation.topCandidates(1).first?.string else { return nil }
            return OCRLine(text: line, bounds: observation.boundingBox)
        }
        return (lines, thai)
    }

    static func render(_ image: CGImage, boxes: [RedactionBox], placeholders: Bool = false) -> CGImage? {
        let w = image.width, h = image.height
        guard boxes.contains(where: { $0.enabled }),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let frame = CGRect(x: 0, y: 0, width: w, height: h)
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(frame)
        ctx.draw(image, in: frame)
        ctx.setShouldAntialias(false)
        ctx.setFillColor(gray: 0, alpha: 1)
        for (index, box) in boxes.enumerated() where box.enabled {
            ctx.setFillColor(placeholders ? MaskColors.cgColor(at: index) : CGColor(gray: 0, alpha: 1))
            let r = box.rect
            ctx.fill(CGRect(x: r.minX * frame.width, y: (1 - r.maxY) * frame.height,
                            width: r.width * frame.width, height: r.height * frame.height).integral)
        }
        if placeholders {
            ctx.setShouldAntialias(true)
            for (index, box) in boxes.enumerated() where box.enabled {
                let r = box.rect
                let region = CGRect(x: r.minX * frame.width, y: (1-r.maxY) * frame.height,
                                    width: r.width * frame.width, height: r.height * frame.height).integral
                let label = "[\(box.label.replacingOccurrences(of: " · ", with: "_"))_\(index+1)]"
                // Measure glyphs and scale the font uniformly, preserving its proportions.
                let padding = min(8, max(1, region.height * 0.14))
                let available = region.insetBy(dx: padding, dy: padding)
                guard available.width > 0, available.height > 0 else { continue }
                func makeLine(_ size: CGFloat) -> CTLine {
                    let font = CTFontCreateWithName("Menlo-Bold" as CFString, size, nil)
                    let attrs: [NSAttributedString.Key: Any] = [
                        NSAttributedString.Key(kCTFontAttributeName as String): font,
                        NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)]
                    return CTLineCreateWithAttributedString(NSAttributedString(string: label, attributes: attrs))
                }
                let initialSize = min(24, available.height)
                let initial = makeLine(initialSize)
                let bounds = CTLineGetBoundsWithOptions(initial, .useGlyphPathBounds)
                let factor = min(1, available.width / max(bounds.width, 1), available.height / max(bounds.height, 1))
                let line = makeLine(initialSize * factor)
                let fitted = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
                ctx.saveGState()
                ctx.clip(to: region)
                ctx.textMatrix = .identity
                ctx.textPosition = CGPoint(x: region.midX - fitted.midX, y: region.midY - fitted.midY)
                CTLineDraw(line, ctx)
                ctx.restoreGState()
            }
        }
        return ctx.makeImage()
    }

    static func png(_ image: CGImage, boxes: [RedactionBox], placeholders: Bool = false) -> Data? {
        guard let output = render(image, boxes: boxes, placeholders: placeholders) else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, output, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }
}
