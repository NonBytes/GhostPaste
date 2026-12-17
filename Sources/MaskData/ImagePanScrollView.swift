import AppKit
import SwiftUI

// Keep the primary button available to SwiftUI's redaction gesture.
// Internal (not private) so ImagePanScrollViewTests can drive rightMouseDragged directly.
final class ImagePanNSScrollView: NSScrollView {
    var onZoom: ((CGFloat) -> Void)?

    override func rightMouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
    }

    override func rightMouseDragged(with event: NSEvent) {
        guard let documentView else { return }
        let clip = contentView
        let origin = Self.pannedOrigin(from: clip.bounds.origin, deltaX: event.deltaX, deltaY: event.deltaY,
            isFlipped: documentView.isFlipped)
        clip.scroll(to: clip.constrainBoundsRect(CGRect(origin: origin, size: clip.bounds.size)).origin)
        reflectScrolledClipView(clip)
    }

    override func rightMouseUp(with event: NSEvent) {}

    // Scrolling over the image zooms it instead of panning; right-drag (above) is the
    // pan gesture, so the scroll wheel/trackpad is free for this instead.
    override func scrollWheel(with event: NSEvent) {
        guard let onZoom else { super.scrollWheel(with: event); return }
        let delta = event.scrollingDeltaY != 0 ? event.scrollingDeltaY : event.deltaY
        guard delta != 0 else { return }
        onZoom(Self.zoomDelta(fromScrollDelta: delta))
    }

    // Pure so it is directly unit-testable without a WindowServer connection,
    // which synthetic NSEvent/CGEvent construction needs and a sandboxed test run lacks.
    static func pannedOrigin(from origin: CGPoint, deltaX: CGFloat, deltaY: CGFloat, isFlipped: Bool) -> CGPoint {
        CGPoint(x: origin.x - deltaX, y: origin.y + (isFlipped ? -deltaY : deltaY))
    }

    // Scrolling up (away from the user) zooms in, matching Maps/Figma-style wheel zoom.
    static func zoomDelta(fromScrollDelta delta: CGFloat) -> CGFloat {
        -delta * 0.01
    }
}

private final class ImagePanHostingView<Content: View>: NSHostingView<Content> {
    private var spacePanning = false

    private var isSpaceHeld: Bool {
        !(window?.firstResponder is NSTextView)
            && CGEventSource.keyState(.combinedSessionState, key: 49)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        if isSpaceHeld, bounds.contains(convert(point, from: superview)) {
            return self
        }
        return super.hitTest(point)
    }

    override func mouseDown(with event: NSEvent) {
        if isSpaceHeld {
            spacePanning = true
            NSCursor.closedHand.push()
            enclosingScrollView?.rightMouseDown(with: event)
            return
        }
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        if spacePanning {
            enclosingScrollView?.rightMouseDragged(with: event)
            return
        }
        super.mouseDragged(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        if spacePanning {
            spacePanning = false
            NSCursor.pop()
            enclosingScrollView?.rightMouseUp(with: event)
            return
        }
        super.mouseUp(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        enclosingScrollView?.rightMouseDown(with: event)
    }
    override func rightMouseDragged(with event: NSEvent) {
        enclosingScrollView?.rightMouseDragged(with: event)
    }
    override func rightMouseUp(with event: NSEvent) {
        enclosingScrollView?.rightMouseUp(with: event)
    }
}

struct ImagePanScrollView<Content: View>: NSViewRepresentable {
    let content: Content
    let contentSize: CGSize
    var onZoom: ((CGFloat) -> Void)? = nil

    init(contentSize: CGSize, onZoom: ((CGFloat) -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.contentSize = contentSize
        self.onZoom = onZoom
        self.content = content()
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = ImagePanNSScrollView()
        scroll.hasHorizontalScroller = true
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        // Give the embedded hosting surface its own opaque, clipped viewport.
        // Transparent backing stores can retain surrounding UI during live resize.
        scroll.drawsBackground = true
        scroll.backgroundColor = .white
        scroll.clipsToBounds = true
        scroll.contentView.clipsToBounds = true
        scroll.onZoom = onZoom
        let host = ImagePanHostingView(rootView: content)
        // The image geometry owns this size, not the hosting view's intrinsic size.
        host.sizingOptions = []
        host.clipsToBounds = true
        host.setFrameSize(contentSize)
        scroll.documentView = host
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        (scroll as? ImagePanNSScrollView)?.onZoom = onZoom
        guard let host = scroll.documentView as? ImagePanHostingView<Content> else { return }
        host.rootView = content
        if host.frame.size != contentSize { host.setFrameSize(contentSize) }
    }
}
