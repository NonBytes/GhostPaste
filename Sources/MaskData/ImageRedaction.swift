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

struct OCRWord: Sendable {
    let range: NSRange
    let bounds: CGRect?
}

struct OCRLine: Sendable {
    let text: String
    let bounds: CGRect
    var words: [OCRWord] = []

    func detected(custom: String, rules: [RegexRule]) -> [RedactionBox] {
        let result = Masker.mask(text, custom: custom, regexRules: rules)
        guard !result.replacements.isEmpty else { return [] }
        func fallback() -> [RedactionBox] {
            RedactionBox.detected(text, bounds: bounds, custom: custom, rules: rules).map { [$0] } ?? []
        }
        guard !words.isEmpty else { return fallback() }
        let replacements = Dictionary(uniqueKeysWithValues: result.replacements.map { ($0.id, $0) })
        var cursor = 0
        var reconstructed = ""
        var boxes: [RedactionBox] = []
        for segment in result.segments {
            guard let id = segment.replacementID, let replacement = replacements[id] else {
                cursor += segment.text.utf16.count
                reconstructed += segment.text
                continue
            }
            let value = replacement.original
            let range = NSRange(location: cursor, length: value.utf16.count)
            guard let swiftRange = Range(range, in: text), String(text[swiftRange]) == value else { return fallback() }
            let covered = words.filter { NSIntersectionRange($0.range, range).length > 0 }
            // Every non-whitespace character must have geometry. Never estimate by
            // proportional character widths: fonts and Thai combining marks vary.
            var coverage = IndexSet()
            var rect = CGRect.null
            for word in covered {
                guard let b = word.bounds, b.minX.isFinite, b.minY.isFinite,
                      b.width.isFinite, b.height.isFinite, b.width > 0, b.height > 0,
                      b.minX >= 0, b.minY >= 0, b.maxX <= 1, b.maxY <= 1 else { return fallback() }
                let intersection = NSIntersectionRange(word.range, range)
                coverage.insert(integersIn: intersection.location..<NSMaxRange(intersection))
                rect = rect.union(b)
            }
            for index in text[swiftRange].indices where !text[index].isWhitespace {
                let next = text.index(after: index)
                let characterRange = NSRange(index..<next, in: text)
                guard coverage.contains(integersIn: characterRange.location..<NSMaxRange(characterRange)) else { return fallback() }
            }
            guard !rect.isNull else { return fallback() }
            let pad = max(bounds.height, rect.height) * 0.16
            let normalized = CGRect(x: rect.minX, y: 1-rect.maxY, width: rect.width, height: rect.height)
                .insetBy(dx: -pad, dy: -pad).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            boxes.append(RedactionBox(label: replacement.kind, rect: normalized, originalText: value))
            cursor += value.utf16.count
            reconstructed += value
        }
        guard reconstructed == text, !boxes.isEmpty else { return fallback() }
        return boxes
    }
}

enum ImageInput: Sendable {
    case data(Data?)
    case file(URL)
}

// A dedicated actor keeps file reading, decoding, bitmap rendering and encoding
// off the main actor, with one expensive image I/O operation at a time.
actor ImageIOService {
    static let shared = ImageIOService()

    func decode(_ source: ImageInput) -> CGImage? {
        let data: Data?
        switch source {
        case .data(let supplied): data = supplied
        case .file(let url): data = try? Data(contentsOf: url, options: .mappedIfSafe)
        }
        return data.flatMap(ImageRedaction.decode)
    }

    func encode(_ image: CGImage, boxes: [RedactionBox], placeholders: Bool) -> Data? {
        ImageRedaction.png(image, boxes: boxes, placeholders: placeholders)
    }

    func write(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
    }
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
        return (lines.flatMap { $0.detected(custom: custom, rules: rules) }, thai)
    }

    static func recognize(_ image: CGImage) throws -> ([OCRLine], Bool) {
        let (request, thai) = try makeRequest()
        return try perform(image, request: request, thai: thai)
    }

    static func makeRequest() throws -> (VNRecognizeTextRequest, Bool) {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        // Language priority alone can select the English model for Thai lines.
        // Let Vision choose the model for mixed Thai/English screenshots.
        request.automaticallyDetectsLanguage = true
        let languages = try request.supportedRecognitionLanguages()
        let thai = languages.first { $0.hasPrefix("th-") }
        request.recognitionLanguages = ["en-US"]
        if let thai { request.recognitionLanguages.append(thai) }
        return (request, thai != nil)
    }

    static func perform(_ image: CGImage, request: VNRecognizeTextRequest, thai: Bool) throws -> ([OCRLine], Bool) {
        try VNImageRequestHandler(cgImage: image).perform([request])
        let lines = (request.results ?? []).compactMap { observation -> OCRLine? in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let line = candidate.string
            // Accurate Vision provides word-level bounds, including punctuation.
            // Store value geometry once so custom-rule edits reuse the OCR cache.
            let tokenPattern = try! NSRegularExpression(pattern: #"\S+"#)
            let tokens = tokenPattern.matches(in: line, range: NSRange(line.startIndex..., in: line)).compactMap { match -> OCRWord? in
                guard let range = Range(match.range, in: line) else { return nil }
                return OCRWord(range: match.range, bounds: (try? candidate.boundingBox(for: range))?.boundingBox)
            }
            return OCRLine(text: line, bounds: observation.boundingBox, words: tokens)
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
