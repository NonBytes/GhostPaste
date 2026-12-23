import SwiftUI
import AppKit
import ServiceManagement
import UniformTypeIdentifiers

enum Theme {
    static let sidebarWidth: CGFloat = 340
    static let blue = Color(red: 0.34, green: 0.29, blue: 0.94)
    static let green = Color(red: 0.16, green: 0.67, blue: 0.28)
    static let background = Color(red: 0.96, green: 0.965, blue: 0.98)
    static let border = Color(red: 0.84, green: 0.84, blue: 0.89)
}

// Backs the Actions menu: ContentView/ImageWorkspace publish the current
// window's actions here as their own state changes, and the App's Commands
// read them back, so each shortcut lives in exactly one place and shows up
// in the menu bar too. (SwiftUI's FocusedValue needs the window to hold
// genuine SwiftUI focus, which this single-window app never establishes, so
// a plain @Observable singleton is used instead.)
struct TextActions {
    let paste: () -> Void
    let copyForAI: () -> Void
    let canCopyForAI: Bool
}

struct ImageActions {
    let open: () -> Void
    let paste: () -> Void
    let fit: () -> Void
    let undo: () -> Void
    let canUndo: Bool
    let redo: () -> Void
    let canRedo: Bool
    let rescan: () -> Void
    let canRescan: Bool
    let exportPNG: () -> Void
    let canExport: Bool
    let copyForAI: () -> Void
    let canCopyForAI: Bool
}

struct SharedActions {
    let manageWords: () -> Void
    let regexRules: () -> Void
    let openSettings: () -> Void
}

@MainActor
@Observable
final class MenuActions {
    static let shared = MenuActions()
    private init() {}

    var textActions: TextActions?
    var imageActions: ImageActions?
    var sharedActions: SharedActions?
}

@MainActor
@Observable
final class AppPreferences {
    var custom = ""
    @ObservationIgnored private var customHistory = UndoRedoStack<String>()
    var canUndoCustom: Bool { customHistory.canUndo }
    var canRedoCustom: Bool { customHistory.canRedo }

    // Every place that edits the custom masking-words list (the Manage masking words sheet, or
    // selecting text in the Text workspace to add it) calls this first, so each edit is one step.
    func pushCustomUndo() {
        customHistory.push(custom)
    }

    func undoCustom() {
        guard let previous = customHistory.undo(current: custom) else { return }
        custom = previous
    }

    func redoCustom() {
        guard let next = customHistory.redo(current: custom) else { return }
        custom = next
    }

    var regexRules: [RegexRule] = []
    var automatic = true
    var detectNames = false
    var saveRulesLocally: Bool {
        didSet {
            UserDefaults.standard.set(saveRulesLocally, forKey: "saveRulesLocally")
            if saveRulesLocally {
                RulesStore.save(custom: custom, rules: regexRules)
            } else {
                RulesStore.clear()
            }
        }
    }
    private enum ClipboardBackup {
        case text(String)
        case image(Data, NSPasteboard.PasteboardType)
    }

    var lastQuickMaskCount: Int?
    var isQuickMasking = false
    var lastUnmaskMappings: [UnmaskMapping] = []
    private var lastClipboardBackup: ClipboardBackup?
    var canUndoQuickMask: Bool { lastClipboardBackup != nil && !isQuickMasking }
    var quickMaskHotkey: QuickMaskHotkey {
        didSet {
            UserDefaults.standard.set(quickMaskHotkey.rawValue, forKey: "quickMaskHotkey")
            applyQuickMaskHotkey()
        }
    }
    var quickUnmaskHotkey: QuickUnmaskHotkey {
        didSet {
            UserDefaults.standard.set(quickUnmaskHotkey.rawValue, forKey: "quickUnmaskHotkey")
            applyQuickUnmaskHotkey()
        }
    }
    var showWindowHotkey: ShowWindowHotkey {
        didSet {
            UserDefaults.standard.set(showWindowHotkey.rawValue, forKey: "showWindowHotkey")
            applyShowWindowHotkey()
        }
    }
    var smartPlaceholderNaming: Bool {
        didSet {
            UserDefaults.standard.set(smartPlaceholderNaming, forKey: "smartPlaceholderNaming")
        }
    }
    var wrapPlaceholdersWithBrackets: Bool {
        didSet {
            UserDefaults.standard.set(wrapPlaceholdersWithBrackets, forKey: "wrapPlaceholdersWithBrackets")
        }
    }
    var localAIAssist: Bool {
        didSet {
            UserDefaults.standard.set(localAIAssist, forKey: "localAIAssist")
        }
    }
    private static var canManageLoginItem: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
            && ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
    }

    var launchAtLogin: Bool {
        didSet {
            UserDefaults.standard.set(launchAtLogin, forKey: "launchAtLogin")
            if launchAtLogin {
                if Self.canManageLoginItem { try? SMAppService.mainApp.register() }
                if !hideDockIcon { hideDockIcon = true }
            } else {
                if Self.canManageLoginItem { try? SMAppService.mainApp.unregister() }
            }
        }
    }
    var hideDockIcon: Bool {
        didSet {
            UserDefaults.standard.set(hideDockIcon, forKey: "hideDockIcon")
            RedactLensAppDelegate.hideDockWhenClosed = hideDockIcon
            applyDockPolicy()
        }
    }
    var showQuickMaskHUD: Bool {
        didSet {
            UserDefaults.standard.set(showQuickMaskHUD, forKey: "showQuickMaskHUD")
        }
    }
    var defaultPDFResolution: PDFResolutionOption {
        didSet {
            UserDefaults.standard.set(defaultPDFResolution.rawValue, forKey: "defaultPDFResolution")
        }
    }
    var defaultExportSuffix: String {
        didSet {
            UserDefaults.standard.set(defaultExportSuffix, forKey: "defaultExportSuffix")
        }
    }
    var autosaveProjects: Bool {
        didSet {
            UserDefaults.standard.set(autosaveProjects, forKey: "autosaveProjects")
        }
    }

    init() {
        let save = UserDefaults.standard.bool(forKey: "saveRulesLocally")
        self.saveRulesLocally = save
        let savedHotkey = UserDefaults.standard.string(forKey: "quickMaskHotkey").flatMap(QuickMaskHotkey.init(rawValue:))
        self.quickMaskHotkey = savedHotkey ?? .ctrlOptionM
        let savedUnmaskHotkey = UserDefaults.standard.string(forKey: "quickUnmaskHotkey").flatMap(QuickUnmaskHotkey.init(rawValue:))
        self.quickUnmaskHotkey = savedUnmaskHotkey ?? .ctrlOptionU
        let savedShowWindowHotkey = UserDefaults.standard.string(forKey: "showWindowHotkey").flatMap(ShowWindowHotkey.init(rawValue:))
        self.showWindowHotkey = savedShowWindowHotkey ?? .ctrlOptionShiftG
        self.smartPlaceholderNaming = UserDefaults.standard.object(forKey: "smartPlaceholderNaming") as? Bool ?? true
        self.wrapPlaceholdersWithBrackets = UserDefaults.standard.object(forKey: "wrapPlaceholdersWithBrackets") as? Bool ?? true
        self.localAIAssist = UserDefaults.standard.bool(forKey: "localAIAssist")
        self.launchAtLogin = UserDefaults.standard.bool(forKey: "launchAtLogin")
        self.hideDockIcon = UserDefaults.standard.bool(forKey: "hideDockIcon")
        self.showQuickMaskHUD = UserDefaults.standard.object(forKey: "showQuickMaskHUD") as? Bool ?? true
        let savedRes = UserDefaults.standard.integer(forKey: "defaultPDFResolution")
        self.defaultPDFResolution = PDFResolutionOption(rawValue: savedRes) ?? .original
        self.defaultExportSuffix = UserDefaults.standard.string(forKey: "defaultExportSuffix") ?? "-redacted"
        self.autosaveProjects = UserDefaults.standard.object(forKey: "autosaveProjects") as? Bool ?? true
        if save {
            let loaded = RulesStore.load()
            self.custom = loaded.custom
            self.regexRules = loaded.rules
        }
        RedactLensAppDelegate.hideDockWhenClosed = self.hideDockIcon
    }

    func applyDockPolicy() {
        let hasVisibleWindow = NSApplication.shared.windows.contains { $0.canBecomeMain && $0.isVisible }
        let policy: NSApplication.ActivationPolicy = (hideDockIcon && !hasVisibleWindow) ? .accessory : .regular
        NSApplication.shared.setActivationPolicy(policy)
        if policy == .regular {
            NSApplication.shared.activate(ignoringOtherApps: true)
        }
    }

    func applyQuickMaskHotkey() {
        GlobalHotKeyManager.shared.register(quickMaskHotkey) { [weak self] in
            self?.maskClipboard(showHUD: true)
        }
    }

    func applyQuickUnmaskHotkey() {
        GlobalHotKeyManager.shared.registerUnmask(quickUnmaskHotkey) { [weak self] in
            self?.unmaskClipboardReply()
        }
    }

    func applyShowWindowHotkey() {
        GlobalHotKeyManager.shared.registerShowWindow(showWindowHotkey) {
            RedactLensAppDelegate.showMainWindow()
        }
    }

    @discardableResult
    func maskClipboard(pasteboard: NSPasteboard = .general, showHUD: Bool = false) -> Int? {
        guard !isQuickMasking else { return nil }
        if let input = pasteboard.string(forType: .string), !input.isEmpty {
            lastClipboardBackup = .text(input)
            let result = Masker.mask(
                input,
                custom: custom,
                automatic: automatic,
                regexRules: regexRules,
                detectNames: detectNames,
                smartNaming: smartPlaceholderNaming,
                includeBrackets: wrapPlaceholdersWithBrackets
            )
            pasteboard.clearContents()
            pasteboard.setString(result.text, forType: .string)
            let mappings = result.replacements.filter(\.isMasked).map {
                UnmaskMapping(placeholder: $0.replacement, original: $0.original, source: "Quick Mask")
            }
            if !mappings.isEmpty { lastUnmaskMappings = mappings }
            let count = result.counts.values.reduce(0, +)
            lastQuickMaskCount = count
            if showHUD && showQuickMaskHUD {
                QuickMaskHUD.shared.show(count > 0 ? "Masked \(count) value\(count == 1 ? "" : "s")" : "No sensitive data found")
            }
            return count
        }
        let imageEntry: (Data, NSPasteboard.PasteboardType)? =
            pasteboard.data(forType: .png).map { ($0, .png) }
            ?? pasteboard.data(forType: .tiff).map { ($0, .tiff) }
        if let (data, type) = imageEntry {
            Task { await maskClipboardImage(data: data, type: type, pasteboard: pasteboard, showHUD: showHUD) }
            return nil
        }
        lastQuickMaskCount = nil
        if showHUD && showQuickMaskHUD {
            QuickMaskHUD.shared.show("Clipboard is empty", isWarning: true)
        }
        return nil
    }

    @discardableResult
    func maskClipboardImage(data: Data, type: NSPasteboard.PasteboardType, pasteboard: NSPasteboard = .general, showHUD: Bool = false) async -> Int? {
        guard !isQuickMasking else { return nil }
        isQuickMasking = true
        defer { isQuickMasking = false }
        let customWords = custom
        let rules = regexRules
        let names = detectNames
        let useAuto = automatic
        let result: (png: Data?, count: Int, mappings: [UnmaskMapping])? = await Task.detached(priority: .userInitiated) { () -> (png: Data?, count: Int, mappings: [UnmaskMapping])? in
            guard let cgImage = ImageRedaction.decode(data),
                  let detected = try? ImageRedaction.scan(cgImage, custom: customWords, rules: rules, detectNames: names) else {
                return nil
            }
            let boxes = useAuto ? detected : detected.filter {
                $0.label == "CUSTOM" || $0.label.hasPrefix("REGEX_") || $0.label == "NAME" || $0.label == "ORG"
            }
            guard !boxes.isEmpty,
                  let png = ImageRedaction.png(cgImage, boxes: boxes, style: .placeholder) else {
                return (nil, 0, [])
            }
            let mappings = zip(boxes, RedactionBox.placeholderLabels(for: boxes)).compactMap { box, label -> UnmaskMapping? in
                guard box.enabled, !box.originalText.isEmpty else { return nil }
                return UnmaskMapping(placeholder: label, original: box.originalText, source: "Quick Mask")
            }
            return (png, boxes.count, mappings)
        }.value
        guard let result else {
            lastQuickMaskCount = nil
            return nil
        }
        if let png = result.png, result.count > 0 {
            lastClipboardBackup = .image(data, type)
            pasteboard.clearContents()
            pasteboard.setData(png, forType: .png)
            if !result.mappings.isEmpty { lastUnmaskMappings = result.mappings }
        }
        lastQuickMaskCount = result.count
        if showHUD && showQuickMaskHUD {
            QuickMaskHUD.shared.show(result.count > 0 ? "Masked \(result.count) area\(result.count == 1 ? "" : "s")" : "No sensitive data found")
        }
        return result.count
    }

    @discardableResult
    func undoLastQuickMask(pasteboard: NSPasteboard = .general) -> Bool {
        guard let backup = lastClipboardBackup else { return false }
        pasteboard.clearContents()
        switch backup {
        case .text(let original):
            pasteboard.setString(original, forType: .string)
        case .image(let data, let type):
            pasteboard.setData(data, forType: type)
        }
        lastClipboardBackup = nil
        lastQuickMaskCount = nil
        return true
    }

    @discardableResult
    func unmaskClipboardReply(pasteboard: NSPasteboard = .general, showHUD: Bool = false) -> Int? {
        guard !lastUnmaskMappings.isEmpty else {
            if showHUD && showQuickMaskHUD {
                QuickMaskHUD.shared.show("No masked placeholders in session", isWarning: true)
            }
            return nil
        }
        guard let input = pasteboard.string(forType: .string), !input.isEmpty else {
            if showHUD && showQuickMaskHUD {
                QuickMaskHUD.shared.show("Clipboard has no text", isWarning: true)
            }
            return nil
        }
        let restored = Masker.unmaskReply(input, using: lastUnmaskMappings)
        guard restored.restoredCount > 0 else {
            if showHUD && showQuickMaskHUD {
                QuickMaskHUD.shared.show("No matching placeholders found", isWarning: true)
            }
            return 0
        }
        lastClipboardBackup = .text(input)
        pasteboard.clearContents()
        pasteboard.setString(restored.text, forType: .string)
        if showHUD && showQuickMaskHUD {
            QuickMaskHUD.shared.show("Restored \(restored.restoredCount) placeholder\(restored.restoredCount == 1 ? "" : "s")")
        }
        return restored.restoredCount
    }

    func exportRulesProfile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "GhostPaste-Profile.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? RulesStore.exportProfileData(custom: custom, rules: regexRules) else { return }
        try? data.write(to: url, options: .atomic)
    }

    func importRulesProfile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? Data(contentsOf: url),
              let profile = try? RulesStore.importProfile(from: data) else { return }
        pushCustomUndo()
        custom = CustomWords.merging(profile.customWords.joined(separator: "\n"), into: custom)
        regexRules = RulesStore.mergeRegexRules(existing: regexRules, imported: profile.regexRules)
    }
}

@MainActor
private final class HoldEyeButton: NSButton {
    var onHoldChanged: ((Bool) -> Void)?

    override func mouseDown(with event: NSEvent) {
        isHighlighted = true
        onHoldChanged?(true)
        while let nextEvent = window?.nextEvent(matching: [.leftMouseUp, .leftMouseDragged]) {
            if nextEvent.type == .leftMouseUp {
                break
            }
        }
        isHighlighted = false
        onHoldChanged?(false)
    }
}

@MainActor
private final class PasswordAccessoryView: NSView {
    private let secureField: NSSecureTextField
    private let plainField: NSTextField
    private let toggleButton: HoldEyeButton
    private var revealed = false
    private var savedSelection: NSRange?

    var activeField: NSTextField { revealed ? plainField : secureField }
    var password: String { activeField.stringValue }

    init(placeholder: String, initialPassword: String = "", width: CGFloat = 260) {
        let fieldRect = NSRect(x: 0, y: 0, width: width, height: 24)
        self.secureField = NSSecureTextField(frame: fieldRect)
        self.plainField = NSTextField(frame: fieldRect)
        self.toggleButton = HoldEyeButton(frame: NSRect(x: width - 28, y: 2, width: 22, height: 20))
        super.init(frame: fieldRect)

        secureField.placeholderString = placeholder
        plainField.placeholderString = placeholder
        secureField.stringValue = initialPassword
        plainField.stringValue = initialPassword
        plainField.isHidden = true

        toggleButton.bezelStyle = .inline
        toggleButton.isBordered = false
        toggleButton.contentTintColor = .secondaryLabelColor
        toggleButton.image = NSImage(systemSymbolName: "eye", accessibilityDescription: "Hold to show password")
        toggleButton.toolTip = "Hold to show password"
        toggleButton.onHoldChanged = { [weak self] isHeld in
            self?.setRevealed(isHeld)
        }

        addSubview(secureField)
        addSubview(plainField)
        addSubview(toggleButton)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    static func makeSavePanelAccessory(initialPassword: String) -> (container: NSView, input: PasswordAccessoryView) {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 392, height: 42))
        let label = NSTextField(labelWithString: "Password (optional):")
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.textColor = .secondaryLabelColor
        label.frame = NSRect(x: 12, y: 12, width: 130, height: 18)

        let input = PasswordAccessoryView(
            placeholder: "Leave empty for no encryption",
            initialPassword: initialPassword,
            width: 236
        )
        input.frame = NSRect(x: 144, y: 9, width: 236, height: 24)
        container.addSubview(label)
        container.addSubview(input)
        return (container, input)
    }

    private func setRevealed(_ show: Bool) {
        guard show != revealed else { return }
        let currentText = activeField.stringValue
        if show {
            savedSelection = secureField.currentEditor()?.selectedRange
        }
        revealed = show
        secureField.stringValue = currentText
        plainField.stringValue = currentText
        secureField.isHidden = show
        plainField.isHidden = !show
        toggleButton.contentTintColor = show ? .labelColor : .secondaryLabelColor
        toggleButton.image = NSImage(
            systemSymbolName: show ? "eye.slash" : "eye",
            accessibilityDescription: show ? "Showing password" : "Hold to show password"
        )
        if !show {
            window?.makeFirstResponder(secureField)
            if let savedSelection {
                secureField.currentEditor()?.selectedRange = savedSelection
            }
        }
    }
}

extension Notification.Name {
    static let redactLensOpenFiles = Notification.Name("redactLensOpenFiles")
    static let ghostPasteToggleFind = Notification.Name("ghostPasteToggleFind")
    static let ghostPasteToggleJumpToLine = Notification.Name("ghostPasteToggleJumpToLine")
}

final class RedactLensAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    @MainActor static var pendingURLs: [URL] = []
    @MainActor static var allowQuit = false
    @MainActor static var hideDockWhenClosed = false
    @MainActor static var hasFittedInitialWindow = false
    @MainActor static var confirmSaveIfDirty: () -> Bool = { true }
    @MainActor static var presentClosePrompt: () -> Void = { promptCloseOrBackground() }
    @MainActor static var openMainWindow: (() -> Void)?

    @MainActor static func showMainWindow(fallbackOpen: (() -> Void)? = nil) {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.unhide(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
        let mainWindow = NSApplication.shared.windows.first {
            $0.canBecomeMain && $0.title == "GhostPaste"
        }
        if let mainWindow {
            if mainWindow.isMiniaturized {
                mainWindow.deminiaturize(nil)
            }
            mainWindow.makeKeyAndOrderFront(nil)
            mainWindow.orderFrontRegardless()
        } else {
            (fallbackOpen ?? openMainWindow)?()
        }
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    @MainActor static func consumePendingURLs() -> [URL] {
        let urls = pendingURLs
        pendingURLs = []
        return urls
    }

    @MainActor static func hideAllWindows() {
        for window in NSApplication.shared.windows where window.isVisible {
            window.orderOut(nil)
        }
        if hideDockWhenClosed {
            NSApplication.shared.setActivationPolicy(.accessory)
        }
    }

    @MainActor static func promptCloseOrBackground() {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
              NSClassFromString("XCTestCase") == nil else { return }
        let alert = NSAlert()
        alert.messageText = "Close GhostPaste?"
        alert.informativeText = "Choose whether to quit GhostPaste completely or keep it running in the Menu Bar."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Run in Background")
        alert.addButton(withTitle: "Close App")
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            hideAllWindows()
        case .alertSecondButtonReturn:
            guard confirmSaveIfDirty() else { return }
            allowQuit = true
            NSApplication.shared.terminate(nil)
        default:
            break
        }
    }

    @MainActor static func attachMainWindowDelegate() {
        guard let delegate = NSApplication.shared.delegate as? NSWindowDelegate else { return }
        for window in NSApplication.shared.windows where window.canBecomeMain && window.title == "GhostPaste" {
            window.delegate = delegate
            if !hasFittedInitialWindow, let screen = window.screen ?? NSScreen.main {
                hasFittedInitialWindow = true
                let targetFrame = screen.visibleFrame
                window.setFrame(targetFrame, display: true)
                DispatchQueue.main.async {
                    window.setFrame(targetFrame, display: true)
                }
            }
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willPowerOffNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in Self.allowQuit = true }
        }
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: nil,
            queue: .main
        ) { note in
            let closing = note.object as? NSWindow
            Task { @MainActor in
                guard Self.hideDockWhenClosed else { return }
                let stillOpen = NSApplication.shared.windows.contains {
                    $0 !== closing && $0.canBecomeMain && $0.isVisible
                }
                if !stillOpen {
                    NSApplication.shared.setActivationPolicy(.accessory)
                }
            }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if MainActor.assumeIsolated({ Self.allowQuit }) {
            return .terminateNow
        }
        Task { @MainActor in
            Self.presentClosePrompt()
        }
        return .terminateCancel
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if MainActor.assumeIsolated({ Self.allowQuit }) {
            return true
        }
        MainActor.assumeIsolated {
            Self.presentClosePrompt()
        }
        return false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let files = urls.filter(\.isFileURL)
        guard !files.isEmpty else { return }
        MainActor.assumeIsolated {
            Self.pendingURLs.append(contentsOf: files)
            if Self.hideDockWhenClosed {
                NSApplication.shared.setActivationPolicy(.regular)
            }
            for window in NSApplication.shared.windows where window.canBecomeMain && window.title == "GhostPaste" {
                window.makeKeyAndOrderFront(nil)
            }
            NSApplication.shared.activate(ignoringOtherApps: true)
            NotificationCenter.default.post(name: .redactLensOpenFiles, object: nil)
        }
    }
}

@main
struct RedactLensApp: App {
    @NSApplicationDelegateAdaptor(RedactLensAppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow
    @State private var updater = UpdateChecker()
    @State private var prefs = AppPreferences()
    @State private var projects = ProjectCoordinator()

    var body: some Scene {
        Window("GhostPaste", id: "main") {
            AppRootView(updater: updater, prefs: prefs)
                .environment(projects)
                .preferredColorScheme(.light)
        }
        .defaultSize(width: 1380, height: 840)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About GhostPaste") {
                    let credits = NSMutableAttributedString(string: "GitHub · NonBytes/GhostPaste")
                    credits.addAttributes([
                        .link: URL(string: "https://github.com/NonBytes/GhostPaste")!,
                        .font: NSFont.systemFont(ofSize: 12)
                    ], range: NSRange(location: 0, length: credits.length))
                    NSApplication.shared.orderFrontStandardAboutPanel(options: [.credits: credits])
                }
            }
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") {
                    Task { await updater.checkInteractively() }
                }
                .disabled(updater.checking)
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { MenuActions.shared.sharedActions?.openSettings() }
                    .keyboardShortcut(",", modifiers: [.command])
                    .disabled(MenuActions.shared.sharedActions == nil)
            }
            CommandGroup(replacing: .appTermination) {
                Button("Quit GhostPaste…") {
                    RedactLensAppDelegate.promptCloseOrBackground()
                }
                .keyboardShortcut("q", modifiers: [.command])
            }
            CommandMenu("Actions") {
                Button("Paste from Clipboard") { MenuActions.shared.textActions?.paste() }
                    .keyboardShortcut("v", modifiers: [.command, .shift])
                    .disabled(MenuActions.shared.textActions == nil)
                Button("Find in Text…") { NotificationCenter.default.post(name: .ghostPasteToggleFind, object: nil) }
                    .keyboardShortcut("f", modifiers: [.command])
                    .disabled(MenuActions.shared.textActions == nil)
                Button("Jump to Line…") { NotificationCenter.default.post(name: .ghostPasteToggleJumpToLine, object: nil) }
                    .keyboardShortcut("l", modifiers: [.command])
                    .disabled(MenuActions.shared.textActions == nil)
                Button("Open Image…") { MenuActions.shared.imageActions?.open() }
                    .disabled(MenuActions.shared.imageActions == nil)
                Divider()
                Button("Fit to Window") { MenuActions.shared.imageActions?.fit() }
                    .keyboardShortcut("0", modifiers: [.command])
                    .disabled(MenuActions.shared.imageActions == nil)
                Divider()
                Button("Manage Masking Words…") { MenuActions.shared.sharedActions?.manageWords() }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                    .disabled(MenuActions.shared.sharedActions == nil)
                Button("Regex Rules…") { MenuActions.shared.sharedActions?.regexRules() }
                    .keyboardShortcut("r", modifiers: [.command])
                    .disabled(MenuActions.shared.sharedActions == nil)
                Divider()
                Button("Export Rules Profile…") { prefs.exportRulesProfile() }
                Button("Import Rules Profile…") { prefs.importRulesProfile() }
                Divider()
                Button("Rescan Image") { MenuActions.shared.imageActions?.rescan() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                    .disabled(!(MenuActions.shared.imageActions?.canRescan ?? false))
                Button("Export PNG…") { MenuActions.shared.imageActions?.exportPNG() }
                    .keyboardShortcut("s", modifiers: [.command])
                    .disabled(!(MenuActions.shared.imageActions?.canExport ?? false))
                Button("Copy for AI") {
                    if let textActions = MenuActions.shared.textActions {
                        textActions.copyForAI()
                    } else {
                        MenuActions.shared.imageActions?.copyForAI()
                    }
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(!(MenuActions.shared.textActions?.canCopyForAI ?? MenuActions.shared.imageActions?.canCopyForAI ?? false))
            }
        }
        MenuBarExtra("GhostPaste", systemImage: "eye.slash.circle") {
            MenuBarContentView(prefs: prefs, projects: projects) {
                openWindow(id: "main")
            }
        }
    }
}

struct MenuBarContentView: View {
    @Bindable var prefs: AppPreferences
    @Bindable var projects: ProjectCoordinator
    let openMainWindow: () -> Void

    private var hasOpenProject: Bool {
        projects.activeProjectURL != nil || projects.activeProjectName != "Untitled Project"
    }

    var body: some View {
        Button("Mask Clipboard (\(prefs.quickMaskHotkey.title))") {
            prefs.maskClipboard(showHUD: true)
        }
        .disabled(prefs.isQuickMasking)
        Button("Unmask Clipboard Reply") {
            prefs.unmaskClipboardReply(showHUD: true)
        }
        .disabled(prefs.lastUnmaskMappings.isEmpty)
        Button("Undo Last Quick Mask") {
            if prefs.undoLastQuickMask(), prefs.showQuickMaskHUD {
                QuickMaskHUD.shared.show("Restored previous clipboard")
            }
        }
        .disabled(!prefs.canUndoQuickMask)
        if let count = prefs.lastQuickMaskCount {
            Text("Last masked: \(count) value\(count == 1 ? "" : "s")")
        }
        if hasOpenProject {
            Divider()
            Button("Add Clipboard to \"\(projects.activeProjectName)\"") {
                projects.onAddClipboardToProject()
            }
        }
        Divider()
        Button(prefs.showWindowHotkey == .off ? "Show GhostPaste" : "Show GhostPaste (\(prefs.showWindowHotkey.title))") {
            RedactLensAppDelegate.showMainWindow(fallbackOpen: openMainWindow)
        }
        Button("Settings…") {
            NSApplication.shared.setActivationPolicy(.regular)
            NSApplication.shared.activate(ignoringOtherApps: true)
            MenuActions.shared.sharedActions?.openSettings()
        }
        Divider()
        Button("Quit GhostPaste") {
            guard RedactLensAppDelegate.confirmSaveIfDirty() else { return }
            RedactLensAppDelegate.allowQuit = true
            NSApplication.shared.terminate(nil)
        }
    }
}

// On a bundle id that has never run Accurate OCR on this device, Vision's
// first-use ANE/CoreML compile costs ~25s (see HANDOFF.md); show a splash
// instead of a frozen window while OCRService.prepare() pays that cost once.
struct AppRootView: View {
    @Environment(\.openWindow) private var openWindow
    let updater: UpdateChecker
    let prefs: AppPreferences
    @State private var ready = false

    var body: some View {
        ZStack {
            ContentView(updater: updater, prefs: prefs)
                .opacity(ready ? 1 : 0)
            if !ready {
                SplashView()
            }
        }
        .task {
            RedactLensAppDelegate.openMainWindow = { openWindow(id: "main") }
            prefs.applyDockPolicy()
            prefs.applyQuickMaskHotkey()
            prefs.applyQuickUnmaskHotkey()
            prefs.applyShowWindowHotkey()
            await OCRService.shared.prepare()
            withAnimation(.easeOut(duration: 0.25)) { ready = true }
            await updater.checkInBackground()
        }
    }
}

struct SplashView: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(nsImage: Brand.icon).resizable().interpolation(.high)
                .frame(width: 72, height: 72)
            Text("GhostPaste").font(.title2.bold())
            ProgressView().controlSize(.small)
            Text("Preparing on-device OCR…")
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(minWidth: 1220, minHeight: 780)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
    }
}

struct ContentView: View {
    @Environment(ProjectCoordinator.self) private var projects
    let updater: UpdateChecker
    @Bindable var prefs: AppPreferences
    @State private var restoringProject = false
    @State private var source = ""
    @State private var wordsWindow: NSWindow?
    @State private var regexWindow: NSWindow?
    @State private var settingsWindow: NSWindow?
    @State private var textWindow: NSWindow?
    @State private var editedOutput: String?
    @State private var copied = false
    @State private var clipboardChange: Int?
    @State private var excluded: Set<String> = []
    @State private var customPlaceholders: [String: String] = [:]
    @State private var masking = TextMaskSession()
    // Tracks whichever text editor's selection changed last, so the toolbar's "Add to custom mask"
    // button works for people who don't reach for the right-click menu. The view itself is kept
    // too, so the button can call its maskCurrentSelection() and get the same collapse-the-
    // selection behavior as the context-menu path, rather than mutating prefs.custom directly and
    // leaving the view's own (now stale) selection highlighted.
    @State private var hasMaskSelection = false
    @State private var activeMaskView: MaskingNSTextView?
    private var result: MaskResult { masking.result }
    private var maskInput: TextMaskInput {
        .init(source: source, custom: prefs.custom, automatic: prefs.automatic,
              excluded: excluded, rules: prefs.regexRules, detectNames: prefs.detectNames,
              reservedPlaceholders: reservedPlaceholders(for: .image),
              customPlaceholders: customPlaceholders,
              smartNaming: prefs.smartPlaceholderNaming,
              includeBrackets: prefs.wrapPlaceholdersWithBrackets)
    }

    @State private var mode: WorkspaceMode = .text
    @State private var session = ImageSession()
    @State private var autosaveTask: Task<Void, Never>?
    @State private var cachedProjectPNGs: [ObjectIdentifier: Data] = [:]
    @State private var scrollSync = ScrollSyncCoordinator()
    @AppStorage("syncTextScroll") private var syncTextScroll = true
    @State private var showTextFind = false
    @State private var textFindQuery = ""
    @State private var findMatchStatus: (current: Int, total: Int) = (0, 0)
    @State private var showJumpToLine = false
    @State private var jumpLineText = ""

    var body: some View {
        mainShell
            .onAppear {
                MenuActions.shared.sharedActions = SharedActions(
                    manageWords: openWordsWindow,
                    regexRules: openRegexWindow,
                    openSettings: openSettingsWindow
                )
            }
            .onChange(of: syncTextScroll) { scrollSync.isEnabled = syncTextScroll }
            .onChange(of: source) { oldValue, newValue in
                if oldValue.isEmpty && !newValue.isEmpty {
                    scrollSync.scrollToTop()
                }
            }
            .onChange(of: maskInput) {
                masking.update(maskInput)
                if !source.isEmpty || !excluded.isEmpty || projects.activeProjectID != nil {
                    markProjectDirty()
                }
            }
            .onChange(of: prefs.custom) {
                session.scan(prefs.custom, prefs.regexRules, detectNames: prefs.detectNames)
                if prefs.saveRulesLocally { RulesStore.save(custom: prefs.custom, rules: prefs.regexRules) }
            }
            .onChange(of: prefs.regexRules) {
                session.scan(prefs.custom, prefs.regexRules, detectNames: prefs.detectNames)
                if prefs.saveRulesLocally { RulesStore.save(custom: prefs.custom, rules: prefs.regexRules) }
            }
            .onChange(of: prefs.detectNames) {
                session.scan(prefs.custom, prefs.regexRules, detectNames: prefs.detectNames)
            }
            .onChange(of: prefs.smartPlaceholderNaming) { _, enabled in
                session.smartNaming = enabled
                session.scan(prefs.custom, prefs.regexRules, detectNames: prefs.detectNames)
            }
            .onChange(of: prefs.autosaveProjects) { _, enabled in
                if enabled {
                    scheduleAutosave()
                } else {
                    autosaveTask?.cancel()
                }
            }
            .onChange(of: mode) { _, newMode in handleModeChange(newMode) }
            .onChange(of: result.replacements.map(\.id)) {
                if mode != .image {
                    session.syncReservedPlaceholders(reservedPlaceholders(for: .text))
                }
            }
            .onChange(of: session.boxes) {
                markProjectDirty()
                if mode != .text {
                    masking.update(maskInput)
                }
            }
            .onChange(of: session.projectImages.map(\.id)) {
                markProjectDirty()
            }
    }

    private var mainShell: some View {
        VStack(spacing: 0) {
            if let update = updater.availableUpdate, !updater.dismissed {
                updateBanner(update)
            }
            workspaceContent
        }
        .background(Theme.background)
        .onAppear(perform: handleAppear)
        .onReceive(NotificationCenter.default.publisher(for: .redactLensOpenFiles)) { _ in
            let files = RedactLensAppDelegate.consumePendingURLs()
            if handleIncomingURLs(files) {
                NSApplication.shared.activate(ignoringOtherApps: true)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            handleIncomingURLs(urls.filter(\.isFileURL))
        }
    }

    private var textFindPopover: some View {
        HStack(spacing: 8) {
            SearchField(prompt: "Find in text…", text: $textFindQuery)
                .frame(width: 210)
                .onSubmit {
                    findMatchStatus = scrollSync.findText(textFindQuery, forward: true)
                }
                .onChange(of: textFindQuery) { _, newValue in
                    findMatchStatus = scrollSync.findText(newValue, forward: true)
                }
            Text(textFindQuery.isEmpty ? "" : "\(findMatchStatus.current)/\(findMatchStatus.total)")
                .font(.caption.monospacedDigit().weight(.medium))
                .foregroundStyle(findMatchStatus.total > 0 ? Theme.blue : .secondary)
                .lineLimit(1)
                .frame(width: 48, alignment: .trailing)
            Button {
                findMatchStatus = scrollSync.findText(textFindQuery, forward: false)
            } label: {
                Image(systemName: "chevron.up")
            }
            .buttonStyle(ActionButtonStyle())
            .disabled(textFindQuery.isEmpty)
            .help("Previous match")
            Button {
                findMatchStatus = scrollSync.findText(textFindQuery, forward: true)
            } label: {
                Image(systemName: "chevron.down")
            }
            .buttonStyle(ActionButtonStyle())
            .disabled(textFindQuery.isEmpty)
            .help("Next match")
        }
        .padding(12)
        .presentationBackground(Color.white)
    }

    private var jumpToLinePopover: some View {
        HStack(spacing: 8) {
            TextField("Line #", text: $jumpLineText)
                .textFieldStyle(.roundedBorder)
                .frame(width: 90)
                .onSubmit(submitJumpToLine)
            Button("Go", action: submitJumpToLine)
                .buttonStyle(ActionButtonStyle(primary: true))
        }
        .padding(12)
        .presentationBackground(Color.white)
    }

    private func handleModeChange(_ newMode: WorkspaceMode) {
        if newMode != .image { session.syncCurrentSlotFromSession() }
        if newMode != .text { MenuActions.shared.textActions = nil }
        if newMode != .image { MenuActions.shared.imageActions = nil }
        if newMode == .image {
            commitModeMappings(.text)
            session.syncReservedPlaceholders(reservedPlaceholders(for: .text))
        } else if newMode == .text {
            commitModeMappings(.image)
            masking.update(maskInput)
        } else if newMode == .unmask {
            let mappings = combinedWorkspaceMappings()
            if !mappings.isEmpty { projects.projectMappings = mappings }
        }
    }

    @ViewBuilder
    private var workspaceContent: some View {
        switch mode {
        case .image:
            ImageWorkspace(
                session: session,
                mode: $mode,
                detectNames: $prefs.detectNames,
                smartNaming: $prefs.smartPlaceholderNaming,
                custom: prefs.custom,
                rules: prefs.regexRules,
                words: openWordsWindow,
                regex: openRegexWindow,
                customPlaceholders: customPlaceholders,
                isPlaceholderInUse: isPlaceholderInUse,
                onRenamePlaceholder: renamePlaceholder,
                onResetPlaceholder: resetPlaceholder,
                showAIAssist: prefs.localAIAssist,
                onAIAssist: runImageLocalAIAssist
            )
        case .text:
            textWorkspace
        case .unmask:
            UnmaskReplyView(mode: $mode, prefs: prefs) {
                combinedWorkspaceMappings()
            }
        }
    }

    private func updateBanner(_ update: AppUpdateInfo) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill")
                .foregroundStyle(Theme.blue)
            Text("GhostPaste \(update.version) is available")
                .font(.callout.weight(.medium))
            Link("Download on GitHub", destination: update.url)
                .font(.callout.weight(.semibold))
                .foregroundStyle(Theme.blue)
            Spacer()
            Button { updater.dismissed = true } label: { Image(systemName: "xmark") }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss update notification")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Theme.blue.opacity(0.08))
        .overlay(Rectangle().frame(height: 1).foregroundStyle(Theme.border), alignment: .bottom)
    }

    private func handleAppear() {
        RedactLensAppDelegate.attachMainWindowDelegate()
        wireProjects()
        session.smartNaming = prefs.smartPlaceholderNaming
        session.onBeforeReplace = { commitModeMappings(.image) }
        session.onCommitExport = { commitModeMappings(.image) }
        masking.update(maskInput)
        scrollSync.isEnabled = syncTextScroll
        _ = handleIncomingURLs(RedactLensAppDelegate.consumePendingURLs())
    }

    private static let textFileExtensions: Set<String> = [
        "txt", "log", "json", "yaml", "yml", "env", "md", "markdown",
        "csv", "tsv", "xml", "conf", "ini", "properties", "sql",
        "sh", "zsh", "swift", "py", "js", "ts", "toml"
    ]

    private func isTextFileURL(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if Self.textFileExtensions.contains(ext) { return true }
        if let type = UTType(filenameExtension: ext),
           type.conforms(to: .plainText) || type.conforms(to: .sourceCode) {
            return true
        }
        return false
    }

    private func handleIncomingURLs(_ urls: [URL]) -> Bool {
        if let projectURL = urls.first(where: { $0.pathExtension.lowercased() == "ghostpaste" }) {
            openProjectFile(at: projectURL)
            return true
        }
        if let textURL = urls.first(where: isTextFileURL) {
            do {
                source = try String(contentsOf: textURL, encoding: .utf8)
                editedOutput = nil
                mode = .text
            } catch {
                showOpenFileError(url: textURL, error: error)
            }
            return true
        }
        guard !urls.isEmpty else { return false }
        mode = .image
        session.syncReservedPlaceholders(reservedPlaceholders(for: .text))
        session.loadFiles(urls, custom: prefs.custom, rules: prefs.regexRules, detectNames: prefs.detectNames)
        return true
    }

    private var hasProjectContent: Bool {
        !source.isEmpty
            || session.image != nil
            || !session.boxes.isEmpty
            || !projects.projectMappings.isEmpty
            || !customPlaceholders.isEmpty
    }

    private func markProjectDirty() {
        guard !restoringProject else { return }
        if projects.activeProjectID == nil && !hasProjectContent {
            projects.isDirty = false
            autosaveTask?.cancel()
        } else {
            projects.isDirty = true
            scheduleAutosave()
        }
    }

    private func scheduleAutosave() {
        autosaveTask?.cancel()
        guard prefs.autosaveProjects,
              projects.isDirty,
              projects.activeProjectURL != nil,
              projects.activeProjectID != nil,
              !restoringProject else { return }
        autosaveTask = Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard prefs.autosaveProjects,
                      projects.isDirty,
                      projects.activeProjectURL != nil,
                      projects.activeProjectID != nil,
                      !restoringProject else { return }
                _ = saveCurrentProject(saveAs: false)
            }
        }
    }

    private var canCopyTextForAI: Bool {
        !source.isEmpty && masking.isCurrent(maskInput)
    }

    private func syncTextMenuActions() {
        MenuActions.shared.textActions = TextActions(
            paste: pasteFromClipboard,
            copyForAI: copyTextForAI,
            canCopyForAI: canCopyTextForAI
        )
    }

    private var textWorkspace: some View {
        HStack(alignment: .top, spacing: 20) {
        VStack(alignment: .leading, spacing: 20) {
            WorkspaceHeader(mode: $mode)


            WorkspaceSummaryBar(
                originalTitle: "Original text", originalValue: "\(source.count) characters",
                maskedTitle: "Masked values", maskedValue: "\(result.counts.values.reduce(0, +)) values",
                trailingTitle: "Automatic detection") {
                    Text(prefs.automatic ? "Enabled" : "Disabled")
                }

            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Original text").font(.headline)
                        Spacer()
                        Button("Open File", systemImage: "doc.text", action: openTextFile)
                            .buttonStyle(ActionButtonStyle())
                        Button("Paste from clipboard", systemImage: "doc.on.clipboard", action: pasteFromClipboard)
                            .buttonStyle(ActionButtonStyle())
                    }
                    editor($source)
                }
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Text for AI").font(.headline)
                        Spacer()
                        Text(masking.processing ? "Updating…" : (editedOutput == nil ? "\(result.counts.values.reduce(0, +)) masked" : "Edited"))
                            .font(.caption.weight(.semibold)).foregroundStyle(Theme.blue)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Theme.blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 5))
                        Button {
                            showTextFind.toggle()
                            if !showTextFind { textFindQuery = "" }
                        } label: {
                            Label("Find", systemImage: "magnifyingglass")
                        }
                        .buttonStyle(ActionButtonStyle(selected: showTextFind))
                        .disabled(source.isEmpty)
                        .help("Find in text (⌘F)")
                        .popover(isPresented: $showTextFind, arrowEdge: .bottom) {
                            textFindPopover
                        }
                        Button {
                            showJumpToLine.toggle()
                        } label: {
                            Label("Line", systemImage: "number")
                        }
                        .buttonStyle(ActionButtonStyle(selected: showJumpToLine))
                        .disabled(source.isEmpty)
                        .help("Jump to line (⌘L)")
                        .popover(isPresented: $showJumpToLine, arrowEdge: .bottom) {
                            jumpToLinePopover
                        }
                        Button { openTextWindow() } label: {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                        }
                        .buttonStyle(ActionButtonStyle())
                        .disabled(!masking.isCurrent(maskInput))
                        .help("Expand and edit text")
                        .accessibilityLabel("Expand and edit text")
                        if prefs.localAIAssist {
                            AIAssistButton(
                                isDisabled: source.isEmpty,
                                readyHelp: "Scan with local Qwen2.5-0.5B for missed sensitive values",
                                action: runLocalAIAssist
                            )
                        }
                    }.frame(height: 36)
                    MaskablePreviewText(result: result, editedOutput: editedOutput, scrollSync: scrollSync, syncRole: .right, onMaskSelection: { selected in
                        prefs.pushCustomUndo()
                        prefs.custom = CustomWords.merging(selected, into: prefs.custom)
                    }, onSelectionChange: { text, view in hasMaskSelection = !text.isEmpty; activeMaskView = view })
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.blue.opacity(0.45)))
                }
            }
            .frame(minHeight: 260)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Toggle("Auto-detect personal data & secrets", isOn: $prefs.automatic)
                        .toggleStyle(ThemeToggleStyle())
                    Toggle("Detect names & orgs (on-device)", isOn: $prefs.detectNames)
                        .toggleStyle(ThemeToggleStyle())
                    Toggle("Sync scroll", isOn: $syncTextScroll)
                        .toggleStyle(ThemeToggleStyle())
                    Toggle("Auto Name", isOn: $prefs.smartPlaceholderNaming)
                        .toggleStyle(ThemeToggleStyle())
                        .help("Automatically name placeholders from surrounding config keys (e.g. DB_SERVER)")
                    BracketFormatPill(wrapWithBrackets: $prefs.wrapPlaceholdersWithBrackets)
                        .help("Choose whether masked placeholders are wrapped with [ ] (e.g. [EMAIL_1] vs EMAIL_1)")
                    Spacer()
                    Button("Add to custom mask", systemImage: "eye.slash") {
                        // Goes through the view itself (same as the right-click menu item) rather
                        // than mutating prefs.custom here directly, so its selection highlight is
                        // also collapsed — otherwise it's left pointing at stale text/offsets once
                        // the mask shrinks what was selected down to a placeholder.
                        activeMaskView?.maskCurrentSelection()
                    }
                    .buttonStyle(ActionButtonStyle())
                    .help("Add the selected text in either panel to custom masking words")
                    .disabled(!hasMaskSelection)
                    Button("Undo", systemImage: "arrow.uturn.backward") { prefs.undoCustom() }
                        .buttonStyle(ActionButtonStyle())
                        .keyboardShortcut("z")
                        .disabled(!prefs.canUndoCustom)
                    Button("Redo", systemImage: "arrow.uturn.forward") { prefs.redoCustom() }
                        .buttonStyle(ActionButtonStyle())
                        .keyboardShortcut("z", modifiers: [.command, .shift])
                        .disabled(!prefs.canRedoCustom)
                }
                Text("Email • Thai phone • ID • Long numbers • IP • URL / Domain • Token / Password / API key")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Custom masking").font(.headline)
                        Text("\(CustomWords.values(in: prefs.custom).count) words • Customer names, companies, addresses, or other values")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Manage masking words", systemImage: "list.bullet.rectangle") {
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
                Label("Review before sending. Detection may miss sensitive data.", systemImage: "eye")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                HStack(spacing: 10) {
                Button("Clear data", systemImage: "trash", role: .destructive) {
                    session.clear()
                    source = ""
                    prefs.custom = ""
                    editedOutput = nil
                    excluded.removeAll()
                    copied = false
                    projects.projectMappings = []
                    if NSPasteboard.general.changeCount == clipboardChange {
                        NSPasteboard.general.clearContents()
                    }
                    clipboardChange = nil
                }
                .buttonStyle(ActionButtonStyle())
                Button("Copy Original", systemImage: "doc.on.doc", action: copyOriginalText)
                    .buttonStyle(ActionButtonStyle())
                    .disabled(source.isEmpty)
                Button("Export", systemImage: "square.and.arrow.up", action: exportMaskedTextFile)
                    .buttonStyle(ActionButtonStyle())
                    .disabled(source.isEmpty || !masking.isCurrent(maskInput))
                Button(copied ? "Copied" : "Copy for AI", systemImage: copied ? "checkmark" : "doc.on.doc", action: copyTextForAI)
                .buttonStyle(ActionButtonStyle(primary: true))
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(source.isEmpty || !masking.isCurrent(maskInput))
                }
            }
        }
        .frame(maxWidth: .infinity)
        ComparisonView(
            replacements: result.replacements,
            excluded: $excluded,
            customPlaceholders: customPlaceholders,
            isPlaceholderInUse: isPlaceholderInUse,
            onRenamePlaceholder: renamePlaceholder,
            onResetPlaceholder: resetPlaceholder,
            onSelectCard: { entry in
                scrollSync.revealMatch(original: entry.original, placeholder: entry.replacement)
            }
        )
            .frame(width: Theme.sidebarWidth)
            .frame(maxHeight: .infinity)
        }
        .padding(24)
        .onAppear { syncTextMenuActions() }
        .onChange(of: canCopyTextForAI) { syncTextMenuActions() }
        .onDisappear { MenuActions.shared.textActions = nil }
        .onReceive(NotificationCenter.default.publisher(for: .ghostPasteToggleFind)) { _ in
            showTextFind.toggle()
            if !showTextFind { textFindQuery = "" }
        }
        .onReceive(NotificationCenter.default.publisher(for: .ghostPasteToggleJumpToLine)) { _ in
            showJumpToLine.toggle()
        }
        .frame(minWidth: 1220, minHeight: 780)
        .background(Theme.background)
        .tint(Theme.blue)
        .onChange(of: source) { copied = false; editedOutput = nil }
        .onChange(of: prefs.custom) { copied = false; editedOutput = nil }
        .onChange(of: prefs.regexRules) { copied = false; editedOutput = nil }
        .onChange(of: prefs.automatic) { copied = false; editedOutput = nil }
        .onChange(of: prefs.detectNames) { copied = false; editedOutput = nil }
        .onChange(of: excluded) { copied = false; editedOutput = nil }
    }

    private func pasteFromClipboard() {
        commitModeMappings(.text)
        excluded.removeAll()
        source = NSPasteboard.general.string(forType: .string) ?? ""
        scrollSync.scrollToTop()
    }

    private func copyOriginalText() {
        guard !source.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(source, forType: .string)
        QuickMaskHUD.shared.show("Copied original text")
    }

    private func copyTextForAI() {
        guard !source.isEmpty, masking.isCurrent(maskInput) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(editedOutput ?? result.text, forType: .string)
        clipboardChange = NSPasteboard.general.changeCount
        copied = true
        commitModeMappings(.text)
    }

    private func commitModeMappings(_ sourceMode: WorkspaceMode) {
        let additions = mappingsForMode(sourceMode)
        guard !additions.isEmpty else { return }
        projects.projectMappings = mergeMappings(projects.projectMappings, adding: additions)
    }

    private func mergeMappings(_ base: [UnmaskMapping], adding additions: [UnmaskMapping]) -> [UnmaskMapping] {
        var indexByPlaceholder: [String: Int] = [:]
        var merged: [UnmaskMapping] = []
        for item in base + additions {
            if let idx = indexByPlaceholder[item.placeholder] {
                if !item.source.isEmpty,
                   merged[idx].source != item.source,
                   !merged[idx].source.contains(item.source),
                   merged[idx].source != "Quick Mask",
                   item.source != "Quick Mask" {
                    merged[idx].source = merged[idx].source.isEmpty ? item.source : "\(merged[idx].source) + \(item.source)"
                }
            } else {
                indexByPlaceholder[item.placeholder] = merged.count
                merged.append(item)
            }
        }
        return merged
    }

    private func reservedPlaceholders(for targetMode: WorkspaceMode) -> [String: String] {
        Dictionary(
            (projects.projectMappings + mappingsForMode(targetMode)).map { ($0.placeholder, $0.original) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    private func combinedWorkspaceMappings() -> [UnmaskMapping] {
        let activeItems = mappingsForMode(.text) + mappingsForMode(.image)
        if activeItems.isEmpty { return projects.projectMappings }
        return mergeMappings(projects.projectMappings, adding: activeItems)
    }

    private func mappingsForMode(_ targetMode: WorkspaceMode) -> [UnmaskMapping] {
        switch targetMode {
        case .image:
            let allBoxes: [RedactionBox]
            if session.projectImages.isEmpty {
                allBoxes = session.boxes
            } else {
                allBoxes = session.projectImages.enumerated().flatMap { idx, slot in
                    idx == session.activeProjectImageIndex ? session.boxes : slot.boxes
                }
            }
            let labels = RedactionBox.placeholderLabels(
                for: allBoxes,
                reservedPlaceholders: session.reservedPlaceholders,
                customPlaceholders: customPlaceholders
            )
            return zip(allBoxes, labels).compactMap { box, label -> UnmaskMapping? in
                guard box.enabled, !box.originalText.isEmpty else { return nil }
                return UnmaskMapping(placeholder: label, original: box.originalText, source: "Image")
            }
        case .text:
            return result.replacements
                .filter(\.isMasked)
                .map { UnmaskMapping(placeholder: $0.replacement, original: $0.original, source: "Text") }
        case .unmask:
            return projects.projectMappings
        }
    }

    private func isPlaceholderInUse(_ candidate: String, excludingOriginal original: String) -> Bool {
        combinedWorkspaceMappings().contains {
            $0.placeholder == candidate && $0.original != original
        }
    }

    private func customPlaceholderKey(for original: String, oldPlaceholder: String) -> String {
        let matching = result.replacements.filter { $0.original == original }
        if matching.count > 1, let entry = matching.first(where: { $0.replacement == oldPlaceholder }) {
            return entry.id
        }
        return original
    }

    private func renamePlaceholder(original: String, oldPlaceholder: String, newPlaceholder: String) {
        guard !original.isEmpty else { return }
        let key = customPlaceholderKey(for: original, oldPlaceholder: oldPlaceholder)
        customPlaceholders[key] = newPlaceholder
        for index in projects.projectMappings.indices {
            if projects.projectMappings[index].placeholder == oldPlaceholder {
                let source = projects.projectMappings[index].source
                projects.projectMappings[index] = UnmaskMapping(
                    placeholder: newPlaceholder,
                    original: original,
                    source: source
                )
            }
        }
        session.syncCustomPlaceholders(customPlaceholders)
        masking.update(maskInput)
        markProjectDirty()
    }

    private func resetPlaceholder(original: String, currentPlaceholder: String) {
        guard !original.isEmpty else { return }
        let key = customPlaceholderKey(for: original, oldPlaceholder: currentPlaceholder)
        customPlaceholders.removeValue(forKey: key)
        if key != original {
            customPlaceholders.removeValue(forKey: original)
        }
        projects.projectMappings.removeAll {
            $0.placeholder == currentPlaceholder
        }
        session.syncCustomPlaceholders(customPlaceholders)
        masking.update(maskInput)
        markProjectDirty()
    }

    private func confirmSaveIfDirty() -> Bool {
        guard projects.isDirty else { return true }
        NSApplication.shared.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Save changes to \"\(projects.activeProjectName)\"?"
        alert.informativeText = "Your project has unsaved changes. If you don't save, your recent edits will be lost."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            return saveCurrentProject(saveAs: false)
        case .alertSecondButtonReturn:
            return true
        default:
            return false
        }
    }

    private func wireProjects() {
        RedactLensAppDelegate.confirmSaveIfDirty = confirmSaveIfDirty
        projects.onNewProject = newProject
        projects.onSaveProject = { _ = saveCurrentProject(saveAs: false) }
        projects.onSaveProjectAs = { _ = saveCurrentProject(saveAs: true) }
        projects.onOpenProject = openProjectFileFromPanel
        projects.onOpenRecentProject = { recent in openProjectFile(at: recent.url) }
        projects.onRenameProject = renameCurrentProject
        projects.onDeleteProject = deleteCurrentProject
        projects.onSetProjectPassword = configureProjectPassword
        projects.onAddClipboardToProject = addClipboardToProject
    }

    private func addClipboardToProject() {
        let pb = NSPasteboard.general
        if let text = pb.string(forType: .string), !text.isEmpty {
            commitModeMappings(.text)
            source = source.isEmpty ? text : source + "\n\n" + text
            mode = .text
            projects.isDirty = true
            if prefs.showQuickMaskHUD {
                QuickMaskHUD.shared.show("Added text to \(projects.activeProjectName)")
            }
            return
        }
        if let data = pb.data(forType: .png) ?? pb.data(forType: .tiff) {
            commitModeMappings(.image)
            session.syncReservedPlaceholders(reservedPlaceholders(for: .text))
            session.load(data, custom: prefs.custom, rules: prefs.regexRules, detectNames: prefs.detectNames)
            mode = .image
            projects.isDirty = true
            if prefs.showQuickMaskHUD {
                QuickMaskHUD.shared.show("Added image to \(projects.activeProjectName)")
            }
            return
        }
        if prefs.showQuickMaskHUD {
            QuickMaskHUD.shared.show("Clipboard is empty", isWarning: true)
        }
    }

    private func newProject() {
        guard confirmSaveIfDirty() else { return }
        autosaveTask?.cancel()
        restoringProject = true
        session.clear()
        source = ""
        editedOutput = nil
        excluded.removeAll()
        customPlaceholders.removeAll()
        cachedProjectPNGs.removeAll()
        session.syncCustomPlaceholders([:])
        copied = false
        projects.projectMappings = []
        projects.activeProjectID = nil
        projects.activeProjectURL = nil
        projects.activeProjectName = "Untitled Project"
        projects.activeProjectPassword = nil
        projects.activeProjectIsEncrypted = false
        projects.isDirty = false
        restoringProject = false
    }

    private func cachedPNGData(for image: CGImage) -> Data? {
        let imageID = ObjectIdentifier(image)
        if let cached = cachedProjectPNGs[imageID] {
            return cached
        }
        guard let encoded = ProjectStore.pngData(from: image) else { return nil }
        cachedProjectPNGs[imageID] = encoded
        return encoded
    }

    private func snapshotProject(id: UUID, name: String) -> GhostPasteProject {
        session.syncCurrentSlotFromSession()
        let savedImages: [SavedProjectImage] = session.projectImages.compactMap { slot in
            guard let data = cachedPNGData(for: slot.image) else { return nil }
            return SavedProjectImage(
                id: slot.id,
                name: slot.name,
                pngData: data,
                boxes: slot.boxes.map(SavedRedactionBox.init),
                maskStyleRaw: slot.maskStyle.rawValue
            )
        }
        let activePNG = session.image.flatMap(cachedPNGData(for:))
        return GhostPasteProject(
            id: id,
            name: name,
            updatedAt: Date(),
            textSource: source,
            excludedIDs: Array(excluded).sorted(),
            customWords: prefs.custom,
            regexRules: prefs.regexRules,
            unmaskMappings: combinedWorkspaceMappings(),
            customPlaceholders: customPlaceholders,
            imagePNGData: activePNG,
            imageBoxes: session.boxes.map(SavedRedactionBox.init),
            maskStyleRaw: session.maskStyle.rawValue,
            images: savedImages,
            selectedImageIndex: session.activeProjectImageIndex
        )
    }

    @discardableResult
    private func saveCurrentProject(saveAs: Bool) -> Bool {
        autosaveTask?.cancel()
        if !saveAs, let url = projects.activeProjectURL, let existingID = projects.activeProjectID {
            let project = snapshotProject(id: existingID, name: projects.activeProjectName)
            do {
                try ProjectStore.save(project, to: url, password: projects.activeProjectPassword)
                projects.isDirty = false
                projects.activeProjectIsEncrypted = !(projects.activeProjectPassword ?? "").isEmpty
                projects.recentProjects = ProjectStore.recordRecent(project, url: url)
                return true
            } catch {
                return false
            }
        }

        let suggestedBase: String
        if saveAs {
            suggestedBase = projects.activeProjectName == "Untitled Project"
                ? "Project \(projects.recentProjects.count + 1)"
                : "\(projects.activeProjectName) Copy"
        } else if projects.activeProjectName != "Untitled Project" {
            suggestedBase = projects.activeProjectName
        } else {
            suggestedBase = "Project \(projects.recentProjects.count + 1)"
        }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.init(filenameExtension: "ghostpaste") ?? .json]
        panel.nameFieldStringValue = "\(suggestedBase).ghostpaste"
        panel.message = "Choose where to save this GhostPaste project."
        if let currentURL = projects.activeProjectURL {
            panel.directoryURL = currentURL.deletingLastPathComponent()
        }

        let saveAccessory = PasswordAccessoryView.makeSavePanelAccessory(
            initialPassword: projects.activeProjectPassword ?? ""
        )
        panel.accessoryView = saveAccessory.container

        guard panel.runModal() == .OK, let url = panel.url else { return false }

        let enteredPassword = saveAccessory.input.password
        projects.activeProjectPassword = enteredPassword.isEmpty ? nil : enteredPassword

        let targetName = url.deletingPathExtension().lastPathComponent
        let targetID = saveAs ? UUID() : (projects.activeProjectID ?? UUID())
        let project = snapshotProject(id: targetID, name: targetName)
        do {
            try ProjectStore.save(project, to: url, password: projects.activeProjectPassword)
            projects.activeProjectID = project.id
            projects.activeProjectURL = url
            projects.activeProjectName = project.name
            projects.isDirty = false
            projects.activeProjectIsEncrypted = !(projects.activeProjectPassword ?? "").isEmpty
            projects.recentProjects = ProjectStore.recordRecent(project, url: url)
            return true
        } catch {
            return false
        }
    }

    private func renameCurrentProject() {
        guard let entered = promptProjectName(title: "Rename Project", defaultName: projects.activeProjectName) else { return }
        projects.activeProjectName = entered
        if let url = projects.activeProjectURL, let activeID = projects.activeProjectID {
            let project = snapshotProject(id: activeID, name: entered)
            try? ProjectStore.save(project, to: url, password: projects.activeProjectPassword)
            projects.isDirty = false
            projects.recentProjects = ProjectStore.recordRecent(project, url: url)
        } else {
            if !saveCurrentProject(saveAs: false) {
                projects.isDirty = true
            }
        }
    }

    private func openProjectFileFromPanel() {
        guard confirmSaveIfDirty() else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.init(filenameExtension: "ghostpaste") ?? .json, .json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openProjectFile(at: url, skipUnsavedCheck: true)
    }

    private func openProjectFile(at url: URL, skipUnsavedCheck: Bool = false) {
        if !skipUnsavedCheck {
            guard confirmSaveIfDirty() else { return }
        }
        if ProjectStore.isEncryptedFile(at: url) {
            var message = "Enter the password for \"\(url.deletingPathExtension().lastPathComponent)\"."
            while true {
                guard let entered = promptPassword(title: "Unlock Encrypted Project", message: message) else {
                    return
                }
                do {
                    let project = try ProjectStore.load(from: url, password: entered)
                    applyProject(project, url: url, password: entered)
                    return
                } catch ProjectStoreError.invalidPassword {
                    message = "Incorrect password. Please try again."
                } catch {
                    projects.recentProjects = ProjectStore.removeRecent(url: url)
                    showOpenFileError(url: url, error: error)
                    return
                }
            }
        }
        do {
            let project = try ProjectStore.load(from: url)
            applyProject(project, url: url, password: nil)
        } catch {
            projects.recentProjects = ProjectStore.removeRecent(url: url)
            showOpenFileError(url: url, error: error)
        }
    }

    private func configureProjectPassword() {
        let alert = NSAlert()
        alert.messageText = projects.activeProjectIsEncrypted ? "Change or Remove Project Password" : "Encrypt Project with Password"
        alert.informativeText = "Enter a password to encrypt this .ghostpaste file with AES-GCM, or leave empty to remove encryption."
        alert.addButton(withTitle: "Save Password")
        alert.addButton(withTitle: "Cancel")
        let accessory = PasswordAccessoryView(placeholder: "Password (optional)")
        alert.accessoryView = accessory
        alert.window.initialFirstResponder = accessory.activeField
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let entered = accessory.password
        projects.activeProjectPassword = entered.isEmpty ? nil : entered
        projects.activeProjectIsEncrypted = !entered.isEmpty
        if projects.activeProjectURL != nil {
            _ = saveCurrentProject(saveAs: false)
        } else {
            projects.isDirty = true
        }
    }

    private func promptPassword(title: String, message: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "Unlock")
        alert.addButton(withTitle: "Cancel")
        let accessory = PasswordAccessoryView(placeholder: "Password")
        alert.accessoryView = accessory
        alert.window.initialFirstResponder = accessory.activeField
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return accessory.password
    }

    private func openTextFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .sourceCode, .json, .data]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if url.pathExtension.lowercased() == "ghostpaste" {
            showOpenFileError(
                url: url,
                message: "GhostPaste project files (.ghostpaste) cannot be opened as plain text. Use Project → Open Project… or double-click the file in Finder."
            )
            return
        }
        do {
            source = try String(contentsOf: url, encoding: .utf8)
            editedOutput = nil
        } catch {
            showOpenFileError(url: url, error: error)
        }
    }

    private func showOpenFileError(url: URL, error: Error? = nil, message: String? = nil) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Unable to Open \"\(url.lastPathComponent)\""
        if let message {
            alert.informativeText = message
        } else if let error {
            let nsError = error as NSError
            if nsError.domain == NSCocoaErrorDomain && nsError.code == NSFileReadInapplicableStringEncodingError {
                alert.informativeText = "This file is not valid UTF-8 plain text (it may be a binary file or use an unsupported text encoding).\n\n\(error.localizedDescription)"
            } else {
                alert.informativeText = error.localizedDescription
            }
        }
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private func runLocalAIAssist() {
        let sourceSnapshot = source
        runLocalAIAssist(
            maskedSnapshot: result.text,
            sourceSnapshot: sourceSnapshot,
            replacements: result.replacements,
            isStillCurrent: { source == sourceSnapshot },
            onApply: { masking.update(maskInput) }
        )
    }

    private func runImageLocalAIAssist() {
        let ocrSnapshot = session.ocrText
        guard !ocrSnapshot.isEmpty else { return }
        let maskResult = Masker.mask(
            ocrSnapshot,
            custom: prefs.custom,
            automatic: true,
            regexRules: prefs.regexRules,
            detectNames: prefs.detectNames,
            reservedPlaceholders: session.reservedPlaceholders,
            customPlaceholders: customPlaceholders,
            smartNaming: prefs.smartPlaceholderNaming
        )
        runLocalAIAssist(
            maskedSnapshot: maskResult.text,
            sourceSnapshot: ocrSnapshot,
            replacements: maskResult.replacements,
            isStillCurrent: { session.ocrText == ocrSnapshot },
            onApply: {
                session.syncCustomPlaceholders(customPlaceholders)
                session.scan(prefs.custom, prefs.regexRules, detectNames: prefs.detectNames)
            }
        )
    }

    private func runLocalAIAssist(
        maskedSnapshot: String,
        sourceSnapshot: String,
        replacements: [MaskReplacement],
        isStillCurrent: @escaping @MainActor () -> Bool,
        onApply: @escaping @MainActor () -> Void
    ) {
        let customRenameCandidates = replacements.filter {
            ($0.kind == "CUSTOM" || $0.kind == "SECRET" || $0.kind == "NUMBER")
                && customPlaceholders[$0.original] == nil
        }
        Task {
            let suggestions = await LocalAIManager.shared.suggestSensitiveValues(
                in: maskedSnapshot,
                originalSource: sourceSnapshot
            )
            guard isStillCurrent() else { return }

            var addedCount = 0
            if !suggestions.isEmpty {
                prefs.pushCustomUndo()
                for item in suggestions {
                    prefs.custom = CustomWords.merging(item.value, into: prefs.custom)
                    if customPlaceholders[item.value] == nil,
                       let normalized = Masker.normalizedCustomPlaceholder(item.label, includeBrackets: prefs.wrapPlaceholdersWithBrackets),
                       !isPlaceholderInUse(normalized, excludingOriginal: item.value) {
                        customPlaceholders[item.value] = normalized
                    }
                    addedCount += 1
                }
            }

            var renamedCount = 0
            if !customRenameCandidates.isEmpty {
                let renameMap = await LocalAIManager.shared.suggestPlaceholderRenames(
                    for: customRenameCandidates.map(\.replacement),
                    in: maskedSnapshot
                )
                guard isStillCurrent() else { return }
                for candidate in customRenameCandidates {
                    if let suggestedLabel = renameMap[candidate.replacement],
                       let normalized = Masker.normalizedCustomPlaceholder(suggestedLabel, includeBrackets: prefs.wrapPlaceholdersWithBrackets),
                       normalized != candidate.replacement,
                       !isPlaceholderInUse(normalized, excludingOriginal: candidate.original) {
                        customPlaceholders[candidate.original] = normalized
                        renamedCount += 1
                    }
                }
            }

            if addedCount > 0 || renamedCount > 0 {
                onApply()
                markProjectDirty()
                var parts: [String] = []
                if addedCount > 0 { parts.append("masked \(addedCount)") }
                if renamedCount > 0 { parts.append("renamed \(renamedCount)") }
                QuickMaskHUD.shared.show("AI Assist: \(parts.joined(separator: ", "))")
            } else {
                QuickMaskHUD.shared.show("AI Assist: no changes needed")
            }
        }
    }

    private func exportMaskedTextFile() {
        let text = editedOutput ?? result.text
        guard !text.isEmpty else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "masked-output.txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }

    private func deleteCurrentProject() {
        autosaveTask?.cancel()
        if let url = projects.activeProjectURL {
            try? FileManager.default.removeItem(at: url)
            projects.recentProjects = ProjectStore.removeRecent(url: url)
        }
        projects.activeProjectID = nil
        projects.activeProjectURL = nil
        projects.activeProjectName = "Untitled Project"
        projects.activeProjectPassword = nil
        projects.activeProjectIsEncrypted = false
        projects.isDirty = false
        cachedProjectPNGs.removeAll()
    }

    private func applyProject(_ project: GhostPasteProject, url: URL, password: String?) {
        autosaveTask?.cancel()
        restoringProject = true
        cachedProjectPNGs.removeAll()
        source = project.textSource
        editedOutput = nil
        excluded = Set(project.excludedIDs)
        prefs.custom = project.customWords
        prefs.regexRules = project.regexRules
        customPlaceholders = project.customPlaceholders
        projects.projectMappings = project.unmaskMappings
        session.syncCustomPlaceholders(project.customPlaceholders)
        if !project.images.isEmpty {
            session.restoreProjectImages(project.images, selectedIndex: project.selectedImageIndex)
        } else {
            let style = MaskStyle(rawValue: project.maskStyleRaw) ?? .placeholder
            let boxes = project.imageBoxes.map(\.redactionBox)
            session.restore(imageData: project.imagePNGData, boxes: boxes, style: style)
        }
        projects.activeProjectID = project.id
        projects.activeProjectURL = url
        projects.activeProjectName = project.name
        projects.activeProjectPassword = password
        projects.activeProjectIsEncrypted = !(password ?? "").isEmpty
        projects.isDirty = false
        projects.recentProjects = ProjectStore.recordRecent(project, url: url)
        masking.update(maskInput)
        restoringProject = false
    }

    private func promptProjectName(title: String, defaultName: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = "Enter a name for this GhostPaste project."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = defaultName
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let trimmed = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func submitJumpToLine() {
        if let line = Int(jumpLineText.trimmingCharacters(in: .whitespacesAndNewlines)) {
            scrollSync.jumpToLine(line)
        }
        showJumpToLine = false
    }

    private func openTextWindow() {
        if let textWindow, textWindow.isVisible {
            textWindow.makeKeyAndOrderFront(nil)
            return
        }
        let base = result.text
        let originalSource = source
        let originalCustom = prefs.custom
        let originalRules = prefs.regexRules
        let originalAutomatic = prefs.automatic
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1320, height: 800),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "Edit text for AI"
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 1060, height: 560)
        window.contentViewController = NSHostingController(rootView: ExpandedTextEditor(
            initialText: editedOutput ?? base,
            source: $source, custom: $prefs.custom, automatic: $prefs.automatic, rules: $prefs.regexRules, excluded: $excluded,
            apply: { text in
                guard source == originalSource, prefs.custom == originalCustom,
                      prefs.regexRules == originalRules, prefs.automatic == originalAutomatic else { return false }
                editedOutput = text
                copied = false
                return true
            },
            close: { [weak window] in window?.close() },
            onCopy: {
                clipboardChange = NSPasteboard.general.changeCount
                copied = true
            }
        ).preferredColorScheme(.light))
        window.center()
        window.makeKeyAndOrderFront(nil)
        textWindow = window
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
            RegexRulesView(rules: $prefs.regexRules, saveRulesLocally: $prefs.saveRulesLocally).preferredColorScheme(.light))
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
        window.title = "Manage masking words"
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 620, height: 420)
        window.contentViewController = NSHostingController(rootView:
            CustomWordsView(prefs: prefs, custom: $prefs.custom, saveRulesLocally: $prefs.saveRulesLocally).preferredColorScheme(.light))
        window.center()
        window.makeKeyAndOrderFront(nil)
        wordsWindow = window
    }

    private func openSettingsWindow() {
        if let settingsWindow {
            settingsWindow.makeKeyAndOrderFront(nil)
            return
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 560),
                              styleMask: [.titled, .closable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.title = "Settings"
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView:
            SettingsView(prefs: prefs, openWords: openWordsWindow, openRegex: openRegexWindow)
                .preferredColorScheme(.light))
        window.center()
        window.makeKeyAndOrderFront(nil)
        settingsWindow = window
    }

    private func editor(_ binding: Binding<String>) -> some View {
        HighlightedTextEditor(text: binding, replacements: [], fontSize: 13, scrollSync: scrollSync, syncRole: .left, onMaskSelection: { selected in
            prefs.pushCustomUndo()
            prefs.custom = CustomWords.merging(selected, into: prefs.custom)
        }, onSelectionChange: { text, view in hasMaskSelection = !text.isEmpty; activeMaskView = view },
        onBeforePaste: { commitModeMappings(.text) })
        .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border))
    }
}

struct ThemeToggleStyle: ToggleStyle {
    var compact = false
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: compact
                      ? (configuration.isOn ? "eye.slash.fill" : "eye")
                      : (configuration.isOn ? "checkmark.circle.fill" : "circle"))
                    .font(.system(size: compact ? 12 : 13, weight: .semibold))
                if !compact {
                    configuration.label
                        .font(.system(size: 12.5, weight: configuration.isOn ? .semibold : .medium))
                }
            }
            .foregroundStyle(configuration.isOn ? Theme.blue : Color.secondary)
            .frame(width: compact ? 34 : nil, height: compact ? 22 : nil)
            .padding(.horizontal, compact ? 0 : 12)
            .padding(.vertical, compact ? 0 : 6)
            .background(
                (configuration.isOn
                 ? Theme.blue.opacity(hovering ? 0.16 : 0.11)
                 : Color.black.opacity(hovering ? 0.06 : 0.03)),
                in: Capsule()
            )
            .overlay {
                if !configuration.isOn {
                    Capsule().stroke(Theme.border.opacity(0.85), lineWidth: 1)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct BracketFormatPill: View {
    @Binding var wrapWithBrackets: Bool
    @State private var hoveredOption: Bool? = nil

    var body: some View {
        HStack(spacing: 2) {
            option("[NAME]", value: true)
            option("NAME", value: false)
        }
        .padding(3)
        .background(Color.black.opacity(0.03), in: Capsule())
        .overlay(Capsule().stroke(Theme.border.opacity(0.85), lineWidth: 1))
    }

    private func option(_ title: String, value: Bool) -> some View {
        let selected = wrapWithBrackets == value
        let hovered = hoveredOption == value
        return Button {
            wrapWithBrackets = value
        } label: {
            Text(title)
                .font(.system(size: 11.5, weight: selected ? .semibold : .medium, design: .monospaced))
                .foregroundStyle(selected ? Theme.blue : Color.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 3.5)
                .background(
                    selected
                        ? Theme.blue.opacity(hovered ? 0.18 : 0.13)
                        : (hovered ? Color.black.opacity(0.05) : Color.clear),
                    in: Capsule()
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hoveredOption = $0 ? value : (hoveredOption == value ? nil : hoveredOption) }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct MaskAllButton: View {
    let allMasked: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(allMasked ? "Unmask all" : "Mask all", systemImage: allMasked ? "eye" : "eye.slash")
                .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.blue)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(Theme.blue.opacity(0.1), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

func matchesSidebarSearch(_ query: String, in fields: String...) -> Bool {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return true }
    return fields.contains { $0.localizedCaseInsensitiveContains(trimmed) }
}

struct SearchField: View {
    let prompt: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .font(.callout)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.border, lineWidth: 1))
    }
}

struct AIAssistButton: View {
    let isDisabled: Bool
    let readyHelp: String
    let action: () -> Void
    private var ai: LocalAIManager { .shared }

    var body: some View {
        Button(action: action) {
            Label(ai.isScanning ? "Scanning…" : "AI Assist", systemImage: "sparkles")
        }
        .buttonStyle(ActionButtonStyle())
        .disabled(!ai.isReady || ai.isScanning || isDisabled)
        .help(ai.isReady ? readyHelp : "Download Qwen2.5-0.5B in Settings first")
    }
}

struct ActionButtonStyle: ButtonStyle {
    var primary = false
    var selected = false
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
                    .fill(primary ? Theme.blue : (selected ? Theme.blue.opacity(0.06) : Color.white))
                    .overlay {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(Color.black.opacity(configuration.isPressed ? 0.10 : (hovering ? 0.04 : 0)))
                    }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(selected ? Theme.blue.opacity(0.6) : (primary ? Color.black.opacity(0.04) : Theme.border.opacity(0.8)))
            }
            .shadow(color: .black.opacity(primary ? 0.08 : 0.025), radius: 2, y: 1)
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(RoundedRectangle(cornerRadius: 9))
            .onHover { hovering = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovering)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: configuration.isPressed)
    }
}

struct ComparisonView: View {
    let replacements: [MaskReplacement]
    @Binding var excluded: Set<String>
    var customPlaceholders: [String: String] = [:]
    var isPlaceholderInUse: (String, String) -> Bool = { _, _ in false }
    var onRenamePlaceholder: (String, String, String) -> Void = { _, _, _ in }
    var onResetPlaceholder: (String, String) -> Void = { _, _ in }
    var onSelectCard: (MaskReplacement) -> Void = { _ in }
    @State private var showingTable = false
    @State private var searchText = ""
    private var allMasked: Bool {
        !replacements.isEmpty && replacements.allSatisfy { !excluded.contains($0.id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 5) {
                Label("Detected values", systemImage: "rectangle.stack")
                    .font(.headline)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                if !replacements.isEmpty {
                    MaskAllButton(allMasked: allMasked) {
                        if allMasked { excluded.formUnion(replacements.map(\.id)) }
                        else { excluded.subtract(replacements.map(\.id)) }
                    }
                    .accessibilityLabel(allMasked ? "Unmask all values" : "Mask all values")
                }
                Button { showingTable = true } label: {
                    Text("\(replacements.count)")
                        .font(.caption.bold()).foregroundStyle(Theme.blue)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Theme.blue.opacity(0.1), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(replacements.isEmpty)
                .help("Open detected values as a table")
                .accessibilityLabel("Open detected values as a table")
            }
            Text("Toggle masking per value. Preview and copied text follow your choices.")
                .font(.caption).foregroundStyle(.secondary)
            if !replacements.isEmpty {
                SearchField(prompt: "Filter values…", text: $searchText)
            }
            Divider()
            if replacements.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "rectangle.stack.badge.checkmark")
                        .font(.system(size: 30)).foregroundStyle(Theme.blue.opacity(0.6))
                    Text("No masked values yet").font(.headline)
                    Text("Paste text to see replacements here")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let filtered = replacements.enumerated().filter { _, entry in
                    matchesSidebarSearch(searchText, in: entry.replacement, entry.kind, entry.original)
                }
                if filtered.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 24)).foregroundStyle(.secondary)
                        Text("No matching values").font(.subheadline.weight(.medium))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                ScrollView {
                    LazyVStack(spacing: 20) {
                        ForEach(filtered, id: \.element.id) { index, entry in
                            ReplacementCard(
                                entry: entry,
                                color: MaskColors.color(at: index),
                                isMasked: Binding(
                                    get: { !excluded.contains(entry.id) },
                                    set: { enabled in
                                        if enabled { excluded.remove(entry.id) }
                                        else { excluded.insert(entry.id) }
                                    }
                                ),
                                isCustom: customPlaceholders[entry.id] != nil || customPlaceholders[entry.original] != nil,
                                isPlaceholderInUse: isPlaceholderInUse,
                                onRename: { newName in
                                    onRenamePlaceholder(entry.original, entry.replacement, newName)
                                },
                                onReset: {
                                    onResetPlaceholder(entry.original, entry.replacement)
                                },
                                onSelect: {
                                    onSelectCard(entry)
                                }
                            )
                        }
                    }
                    .padding(20)
                }
                .padding(.horizontal, -20)
                }
            }
            Divider()
            Label("Unmasked values are copied as their original text", systemImage: "info.circle")
                .font(.caption).foregroundStyle(.secondary)
            Text("Skipped numbers stay reserved in Unmask until Clear data or New Project.")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(20)
        .background(Color.white.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.border.opacity(0.7)))
        .sheet(isPresented: $showingTable) {
            DetectedValuesTableView(replacements: replacements, excluded: $excluded)
        }
    }
}

private struct ReplacementCard: View {
    let entry: MaskReplacement
    let color: Color
    @Binding var isMasked: Bool
    let isCustom: Bool
    let isPlaceholderInUse: (String, String) -> Bool
    let onRename: (String) -> Void
    let onReset: () -> Void
    var onSelect: () -> Void = {}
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
                Text("\(entry.occurrences) \(entry.occurrences == 1 ? "occurrence" : "occurrences")")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Button { isMasked.toggle() } label: {
                Label(isMasked ? "Mask" : "Unmasked",
                      systemImage: isMasked ? "eye.slash" : "eye")
                    .labelStyle(.titleAndIcon)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(color)
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(color.opacity(0.1), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Mask \(entry.kind): \(entry.original)")
            VStack(alignment: .leading, spacing: 5) {
                Text("Original value").font(.caption).foregroundStyle(.secondary)
                Text(entry.original)
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                    .lineLimit(expanded ? nil : 3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                if entry.original.count > 70 || entry.original.contains("\n") {
                    Button(expanded ? "Show less" : "Show all") { expanded.toggle() }
                        .buttonStyle(.plain).font(.caption).foregroundStyle(color)
                }
            }
            EditablePlaceholderBar(
                placeholder: entry.replacement,
                originalValue: entry.original,
                isMasked: isMasked,
                canEdit: isMasked && !entry.original.isEmpty,
                isCustom: isCustom,
                color: color,
                isPlaceholderInUse: isPlaceholderInUse,
                onSave: onRename,
                onReset: onReset
            )
        }
        .padding(14)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(color.opacity(isMasked ? 0.35 : 0.15)))
        .shadow(color: .black.opacity(0.035), radius: 3, y: 2)
        .contentShape(RoundedRectangle(cornerRadius: 11))
        .onTapGesture { onSelect() }
    }
}

enum MaskColors {
    // Dark enough to read on white; assignment includes unmasked cards so
    // switching a value off does not change the colors of the other items.
    static func color(at index: Int) -> Color {
        Color(cgColor: cgColor(at: index))
    }

    static func cgColor(at index: Int) -> CGColor {
        let palette: [CGColor] = [
            CGColor(srgbRed: 0.12, green: 0.37, blue: 0.78, alpha: 1),
            CGColor(srgbRed: 0.48, green: 0.25, blue: 0.72, alpha: 1),
            CGColor(srgbRed: 0.02, green: 0.47, blue: 0.39, alpha: 1),
            CGColor(srgbRed: 0.70, green: 0.27, blue: 0.08, alpha: 1),
            CGColor(srgbRed: 0.70, green: 0.18, blue: 0.39, alpha: 1),
            CGColor(srgbRed: 0.13, green: 0.43, blue: 0.57, alpha: 1),
            CGColor(srgbRed: 0.42, green: 0.43, blue: 0.10, alpha: 1),
            CGColor(srgbRed: 0.62, green: 0.23, blue: 0.22, alpha: 1)
        ]
        if index < palette.count { return palette[index] }
        return NSColor(calibratedHue: (Double(index) * 0.61803398875).truncatingRemainder(dividingBy: 1),
                       saturation: 0.72, brightness: 0.58, alpha: 1)
            .usingColorSpace(.sRGB)!.cgColor
    }
}

enum Brand {
    static var icon: NSImage {
        let local = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Assets/GhostPaste.png")
        let url = Bundle.main.url(forResource: "GhostPaste", withExtension: "png") ?? local
        return NSImage(contentsOf: url) ?? NSImage(systemSymbolName: "shield.fill", accessibilityDescription: "GhostPaste")!
    }
}


// Both workspaces use one layout so changing tabs never resizes the summary.
struct WorkspaceSummaryBar<TrailingValue: View>: View {
    let originalTitle: String
    let originalValue: String
    let maskedTitle: String
    let maskedValue: String
    let trailingTitle: String
    @ViewBuilder let trailingValue: TrailingValue

    var body: some View {
        HStack(spacing: 0) {
            metric(originalTitle) { Text(originalValue) }
            separator
            metric(maskedTitle) { Text(maskedValue) }
            separator
            metric(trailingTitle) { trailingValue }
        }
        .frame(height: 76)
        .foregroundStyle(.white)
        .background(Theme.blue, in: RoundedRectangle(cornerRadius: 12))
    }

    private var separator: some View {
        Rectangle().fill(.white.opacity(0.25)).frame(width: 1, height: 36)
    }

    private func metric<Value: View>(_ title: String, @ViewBuilder value: () -> Value) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.8))
            value().font(.title3.bold())
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
    }
}

enum WorkspaceMode: String, CaseIterable, Sendable {
    case text = "Text"
    case image = "Image"
    case unmask = "Unmask"
}

struct WorkspaceHeader: View {
    @Environment(ProjectCoordinator.self) private var projects
    @Binding var mode: WorkspaceMode

    private var subtitle: String {
        switch mode {
        case .text: "Prepare text before sending it to AI"
        case .image: "Prepare screenshots before sending them to AI"
        case .unmask: "Restore placeholders in an AI reply locally"
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: Brand.icon).resizable().interpolation(.high)
                .frame(width: 48, height: 48).accessibilityLabel("GhostPaste")
            VStack(alignment: .leading, spacing: 3) {
                Text("GhostPaste").font(.title.bold())
                Text(subtitle)
                    .foregroundStyle(.secondary).font(.callout)
            }
            Spacer(minLength: 12)
            Menu {
                Button("Save Project…", systemImage: "square.and.arrow.down") { projects.onSaveProject() }
                Button("Save Project As…", systemImage: "doc.badge.plus") { projects.onSaveProjectAs() }
                Button("Rename Project…", systemImage: "pencil") { projects.onRenameProject() }
                if projects.activeProjectURL != nil {
                    Button(projects.activeProjectIsEncrypted ? "Change Password…" : "Encrypt with Password…", systemImage: "lock") {
                        projects.onSetProjectPassword()
                    }
                }
                Divider()
                Button("New Project", systemImage: "plus.square") { projects.onNewProject() }
                Button("Open Project…", systemImage: "folder") { projects.onOpenProject() }
                if !projects.recentProjects.isEmpty {
                    Divider()
                    Section("Recent Projects") {
                        ForEach(projects.recentProjects) { recent in
                            Button {
                                projects.onOpenRecentProject(recent)
                            } label: {
                                Label(
                                    recent.name,
                                    systemImage: recent.url == projects.activeProjectURL ? "checkmark.circle.fill" : "doc.text"
                                )
                            }
                        }
                    }
                }
                if projects.activeProjectURL != nil {
                    Divider()
                    Button("Delete Project File", systemImage: "trash", role: .destructive) {
                        projects.onDeleteProject()
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "folder")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.blue)
                    Text(projects.activeProjectName)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if projects.isDirty {
                        Circle()
                            .fill(Theme.blue)
                            .frame(width: 6, height: 6)
                    }
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .frame(height: 36)
                .frame(maxWidth: 210)
                .background(.white, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border.opacity(0.7)))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Save, open, or switch GhostPaste projects")
            HStack(spacing: 4) {
                modeButton("Text", symbol: "text.alignleft", target: .text)
                modeButton("Image", symbol: "photo", target: .image)
                modeButton("Unmask", symbol: "arrow.uturn.backward.circle", target: .unmask)
            }.padding(4).background(.white, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border.opacity(0.7)))
            Button { MenuActions.shared.sharedActions?.openSettings() } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 36, height: 36)
                    .background(.white, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border.opacity(0.7)))
            }
            .buttonStyle(.plain)
            .help("Settings (⌘,)")
            .accessibilityLabel("Settings")
        }
    }

    private func modeButton(_ title: String, symbol: String, target: WorkspaceMode) -> some View {
        Button { mode = target } label: {
            Label(title, systemImage: symbol).font(.system(size: 13, weight: .semibold))
                .frame(width: 94, height: 32)
                .foregroundStyle(mode == target ? .white : Theme.blue)
                .background(mode == target ? Theme.blue : .clear, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(RoundedRectangle(cornerRadius: 8))
        }.buttonStyle(.plain)
            .accessibilityAddTraits(mode == target ? .isSelected : [])
    }
}
