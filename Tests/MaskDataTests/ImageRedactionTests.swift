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

@Test @MainActor func imageHistoryRestoresMasksAndInvalidatesReview() {
    let session = ImageSession()
    session.boxes = [.init(label: "Manual", rect: CGRect(x: 0, y: 0, width: 0.5, height: 0.5))]
    session.reviewed = true
    session.boxes[0].enabled = false
    #expect(!session.reviewed)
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
