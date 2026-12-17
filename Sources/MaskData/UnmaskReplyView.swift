import AppKit
import SwiftUI

struct UnmaskReplyView: View {
    @Bindable var prefs: AppPreferences
    let resolveMappings: @MainActor () -> [UnmaskMapping]

    @State private var replyInput = ""
    @State private var copied = false

    private var activeMappings: [UnmaskMapping] {
        let resolved = resolveMappings()
        return resolved.isEmpty ? prefs.lastUnmaskMappings : resolved
    }

    private var result: UnmaskReplyResult {
        Masker.unmaskReply(replyInput, using: activeMappings)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            inputCard
            outputCard
            footer
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.background)
        .onAppear {
            if replyInput.isEmpty,
               let clip = NSPasteboard.general.string(forType: .string),
               !clip.isEmpty,
               Masker.unmaskReply(clip, using: activeMappings).restoredCount > 0 {
                replyInput = clip
            }
        }
        .onChange(of: replyInput) { copied = false }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Unmask AI Reply")
                    .font(.title3.bold())
                Text("Paste an AI reply containing placeholders like [SECRET_1] or [URL_1] to restore original values locally.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            let count = activeMappings.count
            Text("\(count) placeholder\(count == 1 ? "" : "s") ready")
                .font(.caption.weight(.semibold))
                .foregroundStyle(count > 0 ? Theme.blue : .secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background((count > 0 ? Theme.blue : Color.secondary).opacity(0.12), in: Capsule())
        }
    }

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("AI reply (with placeholders)")
                    .font(.headline)
                Spacer()
                Button("Paste from clipboard", systemImage: "doc.on.clipboard") {
                    if let text = NSPasteboard.general.string(forType: .string) {
                        replyInput = text
                    }
                }
                .buttonStyle(ActionButtonStyle())
                Button("Clear", systemImage: "xmark.circle") {
                    replyInput = ""
                }
                .buttonStyle(ActionButtonStyle())
                .disabled(replyInput.isEmpty)
            }
            TextEditor(text: $replyInput)
                .font(.system(size: 13, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(8)
                .frame(minHeight: 160, maxHeight: .infinity)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border.opacity(0.75)))
        }
    }

    private var outputCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Restored output")
                    .font(.headline)
                Spacer()
                if !replyInput.isEmpty {
                    let restored = result.restoredCount
                    Text(restored > 0
                         ? "Restored \(restored) placeholder\(restored == 1 ? "" : "s")"
                         : "No placeholders matched")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(restored > 0 ? Theme.blue : .secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background((restored > 0 ? Theme.blue : Color.secondary).opacity(0.12), in: Capsule())
                }
            }
            ScrollView {
                Text(result.text.isEmpty ? "Restored text will appear here." : result.text)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(result.text.isEmpty ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(10)
            }
            .frame(minHeight: 160, maxHeight: .infinity)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border.opacity(0.75)))
        }
    }

    private var footer: some View {
        HStack {
            Label("All restoration stays in memory on your Mac.", systemImage: "lock.shield")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            Button(copied ? "Copied" : "Copy restored", systemImage: copied ? "checkmark" : "doc.on.doc") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(result.text, forType: .string)
                copied = true
            }
            .buttonStyle(ActionButtonStyle(primary: true))
            .keyboardShortcut("c")
            .disabled(result.text.isEmpty)
        }
    }
}
