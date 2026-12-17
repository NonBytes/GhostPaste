import Testing
import Foundation
import ImageIO
import UniformTypeIdentifiers
@testable import MaskData

@Test func imageDetectionUsesSharedRulesAndFlipsVisionCoordinates() throws {
    let bounds = CGRect(x: 0.2, y: 0.8, width: 0.5, height: 0.1)
    for (line, label) in [("demo@example.com", "EMAIL"), ("0812345678", "PHONE"), ("ลูกค้า", "CUSTOM"), ("ABC42", "REGEX_REF")] {
        let box = try #require(RedactionBox.detected(line, bounds: bounds, custom: "ลูกค้า",
            rules: [RegexRule(name: "ref", pattern: "ABC[0-9]+")]))
        #expect(box.label == label)
        #expect(box.rect.contains(CGPoint(x: 0.3, y: 0.15)))
        #expect(box.rect.maxY < 0.3)
    }
    #expect(RedactionBox.detected("hello", bounds: bounds, custom: "", rules: []) == nil)
}

@Test func exportedPixelsAreOpaqueAndSourceMetadataIsDropped() throws {
    let ctx = try #require(CGContext(data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 128,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    ctx.setFillColor(gray: 1, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
    let input = NSMutableData()
    let writer = try #require(CGImageDestinationCreateWithData(input, UTType.png.identifier as CFString, 1, nil))
    let original = try #require(ctx.makeImage())
    CGImageDestinationAddImage(writer, original, [kCGImagePropertyPNGDictionary: [kCGImagePropertyPNGDescription: "private-source-note"]] as CFDictionary)
    #expect(CGImageDestinationFinalize(writer))
    let marker = Data("private-source-note".utf8)
    #expect((input as Data).range(of: marker) != nil)
    let image = try #require(ImageRedaction.decode(input as Data))
    let box = RedactionBox(label: "Manual", rect: CGRect(x: 0, y: 0, width: 0.5, height: 0.25))
    let off = RedactionBox(label: "Manual", rect: CGRect(x: 0, y: 0, width: 1, height: 1), enabled: false)
    #expect(ImageRedaction.png(image, boxes: [off]) == nil)
    let png = try #require(ImageRedaction.png(image, boxes: [box, off]))
    #expect(png.range(of: marker) == nil)
    let decoded = try #require(ImageRedaction.decode(png))
    #expect(decoded.width == 32 && decoded.height == 32)
    ctx.clear(CGRect(x: 0, y: 0, width: 32, height: 32))
    ctx.draw(decoded, in: CGRect(x: 0, y: 0, width: 32, height: 32))
    let bytes = try #require(ctx.data).assumingMemoryBound(to: UInt8.self)
    for y in 0..<32 {
        for x in 0..<32 {
            let offset = 128*y + x*4
            let expected: UInt8 = x < 16 && y < 8 ? 0 : 255
            #expect(bytes[offset] == expected && bytes[offset+1] == expected && bytes[offset+2] == expected && bytes[offset+3] == 255)
        }
    }
}

@Test @MainActor func imageHistoryRestoresMasks() {
    let session = ImageSession()
    session.boxes = [.init(label: "Manual", rect: CGRect(x: 0, y: 0, width: 0.5, height: 0.5))]
    session.boxes[0].enabled = false
    session.undo()
    #expect(session.boxes[0].enabled)
    session.redo()
    #expect(!session.boxes[0].enabled)
    session.undo()
    session.boxes[0].rect.origin.x = 0.2
    #expect(!session.canRedo)
    session.clear()
    #expect(!session.canUndo && !session.canRedo && session.boxes.isEmpty)
}

@Test func placeholderExportHasOpaquePixelsAndNoOriginalLabel() throws {
    let ctx = try #require(CGContext(data: nil, width: 300, height: 60, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    ctx.setFillColor(gray: 1, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: 300, height: 60))
    let image = try #require(ctx.makeImage())
    let boxes = [RedactionBox(label: "EMAIL", rect: CGRect(x: 0, y: 0, width: 1, height: 1))]
    let solid = try #require(ImageRedaction.png(image, boxes: boxes))
    let labeled = try #require(ImageRedaction.png(image, boxes: boxes, placeholders: true))
    #expect(solid != labeled)
    #expect(ImageRedaction.decode(labeled)?.width == 300)
}

@Test func placeholderGlyphsStayCenteredInWideAndNarrowAreas() throws {
    for (width, height) in [(300, 60), (90, 60), (250, 25)] {
        let ctx = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width*4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try #require(ctx.makeImage())
        let png = try #require(ImageRedaction.png(image, boxes: [
            .init(label: "EMAIL", rect: CGRect(x: 0, y: 0, width: 1, height: 1))
        ], placeholders: true))
        let rendered = try #require(ImageRedaction.decode(png))
        ctx.draw(rendered, in: CGRect(x: 0, y: 0, width: width, height: height))
        let bytes = try #require(ctx.data).assumingMemoryBound(to: UInt8.self)
        var xs: [Int] = [], ys: [Int] = []
        for y in 0..<height {
            for x in 0..<width where bytes[(y*width+x)*4] > 80 {
                xs.append(x); ys.append(y)
            }
        }
        let minX = try #require(xs.min()), maxX = try #require(xs.max())
        let minY = try #require(ys.min()), maxY = try #require(ys.max())
        #expect(abs(Double(minX+maxX)/2 - Double(width-1)/2) <= 2)
        #expect(abs(Double(minY+maxY)/2 - Double(height-1)/2) <= 2)
        #expect(minX > 0 && maxX < width-1 && minY > 0 && maxY < height-1)
    }
}

@Test @MainActor func zoomReusesRenderedPreviewAndClearDiscardsPendingWork() async throws {
    let ctx = try #require(CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8,
        bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    let session = ImageSession()
    session.image = try #require(ctx.makeImage())
    session.boxes = [.init(label: "Manual", rect: CGRect(x: 0, y: 0, width: 0.5, height: 1))]
    for _ in 0..<200 {
        if session.renderedPreview != nil { break }
        try await Task.sleep(for: .milliseconds(10))
    }
    let cached = try #require(session.renderedPreview)
    for zoom in [1.5, 2.0, 3.0, 5.0] {
        session.zoom = zoom
        #expect(session.renderedPreview === cached)
    }
    session.placeholders = true
    session.clear()
    try await Task.sleep(for: .milliseconds(100))
    #expect(session.renderedPreview == nil && session.image == nil)
}

@Test func placeholderFillsMatchCardColorsAndKeepDisabledIndices() throws {
    let context = try #require(CGContext(data: nil, width: 100, height: 80, bitsPerComponent: 8,
        bytesPerRow: 400, space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    let image = try #require(context.makeImage())
    let boxes = [
        RedactionBox(label: "EMAIL", rect: CGRect(x: 0, y: 0, width: 1, height: 0.5), enabled: false),
        RedactionBox(label: "PHONE", rect: CGRect(x: 0, y: 0.5, width: 1, height: 0.5))
    ]
    let png = try #require(ImageRedaction.png(image, boxes: boxes, placeholders: true))
    let rendered = try #require(ImageRedaction.decode(png))
    context.draw(rendered, in: CGRect(x: 0, y: 0, width: 100, height: 80))
    let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
    let offset = 400*41 + 4
    // Purple is the second card, even though the first card is unmasked.
    #expect(abs(Int(bytes[offset])-122) <= 2)
    #expect(abs(Int(bytes[offset+1])-64) <= 2)
    #expect(abs(Int(bytes[offset+2])-184) <= 2)
    #expect(bytes[offset+3] == 255)
}

@Test @MainActor func areaTableBulkToggleIsOneUndoAndHandlesRepeatedText() {
    let session = ImageSession()
    session.boxes = [
        .init(label: "EMAIL", rect: CGRect(x: 0, y: 0, width: 0.2, height: 0.2), originalText: "same@example.com"),
        .init(label: "EMAIL", rect: CGRect(x: 0, y: 0.4, width: 0.2, height: 0.2), originalText: "same@example.com"),
        .init(label: "Manual", rect: CGRect(x: 0.5, y: 0.4, width: 0.2, height: 0.2))
    ]
    let first = session.boxes[0].id
    session.setMask(ids: [first], enabled: false)
    #expect(!session.boxes[0].enabled && session.boxes[1].enabled)
    session.setMask(enabled: false)
    #expect(session.boxes.allSatisfy { !$0.enabled })
    session.undo()
    #expect(!session.boxes[0].enabled && session.boxes[1].enabled && session.boxes[2].enabled)
    session.redo()
    #expect(session.boxes.allSatisfy { !$0.enabled })
}

@Test func bitmapPreviewAndPNGExportHaveIdenticalPixels() throws {
    let ctx = try #require(CGContext(data: nil, width: 100, height: 60, bitsPerComponent: 8, bytesPerRow: 400,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    ctx.setFillColor(gray: 1, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 60))
    let source = try #require(ctx.makeImage())
    let boxes = [RedactionBox(label: "EMAIL", rect: CGRect(x: 0.1, y: 0.2, width: 0.8, height: 0.5))]
    func pixels(_ image: CGImage) throws -> Data {
        let output = try #require(CGContext(data: nil, width: 100, height: 60, bitsPerComponent: 8, bytesPerRow: 400,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        output.draw(image, in: CGRect(x: 0, y: 0, width: 100, height: 60))
        return Data(bytes: try #require(output.data), count: 24000)
    }
    for labels in [true, false] {
        let direct = try #require(ImageRedaction.render(source, boxes: boxes, placeholders: labels))
        let encoded = try #require(ImageRedaction.png(source, boxes: boxes, placeholders: labels))
        let decoded = try #require(ImageRedaction.decode(encoded))
        #expect(try pixels(direct) == pixels(decoded))
    }
}

@Test @MainActor func OCRMatchingKeepsNewestRulesAndClearRejectsPendingResults() async throws {
    let session = ImageSession()
    let lines = [OCRLine(text: "Customer", bounds: CGRect(x: 0, y: 0.5, width: 0.5, height: 0.1))]
    session.applyOCR(lines, custom: "Customer", rules: [])
    session.applyOCR(lines, custom: "", rules: [])
    for _ in 0..<200 {
        if !session.matching { break }
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(!session.matching && session.boxes.isEmpty)
    session.applyOCR(lines, custom: "Customer", rules: [])
    session.clear()
    try await Task.sleep(for: .milliseconds(100))
    #expect(session.boxes.isEmpty && !session.matching)
}

@Test func wordMasksKeepPublicContextAndSeparateRepeatedValues() {
    let text = "Contact demo@example.com or demo@example.com today"
    let ns = text as NSString
    let words = ["Contact", "demo@example.com", "or", "demo@example.com", "today"]
    var cursor = 0
    let geometry = words.enumerated().map { index, word -> OCRWord in
        let range = ns.range(of: word, range: NSRange(location: cursor, length: ns.length-cursor))
        cursor = NSMaxRange(range)
        return OCRWord(range: range, bounds: CGRect(x: 0.05+Double(index)*0.18, y: 0.6, width: 0.15, height: 0.04))
    }
    let line = OCRLine(text: text, bounds: CGRect(x: 0.05, y: 0.6, width: 0.9, height: 0.04), words: geometry)
    let boxes = line.detected(custom: "", rules: [])
    #expect(boxes.count == 2)
    #expect(boxes.allSatisfy { $0.label == "EMAIL" && $0.originalText == "demo@example.com" })
    #expect(boxes[0].rect.maxX < boxes[1].rect.minX)
    #expect(boxes[0].rect.width < line.bounds.width/2)
}

@Test func missingWordGeometryFallsBackForTheEntireLine() {
    let text = "Contact demo@example.com now"
    let bounds = CGRect(x: 0.1, y: 0.6, width: 0.8, height: 0.04)
    let line = OCRLine(text: text, bounds: bounds, words: [
        OCRWord(range: (text as NSString).range(of: "demo@example.com"), bounds: nil)])
    let boxes = line.detected(custom: "", rules: [])
    #expect(boxes.count == 1)
    #expect(boxes[0].originalText == text)
    #expect(boxes[0].rect.width > bounds.width)
}

@Test func unicodeCustomWordGeometryUsesUTF16RangesAndKeepsCombiningMarks() {
    let text = "🙂 ลูกค้า คุณศรัญยู ยืนยัน"
    let word = "คุณศรัญยู"
    let bounds = CGRect(x: 0.1, y: 0.5, width: 0.8, height: 0.05)
    let region = CGRect(x: 0.4, y: 0.5, width: 0.2, height: 0.05)
    let line = OCRLine(text: text, bounds: bounds, words: [
        OCRWord(range: (text as NSString).range(of: word), bounds: region)])
    let boxes = line.detected(custom: word, rules: [])
    #expect(boxes.count == 1)
    #expect(boxes[0].originalText == word)
    #expect(boxes[0].rect.minX < region.minX && boxes[0].rect.maxX > region.maxX)
    #expect(boxes[0].rect.width < bounds.width)
}

@Test func multiwordRegexRequiresCompleteCoverage() {
    let text = "Login password = supersecret done"
    let ns = text as NSString
    let bounds = CGRect(x: 0.1, y: 0.5, width: 0.8, height: 0.05)
    let words = ["password", "=", "supersecret"].enumerated().map { index, word in
        OCRWord(range: ns.range(of: word), bounds: CGRect(x: 0.25+Double(index)*0.15, y: 0.5, width: 0.12, height: 0.05))
    }
    let line = OCRLine(text: text, bounds: bounds, words: words)
    #expect(line.detected(custom: "", rules: []).first?.originalText == "supersecret")
    let incomplete = OCRLine(text: text, bounds: bounds, words: Array(words.dropLast()))
    #expect(incomplete.detected(custom: "", rules: []).first?.originalText == text)
}

@Test func wrappedSecretAcrossTwoLinesIsFullyRedactedNotJustTheFirstHalf() {
    // A long token with no spaces wraps onto the next visual line in the source screenshot, so
    // Vision reports it as two separate lines with nothing to join them. Each line alone only
    // sees half the value.
    let firstHalf = "PASSWORD=EC7A1F8E20E0409B028BC4D003F9AAF983"
    let secondHalf = "4C531862A5482B519D8D43B2D41D77"
    let firstBounds = CGRect(x: 0.05, y: 0.6, width: 0.9, height: 0.05)
    let secondBounds = CGRect(x: 0.05, y: 0.55, width: 0.6, height: 0.05)
    let first = OCRLine(text: firstHalf, bounds: firstBounds,
        words: [OCRWord(range: (firstHalf as NSString).range(of: firstHalf), bounds: firstBounds)])
    let second = OCRLine(text: secondHalf, bounds: secondBounds,
        words: [OCRWord(range: (secondHalf as NSString).range(of: secondHalf), bounds: secondBounds)])

    #expect(first.detected(custom: "", rules: []).first?.originalText == "EC7A1F8E20E0409B028BC4D003F9AAF983")
    #expect(second.detected(custom: "", rules: []).isEmpty)

    let boxes = [first, second].detectedBoxes(custom: "", rules: [])
    #expect(boxes.count == 2)
    #expect(boxes.allSatisfy { $0.originalText == "EC7A1F8E20E0409B028BC4D003F9AAF983" + secondHalf })
    #expect(RedactionBox.placeholderLabels(for: boxes) == ["[SECRET_1]", "[SECRET_1]"])
}

@Test func wrappedSecretInMiddleOfLinesLeavesSurroundingNormalTextUnmasked() {
    let line1 = "normal data PASSWORD=EC7A1F8E20E0409B"
    let line2 = "028BC4D003F9AAF9834C53186 normal data"
    let line3 = "end normal data"
    let ns1 = line1 as NSString
    let ns2 = line2 as NSString
    let ns3 = line3 as NSString

    let l1 = OCRLine(text: line1, bounds: CGRect(x: 0.05, y: 0.65, width: 0.9, height: 0.05), words: [
        OCRWord(range: ns1.range(of: "normal"), bounds: CGRect(x: 0.05, y: 0.65, width: 0.15, height: 0.05)),
        OCRWord(range: ns1.range(of: "data"), bounds: CGRect(x: 0.22, y: 0.65, width: 0.10, height: 0.05)),
        OCRWord(range: ns1.range(of: "PASSWORD=EC7A1F8E20E0409B"), bounds: CGRect(x: 0.50, y: 0.65, width: 0.45, height: 0.05))
    ])
    let l2 = OCRLine(text: line2, bounds: CGRect(x: 0.05, y: 0.59, width: 0.9, height: 0.05), words: [
        OCRWord(range: ns2.range(of: "028BC4D003F9AAF9834C53186"), bounds: CGRect(x: 0.05, y: 0.59, width: 0.40, height: 0.05)),
        OCRWord(range: ns2.range(of: "normal"), bounds: CGRect(x: 0.55, y: 0.59, width: 0.15, height: 0.05)),
        OCRWord(range: ns2.range(of: "data"), bounds: CGRect(x: 0.72, y: 0.59, width: 0.10, height: 0.05))
    ])
    let l3 = OCRLine(text: line3, bounds: CGRect(x: 0.05, y: 0.53, width: 0.4, height: 0.05), words: [
        OCRWord(range: ns3.range(of: "end"), bounds: CGRect(x: 0.05, y: 0.53, width: 0.08, height: 0.05)),
        OCRWord(range: ns3.range(of: "normal"), bounds: CGRect(x: 0.15, y: 0.53, width: 0.15, height: 0.05)),
        OCRWord(range: ns3.range(of: "data"), bounds: CGRect(x: 0.32, y: 0.53, width: 0.10, height: 0.05))
    ])

    let boxes = [l1, l2, l3].detectedBoxes(custom: "", rules: []).sorted { $0.rect.minY < $1.rect.minY }
    #expect(boxes.count == 2)
    #expect(boxes.allSatisfy { $0.originalText == "EC7A1F8E20E0409B028BC4D003F9AAF9834C53186" })
    #expect(RedactionBox.placeholderLabels(for: boxes) == ["[SECRET_1]", "[SECRET_1]"])
    // Line 1 box stays on the right half; line 2 box stays on the left half.
    #expect(boxes[0].rect.minX > 0.45)
    #expect(boxes[1].rect.maxX < 0.50)
}

@Test func spaceSeparatedSecretAcrossTwoLinesIsMaskedPerLine() {
    let line1 = "Header Bearer"
    let line2 = "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjMifQ.abc footer"
    let ns1 = line1 as NSString
    let ns2 = line2 as NSString

    let l1 = OCRLine(text: line1, bounds: CGRect(x: 0.05, y: 0.65, width: 0.9, height: 0.05), words: [
        OCRWord(range: ns1.range(of: "Header"), bounds: CGRect(x: 0.05, y: 0.65, width: 0.15, height: 0.05)),
        OCRWord(range: ns1.range(of: "Bearer"), bounds: CGRect(x: 0.70, y: 0.65, width: 0.25, height: 0.05))
    ])
    let l2 = OCRLine(text: line2, bounds: CGRect(x: 0.05, y: 0.59, width: 0.9, height: 0.05), words: [
        OCRWord(range: ns2.range(of: "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjMifQ.abc"), bounds: CGRect(x: 0.05, y: 0.59, width: 0.55, height: 0.05)),
        OCRWord(range: ns2.range(of: "footer"), bounds: CGRect(x: 0.75, y: 0.59, width: 0.15, height: 0.05))
    ])

    let boxes = [l1, l2].detectedBoxes(custom: "", rules: []).sorted { $0.rect.minY < $1.rect.minY }
    #expect(boxes.count == 2)
    #expect(boxes.allSatisfy { $0.originalText == "Bearer eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjMifQ.abc" })
    #expect(boxes[0].rect.minX > 0.65)
    #expect(boxes[1].rect.maxX < 0.65)
}

@Test func secretWrappedAcrossThreeLinesProducesThreeLinkedBoxes() {
    let p1 = "TOKEN=AAAA1111"
    let p2 = "BBBB2222"
    let p3 = "CCCC3333"
    let l1 = OCRLine(text: p1, bounds: CGRect(x: 0.05, y: 0.70, width: 0.9, height: 0.05),
        words: [OCRWord(range: NSRange(location: 0, length: p1.utf16.count), bounds: CGRect(x: 0.50, y: 0.70, width: 0.45, height: 0.05))])
    let l2 = OCRLine(text: p2, bounds: CGRect(x: 0.05, y: 0.64, width: 0.9, height: 0.05),
        words: [OCRWord(range: NSRange(location: 0, length: p2.utf16.count), bounds: CGRect(x: 0.05, y: 0.64, width: 0.90, height: 0.05))])
    let l3 = OCRLine(text: p3, bounds: CGRect(x: 0.05, y: 0.58, width: 0.5, height: 0.05),
        words: [OCRWord(range: NSRange(location: 0, length: p3.utf16.count), bounds: CGRect(x: 0.05, y: 0.58, width: 0.45, height: 0.05))])

    let boxes = [l1, l2, l3].detectedBoxes(custom: "", rules: [])
    #expect(boxes.count == 3)
    #expect(boxes.allSatisfy { $0.originalText == "AAAA1111" + p2 + p3 })
    #expect(RedactionBox.placeholderLabels(for: boxes) == ["[SECRET_1]", "[SECRET_1]", "[SECRET_1]"])
}

@Test func imageDetectionRespectsSmartNamingAndValueOnlySecretMasking() {
    let text = "DB_SERVER=v2:E78dlQqhxIEk1Hyo04TR"
    let bounds = CGRect(x: 0.05, y: 0.7, width: 0.8, height: 0.05)
    let line = OCRLine(text: text, bounds: bounds, words: [
        OCRWord(range: NSRange(location: 0, length: text.utf16.count), bounds: bounds)
    ])
    let boxes = [line].detectedBoxes(custom: "", rules: [], smartNaming: true)
    #expect(boxes.count == 1)
    #expect(boxes.first?.originalText == "v2:E78dlQqhxIEk1Hyo04TR")
    #expect(RedactionBox.placeholderLabels(for: boxes) == ["[DB_SERVER_1]"])
}

@Test func unrelatedDistantLinesAreNotJoined() {
    let a = OCRLine(text: "TOKEN=abc123", bounds: CGRect(x: 0.05, y: 0.9, width: 0.3, height: 0.05),
        words: [OCRWord(range: NSRange(location: 0, length: 12), bounds: CGRect(x: 0.05, y: 0.9, width: 0.3, height: 0.05))])
    let b = OCRLine(text: "def456", bounds: CGRect(x: 0.05, y: 0.1, width: 0.3, height: 0.05),
        words: [OCRWord(range: NSRange(location: 0, length: 6), bounds: CGRect(x: 0.05, y: 0.1, width: 0.3, height: 0.05))])
    #expect(OCRLine.joined(a, b) == nil)
}

@Test func placeholderLabelsShareDuplicateValuesAndSeparateManualAreas() {
    let boxes = [
        RedactionBox(label: "EMAIL", rect: .zero, originalText: "same@example.com"),
        RedactionBox(label: "PHONE", rect: .zero, originalText: "0812345678"),
        RedactionBox(label: "EMAIL", rect: .zero, originalText: "same@example.com"),
        RedactionBox(label: "EMAIL", rect: .zero, originalText: "other@example.com"),
        RedactionBox(label: "Manual", rect: .zero),
        RedactionBox(label: "Manual", rect: .zero)
    ]
    #expect(RedactionBox.placeholderLabels(for: boxes) == [
        "[EMAIL_1]", "[PHONE_1]", "[EMAIL_1]", "[EMAIL_2]", "[Manual_1]", "[Manual_2]"
    ])
    #expect(RedactionBox.colorIndices(for: boxes) == [0, 1, 0, 2, 3, 4])
}

@Test func prepareForOCRUpscalesSmallImagesOnly() throws {
    let smallCtx = try #require(CGContext(data: nil, width: 1200, height: 450, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    let small = try #require(smallCtx.makeImage())
    let upscaled = ImageRedaction.prepareForOCR(small)
    #expect(upscaled.width == 2400 && upscaled.height == 900)

    let largeCtx = try #require(CGContext(data: nil, width: 2400, height: 1600, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    let large = try #require(largeCtx.makeImage())
    let untouched = ImageRedaction.prepareForOCR(large)
    #expect(untouched.width == 2400 && untouched.height == 1600)
}

@Test func imageLabelAllocatorReusesMappingsWithoutRenumberingGroups() {
    let boxes = [
        RedactionBox(label: "EMAIL", rect: .zero, originalText: "new@example.com"),
        RedactionBox(label: "EMAIL", rect: .zero, originalText: "old@example.com"),
        RedactionBox(label: "EMAIL", rect: .zero, originalText: "new@example.com"),
        RedactionBox(label: "Manual", rect: .zero, originalText: "")
    ]
    let labels = RedactionBox.placeholderLabels(for: boxes,
        reservedPlaceholders: ["[EMAIL_1]": "old@example.com", "[Manual_1]": ""],
        customPlaceholders: ["absent": "[EMAIL_2]"])
    #expect(labels == ["[EMAIL_3]", "[EMAIL_1]", "[EMAIL_3]", "[Manual_2]"])
}
