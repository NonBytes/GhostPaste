import SwiftUI

struct RegexRulesView: View {
    @AppStorage("appLanguage") private var language = "th"
    @Binding var rules: [RegexRule]
    @State private var editing = false
    @State private var draft = RegexRule(name: "", pattern: "")
    @State private var sample = ""
    @State private var testOutput: String?

    private var validationError: String? {
        if let error = draft.validationError { return error }
        if rules.contains(where: { $0.id != draft.id && $0.kind == draft.kind }) {
            return L("ชื่อกฎนี้มีอยู่แล้ว กรุณาใช้ชื่ออื่น", "This rule name already exists. Choose another name.")
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Regex Rules").font(.title2.bold())
                    Text(L("\(rules.filter(\.isEnabled).count) / \(rules.count) กฎที่เปิดใช้งาน", "\(rules.filter(\.isEnabled).count) / \(rules.count) rules enabled"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(L("เพิ่มกฎ", "Add rule"), systemImage: "curlybraces") {
                    draft = RegexRule(name: "", pattern: "")
                    sample = ""
                    testOutput = nil
                    editing = true
                }.buttonStyle(ActionButtonStyle())
            }
            Text(L("กฎเพิ่มเติมทำงานก่อนคำและกฎอัตโนมัติ แทนทั้ง match • ใช้ (?i) เพื่อไม่แยกตัวพิมพ์ใหญ่/เล็ก", "Custom rules run before words and built-in rules, replacing the full match • Use (?i) for case-insensitive matching"))
                .font(.caption).foregroundStyle(.secondary)
            Table(rules) {
                TableColumn(L("ใช้", "Enabled")) { rule in
                    Toggle(L("ใช้กฎ \(rule.name)", "Enable rule \(rule.name)"), isOn: Binding(
                        get: { rules.first { $0.id == rule.id }?.isEnabled ?? false },
                        set: { enabled in
                            if let index = rules.firstIndex(where: { $0.id == rule.id }) { rules[index].isEnabled = enabled }
                        }))
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
                }.width(50)
                TableColumn(L("ชื่อกฎ", "Rule name"), value: \.name).width(min: 100, ideal: 130)
                TableColumn("Regex") { rule in
                    Text(rule.pattern).font(.system(.body, design: .monospaced))
                        .lineLimit(2).help(rule.pattern)
                }
                TableColumn(L("จัดการ", "Actions")) { rule in
                    HStack(spacing: 14) {
                        Button {
                            draft = rule
                            sample = ""
                            testOutput = nil
                            editing = true
                        } label: { Image(systemName: "pencil") }
                        .accessibilityLabel(L("แก้ไขกฎ \(rule.name)", "Edit rule \(rule.name)"))
                        Button(role: .destructive) { rules.removeAll { $0.id == rule.id } } label: {
                            Image(systemName: "trash")
                        }.accessibilityLabel(L("ลบกฎ \(rule.name)", "Delete rule \(rule.name)"))
                    }.buttonStyle(.borderless)
                }.width(80)
            }
            .overlay {
                if rules.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "curlybraces").font(.system(size: 30)).foregroundStyle(.tertiary)
                        Text(L("ยังไม่มีกฎเพิ่มเติม", "No custom rules yet")).font(.headline)
                        Text(L(#"ตัวอย่างชื่อ CUSTOMER และ regex \bCUST-\d{6}\b"#, #"Example: CUSTOMER with regex \bCUST-\d{6}\b"#))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.white).padding(.top, 28).allowsHitTesting(false)
                }
            }
            Text(L("กฎเก็บในหน่วยความจำและใช้กับข้อความในเครื่องเท่านั้น • รายการที่ตรวจพบยังเลือกไม่ Mask เป็นรายค่าได้", "Rules stay in memory and run locally • You can still choose whether to mask each detected value"))
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(20).frame(minWidth: 740, minHeight: 460)
        .background(Theme.background).tint(Theme.blue)
        .sheet(isPresented: $editing) { editor }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("ตั้งค่า Regex Rule", "Configure regex rule")).font(.title3.bold())
            TextField(L("ชื่อกฎ เช่น CUSTOMER", "Rule name, e.g. CUSTOMER"), text: $draft.name).textFieldStyle(.roundedBorder)
            TextField(L(#"Regex เช่น \bCUST-\d{6}\b"#, #"Regex, e.g. \bCUST-\d{6}\b"#), text: $draft.pattern)
                .textFieldStyle(.roundedBorder).font(.system(.body, design: .monospaced))
                .disableAutocorrection(true)
            if let error = validationError {
                Text(error).font(.caption).foregroundStyle(.red)
            } else {
                Text(L("แทนค่าที่พบเป็น [\(draft.kind)_1]", "Matches become [\(draft.kind)_1]")).font(.caption).foregroundStyle(Theme.green)
            }
            Text(L("ข้อความทดลอง", "Sample text")).font(.headline)
            TextEditor(text: $sample).font(.system(.body, design: .monospaced))
                .frame(height: 90).border(Theme.border)
            Button(L("ทดสอบกฎ", "Test rule"), systemImage: "play") {
                let result = Masker.mask(sample, custom: "", automatic: false, regexRules: [RegexRule(
                    id: draft.id, name: draft.name, pattern: draft.pattern, isEnabled: true)])
                let count = result.replacements.reduce(0) { $0 + $1.occurrences }
                testOutput = L("พบ \(count) ตำแหน่ง\n\(result.text)", "\(count) matches\n\(result.text)")
            }.buttonStyle(ActionButtonStyle()).disabled(validationError != nil || sample.isEmpty)
            if let testOutput {
                ScrollView {
                    Text(testOutput).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.frame(height: 90)
            }
            HStack {
                Toggle(L("เปิดใช้งานกฎ", "Enable rule"), isOn: $draft.isEnabled).toggleStyle(.switch).controlSize(.small)
                Spacer()
                Button(L("ยกเลิก", "Cancel")) { editing = false }.keyboardShortcut(.cancelAction)
                Button(L("บันทึก", "Save")) {
                    guard validationError == nil else { return }
                    if let index = rules.firstIndex(where: { $0.id == draft.id }) { rules[index] = draft }
                    else { rules.append(draft) }
                    editing = false
                }.keyboardShortcut(.defaultAction).disabled(validationError != nil)
            }
        }
        .padding(24).frame(width: 580)
        .onChange(of: draft.pattern) { testOutput = nil }
        .onChange(of: draft.name) { testOutput = nil }
        .onChange(of: sample) { testOutput = nil }
    }
}
