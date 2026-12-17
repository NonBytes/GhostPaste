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
    private var lastRevealKey: String?
    private var lastRevealLocation = 0

    @MainActor
    func revealMatch(original: String, placeholder: String, focusRight: Bool = false) {
        guard !original.isEmpty else { return }
        let searchKey = focusRight ? placeholder : original
        let searchFrom: Int
        if lastRevealKey == searchKey {
            searchFrom = lastRevealLocation
        } else {
            lastRevealKey = searchKey
            searchFrom = 0
        }

        if let leftView = left?.documentView as? NSTextView {
            let nsLeft = leftView.string as NSString
            let start = focusRight ? 0 : min(searchFrom, nsLeft.length)
            var range = nsLeft.range(of: original, options: [], range: NSRange(location: start, length: max(0, nsLeft.length - start)))
            if range.location == NSNotFound, start > 0 {
                range = nsLeft.range(of: original)
            }
            if range.location != NSNotFound {
                if !focusRight {
                    lastRevealLocation = range.location + range.length
                    leftView.window?.makeFirstResponder(leftView)
                    leftView.setSelectedRange(range)
                }
                leftView.scrollRangeToVisible(range)
                leftView.showFindIndicator(for: range)
            }
        }

        if let rightView = right?.documentView as? NSTextView {
            let nsRight = rightView.string as NSString
            let start = focusRight ? min(searchFrom, nsRight.length) : 0
            var range = nsRight.range(of: placeholder, options: [], range: NSRange(location: start, length: max(0, nsRight.length - start)))
            if range.location == NSNotFound, start > 0 {
                range = nsRight.range(of: placeholder)
            }
            if range.location == NSNotFound {
                range = nsRight.range(of: original)
            }
            if range.location != NSNotFound {
                if focusRight {
                    lastRevealLocation = range.location + range.length
                    rightView.window?.makeFirstResponder(rightView)
                    rightView.setSelectedRange(range)
                }
                rightView.scrollRangeToVisible(range)
                rightView.showFindIndicator(for: range)
            }
        }
    }

    @MainActor
    func scrollToTop() {
        Task { @MainActor in
            await Task.yield()
            if let leftView = left?.documentView as? NSTextView {
                leftView.setSelectedRange(NSRange(location: 0, length: 0))
                leftView.scrollRangeToVisible(NSRange(location: 0, length: 0))
            }
            if let rightView = right?.documentView as? NSTextView {
                rightView.setSelectedRange(NSRange(location: 0, length: 0))
                rightView.scrollRangeToVisible(NSRange(location: 0, length: 0))
            }
        }
    }

    @MainActor
    @discardableResult
    func findText(_ query: String, forward: Bool = true) -> (current: Int, total: Int) {
        guard !query.isEmpty else { return (0, 0) }
        let rightView = right?.documentView as? NSTextView
        let leftView = left?.documentView as? NSTextView
        let activeView: NSTextView? = (rightView?.window?.firstResponder === rightView) ? rightView : (leftView ?? rightView)
        guard let targetView = activeView else { return (0, 0) }

        let ns = targetView.string as NSString
        guard ns.length > 0 else { return (0, 0) }
        var matches: [NSRange] = []
        var searchLoc = 0
        while searchLoc < ns.length {
            let found = ns.range(of: query, options: [.caseInsensitive], range: NSRange(location: searchLoc, length: ns.length - searchLoc))
            guard found.location != NSNotFound, found.length > 0 else { break }
            matches.append(found)
            searchLoc = NSMaxRange(found)
        }
        guard !matches.isEmpty else { return (0, 0) }

        let sel = targetView.selectedRange()
        let chosenIndex: Int
        if forward {
            if let exact = matches.firstIndex(where: { $0 == sel }) {
                chosenIndex = (exact + 1) % matches.count
            } else if let next = matches.firstIndex(where: { $0.location >= NSMaxRange(sel) }) {
                chosenIndex = next
            } else {
                chosenIndex = 0
            }
        } else {
            if let exact = matches.firstIndex(where: { $0 == sel }) {
                chosenIndex = (exact - 1 + matches.count) % matches.count
            } else if let prev = matches.lastIndex(where: { $0.location < sel.location }) {
                chosenIndex = prev
            } else {
                chosenIndex = matches.count - 1
            }
        }

        let found = matches[chosenIndex]
        targetView.setSelectedRange(found)
        targetView.scrollRangeToVisible(found)
        targetView.showFindIndicator(for: found)
        return (chosenIndex + 1, matches.count)
    }

    @MainActor
    func jumpToLine(_ line: Int) {
        for view in [left?.documentView as? NSTextView, right?.documentView as? NSTextView].compactMap({ $0 }) {
            let range = Self.lineRange(forOneBasedLine: line, in: view.string)
            view.setSelectedRange(NSRange(location: range.location, length: 0))
            view.scrollRangeToVisible(range)
            if range.length > 0 {
                view.showFindIndicator(for: range)
            }
        }
    }

    nonisolated static func lineRange(forOneBasedLine line: Int, in text: String) -> NSRange {
        let ns = text as NSString
        guard ns.length > 0 else { return NSRange(location: 0, length: 0) }
        let targetLine = max(1, line)
        var currentLine = 1
        var lineStart = 0
        var idx = 0
        while idx < ns.length && currentLine < targetLine {
            if ns.character(at: idx) == 0x0A {
                currentLine += 1
                lineStart = idx + 1
            }
            idx += 1
        }
        var lineEnd = lineStart
        while lineEnd < ns.length && ns.character(at: lineEnd) != 0x0A {
            lineEnd += 1
        }
        return NSRange(location: lineStart, length: max(0, lineEnd - lineStart))
    }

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
    var onBeforePaste: (() -> Void)?
    // Lets a toolbar button elsewhere act on "whatever is currently selected", for people who
    // don't reach for right-click: it's handed this view itself, so it can later call
    // maskCurrentSelection() on it directly and get the exact same collapse-the-selection
    // behavior as the context-menu path, instead of reimplementing it against stale state.
    var onSelectionChange: ((String, MaskingNSTextView) -> Void)?

    override func paste(_ sender: Any?) {
        onBeforePaste?()
        super.paste(sender)
    }

    override func pasteAsPlainText(_ sender: Any?) {
        onBeforePaste?()
        super.pasteAsPlainText(sender)
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        // Skip the (substring + trim) cost of selectedValue() on every in-between tick of a drag
        // selection; only the value once the drag settles is ever used.
        guard !stillSelecting else { return }
        onSelectionChange?(selectedValue(), self)
    }

    // A plain, short menu instead of AppKit's full text-editing menu (Siri, Look Up, Translate,
    // Search With Google, Share, Font, Spelling, Substitutions, Speech, Services, ...), which
    // buries the one action this view actually adds among a dozen rarely-used system ones.
    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        let hasSelection = !selectedValue().isEmpty
        if hasSelection, onMaskSelection != nil {
            let item = NSMenuItem(title: "Add to custom mask", action: #selector(maskCurrentSelection), keyEquivalent: "")
            item.target = self
            item.image = NSImage(systemSymbolName: "eye.slash", accessibilityDescription: nil)
            menu.addItem(item)
            menu.addItem(.separator())
        }
        if isEditable, hasSelection {
            menu.addItem(withTitle: "Cut", action: #selector(cut(_:)), keyEquivalent: "")
        }
        if hasSelection {
            menu.addItem(withTitle: "Copy", action: #selector(copy(_:)), keyEquivalent: "")
        }
        if isEditable {
            menu.addItem(withTitle: "Paste", action: #selector(paste(_:)), keyEquivalent: "")
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Select All", action: #selector(selectAll(_:)), keyEquivalent: "")
        return menu
    }

    private func selectedValue() -> String {
        guard selectedRange().length > 0 else { return "" }
        return (string as NSString).substring(with: selectedRange())
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func selectedText() -> String {
        let ns = string as NSString
        let range = selectedRange()
        guard range.location != NSNotFound, range.length > 0, range.location + range.length <= ns.length else {
            return ""
        }
        return ns.substring(with: range)
    }

    @objc func maskCurrentSelection() {
        let value = selectedValue()
        guard !value.isEmpty else { return }
        let collapsedAt = selectedRange().location
        onMaskSelection?(value)
        // The text that follows this point is about to become a mask placeholder, which is
        // usually shorter than what was selected; collapsing to its start keeps the caret valid.
        setSelectedRange(NSRange(location: min(collapsedAt, (string as NSString).length), length: 0))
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
        let ruler = LineNumberRulerView(scrollView: scroll, textView: textView)
        scroll.verticalRulerView = ruler
        scroll.hasVerticalRuler = true
        scroll.rulersVisible = true
        return (scroll, textView)
    }
}

@MainActor
final class LineNumberRulerView: NSRulerView {
    private weak var textView: NSTextView?
    private var lastTextLength = -1
    private var lineStartOffsets: [Int] = [0]

    init(scrollView: NSScrollView, textView: NSTextView) {
        self.textView = textView
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        self.clientView = textView
        self.ruleThickness = 38
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(textDidChange),
            name: NSText.didChangeNotification,
            object: textView
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(refresh),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(refresh),
            name: NSView.frameDidChangeNotification,
            object: textView
        )
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    @objc private func textDidChange() {
        refresh(forceRebuild: true)
    }

    @objc func refresh(forceRebuild: Bool = false) {
        updateLineCacheIfNeeded(force: forceRebuild)
        needsDisplay = true
    }

    private func updateLineCacheIfNeeded(force: Bool = false) {
        guard let textView else { return }
        let length = (textView.string as NSString).length
        guard force || length != lastTextLength else { return }
        lastTextLength = length
        var offsets: [Int] = [0]
        var idx = 0
        for unit in textView.string.utf16 {
            idx += 1
            if unit == 0x0A {
                offsets.append(idx)
            }
        }
        lineStartOffsets = offsets
        let digits = String(max(1, offsets.count)).count
        let desired = max(38, CGFloat(digits) * 8 + 16)
        if abs(ruleThickness - desired) > 0.5 {
            ruleThickness = desired
        }
    }

    private func startingLineNumber(forUTF16Offset offset: Int) -> Int {
        var lo = 0
        var hi = lineStartOffsets.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if lineStartOffsets[mid] <= offset {
                lo = mid
            } else {
                hi = mid - 1
            }
        }
        return lineStartOffsets[lo] == offset ? (lo + 1) : (lo + 2)
    }

    override func draw(_ dirtyRect: NSRect) {
        drawHashMarksAndLabels(in: dirtyRect)
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        NSColor.black.withAlphaComponent(0.012).setFill()
        rect.fill()

        let borderRect = NSRect(x: bounds.maxX - 1, y: rect.minY, width: 1, height: rect.height)
        NSColor.black.withAlphaComponent(0.07).setFill()
        borderRect.fill()

        guard let textView,
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer,
              let scrollView else { return }

        let visibleRect = scrollView.contentView.bounds
        let glyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
        guard glyphRange.location != NSNotFound else { return }

        let nsString = textView.string as NSString
        let firstChar = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil).location
        updateLineCacheIfNeeded()
        var lineNumber = startingLineNumber(forUTF16Offset: firstChar)

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular),
            .foregroundColor: NSColor.secondaryLabelColor.withAlphaComponent(0.75)
        ]

        var glyphIndex = glyphRange.location
        let maxGlyph = NSMaxRange(glyphRange)
        while glyphIndex < maxGlyph {
            var lineGlyphRange = NSRange()
            let lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: &lineGlyphRange)
            let charRange = layoutManager.characterRange(forGlyphRange: lineGlyphRange, actualGlyphRange: nil)
            let isLogicalLineStart = charRange.location == 0 || nsString.character(at: charRange.location - 1) == 0x0A
            if isLogicalLineStart {
                let y = lineRect.minY + textView.textContainerInset.height - visibleRect.origin.y
                let label = "\(lineNumber)" as NSString
                let size = label.size(withAttributes: attrs)
                let drawPoint = NSPoint(
                    x: ruleThickness - size.width - 8,
                    y: y + (lineRect.height - size.height) / 2
                )
                label.draw(at: drawPoint, withAttributes: attrs)
                lineNumber += 1
            }
            glyphIndex = NSMaxRange(lineGlyphRange)
        }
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
    var onSelectionChange: ((String, MaskingNSTextView) -> Void)? = nil

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let (scroll, textView) = MaskingNSTextView.scrollable(inset: 12)
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.layoutManager?.allowsNonContiguousLayout = false
        scrollSync?.attach(scroll, role: syncRole)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        scrollSync?.attach(scroll, role: syncRole)
        guard let textView = scroll.documentView as? MaskingNSTextView else { return }
        textView.onSelectionChange = onSelectionChange
        textView.onMaskSelection = onMaskSelection
        let key = Coordinator.Key(text: result.text, masked: result.replacements.map(\.isMasked), edited: editedOutput)
        guard context.coordinator.lastKey != key else { return }
        context.coordinator.lastKey = key
        let next = buildAttributedString()
        let selections = textView.selectedRanges
        if let storage = textView.textStorage {
            storage.beginEditing()
            storage.setAttributedString(next)
            storage.endEditing()
        }
        if let layoutManager = textView.layoutManager, let textContainer = textView.textContainer {
            layoutManager.ensureLayout(for: textContainer)
        }
        textView.sizeToFit()
        textView.selectedRanges = clampedTextSelections(selections, maxLength: next.length)
        scroll.reflectScrolledClipView(scroll.contentView)
        textView.needsDisplay = true
        scroll.contentView.needsDisplay = true
        (scroll.verticalRulerView as? LineNumberRulerView)?.refresh(forceRebuild: true)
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
        let byID = Dictionary(uniqueKeysWithValues: result.replacements.map { ($0.id, $0) })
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
            if let id = segment.replacementID,
               let entry = byID[id],
               entry.isMasked {
                let pad = Self.collapsedLinePadding(original: entry.original, rendered: segment.text)
                if !pad.isEmpty {
                    output.append(NSAttributedString(string: pad, attributes: [
                        .font: regular,
                        .foregroundColor: NSColor.labelColor
                    ]))
                }
            }
        }
        return output
    }

    nonisolated static func collapsedLinePadding(original: String, rendered: String) -> String {
        let originalNewlines = original.utf16.reduce(into: 0) { if $1 == 0x0A { $0 += 1 } }
        let renderedNewlines = rendered.utf16.reduce(into: 0) { if $1 == 0x0A { $0 += 1 } }
        guard originalNewlines > renderedNewlines else { return "" }
        return String(repeating: "\n", count: originalNewlines - renderedNewlines)
    }
}

struct HighlightedTextEditor: NSViewRepresentable {
    @Binding var text: String
    let replacements: [MaskReplacement]
    let fontSize: Double
    var scrollSync: ScrollSyncCoordinator? = nil
    var syncRole: ScrollSyncRole = .left
    var onMaskSelection: ((String) -> Void)? = nil
    var onSelectionChange: ((String, MaskingNSTextView) -> Void)? = nil
    var onBeforePaste: (() -> Void)? = nil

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
        editor.onSelectionChange = onSelectionChange
        editor.onBeforePaste = onBeforePaste
        if editor.string != text {
            let selections = editor.selectedRanges
            editor.string = text
            editor.selectedRanges = clampedTextSelections(selections, maxLength: (text as NSString).length)
        }
        context.coordinator.highlight(editor)
        (scroll.verticalRulerView as? LineNumberRulerView)?.refresh(forceRebuild: true)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: HighlightedTextEditor
        // Re-applying attributes over the whole range on every SwiftUI re-render (most of which
        // have nothing to do with this editor's text or highlights) was enough to make AppKit
        // occasionally skip repainting the view until the next scroll. Skipping the no-op case
        // avoids that, rather than papering over it with a forced redisplay.
        private var lastHighlightKey: HighlightKey?
        init(parent: HighlightedTextEditor) { self.parent = parent }

        struct HighlightKey: Equatable {
            let text: String
            // A combined hash rather than an array of interpolated strings: cheaper to build on
            // every call, since most calls find nothing changed and do no other work.
            let signatureHash: Int
        }

        func textDidChange(_ notification: Notification) {
            guard let editor = notification.object as? NSTextView else { return }
            parent.text = editor.string
            highlight(editor)
        }

        func highlight(_ editor: NSTextView) {
            var hasher = Hasher()
            for entry in parent.replacements {
                hasher.combine(entry.id)
                hasher.combine(entry.replacement)
                hasher.combine(entry.isMasked)
            }
            let key = HighlightKey(text: editor.string, signatureHash: hasher.finalize())
            guard key != lastHighlightKey else { return }
            guard !editor.hasMarkedText(), let storage = editor.textStorage else { return }
            lastHighlightKey = key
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
