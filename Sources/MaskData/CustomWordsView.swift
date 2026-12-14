import SwiftUI
import UniformTypeIdentifiers

struct CustomWordsView: View {
    @AppStorage("appLanguage") private var language = "th"
    @Binding var custom: String
    @State private var importing = false
    @State private var exporting = false
    @State private var exportDocument = WordListDocument(text: "")
    @State private var exported = false
    @State private var editing = false
    @State private var original: String?
    @State private var draft = ""
    @State private var errorMessage: String?
    @State private var selected: Set<String> = []
    private var words: [WordRow] { CustomWords.values(in: custom).map { WordRow(value: $0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("คำที่ต้อง Mask", "Words to mask")).font(.title2.bold())
                    Text(L("\(words.count) คำ • การเปลี่ยนแปลงมีผลกับพรีวิวทันที", "\(words.count) words • Changes apply immediately"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            HStack(spacing: 10) {
                Button {
                    original = nil
                    draft = ""
                    editing = true
                } label: {
                    Label(L("เพิ่มคำ", "Add word"), systemImage: "text.cursor")
                        .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                        .frame(width: 120)
                }
                .buttonStyle(ActionButtonStyle())
                Button { importing = true } label: {
                    Label(L("นำเข้าไฟล์", "Import file"), systemImage: "square.and.arrow.down")
                        .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                        .frame(width: 120)
                }
                .buttonStyle(ActionButtonStyle())
                Button {
                    exportDocument = WordListDocument(text: CustomWords.values(in: custom).joined(separator: "\n") + "\n")
                    exported = false
                    exporting = true
                } label: {
                    Label(L("ส่งออกรายการ", "Export list"), systemImage: "square.and.arrow.up")
                        .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                        .frame(width: 120)
                }
                .buttonStyle(ActionButtonStyle())
                .disabled(words.isEmpty)
                Spacer()

            }
            Text(L("นำเข้า .txt หรือ .text แบบ UTF-8 / UTF-16 หนึ่งค่าต่อบรรทัด คำซ้ำและบรรทัดว่างจะถูกข้าม", "Import UTF-8 / UTF-16 .txt or .text files, one value per line. Duplicates and blank lines are skipped."))
                .font(.caption).foregroundStyle(.secondary)
            if exported {
                Label(L("ส่งออกแล้ว", "Exported"), systemImage: "checkmark.circle.fill")
                    .font(.caption).foregroundStyle(Theme.green)
            }
            Table(words, selection: $selected) {
                TableColumn(L("คำ / ข้อมูลที่ต้องแทน", "Word / value to mask"), value: \.value)
                TableColumn(L("จัดการ", "Actions")) { row in
                    HStack(spacing: 14) {
                        Button {
                            original = row.value
                            draft = row.value
                            editing = true
                        } label: { Image(systemName: "pencil") }
                        .help(L("แก้ไขคำ", "Edit word")).accessibilityLabel(L("แก้ไขคำ", "Edit word"))
                        Button(role: .destructive) { remove([row.id]) } label: {
                            Image(systemName: "trash")
                        }.help(L("ลบคำ", "Delete word")).accessibilityLabel(L("ลบคำ", "Delete word"))
                    }.buttonStyle(.borderless)
                }.width(90)
            }
            .overlay {
                if words.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "text.badge.plus")
                            .font(.system(size: 30, weight: .regular))
                            .foregroundStyle(.tertiary)
                        Text(L("ยังไม่มีคำเพิ่มเติม", "No custom words yet"))
                            .font(.headline).foregroundStyle(.secondary)
                        Text(L("กดเพิ่มคำหรือนำเข้าไฟล์เพื่อเพิ่มข้อมูลที่ต้องแทน", "Add a word or import a file to get started"))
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
                Text(L("คำเก็บในหน่วยความจำ • ส่งออกเพื่อใช้ครั้งหน้า • ไฟล์มีข้อมูลเดิมที่ยังไม่ Mask", "Words stay in memory • Export to reuse • Files contain original values"))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(role: .destructive) { remove(selected) } label: {
                    Label(L("ลบที่เลือก", "Delete selected"), systemImage: "trash").frame(width: 100)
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
                      contentType: .plainText, defaultFilename: "PromptShield-words.txt") { result in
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
                custom = CustomWords.merging(imported, into: custom)
            } catch { errorMessage = error.localizedDescription }
        }
        .alert(L("ดำเนินการกับไฟล์ไม่สำเร็จ", "File operation failed"), isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button(L("ตกลง", "OK")) { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
    }

    private var wordEditor: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(original == nil ? L("เพิ่มคำที่ต้อง Mask", "Add a word to mask") : L("แก้ไขคำ", "Edit word")).font(.headline)
            TextField(L("ชื่อลูกค้า บริษัท หรือข้อมูลที่ต้องแทน", "Customer name, company, or value to mask"), text: $draft)
                .textFieldStyle(.roundedBorder)
                .onSubmit { if validDraft { save() } }
            HStack {
                Spacer()
                Button(L("ยกเลิก", "Cancel")) { editing = false }.keyboardShortcut(.cancelAction)
                Button(L("บันทึก", "Save")) { save() }.keyboardShortcut(.defaultAction)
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
        custom = CustomWords.values(in: values.joined(separator: "\n")).joined(separator: "\n")
        selected.removeAll()
        editing = false
    }

    private func remove(_ ids: Set<String>) {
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
        case .tooLarge: L("รองรับไฟล์ขนาดไม่เกิน 2 MB ต่อไฟล์", "Files must be 2 MB or smaller")
        case .encoding: L("กรุณาใช้ไฟล์ข้อความ UTF-8 หรือ UTF-16 หนึ่งค่าต่อบรรทัด", "Use a UTF-8 or UTF-16 text file, one value per line")
        }
    }
}
