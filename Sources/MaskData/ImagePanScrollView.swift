import AppKit
import SwiftUI

// Keep the primary button available to SwiftUI's redaction gesture.
private final class ImagePanNSScrollView: NSScrollView {
    override func rightMouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
    }

    override func rightMouseDragged(with event: NSEvent) {
        guard let documentView else { return }
        let clip = contentView
        var origin = clip.bounds.origin
        origin.x -= event.deltaX
        origin.y += documentView.isFlipped ? -event.deltaY : event.deltaY
        clip.scroll(to: clip.constrainBoundsRect(CGRect(origin: origin, size: clip.bounds.size)).origin)
        reflectScrolledClipView(clip)
    }

    override func rightMouseUp(with event: NSEvent) {}
}

private final class ImagePanHostingView<Content: View>: NSHostingView<Content> {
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

    init(contentSize: CGSize, @ViewBuilder content: () -> Content) {
        self.contentSize = contentSize
        self.content = content()
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = ImagePanNSScrollView()
        scroll.hasHorizontalScroller = true
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.documentView = ImagePanHostingView(rootView: content)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let host = scroll.documentView as? ImagePanHostingView<Content> else { return }
        host.rootView = content
        if host.frame.size != contentSize { host.setFrameSize(contentSize) }
    }
}
