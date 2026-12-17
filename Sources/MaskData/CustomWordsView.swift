import SwiftUI
import UniformTypeIdentifiers

struct CustomWordsView: View {
    var prefs: AppPreferences
    @Binding var custom: String
    @Binding var saveRulesLocally: Bool
    @State private var importing = false
    @State private var exporting = false
    @State private var exportDocument = WordListDocument(text: "")
    @State private var exported = false
    @State private var editing = false
    @State private var original: String?
    @State private var draft = ""
    @State private var errorMessage: String?
    @State private var selected: Set<String> = []
    @State private var search = ""
    private var words: [WordRow] { CustomWords.values(in: custom).map { WordRow(value: $0) } }
    private var filteredWords: [WordRow] {
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return words }
        return words.filter { $0.value.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Words to mask").font(.title2.bold())
                    Text("\(words.count) words • Changes apply immediately")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("Save locally", isOn: $saveRulesLocally).toggleStyle(ThemeToggleStyle())
                    .help("Save custom words and regex rules on this Mac across app launches")
            }
            HStack(spacing: 10) {
                Button {
                    original = nil
                    draft = ""
                    editing = true
                } label: {
                    Label("Add word", systemImage: "text.cursor")
                        .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                        .frame(width: 120)
                }
                .buttonStyle(ActionButtonStyle())
                Button { importing = true } label: {
                    Label("Import file", systemImage: "square.and.arrow.down")
                        .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                        .frame(width: 120)
                }
                .buttonStyle(ActionButtonStyle())
                Button {
                    exportDocument = WordListDocument(text: CustomWords.values(in: custom).joined(separator: "\n") + "\n")
                    exported = false
                    exporting = true
                } label: {
                    Label("Export list", systemImage: "square.and.arrow.up")
                        .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                        .frame(width: 120)
                }
                .buttonStyle(ActionButtonStyle())
                .disabled(words.isEmpty)
                Spacer()
                // prefs.* directly: shared with the Text workspace's own Undo/Redo, so an edit
                // made here and one made by selecting text over there land in the same history.
                Button("Undo", systemImage: "arrow.uturn.backward") { prefs.undoCustom() }
                    .buttonStyle(ActionButtonStyle()).keyboardShortcut("z").disabled(!prefs.canUndoCustom)
                Button("Redo", systemImage: "arrow.uturn.forward") { prefs.redoCustom() }
                    .buttonStyle(ActionButtonStyle()).keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!prefs.canRedoCustom)
            }
            Text("Import UTF-8 / UTF-16 .txt or .text files, one value per line. Duplicates and blank lines are skipped.")
                .font(.caption).foregroundStyle(.secondary)
            if exported {
                Label("Exported", systemImage: "checkmark.circle.fill")
                    .font(.caption).foregroundStyle(Theme.green)
            }
            SearchField(prompt: "Filter custom words", text: $search)
            Table(filteredWords, selection: $selected) {
                TableColumn("Word / value to mask", value: \.value)
                TableColumn("Actions") { row in
                    HStack(spacing: 14) {
                        Button {
                            original = row.value
                            draft = row.value
                            editing = true
                        } label: { Image(systemName: "pencil") }
                        .help("Edit word").accessibilityLabel("Edit word")
                        Button(role: .destructive) { remove([row.id]) } label: {
                            Image(systemName: "trash")
                        }.help("Delete word").accessibilityLabel("Delete word")
                    }.buttonStyle(.borderless)
                }.width(90)
            }
            .overlay {
                if words.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "text.badge.plus")
                            .font(.system(size: 30, weight: .regular))
                            .foregroundStyle(.tertiary)
                        Text("No custom words yet")
                            .font(.headline).foregroundStyle(.secondary)
                        Text("Add a word or import a file to get started")
                            .font(.callout).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                        .padding(24)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                        .background(Color.white)
                        .padding(.top, 28)
                        .allowsHitTesting(false)
                }
            }
            HStack {
                Text("Words stay in memory • Export to reuse • Files contain original values")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(role: .destructive) { remove(selected) } label: {
                    Label("Delete selected", systemImage: "trash")
                        .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                        .frame(width: 130)
                }
                .buttonStyle(ActionButtonStyle())
                .disabled(selected.isEmpty)
            }
        }
        .padding(20)
        .frame(minWidth: 620, minHeight: 420)
        .background(Theme.background).tint(Theme.blue)
        .sheet(isPresented: $editing) { wordEditor }
        .onChange(of: custom) { exported = false }
        .fileExporter(isPresented: $exporting, document: exportDocument,
                      contentType: .plainText, defaultFilename: "GhostPaste-words.txt") { result in
            switch result {
            case .success: exported = true
            case .failure(let error): errorMessage = error.localizedDescription
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText], allowsMultipleSelection: true) { result in
            do {
                let urls = try result.get()
                var imported = ""
                for url in urls {
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                    guard size <= 2_000_000 else { throw ImportError.tooLarge }
                    let data = try Data(contentsOf: url, options: .mappedIfSafe)
                    guard data.count <= 2_000_000 else { throw ImportError.tooLarge }
                    let utf16BOM = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
                    guard let text = String(data: data, encoding: utf16BOM ? .utf16 : .utf8), !text.contains("\0") else {
                        throw ImportError.encoding
                    }
                    imported = CustomWords.merging(text, into: imported)
                }
                prefs.pushCustomUndo()
                custom = CustomWords.merging(imported, into: custom)
            } catch { errorMessage = error.localizedDescription }
        }
        .alert("File operation failed", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK") { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
    }

    private var wordEditor: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(original == nil ? "Add a word to mask" : "Edit word").font(.title3.bold())
            TextField("Customer name, company, or value to mask", text: $draft)
                .textFieldStyle(.roundedBorder)
                .onSubmit { if validDraft { save() } }
            HStack {
                Spacer()
                Button("Cancel") { editing = false }.buttonStyle(ActionButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Save") { save() }.buttonStyle(ActionButtonStyle(primary: true)).keyboardShortcut(.defaultAction)
                    .disabled(!validDraft)
            }
        }.padding(24).frame(width: 430)
    }

    private var validDraft: Bool { CustomWords.values(in: draft).count == 1 }

    private func save() {
        guard validDraft, let value = CustomWords.values(in: draft).first else { return }
        var values = CustomWords.values(in: custom)
        if let original, let index = values.firstIndex(of: original) { values[index] = value }
        else { values.append(value) }
        prefs.pushCustomUndo()
        custom = CustomWords.values(in: values.joined(separator: "\n")).joined(separator: "\n")
        selected.removeAll()
        editing = false
    }

    private func remove(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        prefs.pushCustomUndo()
        custom = words.filter { !ids.contains($0.id) }.map(\.value).joined(separator: "\n")
        selected.removeAll()
    }
}

private struct WordListDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }
    var text: String

    init(text: String) { self.text = text }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents,
              let text = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        self.text = text
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

private struct WordRow: Identifiable {
    let value: String
    var id: String { value }
}

private enum ImportError: LocalizedError {
    case tooLarge, encoding
    var errorDescription: String? {
        switch self {
        case .tooLarge: "Files must be 2 MB or smaller"
        case .encoding: "Use a UTF-8 or UTF-16 text file, one value per line"
        }
    }
}
