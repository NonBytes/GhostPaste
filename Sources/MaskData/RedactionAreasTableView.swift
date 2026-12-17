import SwiftUI

struct RedactionAreasTableView: View {
    @Bindable var session: ImageSession
    @State private var selection: Set<UUID> = []
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    private var filteredBoxes: [RedactionBox] {
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return session.boxes }
        let labels = RedactionBox.placeholderLabels(for: session.boxes)
        return session.boxes.enumerated().compactMap { index, box in
            let output = session.maskStyle == .placeholder ? labels[index] : session.maskStyle.rawValue
            let text = box.originalText.isEmpty ? "Manual area" : box.originalText
            let matches = box.label.localizedCaseInsensitiveContains(q)
                || text.localizedCaseInsensitiveContains(q)
                || output.localizedCaseInsensitiveContains(q)
            return matches ? box : nil
        }
    }

    private var selectedAreas: [RedactionBox] { session.boxes.filter { selection.contains($0.id) } }
    private var allMasked: Bool { !session.boxes.isEmpty && session.boxes.allSatisfy(\.enabled) }
    private var selectedMasked: Bool { !selectedAreas.isEmpty && selectedAreas.allSatisfy(\.enabled) }
    private var indices: [UUID: Int] {
        Dictionary(uniqueKeysWithValues: session.boxes.enumerated().map { ($1.id, $0) })
    }

    var body: some View {
        let rowIndices = indices
        let labels = RedactionBox.placeholderLabels(for: session.boxes)
        let colorIndices = RedactionBox.colorIndices(for: session.boxes)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Redaction areas").font(.title2.bold())
                    Text("\(session.boxes.count) areas • Toggle Mask per row").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if !session.boxes.isEmpty {
                    MaskAllButton(allMasked: allMasked) { session.setMask(enabled: !allMasked) }
                        .accessibilityLabel(allMasked ? "Unmask all areas" : "Mask all areas")
                }
            }
            SearchField(prompt: "Filter redaction areas", text: $search)
            Table(filteredBoxes, selection: $selection) {
                TableColumn("Type") { area in
                    let colorIndex = rowIndices[area.id].map { colorIndices[$0] } ?? 0
                    Text(area.label.uppercased()).font(.system(size: 10, weight: .bold))
                        .foregroundStyle(MaskColors.color(at: colorIndex))
                }.width(min: 90, ideal: 100)
                TableColumn("Original text") { area in
                    Text(area.originalText.isEmpty ? "Manual area" : area.originalText)
                        .font(.system(.callout, design: .monospaced))
                        .lineLimit(1).truncationMode(.middle)
                }.width(min: 200, ideal: 300)
                TableColumn("Output") { area in
                    Text(session.maskStyle == .placeholder
                         ? (rowIndices[area.id].map { labels[$0] } ?? "")
                         : session.maskStyle.rawValue).font(.system(.callout, design: .monospaced))
                }.width(min: 120, ideal: 150)
                TableColumn("Mask") { area in
                    Toggle("Mask \(area.label)", isOn: Binding(
                        get: { session.boxes.first(where: { $0.id == area.id })?.enabled ?? false },
                        set: { session.setMask(ids: [area.id], enabled: $0) }
                    )).labelsHidden().toggleStyle(ThemeToggleStyle(compact: true))
                }.width(min: 50, max: 60)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .contextMenu(forSelectionType: RedactionBox.ID.self) { items in
                let targets = items.isEmpty ? selection : items
                let texts = session.boxes
                    .filter { targets.contains($0.id) && !$0.originalText.isEmpty }
                    .map(\.originalText)
                if !texts.isEmpty {
                    Button("Copy original text", systemImage: "doc.on.doc") { copyLinesToPasteboard(texts) }
                }
            }
            HStack {
                Text("Unmasked areas remain visible in copied and exported images.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                if !selectedAreas.isEmpty {
                    Button(selectedMasked ? "Unmask selected" : "Mask selected") {
                        session.setMask(ids: selection, enabled: !selectedMasked)
                    }.buttonStyle(ActionButtonStyle())
                }
                Button("Done") { dismiss() }.buttonStyle(ActionButtonStyle(primary: true))
                    .keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width: 740, height: 460)
            .background(Theme.background).tint(Theme.blue)
    }
}
