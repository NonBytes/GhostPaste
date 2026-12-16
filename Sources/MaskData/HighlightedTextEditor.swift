import SwiftUI
import AppKit

enum ScrollSyncRole {
    case left
    case right
}

@MainActor
final class ScrollSyncCoordinator: NSObject {
    weak var left: NSScrollView?
    weak var right: NSScrollView?
    var isEnabled = true
    private var syncing = false

    static func syncedY(sourceOffset: CGFloat, sourceMax: CGFloat, targetMax: CGFloat) -> CGFloat {
        guard sourceMax > 0, targetMax > 0 else { return 0 }
        let fraction = min(1, max(0, sourceOffset / sourceMax))
        return fraction * targetMax
    }

    func attach(_ scroll: NSScrollView, role: ScrollSyncRole) {
        let alreadyAttached = (role == .left && left === scroll) || (role == .right && right === scroll)
        switch role {
        case .left: left = scroll
        case .right: right = scroll
        }
        guard !alreadyAttached else { return }
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(boundsChanged(_:)),
            name: NSView.boundsDidChangeNotification,
            object: scroll.contentView
        )
    }

    @objc private func boundsChanged(_ notification: Notification) {
        guard isEnabled, !syncing, let clip = notification.object as? NSClipView,
              let source = clip.enclosingScrollView else { return }
        let target: NSScrollView?
        if source === left { target = right }
        else if source === right { target = left }
        else { return }
        guard let target, let sourceDoc = source.documentView, let targetDoc = target.documentView else { return }
        syncing = true
        defer { syncing = false }
        let sourceMax = max(0, sourceDoc.bounds.height - clip.bounds.height)
        let targetMax = max(0, targetDoc.bounds.height - target.contentView.bounds.height)
        let nextY = Self.syncedY(sourceOffset: clip.bounds.origin.y, sourceMax: sourceMax, targetMax: targetMax)
        if abs(target.contentView.bounds.origin.y - nextY) > 0.5 {
            target.contentView.scroll(to: NSPoint(x: target.contentView.bounds.origin.x, y: nextY))
            target.reflectScrolledClipView(target.contentView)
        }
    }
}

final class MaskingNSTextView: NSTextView {
    var onMaskSelection: ((String) -> Void)?

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu()
        let selected = selectedValue()
        if !selected.isEmpty, onMaskSelection != nil {
            let item = NSMenuItem(title: "Add to custom mask", action: #selector(maskSelectedValue), keyEquivalent: "")
            item.target = self
            item.image = NSImage(systemSymbolName: "eye.slash", accessibilityDescription: nil)
            menu.insertItem(item, at: 0)
            menu.insertItem(.separator(), at: 1)
        }
        return menu
    }

    private func selectedValue() -> String {
        guard selectedRange().length > 0 else { return "" }
        return (string as NSString).substring(with: selectedRange())
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @objc private func maskSelectedValue() {
        let value = selectedValue()
        guard !value.isEmpty else { return }
        onMaskSelection?(value)
    }

    @MainActor static func scrollable(inset: CGFloat) -> (NSScrollView, MaskingNSTextView) {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        let textView = MaskingNSTextView()
        textView.textContainerInset = NSSize(width: inset, height: inset)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        scroll.documentView = textView
        return (scroll, textView)
    }
}

func clampedTextSelections(_ selections: [NSValue], maxLength: Int) -> [NSValue] {
    let valid = selections.filter { NSMaxRange($0.rangeValue) <= maxLength }
    return valid.isEmpty ? [NSValue(range: NSRange(location: 0, length: 0))] : valid
}

private func applyPlaceholderHighlights(to storage: NSMutableAttributedString, text: String,
                                        replacements: [MaskReplacement], fontSize: CGFloat, weight: NSFont.Weight) {
    let ns = text as NSString
    let bold = NSFont.monospacedSystemFont(ofSize: fontSize, weight: weight)
    for (index, entry) in replacements.enumerated() where entry.isMasked {
        let color = NSColor(MaskColors.color(at: index))
        let attrs: [NSAttributedString.Key: Any] = [
            .foregroundColor: color,
            .backgroundColor: color.withAlphaComponent(0.10),
            .font: bold
        ]
        var location = 0
        while location < ns.length {
            let found = ns.range(of: entry.replacement, range: NSRange(location: location, length: ns.length - location))
            guard found.location != NSNotFound else { break }
            storage.addAttributes(attrs, range: found)
            location = NSMaxRange(found)
        }
    }
}

struct MaskablePreviewText: NSViewRepresentable {
    let result: MaskResult
    let editedOutput: String?
    var scrollSync: ScrollSyncCoordinator? = nil
    var syncRole: ScrollSyncRole = .right
    let onMaskSelection: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let (scroll, textView) = MaskingNSTextView.scrollable(inset: 12)
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        scrollSync?.attach(scroll, role: syncRole)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        scrollSync?.attach(scroll, role: syncRole)
        guard let textView = scroll.documentView as? MaskingNSTextView else { return }
        textView.onMaskSelection = onMaskSelection
        let key = Coordinator.Key(text: result.text, masked: result.replacements.map(\.isMasked), edited: editedOutput)
        guard context.coordinator.lastKey != key else { return }
        context.coordinator.lastKey = key
        let next = buildAttributedString()
        let selections = textView.selectedRanges
        textView.textStorage?.setAttributedString(next)
        textView.selectedRanges = clampedTextSelections(selections, maxLength: next.length)
    }

    final class Coordinator {
        struct Key: Equatable {
            let text: String
            let masked: [Bool]
            let edited: String?
        }
        var lastKey: Key?
    }

    private func buildAttributedString() -> NSAttributedString {
        let regular = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        let bold = NSFont.monospacedSystemFont(ofSize: 13, weight: .bold)
        if let editedOutput {
            let output = NSMutableAttributedString(string: editedOutput, attributes: [
                .font: regular,
                .foregroundColor: NSColor.labelColor
            ])
            applyPlaceholderHighlights(to: output, text: editedOutput, replacements: result.replacements, fontSize: 13, weight: .bold)
            return output
        }
        if result.text.isEmpty {
            return NSAttributedString(string: "Masked text will appear here", attributes: [
                .font: regular,
                .foregroundColor: NSColor.secondaryLabelColor
            ])
        }
        let colors = Dictionary(uniqueKeysWithValues: result.replacements.enumerated().map {
            ($0.element.id, NSColor(MaskColors.color(at: $0.offset)))
        })
        let output = NSMutableAttributedString()
        for segment in result.segments {
            var attrs: [NSAttributedString.Key: Any] = [
                .font: regular,
                .foregroundColor: NSColor.labelColor
            ]
            if let id = segment.replacementID, let color = colors[id] {
                attrs[.foregroundColor] = color
                attrs[.backgroundColor] = color.withAlphaComponent(0.10)
                attrs[.font] = bold
            }
            output.append(NSAttributedString(string: segment.text, attributes: attrs))
        }
        return output
    }
}

struct HighlightedTextEditor: NSViewRepresentable {
    @Binding var text: String
    let replacements: [MaskReplacement]
    let fontSize: Double
    var scrollSync: ScrollSyncCoordinator? = nil
    var syncRole: ScrollSyncRole = .left
    var onMaskSelection: ((String) -> Void)? = nil

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeNSView(context: Context) -> NSScrollView {
        let (scroll, editor) = MaskingNSTextView.scrollable(inset: 14)
        editor.delegate = context.coordinator
        editor.isRichText = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.backgroundColor = .white
        scrollSync?.attach(scroll, role: syncRole)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        scrollSync?.attach(scroll, role: syncRole)
        let editor = scroll.documentView as! MaskingNSTextView
        editor.onMaskSelection = onMaskSelection
        if editor.string != text {
            let selections = editor.selectedRanges
            editor.string = text
            editor.selectedRanges = clampedTextSelections(selections, maxLength: (text as NSString).length)
        }
        context.coordinator.highlight(editor)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: HighlightedTextEditor
        init(parent: HighlightedTextEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let editor = notification.object as? NSTextView else { return }
            parent.text = editor.string
            highlight(editor)
        }

        func highlight(_ editor: NSTextView) {
            guard !editor.hasMarkedText(), let storage = editor.textStorage else { return }
            let range = NSRange(location: 0, length: storage.length)
            let base: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: parent.fontSize, weight: .regular),
                .foregroundColor: NSColor.labelColor
            ]
            storage.beginEditing()
            storage.setAttributes(base, range: range)
            applyPlaceholderHighlights(to: storage, text: editor.string, replacements: parent.replacements,
                                       fontSize: parent.fontSize, weight: .semibold)
            storage.endEditing()
            editor.typingAttributes = base
        }
    }
}
