import SwiftUI

struct DetectedValuesTableView: View {
    let replacements: [MaskReplacement]
    @Binding var excluded: Set<String>
    @State private var selection: Set<String> = []
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    private var filteredReplacements: [MaskReplacement] {
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return replacements }
        return replacements.filter {
            $0.kind.localizedCaseInsensitiveContains(q)
            || $0.original.localizedCaseInsensitiveContains(q)
            || $0.replacement.localizedCaseInsensitiveContains(q)
        }
    }

    private var allMasked: Bool {
        !replacements.isEmpty && replacements.allSatisfy { !excluded.contains($0.id) }
    }
    private var colorByID: [String: Color] {
        Dictionary(uniqueKeysWithValues: replacements.enumerated().map { ($1.id, MaskColors.color(at: $0)) })
    }
    private var selectionAllMasked: Bool {
        !selection.isEmpty && selection.allSatisfy { !excluded.contains($0) }
    }

    var body: some View {
        let colors = colorByID
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Detected values").font(.title2.bold())
                    Text("\(replacements.count) values • Toggle Mask per row")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if !replacements.isEmpty {
                    Button {
                        if allMasked { excluded.formUnion(replacements.map(\.id)) }
                        else { excluded.subtract(replacements.map(\.id)) }
                    } label: {
                        Label(allMasked ? "Unmask all" : "Mask all",
                              systemImage: allMasked ? "eye" : "eye.slash")
                            .labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(.plain)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.blue)
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(Theme.blue.opacity(0.1), in: Capsule())
                    .accessibilityLabel(allMasked ? "Unmask all values" : "Mask all values")
                }
            }
            SearchField(prompt: "Filter detected values", text: $search)
            Table(filteredReplacements, selection: $selection) {
                TableColumn("Type") { entry in
                    let color = colors[entry.id] ?? Theme.blue
                    Text(entry.kind)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(color)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(color.opacity(0.09), in: RoundedRectangle(cornerRadius: 5))
                }.width(min: 90, max: 90)
                TableColumn("Original value") { entry in
                    Text(entry.original)
                        .font(.system(.callout, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }.width(min: 200, ideal: 200)
                TableColumn("Placeholder", value: \.replacement).width(min: 120, max: 120)
                TableColumn("Count") { entry in
                    Text("\(entry.occurrences)").foregroundStyle(.secondary)
                }.width(min: 60, max: 60)
                TableColumn("Mask") { entry in
                    Toggle("Mask", isOn: Binding(
                        get: { !excluded.contains(entry.id) },
                        set: { enabled in
                            if enabled { excluded.remove(entry.id) }
                            else { excluded.insert(entry.id) }
                        }
                    ))
                    .labelsHidden()
                    .toggleStyle(ThemeToggleStyle(compact: true))
                    .accessibilityLabel("Mask \(entry.kind): \(entry.original)")
                }.width(min: 50, max: 50)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contextMenu(forSelectionType: MaskReplacement.ID.self) { items in
                let targets = items.isEmpty ? selection : items
                let texts = replacements
                    .filter { targets.contains($0.id) }
                    .map(\.original)
                if !texts.isEmpty {
                    Button("Copy original text", systemImage: "doc.on.doc") { copyLinesToPasteboard(texts) }
                }
            }
            .overlay {
                if replacements.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "rectangle.stack.badge.checkmark")
                            .font(.system(size: 30, weight: .regular))
                            .foregroundStyle(.tertiary)
                        Text("No masked values yet").font(.headline).foregroundStyle(.secondary)
                        Text("Paste text to see replacements here")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    .background(Color.white)
                    .padding(.top, 28)
                    .allowsHitTesting(false)
                }
            }
            HStack {
                Label("Unmasked values are copied as their original text", systemImage: "info.circle")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                if !selection.isEmpty {
                    Button {
                        if selectionAllMasked { excluded.formUnion(selection) }
                        else { excluded.subtract(selection) }
                    } label: {
                        Label(selectionAllMasked ? "Unmask selected" : "Mask selected",
                              systemImage: selectionAllMasked ? "eye" : "eye.slash")
                    }
                    .buttonStyle(ActionButtonStyle())
                }
                Button("Done") { dismiss() }
                    .buttonStyle(ActionButtonStyle(primary: true))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 680, height: 460)
        .background(Theme.background).tint(Theme.blue)
    }
}
