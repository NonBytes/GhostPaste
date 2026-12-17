import AppKit
import SwiftUI

struct UnmaskReplyView: View {
    @Binding var mode: WorkspaceMode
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
        VStack(alignment: .leading, spacing: 20) {
            WorkspaceHeader(mode: $mode)
            WorkspaceSummaryBar(
                originalTitle: "Active mappings",
                originalValue: "\(activeMappings.count) placeholder\(activeMappings.count == 1 ? "" : "s")",
                maskedTitle: "Matched in reply",
                maskedValue: "\(result.restoredCount) restored",
                trailingTitle: "Restoration"
            ) {
                Text("Local in-memory")
                    .font(.title3.bold())
                    .foregroundStyle(.white)
            }

            HStack(spacing: 16) {
                inputColumn
                outputColumn
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            footer
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    private var inputColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("AI reply (with placeholders)").font(.headline)
                Spacer()
                Button("Paste from clipboard", systemImage: "doc.on.clipboard") {
                    if let text = NSPasteboard.general.string(forType: .string) {
                        replyInput = text
                    }
                }
                .buttonStyle(ActionButtonStyle())
            }
            TextEditor(text: $replyInput)
                .font(.system(size: 13, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(10)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border.opacity(0.6)))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var outputColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Restored output").font(.headline)
                Spacer()
                if !replyInput.isEmpty {
                    let restored = result.restoredCount
                    Text(restored > 0 ? "\(restored) restored" : "0 matched")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(restored > 0 ? Theme.blue : .secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background((restored > 0 ? Theme.blue : Color.secondary).opacity(0.12), in: Capsule())
                }
            }
            ScrollView {
                Text(result.text.isEmpty ? "Paste an AI reply on the left to restore [SECRET_1], [EMAIL_1], [URL_1], etc." : result.text)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(result.text.isEmpty ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border.opacity(0.6)))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var footer: some View {
        HStack {
            Label("All restoration stays in memory on your Mac.", systemImage: "lock.shield")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            HStack(spacing: 10) {
                Button("Clear", systemImage: "trash", role: .destructive) {
                    replyInput = ""
                    copied = false
                }
                .buttonStyle(ActionButtonStyle())
                .disabled(replyInput.isEmpty)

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
}
