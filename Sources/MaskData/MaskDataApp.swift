import SwiftUI
import AppKit

enum Theme {
    static let blue = Color(red: 0, green: 0.48, blue: 1)
    static let green = Color(red: 0.16, green: 0.67, blue: 0.28)
    static let background = Color(red: 0.96, green: 0.96, blue: 0.97)
    static let border = Color(red: 0.85, green: 0.85, blue: 0.87)
}

@main
struct PromptShieldApp: App {
    var body: some Scene {
        WindowGroup("PromptShield") {
            ContentView()
                .preferredColorScheme(.light)
        }
        .defaultSize(width: 1380, height: 840)
    }
}

struct ContentView: View {
    @AppStorage("appLanguage") private var language = "th"
    @State private var source = ""
    @State private var custom = ""
    @State private var wordsWindow: NSWindow?
    @State private var regexWindow: NSWindow?
    @State private var regexRules: [RegexRule] = []
    @State private var automatic = true
    @State private var copied = false
    @State private var clipboardChange: Int?
    @State private var excluded: Set<String> = []
    private var result: MaskResult { Masker.mask(source, custom: custom, automatic: automatic, excluded: excluded, regexRules: regexRules) }

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                Image(nsImage: Brand.icon)
                    .resizable().interpolation(.high)
                    .frame(width: 48, height: 48)
                    .accessibilityLabel("PromptShield")
                VStack(alignment: .leading, spacing: 3) {
                    Text("PromptShield").font(.title.bold())
                    Text(L("เตรียมข้อความก่อนส่งให้ AI", "Prepare text before sending it to AI")).foregroundStyle(.secondary)
                }
                Spacer()
                Picker("Language / ภาษา", selection: $language) {
                    Text("🇹🇭").tag("th").accessibilityLabel("ไทย")
                    Text("🇬🇧").tag("en").accessibilityLabel("English")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 96)
                .accessibilityLabel("Language / ภาษา")
            }

            HStack(spacing: 0) {
                summary(L("ข้อความต้นฉบับ", "Original text"), value: L("\(source.count) ตัวอักษร", "\(source.count) characters"))
                Rectangle().fill(.white.opacity(0.25)).frame(width: 1, height: 36)
                summary(L("ค่าที่ปิดบัง", "Masked values"), value: L("\(result.counts.values.reduce(0, +)) ค่า", "\(result.counts.values.reduce(0, +)) values"))
                Rectangle().fill(.white.opacity(0.25)).frame(width: 1, height: 36)
                summary(L("การตรวจจับอัตโนมัติ", "Automatic detection"), value: automatic ? L("เปิดใช้งาน", "Enabled") : L("ปิดใช้งาน", "Disabled"))
            }
            .padding(.vertical, 16)
            .foregroundStyle(.white)
            .background(Theme.blue, in: RoundedRectangle(cornerRadius: 12))

            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(L("ข้อความต้นฉบับ", "Original text")).font(.headline)
                        Spacer()
                        Button(L("วางจากคลิปบอร์ด", "Paste from clipboard"), systemImage: "doc.on.clipboard") {
                            excluded.removeAll()
                            source = NSPasteboard.general.string(forType: .string) ?? ""
                        }
                        .buttonStyle(ActionButtonStyle())
                    }
                    editor($source)
                }
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(L("ข้อความสำหรับ AI", "Text for AI")).font(.headline)
                        Spacer()
                        Text(L("\(result.counts.values.reduce(0, +)) ค่าที่แทน", "\(result.counts.values.reduce(0, +)) masked"))
                            .font(.caption.weight(.semibold)).foregroundStyle(Theme.blue)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Theme.blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 5))
                    }.frame(height: 36)
                    ScrollView {
                        Text(previewText)
                            .font(.system(.body, design: .monospaced))
                            .foregroundStyle(result.text.isEmpty ? .secondary : .primary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                            .padding(12)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.blue.opacity(0.45)))
                }
            }
            .frame(minHeight: 260)

            VStack(alignment: .leading, spacing: 10) {
                Toggle(L("ตรวจจับข้อมูลส่วนบุคคลและข้อมูลจาก log อัตโนมัติ", "Automatically detect personal data and log secrets"), isOn: $automatic)
                    .toggleStyle(.switch)
                Text(L("อีเมล • เบอร์โทรไทย • เลขบัตร • ตัวเลขยาว • IP • URL / Domain • token / password / API key", "Email • Thai phone • ID • Long numbers • IP • URL / Domain • Token / Password / API key"))
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L("ข้อมูลที่ต้องแทนเพิ่มเติม", "Custom masking")).font(.headline)
                        Text(L("\(CustomWords.values(in: custom).count) คำ • ชื่อลูกค้า บริษัท ที่อยู่ หรือข้อมูลเฉพาะ", "\(CustomWords.values(in: custom).count) words • Customer names, companies, addresses, or other values"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(L("จัดการคำที่ต้อง Mask", "Manage masking words"), systemImage: "list.bullet.rectangle") {
                        openWordsWindow()
                    }
                    .buttonStyle(ActionButtonStyle())
                    Button("Regex Rules", systemImage: "curlybraces") { openRegexWindow() }
                        .buttonStyle(ActionButtonStyle())
                }

            }
            .padding(16)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border.opacity(0.6)))
            HStack {
                Label(L("ตรวจทานผลก่อนส่งเสมอ ระบบอาจตรวจจับข้อมูลได้ไม่ครบ", "Review before sending. Detection may miss sensitive data."), systemImage: "eye")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                HStack(spacing: 10) {
                Button(L("ล้างข้อมูล", "Clear data"), systemImage: "trash", role: .destructive) {
                    source = ""
                    custom = ""
                    excluded.removeAll()
                    copied = false
                    if NSPasteboard.general.changeCount == clipboardChange {
                        NSPasteboard.general.clearContents()
                    }
                    clipboardChange = nil
                }
                .buttonStyle(ActionButtonStyle())
                Button(copied ? L("คัดลอกแล้ว", "Copied") : L("คัดลอกสำหรับ AI", "Copy for AI"), systemImage: copied ? "checkmark" : "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(result.text, forType: .string)
                    clipboardChange = NSPasteboard.general.changeCount
                    copied = true
                }
                .buttonStyle(ActionButtonStyle(primary: true))
                .disabled(source.isEmpty)
                }
            }
        }
        .frame(maxWidth: .infinity)
        ComparisonView(replacements: result.replacements, excluded: $excluded)
            .frame(width: 310)
            .frame(maxHeight: .infinity)
        }
        .padding(24)
        .frame(minWidth: 1220, minHeight: 780)
        .background(Theme.background)
        .tint(Theme.blue)
        .onChange(of: source) { copied = false }
        .onChange(of: custom) { copied = false }
        .onChange(of: regexRules) { copied = false }
        .onChange(of: automatic) { copied = false }
        .onChange(of: excluded) { copied = false }
        .onChange(of: language) {
            wordsWindow?.title = L("จัดการคำที่ต้อง Mask", "Manage masking words")
        }
    }

    private func openRegexWindow() {
        if let regexWindow {
            regexWindow.makeKeyAndOrderFront(nil)
            return
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 540),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "Regex Rules"
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 740, height: 460)
        window.contentViewController = NSHostingController(rootView:
            RegexRulesView(rules: $regexRules).preferredColorScheme(.light))
        window.center()
        window.makeKeyAndOrderFront(nil)
        regexWindow = window
    }

    private func openWordsWindow() {
        if let wordsWindow {
            wordsWindow.makeKeyAndOrderFront(nil)
            return
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 520),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = L("จัดการคำที่ต้อง Mask", "Manage masking words")
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 620, height: 420)
        window.contentViewController = NSHostingController(rootView:
            CustomWordsView(custom: $custom).preferredColorScheme(.light))
        window.center()
        window.makeKeyAndOrderFront(nil)
        wordsWindow = window
    }

    private var previewText: AttributedString {
        let current = result
        if current.text.isEmpty {
            var empty = AttributedString(L("ข้อความที่ปิดบังแล้วจะแสดงที่นี่", "Masked text will appear here"))
            empty.foregroundColor = .secondary
            return empty
        }
        var output = AttributedString()
        let colors = Dictionary(uniqueKeysWithValues: current.replacements.enumerated().map {
            ($0.element.id, MaskColors.color(at: $0.offset))
        })
        for segment in current.segments {
            var part = AttributedString(segment.text)
            if let id = segment.replacementID, let color = colors[id] {
                part.foregroundColor = color
                part.backgroundColor = color.opacity(0.10)
                part.font = .system(.body, design: .monospaced).bold()
            }
            output.append(part)
        }
        return output
    }

    private func summary(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.8))
            Text(value).font(.title3.bold())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
    }

    private func editor(_ binding: Binding<String>) -> some View {
        TextEditor(text: binding)
            .font(.system(.body, design: .monospaced))
            .scrollContentBackground(.hidden)
            .padding(8)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border))
            .disableAutocorrection(true)
    }
}

struct ActionButtonStyle: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .labelStyle(.titleAndIcon)
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(primary ? Color.white : Color.primary.opacity(0.75))
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(primary ? Theme.blue : Color.white)
                    .overlay {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(Color.black.opacity(configuration.isPressed ? 0.10 : (hovering ? 0.04 : 0)))
                    }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(primary ? Color.black.opacity(0.04) : Theme.border.opacity(0.8))
            }
            .shadow(color: .black.opacity(primary ? 0.08 : 0.025), radius: 2, y: 1)
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(RoundedRectangle(cornerRadius: 9))
            .onHover { hovering = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovering)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: configuration.isPressed)
    }
}

private struct ComparisonView: View {
    @AppStorage("appLanguage") private var language = "th"
    let replacements: [MaskReplacement]
    @Binding var excluded: Set<String>

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(L("รายการที่ตรวจพบ", "Detected values"), systemImage: "rectangle.stack")
                    .font(.headline)
                Spacer()
                Text("\(replacements.count)")
                    .font(.caption.bold()).foregroundStyle(Theme.blue)
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(Theme.blue.opacity(0.1), in: Capsule())
            }
            Text(L("เลือก Mask แต่ละค่า ผลลัพธ์และข้อความที่คัดลอกจะเปลี่ยนตาม", "Toggle masking per value. Preview and copied text follow your choices."))
                .font(.caption).foregroundStyle(.secondary)
            Divider()
            if replacements.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "rectangle.stack.badge.checkmark")
                        .font(.system(size: 30)).foregroundStyle(Theme.blue.opacity(0.6))
                    Text(L("ยังไม่มีรายการที่แทน", "No masked values yet")).font(.headline)
                    Text(L("วางข้อความเพื่อดูการเปรียบเทียบที่นี่", "Paste text to see replacements here"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(Array(replacements.enumerated()), id: \.element.id) { index, entry in
                            ReplacementCard(entry: entry, color: MaskColors.color(at: index), isMasked: Binding(
                                get: { !excluded.contains(entry.id) },
                                set: { enabled in
                                    if enabled { excluded.remove(entry.id) }
                                    else { excluded.insert(entry.id) }
                                }
                            ))
                        }
                    }
                    .padding(2)
                }
            }
            Divider()
            Label(L("ค่าที่ปิด Mask จะถูกคัดลอกเป็นข้อมูลเดิม", "Unmasked values are copied as their original text"), systemImage: "info.circle")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .background(Color.white.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.border.opacity(0.7)))
    }
}

private struct ReplacementCard: View {
    @AppStorage("appLanguage") private var language = "th"
    let entry: MaskReplacement
    let color: Color
    @Binding var isMasked: Bool
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(entry.kind)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(color)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(color.opacity(0.09), in: RoundedRectangle(cornerRadius: 5))
                Spacer()
                Text(L("พบ \(entry.occurrences) ครั้ง", "\(entry.occurrences) occurrences"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Toggle(isMasked ? "Mask" : L("ไม่ Mask", "Unmasked"), isOn: $isMasked)
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(color)
                .font(.caption.weight(.medium))
                .accessibilityLabel(L("ปิดบัง \(entry.kind): \(entry.original)", "Mask \(entry.kind): \(entry.original)"))
            VStack(alignment: .leading, spacing: 5) {
                Text(L("ข้อมูลเดิม", "Original value")).font(.caption).foregroundStyle(.secondary)
                Text(entry.original)
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                    .lineLimit(expanded ? nil : 3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                if entry.original.count > 70 || entry.original.contains("\n") {
                    Button(expanded ? L("ย่อข้อมูล", "Show less") : L("แสดงทั้งหมด", "Show all")) { expanded.toggle() }
                        .buttonStyle(.plain).font(.caption).foregroundStyle(color)
                }
            }
            HStack(spacing: 8) {
                Image(systemName: isMasked ? "arrow.turn.down.right" : "eye").foregroundStyle(isMasked ? color : .secondary)
                Text(isMasked ? entry.replacement : L("ใช้ข้อมูลเดิม", "Keep original"))
                    .font(.system(.callout, design: .monospaced).weight(.semibold))
                    .foregroundStyle(isMasked ? color : .secondary).textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(isMasked ? color.opacity(0.08) : Color.gray.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
        }
        .padding(14)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(color.opacity(isMasked ? 0.35 : 0.15)))
        .shadow(color: .black.opacity(0.035), radius: 3, y: 2)
    }
}

private enum MaskColors {
    // Dark enough to read on white; assignment includes unmasked cards so
    // switching a value off does not change the colors of the other items.
    static func color(at index: Int) -> Color {
        let palette: [Color] = [
            Color(red: 0.12, green: 0.37, blue: 0.78),
            Color(red: 0.48, green: 0.25, blue: 0.72),
            Color(red: 0.02, green: 0.47, blue: 0.39),
            Color(red: 0.70, green: 0.27, blue: 0.08),
            Color(red: 0.70, green: 0.18, blue: 0.39),
            Color(red: 0.13, green: 0.43, blue: 0.57),
            Color(red: 0.42, green: 0.43, blue: 0.10),
            Color(red: 0.62, green: 0.23, blue: 0.22)
        ]
        if index < palette.count { return palette[index] }
        return Color(hue: (Double(index) * 0.61803398875).truncatingRemainder(dividingBy: 1),
                     saturation: 0.72, brightness: 0.58)
    }
}

private enum Brand {
    static var icon: NSImage {
        let local = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Assets/PromptShield.png")
        let url = Bundle.main.url(forResource: "PromptShield", withExtension: "png") ?? local
        return NSImage(contentsOf: url) ?? NSImage(systemSymbolName: "shield.fill", accessibilityDescription: "PromptShield")!
    }
}
