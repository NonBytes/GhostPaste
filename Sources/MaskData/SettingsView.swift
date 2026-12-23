import SwiftUI

enum PDFResolutionOption: Int, CaseIterable, Identifiable {
    case original = 0
    case balanced = 1
    case compact = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .original: "Original (100%)"
        case .balanced: "Balanced (75%)"
        case .compact: "Compact (50%)"
        }
    }

    var scale: CGFloat {
        switch self {
        case .original: 1.0
        case .balanced: 0.75
        case .compact: 0.5
        }
    }
}

struct SettingsView: View {
    @Bindable var prefs: AppPreferences
    @State private var localAI = LocalAIManager.shared
    let openWords: () -> Void
    let openRegex: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Settings").font(.title2.bold())
                    Text("Configure Menu Bar Quick Mask, detection defaults, and export options.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                sectionCard(title: "Menu Bar & Quick Mask", systemImage: "eye.slash.circle") {
                    Toggle("Launch at Login", isOn: $prefs.launchAtLogin)
                        .toggleStyle(ThemeToggleStyle())
                    Toggle("Hide Dock icon when window is closed", isOn: $prefs.hideDockIcon)
                        .toggleStyle(ThemeToggleStyle())
                    HStack {
                        Text("Quick Mask Hotkey").font(.callout)
                        Spacer()
                        Picker("Quick Mask Hotkey", selection: $prefs.quickMaskHotkey) {
                            ForEach(QuickMaskHotkey.allCases) { option in
                                Text(option.title).tag(option)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 130)
                    }
                    HStack {
                        Text("Quick Unmask Hotkey").font(.callout)
                        Spacer()
                        Picker("Quick Unmask Hotkey", selection: $prefs.quickUnmaskHotkey) {
                            ForEach(QuickUnmaskHotkey.allCases) { option in
                                Text(option.title).tag(option)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 130)
                    }
                    HStack {
                        Text("Show Window Hotkey").font(.callout)
                        Spacer()
                        Picker("Show Window Hotkey", selection: $prefs.showWindowHotkey) {
                            ForEach(ShowWindowHotkey.allCases) { option in
                                Text(option.title).tag(option)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 130)
                    }
                    Toggle("Show floating HUD after Quick Mask", isOn: $prefs.showQuickMaskHUD)
                        .toggleStyle(ThemeToggleStyle())
                }

                sectionCard(title: "Detection & Rules", systemImage: "checklist") {
                    Toggle("Auto-detect personal data & secrets", isOn: $prefs.automatic)
                        .toggleStyle(ThemeToggleStyle())
                    Toggle("Smart placeholder names (e.g. DB_PASSWORD)", isOn: $prefs.smartPlaceholderNaming)
                        .toggleStyle(ThemeToggleStyle())
                    Toggle("Wrap placeholders with [ ]", isOn: $prefs.wrapPlaceholdersWithBrackets)
                        .toggleStyle(ThemeToggleStyle())
                    Toggle("Detect names & orgs (on-device)", isOn: $prefs.detectNames)
                        .toggleStyle(ThemeToggleStyle())
                    Toggle("Save custom words & regex locally", isOn: $prefs.saveRulesLocally)
                        .toggleStyle(ThemeToggleStyle())
                    Divider()
                    HStack(spacing: 8) {
                        Button("Manage Words", action: openWords)
                            .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                        Button("Regex Rules", action: openRegex)
                            .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 8)
                        Button("Import") { prefs.importRulesProfile() }
                            .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                        Button("Export") { prefs.exportRulesProfile() }
                            .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(ActionButtonStyle())
                }

                sectionCard(title: "Local AI Assist (Qwen2.5-0.5B)", systemImage: "sparkles") {
                    Toggle("Enable Local AI Assist (Qwen2.5-0.5B)", isOn: $prefs.localAIAssist)
                        .toggleStyle(ThemeToggleStyle())
                    Text("Runs 100% on-device after downloading (~398 MB). Suggests missed sensitive values and placeholder names without replacing regex detection.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if !localAI.isRuntimeAvailable {
                        Label("Install llama.cpp (`brew install llama.cpp`) to run Qwen2.5-0.5B locally.", systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    HStack(spacing: 10) {
                        if localAI.isDownloading {
                            ProgressView(value: localAI.downloadProgress)
                                .frame(maxWidth: .infinity)
                            Text("\(Int(localAI.downloadProgress * 100))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                            Button("Cancel") { localAI.cancelDownload() }
                                .buttonStyle(ActionButtonStyle())
                        } else if localAI.isModelDownloaded {
                            Label("Qwen2.5-0.5B ready", systemImage: "checkmark.circle.fill")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.green)
                            Spacer()
                            Button("Delete Model", role: .destructive) { localAI.deleteModel() }
                                .buttonStyle(ActionButtonStyle())
                        } else {
                            Label("Model not downloaded", systemImage: "arrow.down.circle")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Download Model (~398 MB)") { localAI.downloadModel() }
                                .buttonStyle(ActionButtonStyle(primary: true))
                        }
                    }
                    if let status = localAI.statusMessage {
                        Text(status)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                sectionCard(title: "Projects", systemImage: "folder") {
                    Toggle("Autosave opened projects", isOn: $prefs.autosaveProjects)
                        .toggleStyle(ThemeToggleStyle())
                    Text("Automatically saves changes to .ghostpaste files after a short pause. Untitled projects still ask before closing.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                sectionCard(title: "Export Defaults", systemImage: "square.and.arrow.up") {
                    HStack {
                        Text("Default PDF resolution").font(.callout)
                        Spacer()
                        Picker("Default PDF resolution", selection: $prefs.defaultPDFResolution) {
                            ForEach(PDFResolutionOption.allCases) { option in
                                Text(option.title).tag(option)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 165)
                    }
                    HStack {
                        Text("Batch PNG filename suffix").font(.callout)
                        Spacer()
                        TextField("-redacted", text: $prefs.defaultExportSuffix)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 165)
                    }
                }
            }
            .padding(24)
        }
        .frame(width: 560, height: 560)
        .background(Theme.background)
        .tint(Theme.blue)
    }

    private func sectionCard<Content: View>(title: String, systemImage: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: systemImage)
                .font(.headline)
            VStack(alignment: .leading, spacing: 10) {
                content()
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border.opacity(0.8)))
    }
}
