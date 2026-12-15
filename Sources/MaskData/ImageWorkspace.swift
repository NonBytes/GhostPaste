import SwiftUI
import AppKit
import UniformTypeIdentifiers

@MainActor @Observable final class ImageSession {
    var image: CGImage?
    var boxes: [RedactionBox] = [] {
        didSet {
            reviewed = false
            if !restoring && oldValue != boxes {
                undoStack.append(oldValue)
                if undoStack.count > 60 { undoStack.removeFirst() }
                redoStack.removeAll()
            }
        }
    }
    var placeholders = false { didSet { reviewed = false } }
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
    private var generation = UUID()
    private var copiedChange: Int?

    func clear() {
        generation = UUID()
        busy = false
        image = nil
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
        image = decoded
        boxes = []
        resetHistory()
        zoom = 1
        original = false
        scan(custom, rules)
    }

    func scan(_ custom: String, _ rules: [RegexRule]) {
        guard let image else { return }
        let token = UUID()
        generation = token
        busy = true
        reviewed = false
        message = "Recognizing text locally…"
        let work = Task.detached(priority: .userInitiated) {
            try ImageRedaction.scan(image, custom: custom, rules: rules)
        }
        Task {
            let result = await work.result
            guard token == generation else { return }
            busy = false
            switch result {
            case .success(let (found, thai)):
                boxes = found + boxes.filter { $0.label == "Manual" }
                message = "\(found.count) matching regions. " + (thai ? "English + Thai OCR." : "Thai OCR unavailable. Check Thai text manually.")
            case .failure:
                message = "OCR failed. Draw masks manually or retry."
            }
        }
    }

    func export(copy: Bool) {
        guard reviewed, !busy, !original, let image, let data = ImageRedaction.png(image, boxes: boxes, placeholders: placeholders) else {
            message = "Unable to render PNG."
            return
        }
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

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Image redaction").font(.title.bold())
                Spacer()
                Button("Open image", systemImage: "folder") {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.png, .jpeg, .tiff, .heic]
                    if panel.runModal() == .OK, let url = panel.url { open(url) }
                }.keyboardShortcut("o")
                Button("Paste image", systemImage: "doc.on.clipboard") {
                    let pb = NSPasteboard.general
                    session.load(pb.data(forType: .png) ?? pb.data(forType: .tiff), custom: custom, rules: rules)
                }.keyboardShortcut("v")
                Button("Undo") { session.undo() }.keyboardShortcut("z").disabled(!session.canUndo || session.busy)
                Button("Redo") { session.redo() }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!session.canRedo || session.busy)
                Toggle("Placeholders", isOn: $session.placeholders).toggleStyle(.switch)
                Button("Clear image") { session.clear() }
            }
            HStack(spacing: 16) {
                VStack {
                    HStack {
                        Label("Drag to cover an area", systemImage: "rectangle.dashed")
                        Spacer()
                        Slider(value: $session.zoom, in: 1...5).frame(width: 130).accessibilityLabel("Zoom")
                        Button("Fit") { session.zoom = 1 }
                        Toggle("Show original", isOn: $session.original).toggleStyle(.switch)
                    }.disabled(session.image == nil)
                    GeometryReader { proxy in
                        if let image = session.image {
                            canvas(image, proxy.size)
                        } else {
                            ContentUnavailableView("Drop a screenshot here", systemImage: "photo.on.rectangle",
                                description: Text("Paste with ⌘V or open a PNG, JPEG, TIFF or HEIC."))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }.background(targeted ? Theme.blue.opacity(0.12) : Theme.background)
                }.padding().background(.white, in: RoundedRectangle(cornerRadius: 12))
                sidebar.frame(width: 275)
            }
            HStack {
                Toggle("I reviewed the masked image", isOn: $session.reviewed)
                    .disabled(!ready)
                Spacer()
                Button("Export PNG") { session.export(copy: false) }.disabled(!ready || !session.reviewed)
                Button("Copy for AI") { session.export(copy: true) }.buttonStyle(.borderedProminent)
                    .disabled(!ready || !session.reviewed)
            }
        }.padding(24).frame(minWidth: 1030, minHeight: 680)
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first, url.isFileURL else { return false }
            open(url)
            return true
        } isTargeted: { targeted = $0 }
        .onChange(of: session.original) { session.reviewed = false }
    }

    private var ready: Bool { !session.busy && !session.original && session.boxes.contains { $0.enabled } }

    private func open(_ url: URL) {
        session.load(try? Data(contentsOf: url, options: .mappedIfSafe), custom: custom, rules: rules)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Redaction areas").font(.headline)
                Spacer()
                if session.busy { ProgressView().controlSize(.small) }
                Button("Rescan") { session.scan(custom, rules) }.disabled(session.image == nil || session.busy)
            }
            Text(session.message).font(.callout).foregroundStyle(Theme.blue)
            Text("OCR can miss text. Check names, logos and codes. Automatic masks cover whole detected lines.")
                .font(.callout).foregroundStyle(.secondary)
            Divider()
            ScrollView {
                LazyVStack {
                    ForEach($session.boxes) { $box in
                        HStack {
                            Button { selected = box.id } label: {
                                Image(systemName: selected == box.id ? "scope" : "square.dashed")
                            }.help("Select area to move or resize")
                            Toggle(box.label, isOn: $box.enabled).toggleStyle(.switch)
                            Spacer()
                            if box.label == "Manual" {
                                Button("Remove", systemImage: "trash") {
                                    let id = box.id
                                    session.boxes.removeAll { $0.id == id }
                                }.labelsHidden()
                            }
                        }
                    }
                }
            }
            if let index = session.boxes.firstIndex(where: { $0.id == selected }) {
                Text("Selected area (%)").font(.headline)
                coordinate("X", index, \.origin.x, 0...max(0, 1-session.boxes[index].rect.width))
                coordinate("Y", index, \.origin.y, 0...max(0, 1-session.boxes[index].rect.height))
                coordinate("Width", index, \.size.width, 0.001...max(0.001, 1-session.boxes[index].rect.minX))
                coordinate("Height", index, \.size.height, 0.001...max(0.001, 1-session.boxes[index].rect.minY))
            }
            Divider()
            Button("Manage masking words", action: words)
            Button("Regex Rules", action: regex)
        }.padding().background(.white, in: RoundedRectangle(cornerRadius: 12))
    }

    private func preview(_ image: CGImage) -> CGImage {
        guard !session.original,
              let data = ImageRedaction.png(image, boxes: session.boxes, placeholders: session.placeholders),
              let rendered = ImageRedaction.decode(data) else { return image }
        return rendered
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
        return ScrollView([.horizontal, .vertical]) {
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
