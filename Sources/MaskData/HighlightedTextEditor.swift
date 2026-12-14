import SwiftUI
import AppKit

struct HighlightedTextEditor: NSViewRepresentable {
    @Binding var text: String
    let replacements: [MaskReplacement]
    let fontSize: Double

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        let editor = scroll.documentView as! NSTextView
        editor.delegate = context.coordinator
        editor.isRichText = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.textContainerInset = NSSize(width: 14, height: 14)
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = false
        editor.autoresizingMask = [.width]
        editor.textContainer?.widthTracksTextView = true
        editor.backgroundColor = .white
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        let editor = scroll.documentView as! NSTextView
        if editor.string != text {
            let selections = editor.selectedRanges
            editor.string = text
            let length = (text as NSString).length
            editor.selectedRanges = selections.filter { NSMaxRange($0.rangeValue) <= length }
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
            for (index, entry) in parent.replacements.enumerated() where entry.isMasked {
                let color = NSColor(MaskColors.color(at: index))
                let regex = try! NSRegularExpression(pattern: NSRegularExpression.escapedPattern(for: entry.replacement))
                for match in regex.matches(in: editor.string, range: range) {
                    storage.addAttributes([
                        .foregroundColor: color,
                        .backgroundColor: color.withAlphaComponent(0.1),
                        .font: NSFont.monospacedSystemFont(ofSize: parent.fontSize, weight: .semibold)
                    ], range: match.range)
                }
            }
            storage.endEditing()
            editor.typingAttributes = base
        }
    }
}
