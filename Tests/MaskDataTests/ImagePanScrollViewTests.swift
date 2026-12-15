import Testing
import AppKit
@testable import MaskData

// Right-drag pan cannot be driven through GUI automation (no synthetic right-button-drag
// primitive exists for either background or full-screen computer-use tooling), and a
// CGEvent-backed NSEvent crashes in this sandboxed test environment (it needs a WindowServer
// connection, like Vision's CVPixelBuffer creation does). So the pan math
// ImagePanNSScrollView.rightMouseDragged uses is exercised directly here instead.

@MainActor
@Test func rightDragPansContentOppositeToCursorMovementAndIsReversible() {
    let start = CGPoint(x: 150, y: 150)

    let afterDrag = ImagePanNSScrollView.pannedOrigin(from: start, deltaX: 30, deltaY: 10, isFlipped: true)
    #expect(afterDrag.x == start.x - 30)
    #expect(afterDrag.y == start.y - 10) // flipped: dragging down moves origin up, following the cursor

    let afterReturn = ImagePanNSScrollView.pannedOrigin(from: afterDrag, deltaX: -30, deltaY: -10, isFlipped: true)
    #expect(afterReturn == start)
}

@MainActor
@Test func rightDragRespectsNonFlippedDocumentsToo() {
    let start = CGPoint(x: 150, y: 150)
    let afterDrag = ImagePanNSScrollView.pannedOrigin(from: start, deltaX: 30, deltaY: 10, isFlipped: false)
    #expect(afterDrag.x == start.x - 30)
    #expect(afterDrag.y == start.y + 10)
}

@MainActor
@Test func scrollingUpZoomsInAndScrollingDownZoomsOut() {
    #expect(ImagePanNSScrollView.zoomDelta(fromScrollDelta: -10) > 0)
    #expect(ImagePanNSScrollView.zoomDelta(fromScrollDelta: 10) < 0)
    #expect(ImagePanNSScrollView.zoomDelta(fromScrollDelta: 0) == 0)
}

