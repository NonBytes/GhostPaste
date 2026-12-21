import SwiftUI

struct EditablePlaceholderBar: View {
    let placeholder: String
    let originalValue: String
    let isMasked: Bool
    var displayText: String? = nil
    let canEdit: Bool
    let isCustom: Bool
    let color: Color
    let isPlaceholderInUse: (String, String) -> Bool
    let onSave: (String) -> Void
    let onReset: () -> Void

    @State private var editing = false
    @State private var draft = ""
    @State private var includeBrackets = true
    @FocusState private var focused: Bool

    private var normalizedDraft: String? {
        Masker.normalizedCustomPlaceholder(draft, includeBrackets: includeBrackets)
    }

    private var hasConflict: Bool {
        guard let normalized = normalizedDraft, normalized != placeholder else { return false }
        return isPlaceholderInUse(normalized, originalValue)
    }

    private var canSave: Bool {
        normalizedDraft != nil && !hasConflict
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if editing {
                HStack(spacing: 6) {
                    if includeBrackets {
                        Text("[")
                            .font(.system(.callout, design: .monospaced).weight(.semibold))
                            .foregroundStyle(color)
                    }
                    TextField("NAME", text: $draft)
                        .textFieldStyle(.plain)
                        .font(.system(.callout, design: .monospaced).weight(.semibold))
                        .foregroundStyle(color)
                        .focused($focused)
                        .onSubmit { commitEdit() }
                        .onExitCommand { cancelEdit() }
                    if includeBrackets {
                        Text("]")
                            .font(.system(.callout, design: .monospaced).weight(.semibold))
                            .foregroundStyle(color)
                    }
                    Spacer(minLength: 4)
                    if isCustom {
                        Button {
                            editing = false
                            onReset()
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Reset to default name")
                        .accessibilityLabel("Reset placeholder name")
                    }
                    Button { commitEdit() } label: {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.callout)
                            .foregroundStyle(canSave ? color : .secondary.opacity(0.4))
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSave)
                    .help("Save placeholder name")
                    .accessibilityLabel("Save placeholder name")
                    Button { cancelEdit() } label: {
                        Image(systemName: "xmark.circle")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Cancel")
                    .accessibilityLabel("Cancel rename")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(hasConflict ? Color.red.opacity(0.6) : color.opacity(0.45)))

                Toggle("Wrap with [ ]", isOn: $includeBrackets)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 2)

                if hasConflict {
                    Text("Already used by another value")
                        .font(.caption2)
                        .foregroundStyle(.red)
                }
            } else {
                HStack(spacing: 8) {
                    Image(systemName: isMasked ? "arrow.turn.down.right" : "eye")
                        .foregroundStyle(isMasked ? color : .secondary)
                    Text(isMasked ? (displayText ?? placeholder) : "Keep original")
                        .font(.system(.callout, design: .monospaced).weight(.semibold))
                        .foregroundStyle(isMasked ? color : .secondary)
                    Spacer(minLength: 4)
                    if canEdit {
                        let hasBrackets = placeholder.hasPrefix("[") && placeholder.hasSuffix("]")
                        Button { toggleBrackets() } label: {
                            Text("[ ]")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(hasBrackets ? color : .secondary.opacity(0.65))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(
                                    hasBrackets ? color.opacity(0.14) : Color.gray.opacity(0.10),
                                    in: RoundedRectangle(cornerRadius: 4)
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(hasBrackets ? "Remove [ ] brackets for this placeholder" : "Wrap this placeholder with [ ]")
                        .accessibilityLabel(hasBrackets ? "Remove brackets for \(placeholder)" : "Add brackets for \(placeholder)")

                        Button { beginEdit() } label: {
                            Image(systemName: "pencil")
                                .font(.caption)
                                .foregroundStyle(color.opacity(0.75))
                                .padding(4)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Rename placeholder")
                        .accessibilityLabel("Rename \(placeholder)")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(isMasked ? color.opacity(0.08) : Color.gray.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
                .contentShape(RoundedRectangle(cornerRadius: 7))
                .onTapGesture(count: 2) {
                    if canEdit { beginEdit() }
                }
            }
        }
        .onChange(of: canEdit) { _, editable in
            if !editable { editing = false }
        }
    }

    private func toggleBrackets() {
        let nextIncludeBrackets = !(placeholder.hasPrefix("[") && placeholder.hasSuffix("]"))
        guard let toggled = Masker.normalizedCustomPlaceholder(placeholder, includeBrackets: nextIncludeBrackets),
              toggled != placeholder else { return }
        if isPlaceholderInUse(toggled, originalValue) {
            beginEdit(includeBrackets: nextIncludeBrackets)
            return
        }
        onSave(toggled)
    }

    private func beginEdit(includeBrackets overrideBrackets: Bool? = nil) {
        includeBrackets = overrideBrackets ?? (placeholder.hasPrefix("[") && placeholder.hasSuffix("]"))
        var inner = placeholder
        if inner.hasPrefix("[") { inner.removeFirst() }
        if inner.hasSuffix("]") { inner.removeLast() }
        draft = inner
        editing = true
        Task { @MainActor in
            await Task.yield()
            focused = true
        }
    }

    private func commitEdit() {
        guard let normalized = normalizedDraft, !hasConflict else { return }
        editing = false
        if normalized != placeholder {
            onSave(normalized)
        }
    }

    private func cancelEdit() {
        editing = false
    }
}
