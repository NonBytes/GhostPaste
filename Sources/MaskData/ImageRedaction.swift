import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision
import CoreText
import CoreImage

enum MaskStyle: String, CaseIterable, Identifiable, Sendable {
    case placeholder = "Placeholder"
    case solid = "Solid black"
    case blur = "Blur"
    case pixelate = "Pixelate"

    var id: String { rawValue }
}

struct RedactionBox: Identifiable, Equatable {
    let id = UUID()
    let label: String
    // Unit coordinates, origin at top left, independent of zoom.
    var rect: CGRect
    var enabled = true
    var originalText: String = ""

    fileprivate static func paddedNormalizedRect(_ rect: CGRect, dx: CGFloat, dy: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: 1 - rect.maxY, width: rect.width, height: rect.height)
            .insetBy(dx: -dx, dy: -dy)
            .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    static func detected(_ line: String, bounds: CGRect, custom: String, rules: [RegexRule], detectNames: Bool = false) -> Self? {
        let result = Masker.mask(line, custom: custom, regexRules: rules, detectNames: detectNames)
        guard !result.replacements.isEmpty else { return nil }
        // Cover the full observation. OCR character offsets can be inaccurate.
        let rect = paddedNormalizedRect(bounds, dx: bounds.height * 0.06, dy: bounds.height * 0.08)
        return Self(label: result.counts.keys.sorted().joined(separator: " · "), rect: rect, originalText: line)
    }

    static func placeholderLabels(for boxes: [RedactionBox]) -> [String] {
        var counts: [String: Int] = [:]
        var seen: [String: String] = [:]
        return boxes.map { box in
            let kind = box.label.replacingOccurrences(of: " · ", with: "_")
            if !box.originalText.isEmpty, let existing = seen["\(kind):\(box.originalText)"] {
                return existing
            }
            counts[kind, default: 0] += 1
            let label = "[\(kind)_\(counts[kind]!)]"
            if !box.originalText.isEmpty { seen["\(kind):\(box.originalText)"] = label }
            return label
        }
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

    func detected(custom: String, rules: [RegexRule], detectNames: Bool = false) -> [RedactionBox] {
        let result = Masker.mask(text, custom: custom, regexRules: rules, detectNames: detectNames)
        guard !result.replacements.isEmpty else { return [] }
        func fallback() -> [RedactionBox] {
            RedactionBox.detected(text, bounds: bounds, custom: custom, rules: rules, detectNames: detectNames).map { [$0] } ?? []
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
            let normalized = RedactionBox.paddedNormalizedRect(rect, dx: rect.height * 0.06, dy: rect.height * 0.08)
            boxes.append(RedactionBox(label: replacement.kind, rect: normalized, originalText: value))
            cursor += value.utf16.count
            reconstructed += value
        }
        guard reconstructed == text, !boxes.isEmpty else { return fallback() }
        return boxes
    }

    // A value that visually wraps onto the next line in the source screenshot (e.g. a long
    // token with no spaces) is split across two separate Vision observations with no separator
    // between them, and matching each OCRLine alone only ever sees one half. Joining adjacent
    // lines into one, concatenated with no separator, lets detected() see the whole value.
    // Only offered for lines close enough in height and position to plausibly be a wrap of one
    // line, not two unrelated ones; `applyOCR` tries this in addition to (never instead of) each
    // line alone, since the fields that aren't actually a wrap just yield no extra match.
    static func joined(_ first: OCRLine, _ second: OCRLine) -> OCRLine? {
        guard first.bounds.height > 0, second.bounds.height > 0 else { return nil }
        let heightRatio = second.bounds.height / first.bounds.height
        guard heightRatio > 0.5, heightRatio < 2 else { return nil }
        // Vision's bounding boxes have their origin at the bottom left: a line above another has
        // the larger minY. A gap of roughly one line's height or less keeps this to lines that
        // are actually adjacent, not two paragraphs apart.
        let gap = first.bounds.minY - second.bounds.maxY
        guard gap >= -0.3 * first.bounds.height, gap <= 1.5 * first.bounds.height else { return nil }
        let offset = first.text.utf16.count
        let shiftedWords = second.words.map {
            OCRWord(range: NSRange(location: $0.range.location + offset, length: $0.range.length), bounds: $0.bounds)
        }
        return OCRLine(text: first.text + second.text, bounds: first.bounds.union(second.bounds), words: first.words + shiftedWords)
    }
}

extension Array where Element == OCRLine {
    // Every redaction box detected across these OCR lines: each line alone, plus each adjacent
    // pair joined (see OCRLine.joined) to also catch a value that visually wraps across two
    // lines. Two different adjacent pairs can each rediscover the same (or a smaller, already-
    // covered) match, so this keeps only the largest box at each spot: a wrapped value ends up
    // masked once, in full, rather than stacked under a leftover partial box.
    func detectedBoxes(custom: String, rules: [RegexRule], detectNames: Bool = false) -> [RedactionBox] {
        let direct = flatMap { $0.detected(custom: custom, rules: rules, detectNames: detectNames) }
        let joinedBoxes = zip(self, dropFirst())
            .compactMap { OCRLine.joined($0, $1) }
            .flatMap { $0.detected(custom: custom, rules: rules, detectNames: detectNames) }
        guard !joinedBoxes.isEmpty else { return direct }
        var kept: [RedactionBox] = []
        for box in (direct + joinedBoxes).sorted(by: { $0.rect.width * $0.rect.height > $1.rect.width * $1.rect.height }) {
            let shrunk = box.rect.insetBy(dx: box.rect.width * 0.01, dy: box.rect.height * 0.01)
            guard !kept.contains(where: { $0.rect.contains(shrunk) }) else { continue }
            kept.append(box)
        }
        return kept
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

    func encode(_ image: CGImage, boxes: [RedactionBox], style: MaskStyle) -> Data? {
        ImageRedaction.png(image, boxes: boxes, style: style)
    }

    func write(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
    }
}

enum ImageRedaction {
    private static let tokenPattern = try! NSRegularExpression(pattern: #"\S+"#)
    private static let blackColor = CGColor(gray: 0, alpha: 1)
    private static let whiteColor = CGColor(gray: 1, alpha: 1)
    private static let ciContext = CIContext()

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

    static func scan(_ image: CGImage, custom: String, rules: [RegexRule], detectNames: Bool = false) throws -> [RedactionBox] {
        try recognize(image).detectedBoxes(custom: custom, rules: rules, detectNames: detectNames)
    }

    static func recognize(_ image: CGImage) throws -> [OCRLine] {
        try perform(image, request: try makeRequest())
    }

    static func makeRequest() throws -> VNRecognizeTextRequest {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        // Language priority alone can select the English model for Thai lines.
        // Let Vision choose the model for mixed Thai/English screenshots.
        request.automaticallyDetectsLanguage = true
        let languages = try request.supportedRecognitionLanguages()
        request.recognitionLanguages = ["en-US"]
        if let thai = languages.first(where: { $0.hasPrefix("th-") }) { request.recognitionLanguages.append(thai) }
        return request
    }

    // Upscale small screenshots 2x so thin/small Thai glyphs meet Vision's recognition floor.
    static func prepareForOCR(_ image: CGImage) -> CGImage {
        let maxSide = max(image.width, image.height)
        guard maxSide > 0, maxSide <= 1600 else { return image }
        let width = image.width * 2, height = image.height * 2
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            return image
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage() ?? image
    }

    static func perform(_ image: CGImage, request: VNRecognizeTextRequest) throws -> [OCRLine] {
        try VNImageRequestHandler(cgImage: prepareForOCR(image)).perform([request])
        return (request.results ?? []).compactMap { observation -> OCRLine? in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let line = candidate.string
            // Accurate Vision provides word-level bounds, including punctuation.
            // Store value geometry once so custom-rule edits reuse the OCR cache.
            let tokens = tokenPattern.matches(in: line, range: NSRange(line.startIndex..., in: line)).compactMap { match -> OCRWord? in
                guard let range = Range(match.range, in: line) else { return nil }
                return OCRWord(range: match.range, bounds: (try? candidate.boundingBox(for: range))?.boundingBox)
            }
            return OCRLine(text: line, bounds: observation.boundingBox, words: tokens)
        }
    }

    static func render(_ image: CGImage, boxes: [RedactionBox], placeholders: Bool = false) -> CGImage? {
        render(image, boxes: boxes, style: placeholders ? .placeholder : .solid)
    }

    private static func pixelRegion(for rect: CGRect, in frame: CGRect) -> CGRect {
        CGRect(x: rect.minX * frame.width, y: (1 - rect.maxY) * frame.height,
               width: rect.width * frame.width, height: rect.height * frame.height).integral
    }

    private static func filteredRegionImage(_ source: CIImage, extent: CGRect, region: CGRect, style: MaskStyle) -> CGImage? {
        let clamped = source.clampedToExtent()
        let filtered: CIImage
        switch style {
        case .blur:
            let radius = max(10, min(40, region.height * 0.35))
            filtered = clamped.applyingGaussianBlur(sigma: radius)
        case .pixelate:
            let scale = max(12, min(48, region.height * 0.28))
            filtered = clamped.applyingFilter("CIPixellate", parameters: [kCIInputScaleKey: scale])
        case .placeholder, .solid:
            return nil
        }
        let crop = region.intersection(extent)
        guard !crop.isEmpty else { return nil }
        return ciContext.createCGImage(filtered.cropped(to: crop), from: crop)
    }

    static func render(_ image: CGImage, boxes: [RedactionBox], style: MaskStyle) -> CGImage? {
        let w = image.width, h = image.height
        guard boxes.contains(where: { $0.enabled }),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let frame = CGRect(x: 0, y: 0, width: w, height: h)
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(frame)
        ctx.draw(image, in: frame)
        ctx.setShouldAntialias(false)

        if style == .blur || style == .pixelate {
            let ciImage = CIImage(cgImage: image)
            for box in boxes where box.enabled {
                let region = pixelRegion(for: box.rect, in: frame)
                if let filtered = filteredRegionImage(ciImage, extent: frame, region: region, style: style) {
                    ctx.draw(filtered, in: region.intersection(frame))
                } else {
                    ctx.setFillColor(blackColor)
                    ctx.fill(region)
                }
            }
            return ctx.makeImage()
        }

        for (index, box) in boxes.enumerated() where box.enabled {
            ctx.setFillColor(style == .placeholder ? MaskColors.cgColor(at: index) : blackColor)
            ctx.fill(pixelRegion(for: box.rect, in: frame))
        }
        if style == .placeholder {
            let labels = RedactionBox.placeholderLabels(for: boxes)
            ctx.setShouldAntialias(true)
            for (index, box) in boxes.enumerated() where box.enabled {
                let region = pixelRegion(for: box.rect, in: frame)
                let label = labels[index]
                // Measure glyphs and scale the font uniformly, preserving its proportions.
                let padding = min(8, max(1, region.height * 0.14))
                let available = region.insetBy(dx: padding, dy: padding)
                guard available.width > 0, available.height > 0 else { continue }
                func makeLine(_ size: CGFloat) -> CTLine {
                    let font = CTFontCreateWithName("Menlo-Bold" as CFString, size, nil)
                    let attrs: [NSAttributedString.Key: Any] = [
                        NSAttributedString.Key(kCTFontAttributeName as String): font,
                        NSAttributedString.Key(kCTForegroundColorAttributeName as String): whiteColor]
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
        png(image, boxes: boxes, style: placeholders ? .placeholder : .solid)
    }

    static func png(_ image: CGImage, boxes: [RedactionBox], style: MaskStyle) -> Data? {
        guard let output = render(image, boxes: boxes, style: style) else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, output, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }
}
