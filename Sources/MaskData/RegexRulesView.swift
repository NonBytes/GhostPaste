import SwiftUI

struct RegexRulesView: View {
    @Binding var rules: [RegexRule]
    @Binding var saveRulesLocally: Bool
    @State private var editing = false
    @State private var draft = RegexRule(name: "", pattern: "")
    @State private var sample = ""
    @State private var testOutput: String?

    private var validationError: String? {
        if let error = draft.validationError { return error }
        if rules.contains(where: { $0.id != draft.id && $0.kind == draft.kind }) {
            return "This rule name already exists. Choose another name."
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Regex Rules").font(.title2.bold())
                    Text("\(rules.filter(\.isEnabled).count) / \(rules.count) rules enabled")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("Save locally", isOn: $saveRulesLocally).toggleStyle(ThemeToggleStyle())
                    .help("Save custom words and regex rules on this Mac across app launches")
                Button("Add rule", systemImage: "curlybraces") {
                    draft = RegexRule(name: "", pattern: "")
                    sample = ""
                    testOutput = nil
                    editing = true
                }.buttonStyle(ActionButtonStyle())
            }
            Text("Custom rules run before words and built-in rules, replacing the full match • Use (?i) for case-insensitive matching")
                .font(.caption).foregroundStyle(.secondary)
            Table(rules) {
                TableColumn("Enabled") { rule in
                    Toggle("Enable rule \(rule.name)", isOn: Binding(
                        get: { rules.first { $0.id == rule.id }?.isEnabled ?? false },
                        set: { enabled in
                            if let index = rules.firstIndex(where: { $0.id == rule.id }) { rules[index].isEnabled = enabled }
                        }))
                    .labelsHidden().toggleStyle(ThemeToggleStyle(compact: true))
                }.width(50)
                TableColumn("Rule name", value: \.name).width(min: 100, ideal: 130)
                TableColumn("Regex") { rule in
                    Text(rule.pattern).font(.system(.body, design: .monospaced))
                        .lineLimit(2).help(rule.pattern)
                }
                TableColumn("Actions") { rule in
                    HStack(spacing: 14) {
                        Button {
                            draft = rule
                            sample = ""
                            testOutput = nil
                            editing = true
                        } label: { Image(systemName: "pencil") }
                        .accessibilityLabel("Edit rule \(rule.name)")
                        Button(role: .destructive) { rules.removeAll { $0.id == rule.id } } label: {
                            Image(systemName: "trash")
                        }.accessibilityLabel("Delete rule \(rule.name)")
                    }.buttonStyle(.borderless)
                }.width(80)
            }
            .overlay {
                if rules.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "curlybraces").font(.system(size: 30)).foregroundStyle(.tertiary)
                        Text("No custom rules yet").font(.headline)
                        Text(#"Example: CUSTOMER with regex \bCUST-\d{6}\b"#)
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.white).padding(.top, 28).allowsHitTesting(false)
                }
            }
            Text("Rules stay in memory and run locally • You can still choose whether to mask each detected value")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(20).frame(minWidth: 740, minHeight: 460)
        .background(Theme.background).tint(Theme.blue)
        .sheet(isPresented: $editing) { editor }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Configure regex rule").font(.title3.bold())
            TextField("Rule name, e.g. CUSTOMER", text: $draft.name).textFieldStyle(.roundedBorder)
            TextField(#"Regex, e.g. \bCUST-\d{6}\b"#, text: $draft.pattern)
                .textFieldStyle(.roundedBorder).font(.system(.body, design: .monospaced))
                .disableAutocorrection(true)
            if let error = validationError {
                Text(error).font(.caption).foregroundStyle(.red)
            } else {
                Text("Matches become [\(draft.kind)_1]").font(.caption).foregroundStyle(Theme.green)
            }
            Text("Sample text").font(.headline)
            TextEditor(text: $sample).font(.system(.body, design: .monospaced))
                .frame(height: 90).border(Theme.border)
            Button("Test rule", systemImage: "play") {
                let result = Masker.mask(sample, custom: "", automatic: false, regexRules: [RegexRule(
                    id: draft.id, name: draft.name, pattern: draft.pattern, isEnabled: true)])
                let count = result.replacements.reduce(0) { $0 + $1.occurrences }
                testOutput = "\(count) matches\n\(result.text)"
            }.buttonStyle(ActionButtonStyle()).disabled(validationError != nil || sample.isEmpty)
            if let testOutput {
                ScrollView {
                    Text(testOutput).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.frame(height: 90)
            }
            HStack {
                Toggle("Enable rule", isOn: $draft.isEnabled).toggleStyle(ThemeToggleStyle())
                Spacer()
                Button("Cancel") { editing = false }.keyboardShortcut(.cancelAction)
                Button("Save") {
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
