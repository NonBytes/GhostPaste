import SwiftUI
import AppKit
import UniformTypeIdentifiers

@MainActor @Observable final class ImageSession {
    var image: CGImage?
    var renderedPreview: CGImage?
    private var previewGeneration = UUID()
    private var previewTask: Task<Void, Never>?
    private var ocrCache: [OCRLine]?
    private var cachedThai = false
    private var latestCustom = ""
    private var latestRules: [RegexRule] = []

    private func refreshPreview() {
        previewTask?.cancel()
        let token = UUID()
        previewGeneration = token
        guard let image else { renderedPreview = nil; return }
        let boxes = boxes, labels = placeholders
        guard boxes.contains(where: { $0.enabled }) else { renderedPreview = image; return }
        previewTask = Task {
            // Coalesce slider edits while leaving drawing and scrolling responsive.
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            let output = await Task.detached(priority: .userInitiated) {
                guard let data = ImageRedaction.png(image, boxes: boxes, placeholders: labels) else { return image }
                return ImageRedaction.decode(data) ?? image
            }.value
            guard previewGeneration == token, !Task.isCancelled else { return }
            renderedPreview = output
        }
    }
    var boxes: [RedactionBox] = [] {
        didSet {
            reviewed = false
            refreshPreview()
            if !restoring && oldValue != boxes {
                undoStack.append(oldValue)
                if undoStack.count > 60 { undoStack.removeFirst() }
                redoStack.removeAll()
            }
        }
    }
    var placeholders = false { didSet { reviewed = false; refreshPreview() } }
    private var restoring = false
    private var undoStack: [[RedactionBox]] = []
    private var redoStack: [[RedactionBox]] = []
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(boxes)
        restoring = true
        boxes = previous
        restoring = false
    }
    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(boxes)
        restoring = true
        boxes = next
        restoring = false
    }
    private func resetHistory() {
        undoStack.removeAll()
        redoStack.removeAll()
    }
    var reviewed = false
    var original = false
    var zoom = 1.0
    var message = ""
    var busy = false
    var ocrSeconds: Double?
    var ocrStartedAt: TimeInterval?
    var reusedOCR = false
    var ocrMode = OCRMode.accurate
    private var cachedMode: OCRMode?
    var measuredOCRMode: OCRMode?
    private var generation = UUID()
    private var copiedChange: Int?

    func clear() {
        generation = UUID()
        busy = false
        ocrSeconds = nil
        ocrStartedAt = nil
        reusedOCR = false
        measuredOCRMode = nil
        cachedMode = nil
        image = nil
        ocrCache = nil
        renderedPreview = nil
        boxes = []
        resetHistory()
        original = false
        zoom = 1
        message = ""
        if NSPasteboard.general.changeCount == copiedChange { NSPasteboard.general.clearContents() }
        copiedChange = nil
    }

    func load(_ data: Data?, custom: String, rules: [RegexRule]) {
        guard let data, let decoded = ImageRedaction.decode(data) else {
            message = "Cannot load image. Choose a screenshot up to 40 MP and 16,384 px per side."
            reviewed = false
            return
        }
        generation = UUID()
        busy = false
        ocrSeconds = nil
        ocrStartedAt = nil
        reusedOCR = false
        measuredOCRMode = nil
        cachedMode = nil
        image = decoded
        ocrCache = nil
        renderedPreview = decoded
        boxes = []
        resetHistory()
        zoom = 1
        original = false
        scan(custom, rules)
    }

    func scan(_ custom: String, _ rules: [RegexRule], forceOCR: Bool = false) {
        guard let image else { return }
        latestCustom = custom
        latestRules = rules
        if busy { return }
        if !forceOCR, cachedMode == ocrMode, let ocrCache {
            reusedOCR = true
            applyOCR(ocrCache, thai: cachedThai, custom: custom, rules: rules)
            return
        }
        let token = UUID()
        generation = token
        busy = true
        reviewed = false
        message = "Recognizing text locally…"
        reusedOCR = false
        ocrSeconds = nil
        let started = ProcessInfo.processInfo.systemUptime
        ocrStartedAt = started
        let mode = ocrMode
        measuredOCRMode = mode
        let work = Task.detached(priority: .userInitiated) {
            let result = Result { try ImageRedaction.recognize(image, mode: mode) }
            return (result, ProcessInfo.processInfo.systemUptime - started)
        }
        Task {
            let (result, seconds) = await work.value
            guard token == generation else { return }
            busy = false
            ocrSeconds = seconds
            ocrStartedAt = nil
            switch result {
            case .success(let (lines, thai)):
                ocrCache = lines
                cachedMode = mode
                cachedThai = thai
                applyOCR(lines, thai: thai, custom: latestCustom, rules: latestRules)
            case .failure:
                message = "OCR failed. Draw masks manually or retry."
            }
        }
    }

    private func applyOCR(_ lines: [OCRLine], thai: Bool, custom: String, rules: [RegexRule]) {
        let found = lines.compactMap { RedactionBox.detected($0.text, bounds: $0.bounds, custom: custom, rules: rules) }
        boxes = found + boxes.filter { $0.label == "Manual" }
        message = "\(found.count) matching regions. " + (thai ? "English + Thai OCR." : "Thai OCR unavailable. Check Thai text manually.")
    }

    func export(copy: Bool) {
        guard !busy, !original, let image, let data = ImageRedaction.png(image, boxes: boxes, placeholders: placeholders) else {
            message = "Unable to render PNG."
            return
        }
        let confirmation = NSAlert()
        confirmation.messageText = "Have you reviewed the masked image?"
        confirmation.informativeText = "Check that all customer information and secrets are covered before " + (copy ? "copying the image." : "exporting the image.")
        confirmation.alertStyle = .informational
        confirmation.addButton(withTitle: "Yes")
        confirmation.addButton(withTitle: "No").keyEquivalent = "\u{1b}"
        guard confirmation.runModal() == .alertFirstButtonReturn else { return }
        if copy {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            guard pasteboard.setData(data, forType: .png) else { message = "Copy failed."; return }
            copiedChange = pasteboard.changeCount
            message = "Redacted PNG copied."
        } else {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.png]
            panel.nameFieldStringValue = "Redacted.png"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            do { try data.write(to: url, options: .atomic); message = "PNG saved." }
            catch { message = "Could not save PNG." }
        }
    }
}

struct ImageWorkspace: View {
    @Bindable var session: ImageSession
    let custom: String
    let rules: [RegexRule]
    let words: () -> Void
    let regex: () -> Void
    @GestureState private var draft: CGRect?
    @State private var targeted = false
    @State private var selected: UUID?
    @State private var expandedWindow: NSWindow?
    var expanded = false

    var body: some View {
        Group {
            if expanded { expandedEditor }
            else { workspace }
        }
    }

    private func openExpanded() {
        if let expandedWindow {
            expandedWindow.makeKeyAndOrderFront(nil)
            return
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1300, height: 850),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "RedactLens — Image editor"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 960, height: 640)
        window.contentView = NSHostingView(rootView:
            ImageWorkspace(session: session, custom: custom, rules: rules, words: words, regex: regex, expanded: true)
                .preferredColorScheme(.light))
        window.center()
        window.makeKeyAndOrderFront(nil)
        expandedWindow = window
    }

    private var expandedEditor: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("Image editor", systemImage: "rectangle.dashed").font(.title2.bold())
                Spacer()
                OCRTimingView(session: session).font(.callout).foregroundStyle(.secondary)
                Text("Left drag to mask • Right drag to pan").foregroundStyle(.secondary)
                Button("Undo") { session.undo() }.disabled(!session.canUndo || session.busy).keyboardShortcut("z")
                Button("Redo") { session.redo() }.disabled(!session.canRedo || session.busy)
                    .keyboardShortcut("z", modifiers: [.command, .shift])
            }
            HStack(spacing: 16) {
                VStack(spacing: 12) {
                    HStack {
                        Text("Zoom").font(.headline)
                        Slider(value: $session.zoom, in: 1...5).frame(width: 180).accessibilityLabel("Zoom")
                        Text("\(Int(session.zoom*100))%").monospacedDigit().frame(width: 50)
                        Button("Fit") { session.zoom = 1 }
                        Spacer()
                        Toggle("Placeholders", isOn: $session.placeholders).toggleStyle(.switch)
                    }
                    GeometryReader { proxy in
                        if let image = session.image { canvas(image, proxy.size) }
                        else {
                            ContentUnavailableView("No image", systemImage: "photo",
                                description: Text("Open or paste an image in the main window."))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }.padding(12).background(.white, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border))
                }
                sidebar.frame(width: 310)
            }
            HStack {
                Label("Edits are shared with the main window.", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Export PNG") { session.export(copy: false) }.disabled(!ready)
                Button("Copy for AI") { session.export(copy: true) }
                    .buttonStyle(ActionButtonStyle(primary: true)).disabled(!ready)
            }
        }.buttonStyle(ActionButtonStyle()).padding(24).frame(minWidth: 920, minHeight: 600)
            .background(Theme.background).tint(Theme.blue)
    }

    private var workspace: some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 12) {
                    Image(nsImage: Brand.icon).resizable().interpolation(.high)
                        .frame(width: 48, height: 48).accessibilityLabel("RedactLens")
                    VStack(alignment: .leading, spacing: 3) {
                        Text("RedactLens").font(.title.bold())
                        Text("Prepare screenshots before sending them to AI").foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                HStack(spacing: 0) {
                    summary("Original image", session.image.map { "\($0.width) × \($0.height) pixels" } ?? "No image")
                    Rectangle().fill(.white.opacity(0.25)).frame(width: 1, height: 36)
                    summary("Masked areas", "\(session.boxes.filter { $0.enabled }.count) areas")
                    Rectangle().fill(.white.opacity(0.25)).frame(width: 1, height: 36)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("OCR time").font(.caption).opacity(0.85)
                        OCRTimingView(session: session).font(.headline)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20)
                }.padding(.vertical, 16).foregroundStyle(.white)
                    .background(Theme.blue, in: RoundedRectangle(cornerRadius: 12))

                HStack(alignment: .top, spacing: 18) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Original image").font(.headline)
                            Spacer()
                            Button("Open", systemImage: "folder") {
                                let panel = NSOpenPanel()
                                panel.allowedContentTypes = [.png, .jpeg, .tiff, .heic]
                                if panel.runModal() == .OK, let url = panel.url { open(url) }
                            }.keyboardShortcut("o")
                            Button("Paste", systemImage: "doc.on.clipboard") {
                                let pb = NSPasteboard.general
                                session.load(pb.data(forType: .png) ?? pb.data(forType: .tiff), custom: custom, rules: rules)
                            }.keyboardShortcut("v")
                        }.frame(height: 36)
                        GeometryReader { _ in
                            if let image = session.image {
                                Image(decorative: image, scale: 1).resizable().scaledToFit()
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            } else {
                                ContentUnavailableView("Drop a screenshot here", systemImage: "photo.on.rectangle",
                                    description: Text("Paste with ⌘V or open an image."))
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }.padding(12).background(.white, in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border))
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Image for AI").font(.headline)
                            Spacer()
                            Button { openExpanded() } label: {
                                Image(systemName: "arrow.up.left.and.arrow.down.right")
                            }.help("Expand image editor").accessibilityLabel("Expand image editor")
                                .disabled(session.image == nil)
                            Text("\(session.boxes.filter { $0.enabled }.count) masked")
                                .font(.caption.weight(.semibold)).foregroundStyle(Theme.blue)
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Theme.blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 5))
                        }.frame(height: 36)
                        GeometryReader { proxy in
                            if let image = session.image { canvas(image, proxy.size) }
                            else {
                                Text("Masked image will appear here").foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }.padding(12).background(.white, in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border))
                    }
                }.frame(maxHeight: .infinity)
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label("Left drag to mask • Right drag to pan", systemImage: "rectangle.dashed")
                        Spacer()
                        Slider(value: $session.zoom, in: 1...5).frame(width: 110).accessibilityLabel("Zoom")
                        Button("Fit") { session.zoom = 1 }
                        Button("Undo") { session.undo() }.keyboardShortcut("z").disabled(!session.canUndo || session.busy)
                        Button("Redo") { session.redo() }.keyboardShortcut("z", modifiers: [.command, .shift])
                            .disabled(!session.canRedo || session.busy)
                    }
                    Toggle("Show placeholders on masked areas", isOn: $session.placeholders).toggleStyle(.switch)
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Custom masking").font(.headline)
                            Text("\(CustomWords.values(in: custom).count) words • Customer names, companies, addresses, or other values")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Manage masking words", systemImage: "list.bullet.rectangle", action: words)
                        Button("Regex Rules", systemImage: "curlybraces", action: regex)
                    }
                }.padding(16).background(.white, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border.opacity(0.6)))
                HStack {
                    Label("Review before sending. OCR may miss sensitive data.", systemImage: "eye")
                        .font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear image", systemImage: "trash", role: .destructive) { session.clear() }
                    Button("Export PNG") { session.export(copy: false) }.disabled(!ready)
                    Button("Copy for AI", systemImage: "doc.on.doc") { session.export(copy: true) }
                        .buttonStyle(ActionButtonStyle(primary: true)).disabled(!ready)
                }
            }.frame(maxWidth: .infinity)
            sidebar.frame(width: 310).frame(maxHeight: .infinity)
        }.buttonStyle(ActionButtonStyle()).padding(24).frame(minWidth: 1220, minHeight: 780)
            .background(Theme.background).tint(Theme.blue)
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first, url.isFileURL else { return false }
            open(url)
            return true
        } isTargeted: { targeted = $0 }
        .onChange(of: session.original) { session.reviewed = false }
    }

    private func summary(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption).opacity(0.85)
            Text(value).font(.headline)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20)
    }

    private var ready: Bool { !session.busy && !session.original && session.boxes.contains { $0.enabled } }

    private func open(_ url: URL) {
        session.load(try? Data(contentsOf: url, options: .mappedIfSafe), custom: custom, rules: rules)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Label("Redaction areas", systemImage: "rectangle.stack").font(.headline)
                Spacer(minLength: 0)
                if !session.boxes.isEmpty {
                    Button {
                        let enable = !session.boxes.allSatisfy { $0.enabled }
                        var updated = session.boxes
                        for i in updated.indices { updated[i].enabled = enable }
                        session.boxes = updated
                    } label: {
                        Image(systemName: session.boxes.allSatisfy { $0.enabled } ? "eye" : "eye.slash")
                    }.buttonStyle(.plain).foregroundStyle(Theme.blue)
                        .padding(7).background(Theme.blue.opacity(0.1), in: Capsule())
                        .help(session.boxes.allSatisfy { $0.enabled } ? "Unmask all areas" : "Mask all areas")
                }
                Text("\(session.boxes.count)").font(.caption.bold()).foregroundStyle(Theme.blue)
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(Theme.blue.opacity(0.1), in: Capsule())
            }
            Text("Toggle masking per area. Preview and copied image follow your choices.")
                .font(.caption).foregroundStyle(.secondary)
            Divider()
            if session.boxes.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "rectangle.stack.badge.checkmark")
                        .font(.system(size: 30)).foregroundStyle(Theme.blue.opacity(0.6))
                    Text("No masked areas yet").font(.headline)
                    Text("Open or paste an image to see areas here")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(Array(session.boxes.enumerated()), id: \.element.id) { index, box in
                            areaCard(box, index)
                        }
                    }.padding(2)
                }
            }
            Picker("OCR mode", selection: $session.ocrMode) {
                ForEach(OCRMode.allCases, id: \.self) { mode in Text(mode.rawValue).tag(mode) }
            }.disabled(session.busy)
            Text(session.ocrMode == .fast
                 ? "Fast mode recognizes English. Check Thai text manually or use Accurate."
                 : "Accurate mode recognizes English and Thai when available.")
                .font(.caption).foregroundStyle(.secondary)
            OCRTimingView(session: session).font(.caption).foregroundStyle(.secondary)
                .help("Time from OCR request to recognition completion, including queue and setup. Excludes masking and preview rendering. Cached results retain the last measured OCR time.")
            HStack {
                if session.busy { ProgressView().controlSize(.small) }
                Text(session.message).font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button("Rescan") { session.scan(custom, rules, forceOCR: true) }.disabled(session.image == nil || session.busy)
            }
            if let index = session.boxes.firstIndex(where: { $0.id == selected }) {
                Text("Selected area (%)").font(.headline)
                coordinate("X", index, \.origin.x, 0...max(0, 1-session.boxes[index].rect.width))
                coordinate("Y", index, \.origin.y, 0...max(0, 1-session.boxes[index].rect.height))
                coordinate("Width", index, \.size.width, 0.001...max(0.001, 1-session.boxes[index].rect.minX))
                coordinate("Height", index, \.size.height, 0.001...max(0.001, 1-session.boxes[index].rect.minY))
            }
            Divider()
            Label("Review before sending. OCR may miss sensitive data.", systemImage: "eye")
                .font(.callout).foregroundStyle(.secondary)
        }.padding(16).frame(maxHeight: .infinity).background(Color.white.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.border.opacity(0.7)))
    }

    private func areaCard(_ box: RedactionBox, _ index: Int) -> some View {
        let color = MaskColors.color(at: index)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(box.label.uppercased()).font(.system(size: 10, weight: .bold))
                    .foregroundStyle(color).padding(.horizontal, 8).padding(.vertical, 4)
                    .background(color.opacity(0.09), in: RoundedRectangle(cornerRadius: 5))
                Spacer()
                Text("1 area").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Button {
                    guard let i = session.boxes.firstIndex(where: { $0.id == box.id }) else { return }
                    session.boxes[i].enabled.toggle()
                } label: {
                    Label(box.enabled ? "Mask" : "Unmasked", systemImage: box.enabled ? "eye.slash" : "eye")
                }.buttonStyle(.plain).font(.caption.weight(.semibold)).foregroundStyle(color)
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(color.opacity(0.1), in: Capsule())
                Spacer()
                Button(selected == box.id ? "Selected" : "Select") { selected = box.id }
                    .buttonStyle(.plain).font(.caption).foregroundStyle(color)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(box.originalText.isEmpty ? "Manual area" : "Original text")
                    .font(.caption).foregroundStyle(.secondary)
                Text(box.originalText.isEmpty ? "User-drawn redaction" : box.originalText)
                    .font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                    .lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 8) {
                Image(systemName: box.enabled ? "arrow.turn.down.right" : "eye")
                Text(box.enabled ? (session.placeholders ? "[\(box.label.replacingOccurrences(of: " · ", with: "_"))_\(index+1)]" : "Solid black") : "Keep original")
                    .font(.system(.callout, design: .monospaced).weight(.semibold))
            }.foregroundStyle(box.enabled ? color : .secondary)
                .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                .background(color.opacity(box.enabled ? 0.08 : 0.04), in: RoundedRectangle(cornerRadius: 7))
            if box.label == "Manual" {
                Button("Remove area", role: .destructive) { session.boxes.removeAll { $0.id == box.id } }
                    .buttonStyle(.plain).font(.caption)
            }
        }.padding(14).background(.white, in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).stroke(color.opacity(box.enabled ? 0.35 : 0.15)))
            .shadow(color: .black.opacity(0.035), radius: 3, y: 2)
    }

    private func preview(_ image: CGImage) -> CGImage {
        session.original ? image : (session.renderedPreview ?? image)
    }

    private func coordinate(_ title: String, _ index: Int, _ key: WritableKeyPath<CGRect, CGFloat>, _ limits: ClosedRange<CGFloat>) -> some View {
        HStack {
            Text(title).frame(width: 45, alignment: .leading)
            Slider(value: Binding(get: { session.boxes[index].rect[keyPath: key] },
                                  set: { session.boxes[index].rect[keyPath: key] = $0 }), in: limits)
            Text("\(Int(session.boxes[index].rect[keyPath: key]*100))").monospacedDigit().frame(width: 28)
        }
    }

    private func canvas(_ image: CGImage, _ viewport: CGSize) -> some View {
        let scale = min(viewport.width / CGFloat(image.width), viewport.height / CGFloat(image.height)) * session.zoom
        let w = CGFloat(image.width) * scale, h = CGFloat(image.height) * scale
        return ImagePanScrollView(contentSize: CGSize(width: max(w, viewport.width), height: max(h, viewport.height))) {
            ZStack(alignment: .topLeading) {
                Image(decorative: preview(image), scale: 1).resizable().frame(width: w, height: h).background(.white)
                if !session.original {
                    ForEach(session.boxes.filter { $0.enabled }) { box in
                        Rectangle().stroke(selected == box.id ? Theme.blue : Color.clear, lineWidth: 2)
                            .frame(width: w * box.rect.width, height: h * box.rect.height)
                            .offset(x: w * box.rect.minX, y: h * box.rect.minY)
                    }
                    if let draft {
                        Rectangle().stroke(Theme.blue, lineWidth: 2).frame(width: draft.width, height: draft.height)
                            .offset(x: draft.minX, y: draft.minY)
                    }
                }
            }.frame(width: w, height: h, alignment: .topLeading).clipped().contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 2).updating($draft) { value, state, _ in
                state = CGRect(origin: value.startLocation, size: value.translation).standardized
            }.onEnded { value in
                guard !session.original, w > 0, h > 0 else { return }
                let r = CGRect(origin: value.startLocation, size: value.translation).standardized
                    .intersection(CGRect(x: 0, y: 0, width: w, height: h))
                guard !r.isEmpty else { return }
                session.boxes.append(.init(label: "Manual", rect: CGRect(x: r.minX/w, y: r.minY/h, width: r.width/w, height: r.height/h)))
            })
            .frame(minWidth: viewport.width, minHeight: viewport.height)
        }
    }
}


private struct OCRTimingView: View {
    let session: ImageSession

    var body: some View {
        Group {
            if session.busy, let started = session.ocrStartedAt {
                TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                    Text("Processing · \(max(0, ProcessInfo.processInfo.systemUptime-started), specifier: "%.1f") s")
                }
            } else if let seconds = session.ocrSeconds {
                Text("\(seconds, specifier: "%.2f") s · \(session.measuredOCRMode?.rawValue ?? "")\(session.reusedOCR ? " · Cached" : "")")
            } else {
                Text("—")
            }
        }.monospacedDigit()
    }
}
