import AppKit
import SwiftUI

struct UnmaskReplyView: View {
    @Environment(ProjectCoordinator.self) private var projects
    @Binding var mode: WorkspaceMode
    @Bindable var prefs: AppPreferences
    let resolveMappings: @MainActor () -> [UnmaskMapping]

    @State private var replyInput = ""
    @State private var copied = false
    @State private var mappingSearch = ""
    @State private var unmaskScrollSync = ScrollSyncCoordinator()

    private var activeMappings: [UnmaskMapping] {
        let resolved = resolveMappings()
        let base = resolved.isEmpty ? projects.projectMappings : resolved
        return base.sorted { $0.placeholder.localizedStandardCompare($1.placeholder) == .orderedAscending }
    }

    var body: some View {
        let currentMappings = activeMappings
        let currentResult = Masker.unmaskReply(replyInput, using: currentMappings)
        let restoredSet = Set(currentResult.restoredPlaceholders)
        return HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 20) {
                WorkspaceHeader(mode: $mode)
                WorkspaceSummaryBar(
                    originalTitle: "Active mappings",
                    originalValue: "\(currentMappings.count) placeholder\(currentMappings.count == 1 ? "" : "s")",
                    maskedTitle: "Matched in reply",
                    maskedValue: "\(currentResult.restoredCount) restored",
                    trailingTitle: "Restoration"
                ) {
                    Text("Local in-memory")
                        .font(.title3.bold())
                        .foregroundStyle(.white)
                }

                HStack(spacing: 16) {
                    inputColumn
                    outputColumn(for: currentResult)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                footer(for: currentResult)
            }
            .frame(maxWidth: .infinity)

            mappingsSidebar(mappings: currentMappings, restoredSet: restoredSet)
                .frame(width: Theme.sidebarWidth)
                .frame(maxHeight: .infinity)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            if replyInput.isEmpty,
               let clip = NSPasteboard.general.string(forType: .string),
               !clip.isEmpty,
               Masker.unmaskReply(clip, using: currentMappings).restoredCount > 0 {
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
            HighlightedTextEditor(
                text: $replyInput,
                replacements: [],
                fontSize: 13,
                scrollSync: unmaskScrollSync,
                syncRole: .left
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border.opacity(0.6)))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func outputColumn(for result: UnmaskReplyResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Restored output").font(.headline)
                Spacer()
                if !replyInput.isEmpty {
                    let unresolved = Masker.unresolvedPlaceholders(in: result.text)
                    if !unresolved.isEmpty {
                        Label("\(unresolved.count) unresolved", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Color.orange.opacity(0.14), in: Capsule())
                            .help("Unresolved placeholders: \(unresolved.joined(separator: ", "))")
                    }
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
            UnmaskRestoredTextView(
                attributedText: result.text.isEmpty
                    ? NSAttributedString(
                        string: "Paste an AI reply on the left to restore [SECRET_1], [EMAIL_1], [URL_1], etc.",
                        attributes: [
                            .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .regular),
                            .foregroundColor: NSColor.secondaryLabelColor
                        ]
                    )
                    : highlightedRestoredText(from: result.segments),
                cacheKey: result.text,
                scrollSync: unmaskScrollSync
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border.opacity(0.6)))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func highlightedRestoredText(from segments: [UnmaskTextSegment]) -> NSAttributedString {
        let baseFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        let boldFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .semibold)
        let baseAttrs: [NSAttributedString.Key: Any] = [
            .font: baseFont,
            .foregroundColor: NSColor.labelColor
        ]
        let restoredAttrs: [NSAttributedString.Key: Any] = [
            .font: boldFont,
            .foregroundColor: NSColor(Theme.blue),
            .backgroundColor: NSColor(Theme.blue).withAlphaComponent(0.14)
        ]
        let unresolvedAttrs: [NSAttributedString.Key: Any] = [
            .font: boldFont,
            .foregroundColor: NSColor.systemOrange,
            .backgroundColor: NSColor.systemOrange.withAlphaComponent(0.18)
        ]
        let combined = NSMutableAttributedString()
        for segment in segments {
            if segment.placeholder != nil {
                combined.append(NSAttributedString(string: segment.text, attributes: restoredAttrs))
            } else {
                let part = NSMutableAttributedString(string: segment.text, attributes: baseAttrs)
                let ns = segment.text as NSString
                for token in Masker.unresolvedPlaceholders(in: segment.text) {
                    var loc = 0
                    while loc < ns.length {
                        let found = ns.range(of: token, range: NSRange(location: loc, length: ns.length - loc))
                        guard found.location != NSNotFound else { break }
                        part.addAttributes(unresolvedAttrs, range: found)
                        loc = NSMaxRange(found)
                    }
                }
                combined.append(part)
            }
        }
        return combined
    }

    private func mappingsSidebar(mappings: [UnmaskMapping], restoredSet: Set<String>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 5) {
                Label("Active mappings", systemImage: "rectangle.stack")
                    .font(.headline)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                Text("\(mappings.count)")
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
            if !mappings.isEmpty {
                SearchField(prompt: "Filter mappings…", text: $mappingSearch)
            }
            Divider()
            if mappings.isEmpty {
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
                let filtered = mappings.filter { item in
                    matchesSidebarSearch(mappingSearch, in: item.placeholder, item.original, item.source)
                }
                if filtered.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 24))
                            .foregroundStyle(.secondary)
                        Text("No matching mappings")
                            .font(.subheadline.weight(.medium))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(filtered) { item in
                            mappingCard(item, matched: restoredSet.contains(item.placeholder))
                        }
                    }
                    .padding(20)
                }
                .padding(.horizontal, -20)
                }
            }
            Divider()
            HStack(spacing: 8) {
                Button("Import…", systemImage: "square.and.arrow.down", action: importMappings)
                    .buttonStyle(ActionButtonStyle())
                Button("Export…", systemImage: "square.and.arrow.up", action: { exportMappings(mappings) })
                    .buttonStyle(ActionButtonStyle())
                    .disabled(mappings.isEmpty)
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

    private func mappingCard(_ item: UnmaskMapping, matched: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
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
                .lineLimit(3)
        }
        .padding(12)
        .background(matched ? Theme.blue.opacity(0.04) : Theme.background.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(matched ? Theme.blue.opacity(0.6) : Theme.border.opacity(0.75), lineWidth: matched ? 1.5 : 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            unmaskScrollSync.revealMatch(original: item.placeholder, placeholder: item.original, focusRight: true)
        }
    }

    private func footer(for result: UnmaskReplyResult) -> some View {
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
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(result.text.isEmpty)
            }
        }
    }

    private func exportMappings(_ mappings: [UnmaskMapping]) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "GhostPaste-Mappings.json"
        panel.message = "Warning: This file contains unmasked original values. Store it securely."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? RulesStore.exportUnmaskData(mappings: mappings) else { return }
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
        var seen = Set(projects.projectMappings.map(\.placeholder))
        for item in imported where seen.insert(item.placeholder).inserted {
            projects.projectMappings.append(item)
        }
        projects.isDirty = true
    }
}

private struct UnmaskRestoredTextView: NSViewRepresentable {
    let attributedText: NSAttributedString
    let cacheKey: String
    var scrollSync: ScrollSyncCoordinator? = nil

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let (scroll, textView) = MaskingNSTextView.scrollable(inset: 12)
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.layoutManager?.allowsNonContiguousLayout = false
        scrollSync?.attach(scroll, role: .right)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        scrollSync?.attach(scroll, role: .right)
        guard let textView = scroll.documentView as? MaskingNSTextView else { return }
        guard context.coordinator.lastKey != cacheKey else { return }
        context.coordinator.lastKey = cacheKey
        if let storage = textView.textStorage {
            storage.beginEditing()
            storage.setAttributedString(attributedText)
            storage.endEditing()
        }
        if let layoutManager = textView.layoutManager, let textContainer = textView.textContainer {
            layoutManager.ensureLayout(for: textContainer)
        }
        textView.sizeToFit()
        scroll.reflectScrolledClipView(scroll.contentView)
        textView.needsDisplay = true
        scroll.contentView.needsDisplay = true
        (scroll.verticalRulerView as? LineNumberRulerView)?.refresh(forceRebuild: true)
    }

    final class Coordinator {
        var lastKey: String?
    }
}
