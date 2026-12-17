import AppKit
import SwiftUI

@MainActor
final class QuickMaskHUD {
    static let shared = QuickMaskHUD()

    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?

    func show(_ message: String, isWarning: Bool = false) {
        hideTask?.cancel()
        panel?.orderOut(nil)

        let content = HStack(spacing: 8) {
            Image(systemName: isWarning ? "exclamationmark.circle.fill" : "eye.slash.circle.fill")
                .foregroundStyle(isWarning ? Color.orange : Theme.blue)
            Text(message)
                .font(.callout.weight(.semibold))
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.96), in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.12)))

        let hosting = NSHostingView(rootView: content)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        let size = hosting.fittingSize
        let screenFrame = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let origin = NSPoint(
            x: screenFrame.midX - size.width / 2,
            y: screenFrame.maxY - size.height - 28
        )

        let newPanel = NSPanel(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        newPanel.isFloatingPanel = true
        newPanel.level = .statusBar
        newPanel.backgroundColor = .clear
        newPanel.isOpaque = false
        newPanel.hasShadow = true
        newPanel.ignoresMouseEvents = true
        newPanel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        newPanel.contentView = hosting
        newPanel.alphaValue = 1
        newPanel.orderFrontRegardless()
        panel = newPanel

        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled, let self, let activePanel = self.panel else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.25
                activePanel.animator().alphaValue = 0
            }, completionHandler: {
                Task { @MainActor in
                    activePanel.orderOut(nil)
                    if self.panel === activePanel { self.panel = nil }
                }
            })
        }
    }
}
