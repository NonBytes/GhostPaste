import AppKit

let output = CommandLine.arguments[1]
let size = 1024

let cg = CGContext(
    data: nil,
    width: size,
    height: size,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
)!

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: false)

NSColor.clear.setFill()
NSRect(x: 0, y: 0, width: size, height: size).fill()

// 1. Stealth indigo squircle tile (#574AF0 top-left -> #1C174F bottom-right)
let tile = NSBezierPath(roundedRect: NSRect(x: 72, y: 72, width: 880, height: 880), xRadius: 205, yRadius: 205)
NSGraphicsContext.saveGraphicsState()
tile.addClip()
NSGradient(
    starting: NSColor(srgbRed: 0.341, green: 0.290, blue: 0.941, alpha: 1),
    ending: NSColor(srgbRed: 0.110, green: 0.090, blue: 0.310, alpha: 1)
)!.draw(in: tile.bounds, angle: -55)

// Faint radial violet bloom behind the ghost's head
let bloom = NSGradient(
    colors: [
        NSColor(srgbRed: 0.431, green: 0.384, blue: 1.0, alpha: 0.24),
        NSColor(srgbRed: 0.431, green: 0.384, blue: 1.0, alpha: 0.0)
    ]
)!
bloom.draw(fromCenter: NSPoint(x: 512, y: 610), radius: 0, toCenter: NSPoint(x: 512, y: 610), radius: 360, options: [])
NSGraphicsContext.restoreGraphicsState()

// 2. Cusp-free 3-scallop ghost path
func ghostPath(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) -> NSBezierPath {
    let p = NSBezierPath()
    let left = x, right = x + width, midX = x + width / 2
    let troughY = y, peakY = y + height * 0.11, domeTop = y + height
    let shoulderY = domeTop - width * 0.5
    let step = width / 6, h = step * 0.5

    p.move(to: NSPoint(x: left, y: peakY))
    p.line(to: NSPoint(x: left, y: shoulderY))
    p.curve(
        to: NSPoint(x: midX, y: domeTop),
        controlPoint1: NSPoint(x: left, y: domeTop - width * 0.22),
        controlPoint2: NSPoint(x: midX - width * 0.28, y: domeTop)
    )
    p.curve(
        to: NSPoint(x: right, y: shoulderY),
        controlPoint1: NSPoint(x: midX + width * 0.28, y: domeTop),
        controlPoint2: NSPoint(x: right, y: domeTop - width * 0.22)
    )
    p.line(to: NSPoint(x: right, y: peakY))
    p.curve(
        to: NSPoint(x: left + 5 * step, y: troughY),
        controlPoint1: NSPoint(x: right, y: troughY),
        controlPoint2: NSPoint(x: left + 5.5 * step, y: troughY)
    )

    let nodes: [(Int, CGFloat)] = [(4, peakY), (3, troughY), (2, peakY), (1, troughY)]
    var prevX = left + 5 * step, prevY = troughY
    for (i, ty) in nodes {
        let tx = left + CGFloat(i) * step
        p.curve(
            to: NSPoint(x: tx, y: ty),
            controlPoint1: NSPoint(x: prevX - h, y: prevY),
            controlPoint2: NSPoint(x: tx + h, y: ty)
        )
        prevX = tx
        prevY = ty
    }
    p.curve(
        to: NSPoint(x: left, y: peakY),
        controlPoint1: NSPoint(x: left + 0.5 * step, y: troughY),
        controlPoint2: NSPoint(x: left, y: troughY)
    )
    p.close()
    return p
}

let ghost = ghostPath(x: 292, y: 248, width: 440, height: 520)

// Pass A: Soft contact shadow beneath ghost
NSGraphicsContext.saveGraphicsState()
let ghostShadow = NSShadow()
ghostShadow.shadowColor = NSColor(srgbRed: 0.05, green: 0.03, blue: 0.18, alpha: 0.34)
ghostShadow.shadowBlurRadius = 32
ghostShadow.shadowOffset = NSSize(width: 0, height: -16)
ghostShadow.set()
NSColor.white.setFill()
ghost.fill()
NSGraphicsContext.restoreGraphicsState()

// Pass B: Ghost gradient (#FFFFFF -> #E5E2F7) + inner rim light
NSGraphicsContext.saveGraphicsState()
ghost.addClip()
NSGradient(
    starting: NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1),
    ending: NSColor(srgbRed: 0.898, green: 0.886, blue: 0.969, alpha: 1)
)!.draw(in: ghost.bounds, angle: -90)
NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.70).setStroke()
ghost.lineWidth = 4
ghost.stroke()
NSGraphicsContext.restoreGraphicsState()

// 3. Overhanging obsidian-indigo censor bar (520x92, overhangs ghost by 40pt per side)
let barRect = NSRect(x: 252, y: 500, width: 520, height: 92)
let bar = NSBezierPath(roundedRect: barRect, xRadius: 28, yRadius: 28)

// Bar drop shadow onto ghost
NSGraphicsContext.saveGraphicsState()
let barShadow = NSShadow()
barShadow.shadowColor = NSColor(srgbRed: 0.04, green: 0.02, blue: 0.14, alpha: 0.42)
barShadow.shadowBlurRadius = 22
barShadow.shadowOffset = NSSize(width: 0, height: -10)
barShadow.set()
NSColor(srgbRed: 0.10, green: 0.08, blue: 0.25, alpha: 1).setFill()
bar.fill()
NSGraphicsContext.restoreGraphicsState()

// Bar obsidian gradient + top specular rim
NSGraphicsContext.saveGraphicsState()
bar.addClip()
NSGradient(
    starting: NSColor(srgbRed: 0.169, green: 0.141, blue: 0.388, alpha: 1),
    ending: NSColor(srgbRed: 0.063, green: 0.051, blue: 0.161, alpha: 1)
)!.draw(in: barRect, angle: -90)
NSColor(srgbRed: 0.616, green: 0.580, blue: 1.0, alpha: 0.38).setStroke()
bar.lineWidth = 4
bar.stroke()
NSGraphicsContext.restoreGraphicsState()

// 4. Two bold glowing redaction slugs (survive down to 48px)
let slugGrad = NSGradient(
    starting: NSColor(srgbRed: 0.780, green: 0.761, blue: 1.0, alpha: 1),
    ending: NSColor(srgbRed: 0.557, green: 0.522, blue: 1.0, alpha: 1)
)!
let slug1 = NSBezierPath(roundedRect: NSRect(x: 362, y: 528, width: 190, height: 36), xRadius: 18, yRadius: 18)
let slug2 = NSBezierPath(roundedRect: NSRect(x: 574, y: 528, width: 88, height: 36), xRadius: 18, yRadius: 18)
slugGrad.draw(in: slug1, angle: 0)
slugGrad.draw(in: slug2, angle: 0)

NSGraphicsContext.restoreGraphicsState()

let cgImage = cg.makeImage()!
let rep = NSBitmapImageRep(cgImage: cgImage)
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output))
