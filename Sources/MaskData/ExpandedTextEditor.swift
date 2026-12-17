import SwiftUI
import AppKit

struct ExpandedTextEditor: View {
    @State private var text: String
    @State private var fontSize: Double = 15
    @State private var stale = false
    @Binding var source: String
    @Binding var custom: String
    @Binding var automatic: Bool
    @Binding var rules: [RegexRule]
    @Binding var excluded: Set<String>
    private var result: MaskResult {
        Masker.mask(source, custom: custom, automatic: automatic, excluded: excluded, regexRules: rules)
    }
    let apply: (String) -> Bool
    let close: () -> Void
    let onCopy: () -> Void

    init(initialText: String, source: Binding<String>, custom: Binding<String>, automatic: Binding<Bool>, rules: Binding<[RegexRule]>, excluded: Binding<Set<String>>, apply: @escaping (String) -> Bool, close: @escaping () -> Void, onCopy: @escaping () -> Void) {
        _text = State(initialValue: initialText)
        _source = source
        _custom = custom
        _automatic = automatic
        _rules = rules
        _excluded = excluded
        self.apply = apply
        self.close = close
        self.onCopy = onCopy
    }

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Edit text for AI").font(.title2.bold())
                Spacer()
                Text("\(text.count) characters")
                    .font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Text("Font size")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .fixedSize()
                    Image(systemName: "textformat.size.smaller")
                        .font(.caption2).foregroundStyle(.secondary)
                    Slider(value: $fontSize, in: 12...24, step: 1)
                        .frame(width: 110)
                        .tint(Theme.blue)
                    Image(systemName: "textformat.size.larger")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("\(Int(fontSize))")
                        .font(.caption.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(Theme.blue)
                        .frame(width: 16, alignment: .leading)
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Theme.border))
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Font size \(Int(fontSize))")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: fontSize = min(24, fontSize + 1)
                    case .decrement: fontSize = max(12, fontSize - 1)
                    default: break
                    }
                }
            }
            Text("Edit the output directly. Changing the source, rules, or Mask switches regenerates the output and replaces manual edits.")
                .font(.caption).foregroundStyle(.secondary)
            HighlightedTextEditor(text: $text, replacements: result.replacements, fontSize: fontSize)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border))
            HStack {
                Text("Review before copying. Manual edits are not automatically masked again.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", action: close)
                    .buttonStyle(ActionButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Apply edits") {
                    if apply(text) { close() } else { stale = true }
                }.buttonStyle(ActionButtonStyle())
                Button("Apply & copy", systemImage: "doc.on.doc") {
                    guard apply(text) else { stale = true; return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    onCopy()
                    close()
                }.buttonStyle(ActionButtonStyle(primary: true))
            }
        }
        ComparisonView(replacements: result.replacements, excluded: $excluded)
            .frame(width: Theme.sidebarWidth)
        }
        .padding(24).frame(minWidth: 1060, minHeight: 560)
        .onChange(of: result.text) { _, newValue in text = newValue }
        .background(Theme.background).tint(Theme.blue)
        .alert("Source text has changed", isPresented: $stale) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Close and reopen this window to edit the latest output. Your draft remains here for manual selection and copying.")
        }
    }
}
