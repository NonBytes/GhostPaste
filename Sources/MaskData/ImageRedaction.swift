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

    static func detected(_ line: String, bounds: CGRect, custom: String, rules: [RegexRule]) -> Self? {
        let result = Masker.mask(line, custom: custom, regexRules: rules)
        guard !result.replacements.isEmpty else { return nil }
        // Cover the full observation. OCR character offsets can be inaccurate.
        let pad = bounds.height * 0.16
        let rect = CGRect(x: bounds.minX, y: 1 - bounds.maxY, width: bounds.width, height: bounds.height)
            .insetBy(dx: -pad, dy: -pad).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        return Self(label: result.counts.keys.sorted().joined(separator: " · "), rect: rect)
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
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        let languages = try request.supportedRecognitionLanguages()
        let thai = languages.first { $0.hasPrefix("th-") }
        if let thai { request.recognitionLanguages = ["en-US", thai] }
        try VNImageRequestHandler(cgImage: image).perform([request])
        let boxes = (request.results ?? []).compactMap { observation -> RedactionBox? in
            guard let line = observation.topCandidates(1).first?.string else { return nil }
            return .detected(line, bounds: observation.boundingBox, custom: custom, rules: rules)
        }
        return (boxes, thai != nil)
    }

    static func png(_ image: CGImage, boxes: [RedactionBox], placeholders: Bool = false) -> Data? {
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
        for box in boxes where box.enabled {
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
                let font = CTFontCreateWithName("Helvetica" as CFString, min(24, max(4, region.height * 0.55)), nil)
                let attrs: [NSAttributedString.Key: Any] = [
                    NSAttributedString.Key(kCTFontAttributeName as String): font,
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)]
                let line = CTLineCreateWithAttributedString(NSAttributedString(string: label, attributes: attrs))
                let width = CTLineGetTypographicBounds(line, nil, nil, nil)
                ctx.saveGState()
                ctx.clip(to: region)
                let factor = min(1, max(0.01, (region.width-4)/max(width,1)))
                ctx.translateBy(x: region.minX+2, y: region.minY+region.height*0.25)
                ctx.scaleBy(x: factor, y: 1)
                ctx.textMatrix = .identity
                ctx.textPosition = .zero
                CTLineDraw(line, ctx)
                ctx.restoreGState()
            }
        }
        let data = NSMutableData()
        guard let output = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, output, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }
}
