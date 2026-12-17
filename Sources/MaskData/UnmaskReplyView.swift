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

    private var restoredSet: Set<String> {
        Set(result.restoredPlaceholders)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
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
            .frame(maxWidth: .infinity)

            mappingsSidebar
                .frame(width: Theme.sidebarWidth)
                .frame(maxHeight: .infinity)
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
            .frame(minHeight: 30)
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
            .frame(minHeight: 30)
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

    private var mappingsSidebar: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 5) {
                Label("Active mappings", systemImage: "rectangle.stack")
                    .font(.headline)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                Text("\(activeMappings.count)")
                    .font(.caption.bold())
                    .foregroundStyle(Theme.blue)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Theme.blue.opacity(0.1), in: Capsule())
            }
            Text("Combined placeholders from Text and Image so you can verify restored values.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Divider()
            if activeMappings.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "arrow.uturn.backward.circle")
                        .font(.system(size: 30))
                        .foregroundStyle(Theme.blue.opacity(0.6))
                    Text("No active placeholders yet")
                        .font(.headline)
                    Text("Mask text or an image first to see mappings here")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(activeMappings) { item in
                            mappingCard(item)
                        }
                    }
                    .padding(20)
                }
                .padding(.horizontal, -20)
            }
            Divider()
            HStack(spacing: 8) {
                Button("Import…", systemImage: "square.and.arrow.down", action: importMappings)
                    .buttonStyle(ActionButtonStyle())
                Button("Export…", systemImage: "square.and.arrow.up", action: exportMappings)
                    .buttonStyle(ActionButtonStyle())
                    .disabled(activeMappings.isEmpty)
                Spacer(minLength: 0)
            }
            Label("Matched placeholders in reply are highlighted", systemImage: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.white, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.border.opacity(0.85)))
    }

    private func mappingCard(_ item: UnmaskMapping) -> some View {
        let matched = restoredSet.contains(item.placeholder)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(item.placeholder)
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.blue)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Theme.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                if !item.source.isEmpty {
                    Text(item.source)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.secondary.opacity(0.1), in: Capsule())
                }
                Spacer(minLength: 0)
                if matched {
                    Label("Matched", systemImage: "checkmark.circle.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.blue)
                }
            }
            Text("Original value")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(item.original)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .lineLimit(3)
        }
        .padding(12)
        .background(matched ? Theme.blue.opacity(0.04) : Theme.background.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(matched ? Theme.blue.opacity(0.6) : Theme.border.opacity(0.75), lineWidth: matched ? 1.5 : 1)
        )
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

    private func exportMappings() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "GhostPaste-Mappings.json"
        panel.message = "Warning: This file contains unmasked original values. Store it securely."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? RulesStore.exportUnmaskData(mappings: activeMappings) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private func importMappings() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? Data(contentsOf: url),
              let imported = try? RulesStore.importUnmaskMappings(from: data),
              !imported.isEmpty else { return }
        var seen = Set(prefs.lastUnmaskMappings.map(\.placeholder))
        for item in imported where seen.insert(item.placeholder).inserted {
            prefs.lastUnmaskMappings.append(item)
        }
    }
}
