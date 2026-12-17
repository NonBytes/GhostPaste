import SwiftUI
import AppKit
import UniformTypeIdentifiers

func copyLinesToPasteboard(_ lines: [String]) {
    guard !lines.isEmpty else { return }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
}

struct ImageNotice: Equatable {
    let text: String
    var isError = false
}

@MainActor @Observable final class ImageSession {
    @ObservationIgnored private let decode: @Sendable (ImageInput) async -> CGImage?
    @ObservationIgnored private let encode: @Sendable (CGImage, [RedactionBox], MaskStyle) async -> Data?
    @ObservationIgnored private let recognize: @Sendable (CGImage) async throws -> [OCRLine]

    init(recognize: @escaping @Sendable (CGImage) async throws -> [OCRLine] = {
        try await OCRService.shared.recognize($0)
    }, decode: @escaping @Sendable (ImageInput) async -> CGImage? = {
        await ImageIOService.shared.decode($0)
    }, encode: @escaping @Sendable (CGImage, [RedactionBox], MaskStyle) async -> Data? = {
        await ImageIOService.shared.encode($0, boxes: $1, style: $2)
    }) {
        self.recognize = recognize
        self.decode = decode
        self.encode = encode
    }

    var image: CGImage?
    var renderedPreview: CGImage?
    var reservedPlaceholders: [String: String] = [:]
    var customPlaceholders: [String: String] = [:]
    var smartNaming = false
    @ObservationIgnored var onBeforeReplace: () -> Void = {}
    @ObservationIgnored var onCommitExport: () -> Void = {}
    private var previewGeneration = UUID()
    private var previewTask: Task<Void, Never>?
    @ObservationIgnored private var previewRendering = false
    private var ocrCache: [OCRLine]?
    var ocrText: String { ocrCache?.map(\.text).joined(separator: "\n") ?? "" }
    private var latestCustom = ""
    private var latestRules: [RegexRule] = []
    private var latestDetectNames = false
    var matching = false
    @ObservationIgnored private var matchGeneration = UUID()
    @ObservationIgnored private var matchWorker: Task<Void, Never>?
    @ObservationIgnored private var pendingMatch: (token: UUID, lines: [OCRLine], custom: String, rules: [RegexRule], detectNames: Bool)?

    private func invalidateMatching() {
        matchGeneration = UUID()
        pendingMatch = nil
        matching = false
    }

    // Set while a canvas drag (resize or move) is live, so the box being dragged is left out of
    // the baked preview: its stale old position would otherwise linger until the 60ms debounce
    // below settles. The view draws that one box itself for the moment, following the drag exactly.
    var dragExclusion: RedactionBox.ID? { didSet { refreshPreview() } }

    private func refreshPreview() {
        let token = UUID()
        previewGeneration = token
        guard let image else { previewTask?.cancel(); renderedPreview = nil; return }
        guard !previewRendering else { return }
        previewTask?.cancel()
        let boxes = boxes.filter { $0.id != dragExclusion }, style = maskStyle
        guard boxes.contains(where: { $0.enabled }) else { renderedPreview = image; return }
        previewTask = Task {
            // Coalesce slider edits while leaving drawing and scrolling responsive.
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            previewRendering = true
            let output = await Task.detached(priority: .userInitiated) {
                ImageRedaction.render(image, boxes: boxes, style: style) ?? image
            }.value
            previewRendering = false
            guard previewGeneration == token else { refreshPreview(); return }
            guard !Task.isCancelled else { return }
            renderedPreview = output
        }
    }
    var boxes: [RedactionBox] = [] {
        didSet {
            exportRevision = UUID()
            refreshPreview()
            if !restoring && !coalescingUndo && oldValue != boxes {
                history.push(oldValue)
            }
        }
    }
    @ObservationIgnored private var coalescingUndo = false

    // Groups every box.rect change between this call and endCoalescedEdit() into the one undo step
    // that preceded it, so dragging a box (or a slider) counts as a single action instead of one
    // step per pixel/tick of the gesture. Call at the first onChanged of a drag, or when a slider's
    // onEditingChanged fires true.
    func beginCoalescedEdit() {
        guard !coalescingUndo else { return }
        coalescingUndo = true
        history.push(boxes)
    }

    func endCoalescedEdit() {
        coalescingUndo = false
    }
    var maskStyle: MaskStyle = .placeholder { didSet { exportRevision = UUID(); refreshPreview() } }
    var placeholders: Bool {
        get { maskStyle == .placeholder }
        set { maskStyle = newValue ? .placeholder : .solid }
    }
    private var restoring = false
    @ObservationIgnored private var history = UndoRedoStack<[RedactionBox]>()
    var canUndo: Bool { history.canUndo }
    var canRedo: Bool { history.canRedo }
    func undo() {
        guard let previous = history.undo(current: boxes) else { return }
        restoring = true
        boxes = previous
        restoring = false
    }
    func redo() {
        guard let next = history.redo(current: boxes) else { return }
        restoring = true
        boxes = next
        restoring = false
    }
    private func resetHistory() {
        history.reset()
    }
    var original = false
    var zoom = 1.0
    var notice: ImageNotice?
    struct ProjectImageSlot: Identifiable {
        let id: UUID
        var name: String
        var image: CGImage
        var boxes: [RedactionBox]
        var maskStyle: MaskStyle
        var ocrCache: [OCRLine]?
    }

    var projectImages: [ProjectImageSlot] = []
    var activeProjectImageIndex = 0

    var busy = false
    var loading = false
    var exporting = false
    var queue: [URL] = []
    var queueIndex = 0
    var hasQueue: Bool { queue.count > 1 }
    var canGoPrevious: Bool { queueIndex > 0 && !loading && !exporting }
    var canGoNext: Bool { queueIndex + 1 < queue.count && !loading && !exporting }
    private var loadGeneration = UUID()
    private var exportRevision = UUID()
    var canExport: Bool {
        image != nil && !loading && !exporting && !busy && !matching && !original && boxes.contains { $0.enabled }
    }
    var ocrSeconds: Double?
    var ocrStartedAt: TimeInterval?
    var reusedOCR = false
    private var generation = UUID()
    private var copiedChange: Int?
    private var copiedTempFolder: URL?
    private var pdfTempFolder: URL?

    private func cleanupCopiedTempFolder() {
        guard let folder = copiedTempFolder else { return }
        try? FileManager.default.removeItem(at: folder)
        copiedTempFolder = nil
    }

    private func cleanupPDFTempFolder() {
        guard let folder = pdfTempFolder else { return }
        try? FileManager.default.removeItem(at: folder)
        pdfTempFolder = nil
    }

    func clear() {
        cleanupCopiedTempFolder()
        cleanupPDFTempFolder()
        loadGeneration = UUID()
        exportRevision = UUID()
        loading = false
        invalidateMatching()
        generation = UUID()
        busy = false
        ocrSeconds = nil
        ocrStartedAt = nil
        reusedOCR = false
        image = nil
        ocrCache = nil
        renderedPreview = nil
        boxes = []
        resetHistory()
        original = false
        zoom = 1
        notice = nil
        queue = []
        queueIndex = 0
        projectImages = []
        activeProjectImageIndex = 0
        if NSPasteboard.general.changeCount == copiedChange { NSPasteboard.general.clearContents() }
        copiedChange = nil
    }

    func restore(imageData: Data?, boxes savedBoxes: [RedactionBox], style restoredStyle: MaskStyle) {
        clear()
        maskStyle = restoredStyle
        guard let imageData, let decoded = ImageRedaction.decode(imageData) else { return }
        image = decoded
        restoring = true
        boxes = savedBoxes
        restoring = false
        projectImages = [ProjectImageSlot(id: UUID(), name: "Image 1", image: decoded, boxes: savedBoxes, maskStyle: restoredStyle, ocrCache: nil)]
        activeProjectImageIndex = 0
        refreshPreview()
    }

    func restoreProjectImages(_ saved: [SavedProjectImage], selectedIndex: Int) {
        clear()
        var decodedSlots: [ProjectImageSlot] = []
        for item in saved {
            guard let cg = ImageRedaction.decode(item.pngData) else { continue }
            let style = MaskStyle(rawValue: item.maskStyleRaw) ?? .placeholder
            decodedSlots.append(ProjectImageSlot(
                id: item.id,
                name: item.name,
                image: cg,
                boxes: item.boxes.map(\.redactionBox),
                maskStyle: style,
                ocrCache: nil
            ))
        }
        guard !decodedSlots.isEmpty else { return }
        projectImages = decodedSlots
        let safeIndex = min(max(0, selectedIndex), decodedSlots.count - 1)
        activeProjectImageIndex = safeIndex
        let active = decodedSlots[safeIndex]
        maskStyle = active.maskStyle
        image = active.image
        restoring = true
        boxes = active.boxes
        restoring = false
        refreshPreview()
    }

    func syncCurrentSlotFromSession() {
        guard let image else { return }
        if projectImages.indices.contains(activeProjectImageIndex) {
            projectImages[activeProjectImageIndex].image = image
            projectImages[activeProjectImageIndex].boxes = boxes
            projectImages[activeProjectImageIndex].maskStyle = maskStyle
            projectImages[activeProjectImageIndex].ocrCache = ocrCache
        } else if projectImages.isEmpty {
            projectImages = [ProjectImageSlot(
                id: UUID(),
                name: "Image 1",
                image: image,
                boxes: boxes,
                maskStyle: maskStyle,
                ocrCache: ocrCache
            )]
            activeProjectImageIndex = 0
        }
    }

    func selectProjectImage(at index: Int) {
        guard projectImages.indices.contains(index), index != activeProjectImageIndex else { return }
        syncCurrentSlotFromSession()
        invalidateMatching()
        busy = false
        loading = false
        activeProjectImageIndex = index
        let slot = projectImages[index]
        image = slot.image
        ocrCache = slot.ocrCache
        maskStyle = slot.maskStyle
        restoring = true
        boxes = slot.boxes
        restoring = false
        resetHistory()
        zoom = 1
        original = false
        refreshPreview()
    }

    func addProjectImageData(_ data: Data?, name: String? = nil, custom: String, rules: [RegexRule], detectNames: Bool = false) {
        guard let data, let decoded = ImageRedaction.decode(data) else { return }
        syncCurrentSlotFromSession()
        let nextIndex = projectImages.count
        let slotName = name ?? "Image \(nextIndex + 1)"
        let slot = ProjectImageSlot(
            id: UUID(),
            name: slotName,
            image: decoded,
            boxes: [],
            maskStyle: maskStyle,
            ocrCache: nil
        )
        projectImages.append(slot)
        activeProjectImageIndex = nextIndex
        invalidateMatching()
        busy = false
        loading = false
        image = decoded
        ocrCache = nil
        renderedPreview = decoded
        restoring = true
        boxes = []
        restoring = false
        resetHistory()
        zoom = 1
        original = false
        scan(custom, rules, detectNames: detectNames)
    }

    func removeProjectImage(at index: Int) {
        guard projectImages.indices.contains(index) else { return }
        projectImages.remove(at: index)
        if projectImages.isEmpty {
            clear()
            return
        }
        let nextIndex = min(index, projectImages.count - 1)
        activeProjectImageIndex = nextIndex
        let slot = projectImages[nextIndex]
        image = slot.image
        ocrCache = slot.ocrCache
        maskStyle = slot.maskStyle
        restoring = true
        boxes = slot.boxes
        restoring = false
        resetHistory()
        zoom = 1
        original = false
        refreshPreview()
    }

    func load(_ data: Data?, custom: String, rules: [RegexRule], detectNames: Bool = false) {
        queue = []
        queueIndex = 0
        load(.data(data), custom: custom, rules: rules, detectNames: detectNames)
    }

    func loadFile(_ url: URL, custom: String, rules: [RegexRule], detectNames: Bool = false) {
        loadFiles([url], custom: custom, rules: rules, detectNames: detectNames)
    }

    func loadFiles(_ urls: [URL], custom: String, rules: [RegexRule], detectNames: Bool = false) {
        guard !urls.isEmpty else { return }
        cleanupPDFTempFolder()
        guard urls.contains(where: PDFRedaction.isPDF) else {
            queue = urls
            queueIndex = 0
            load(.file(urls[0]), custom: custom, rules: rules, detectNames: detectNames)
            return
        }
        let token = UUID()
        loadGeneration = token
        exportRevision = UUID()
        generation = UUID()
        invalidateMatching()
        busy = false
        loading = true
        notice = nil
        latestCustom = custom
        latestRules = rules
        latestDetectNames = detectNames
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("GhostPaste-PDF-\(UUID().uuidString)", isDirectory: true)
        pdfTempFolder = folder
        Task {
            let expanded = await Task.detached(priority: .userInitiated) { () -> [URL] in
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                var result: [URL] = []
                for url in urls {
                    if PDFRedaction.isPDF(url) {
                        result.append(contentsOf: PDFRedaction.renderPages(from: url, into: folder))
                    } else {
                        result.append(url)
                    }
                }
                return result
            }.value
            guard token == loadGeneration else { return }
            guard let first = expanded.first else {
                loading = false
                notice = ImageNotice(text: "Could not render PDF pages.", isError: true)
                return
            }
            queue = expanded
            queueIndex = 0
            load(.file(first), custom: custom, rules: rules, detectNames: detectNames)
        }
    }

    func previousImage(custom: String, rules: [RegexRule], detectNames: Bool) {
        guard canGoPrevious else { return }
        stepQueue(by: -1, custom: custom, rules: rules, detectNames: detectNames)
    }

    func nextImage(custom: String, rules: [RegexRule], detectNames: Bool) {
        guard canGoNext else { return }
        stepQueue(by: 1, custom: custom, rules: rules, detectNames: detectNames)
    }

    private func stepQueue(by delta: Int, custom: String, rules: [RegexRule], detectNames: Bool) {
        queueIndex += delta
        load(.file(queue[queueIndex]), custom: custom, rules: rules, detectNames: detectNames)
    }

    private func load(_ source: ImageInput, custom: String, rules: [RegexRule], detectNames: Bool = false) {
        onBeforeReplace()
        let token = UUID()
        loadGeneration = token
        exportRevision = UUID()
        generation = UUID()
        invalidateMatching()
        busy = false
        loading = true
        notice = nil
        latestCustom = custom
        latestRules = rules
        latestDetectNames = detectNames
        let decode = decode
        Task {
            let decoded = await decode(source)
            guard loadGeneration == token else { return }
            loading = false
            guard let decoded else {
                notice = ImageNotice(text: "Cannot load image. Choose a screenshot up to 40 MP and 16,384 px per side.", isError: true)
                return
            }
            ocrSeconds = nil
            ocrStartedAt = nil
            reusedOCR = false
            image = decoded
            ocrCache = nil
            renderedPreview = decoded
            boxes = []
            resetHistory()
            zoom = 1
            original = false
            if projectImages.indices.contains(activeProjectImageIndex) {
                projectImages[activeProjectImageIndex].image = decoded
                projectImages[activeProjectImageIndex].boxes = []
                projectImages[activeProjectImageIndex].ocrCache = nil
            } else {
                projectImages = [ProjectImageSlot(id: UUID(), name: "Image 1", image: decoded, boxes: [], maskStyle: maskStyle, ocrCache: nil)]
                activeProjectImageIndex = 0
            }
            scan(latestCustom, latestRules, detectNames: latestDetectNames)
        }
    }

    func scan(_ custom: String, _ rules: [RegexRule], detectNames: Bool = false, forceOCR: Bool = false) {
        latestCustom = custom
        latestRules = rules
        latestDetectNames = detectNames
        guard !loading, let image else { return }
        if busy { return }
        if !forceOCR, let ocrCache {
            reusedOCR = true
            applyOCR(ocrCache, custom: custom, rules: rules, detectNames: detectNames)
            return
        }
        let token = UUID()
        generation = token
        busy = true
        notice = nil
        reusedOCR = false
        ocrSeconds = nil
        let started = ProcessInfo.processInfo.systemUptime
        ocrStartedAt = started
        let recognize = recognize
        let work = Task.detached(priority: .userInitiated) {
            let result: Result<[OCRLine], Error>
            do { result = .success(try await recognize(image)) }
            catch { result = .failure(error) }
            return (result, ProcessInfo.processInfo.systemUptime - started)
        }
        Task {
            let (result, seconds) = await work.value
            guard token == generation else { return }
            busy = false
            ocrSeconds = seconds
            ocrStartedAt = nil
            switch result {
            case .success(let lines):
                ocrCache = lines
                applyOCR(lines, custom: latestCustom, rules: latestRules, detectNames: latestDetectNames)
            case .failure:
                notice = ImageNotice(text: "OCR failed. Draw masks manually or retry.", isError: true)
            }
        }
    }

    func applyOCR(_ lines: [OCRLine], custom: String, rules: [RegexRule], detectNames: Bool = false) {
        let token = UUID()
        matchGeneration = token
        pendingMatch = (token, lines, custom, rules, detectNames)
        matching = true
        guard matchWorker == nil else { return }
        matchWorker = Task {
            while let job = pendingMatch {
                pendingMatch = nil
                let reserved = reservedPlaceholders
                let customMap = customPlaceholders
                let useSmartNaming = smartNaming
                let found = await Task.detached(priority: .userInitiated) {
                    job.lines.detectedBoxes(
                        custom: job.custom,
                        rules: job.rules,
                        detectNames: job.detectNames,
                        reservedPlaceholders: reserved,
                        customPlaceholders: customMap,
                        smartNaming: useSmartNaming
                    )
                }.value
                guard job.token == matchGeneration else { continue }
                let synced = RedactionBox.synchronizedLabels(
                    for: found,
                    reservedPlaceholders: reservedPlaceholders,
                    customPlaceholders: customPlaceholders
                )
                boxes = synced + boxes.filter { $0.label == "Manual" }
            }
            matching = false
            matchWorker = nil
        }
    }

    func syncReservedPlaceholders(_ reserved: [String: String]) {
        guard reserved != reservedPlaceholders else { return }
        reservedPlaceholders = reserved
        guard !boxes.isEmpty else { return }
        let updated = RedactionBox.synchronizedLabels(
            for: boxes,
            reservedPlaceholders: reserved,
            customPlaceholders: customPlaceholders
        )
        if updated != boxes { boxes = updated }
    }

    func syncCustomPlaceholders(_ custom: [String: String]) {
        guard custom != customPlaceholders else { return }
        customPlaceholders = custom
        guard !boxes.isEmpty else { return }
        let updated = RedactionBox.synchronizedLabels(
            for: boxes,
            reservedPlaceholders: reservedPlaceholders,
            customPlaceholders: custom
        )
        if updated != boxes { boxes = updated }
    }

    func setMask(ids: Set<UUID>? = nil, enabled: Bool) {
        var updated = boxes
        for index in updated.indices where ids == nil || ids!.contains(updated[index].id) {
            updated[index].enabled = enabled
        }
        if updated != boxes { boxes = updated }
    }

    struct ExportSnapshot {
        let image: CGImage
        let boxes: [RedactionBox]
        let style: MaskStyle
        let revision: UUID
    }

    private func exportSnapshot() -> ExportSnapshot? {
        guard canExport, let image else { return nil }
        return ExportSnapshot(image: image, boxes: boxes, style: maskStyle, revision: exportRevision)
    }

    // Also used by regression tests without opening save/confirmation dialogs.
    func prepareExport() async -> Data? {
        guard let snapshot = exportSnapshot() else { return nil }
        exporting = true
        defer { exporting = false }
        return await prepareExport(snapshot)
    }

    private func prepareExport(_ snapshot: ExportSnapshot) async -> Data? {
        let data = await encode(snapshot.image, snapshot.boxes, snapshot.style)
        guard snapshot.revision == exportRevision else {
            if image != nil && !loading {
                notice = ImageNotice(text: "Image or masks changed. Copy or export again.", isError: true)
            }
            return nil
        }
        guard let data else {
            notice = ImageNotice(text: "Unable to render PNG.", isError: true)
            return nil
        }
        return data
    }

    func export(copy: Bool) {
        guard canExport else { return }
        var destination: URL?
        if !copy {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.png]
            panel.nameFieldStringValue = "Redacted.png"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            destination = url
        }
        guard let snapshot = exportSnapshot() else { return }
        exporting = true
        notice = nil
        Task {
            defer { exporting = false }
            guard let data = await prepareExport(snapshot) else { return }
            if copy {
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                guard pasteboard.setData(data, forType: .png) else {
                    notice = ImageNotice(text: "Copy failed.", isError: true)
                    return
                }
                copiedChange = pasteboard.changeCount
                notice = ImageNotice(text: "Redacted PNG copied.")
                onCommitExport()
            } else if let destination {
                do {
                    try await ImageIOService.shared.write(data, to: destination)
                    if snapshot.revision == exportRevision {
                        notice = ImageNotice(text: "PNG saved.")
                        onCommitExport()
                    }
                } catch {
                    if snapshot.revision == exportRevision { notice = ImageNotice(text: "Could not save PNG.", isError: true) }
                }
            }
        }
    }

    private func renderQueuePNGData(suffix: String = "-redacted", custom: String, rules: [RegexRule], detectNames: Bool) async -> [(name: String, data: Data)] {
        let urls = queue
        let currentIndex = queueIndex
        let currentBoxes = boxes
        let style = maskStyle
        let decode = decode
        let recognize = recognize
        let encode = encode
        let safeSuffix = suffix.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
        let finalSuffix = safeSuffix.isEmpty ? "-redacted" : safeSuffix
        var results: [(String, Data)] = []
        for (index, url) in urls.enumerated() {
            guard let cgImage = await decode(.file(url)) else { continue }
            let targetBoxes: [RedactionBox]
            if index == currentIndex, !currentBoxes.isEmpty {
                targetBoxes = currentBoxes
            } else if let lines = try? await recognize(cgImage) {
                targetBoxes = lines.detectedBoxes(custom: custom, rules: rules, detectNames: detectNames)
            } else {
                continue
            }
            guard let data = await encode(cgImage, targetBoxes, style) else { continue }
            let stem = url.deletingPathExtension().lastPathComponent
            results.append(("\(stem)\(finalSuffix).png", data))
        }
        return results
    }

    private func renderQueuePNGs(to folder: URL, suffix: String = "-redacted", custom: String, rules: [RegexRule], detectNames: Bool) async -> [URL] {
        let rendered = await renderQueuePNGData(suffix: suffix, custom: custom, rules: rules, detectNames: detectNames)
        var written: [URL] = []
        for (name, data) in rendered {
            let dest = folder.appendingPathComponent(name)
            if (try? await ImageIOService.shared.write(data, to: dest)) != nil {
                written.append(dest)
            }
        }
        return written
    }

    func exportPDF(custom: String, rules: [RegexRule], detectNames: Bool) {
        guard !exporting, !loading else { return }
        if !hasQueue {
            guard canExport else { return }
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "redacted.pdf"
        let scalePopup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 170, height: 26), pullsDown: false)
        scalePopup.addItems(withTitles: PDFResolutionOption.allCases.map(\.title))
        let defaultRes = UserDefaults.standard.integer(forKey: "defaultPDFResolution")
        if defaultRes >= 0 && defaultRes < PDFResolutionOption.allCases.count {
            scalePopup.selectItem(at: defaultRes)
        }
        panel.accessoryView = exportAccessory("PDF resolution:", control: scalePopup)
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        let selectedScale: CGFloat = [1.0, 0.75, 0.5][max(0, min(2, scalePopup.indexOfSelectedItem))]
        exporting = true
        notice = nil
        if hasQueue {
            let total = queue.count
            Task {
                defer { exporting = false }
                let rendered = await renderQueuePNGData(custom: custom, rules: rules, detectNames: detectNames)
                let saved = await Task.detached(priority: .userInitiated) {
                    PDFRedaction.exportPDF(from: rendered.map(\.data), scale: selectedScale, to: destination)
                }.value
                notice = ImageNotice(
                    text: saved ? "Exported \(rendered.count)-page PDF (\(total) total)." : "Could not export PDF.",
                    isError: !saved || rendered.count < total
                )
            }
        } else if let source = image {
            let activeBoxes = boxes
            let style = maskStyle
            let encode = encode
            Task {
                defer { exporting = false }
                guard let png = await encode(source, activeBoxes, style) else {
                    notice = ImageNotice(text: "Could not render PDF page.", isError: true)
                    return
                }
                let saved = await Task.detached(priority: .userInitiated) {
                    PDFRedaction.exportPDF(from: [png], scale: selectedScale, to: destination)
                }.value
                notice = ImageNotice(text: saved ? "PDF saved." : "Could not save PDF.", isError: !saved)
            }
        } else {
            exporting = false
        }
    }

    func exportAll(custom: String, rules: [RegexRule], detectNames: Bool) {
        guard hasQueue, !exporting, !loading else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Export Here"
        let defaultSuffix = UserDefaults.standard.string(forKey: "defaultExportSuffix") ?? "-redacted"
        let suffixField = NSTextField(string: defaultSuffix)
        suffixField.frame = NSRect(x: 0, y: 0, width: 150, height: 22)
        suffixField.placeholderString = "-redacted"
        panel.accessoryView = exportAccessory("Filename suffix:", control: suffixField)
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        let suffix = suffixField.stringValue
        let total = queue.count
        exporting = true
        notice = nil
        Task {
            defer { exporting = false }
            let written = await renderQueuePNGs(to: folder, suffix: suffix, custom: custom, rules: rules, detectNames: detectNames)
            notice = ImageNotice(text: "Exported \(written.count) of \(total) PNGs.", isError: written.count < total)
        }
    }

    private func exportAccessory(_ title: String, control: NSView) -> NSStackView {
        let accessory = NSStackView(views: [NSTextField(labelWithString: title), control])
        accessory.orientation = .horizontal
        accessory.spacing = 8
        accessory.edgeInsets = NSEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        return accessory
    }

    func copyAll(custom: String, rules: [RegexRule], detectNames: Bool) {
        guard hasQueue, !exporting, !loading else { return }
        cleanupCopiedTempFolder()
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("GhostPaste-CopyAll-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            notice = ImageNotice(text: "Could not prepare clipboard files: \(error.localizedDescription)", isError: true)
            return
        }
        copiedTempFolder = folder
        let total = queue.count
        exporting = true
        notice = nil
        Task {
            defer { exporting = false }
            let copiedURLs = await renderQueuePNGs(to: folder, custom: custom, rules: rules, detectNames: detectNames)
            if !copiedURLs.isEmpty {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects(copiedURLs as [NSURL])
                copiedChange = NSPasteboard.general.changeCount
            }
            notice = ImageNotice(text: "Copied \(copiedURLs.count) of \(total) PNGs to clipboard.", isError: copiedURLs.count < total)
        }
    }

}

struct ImageWorkspace: View {
    @Bindable var session: ImageSession
    @Binding var mode: WorkspaceMode
    @Binding var detectNames: Bool
    @Binding var smartNaming: Bool
    let custom: String
    let rules: [RegexRule]
    let words: () -> Void
    let regex: () -> Void
    var customPlaceholders: [String: String] = [:]
    var isPlaceholderInUse: (String, String) -> Bool = { _, _ in false }
    var onRenamePlaceholder: (String, String, String) -> Void = { _, _, _ in }
    var onResetPlaceholder: (String, String) -> Void = { _, _ in }
    var showAIAssist: Bool = false
    var onAIAssist: () -> Void = {}
    @GestureState private var draft: CGRect?
    @GestureState private var resizeAnchor: ResizeAnchor?
    @GestureState private var moveAnchor: MoveAnchor?
    @State private var targeted = false
    @State private var selected: UUID?
    @State private var showingAreasTable = false
    @State private var areaSearch = ""
    private struct ImageActionFlags: Equatable {
        let canUndo: Bool
        let canRedo: Bool
        let canRescan: Bool
        let canExport: Bool
    }

    private var imageActionFlags: ImageActionFlags {
        ImageActionFlags(
            canUndo: session.canUndo && !session.busy,
            canRedo: session.canRedo && !session.busy,
            canRescan: session.image != nil && !session.busy && !session.loading,
            canExport: ready
        )
    }

    private func syncImageMenuActions() {
        let flags = imageActionFlags
        MenuActions.shared.imageActions = ImageActions(
            open: openPanel,
            paste: pasteImage,
            fit: { session.zoom = 1 },
            undo: { session.undo() },
            canUndo: flags.canUndo,
            redo: { session.redo() },
            canRedo: flags.canRedo,
            rescan: { session.scan(custom, rules, detectNames: detectNames, forceOCR: true) },
            canRescan: flags.canRescan,
            exportPNG: { session.export(copy: false) },
            canExport: flags.canExport,
            copyForAI: { session.export(copy: true) },
            canCopyForAI: flags.canExport
        )
    }

    var body: some View {
        workspace
            .onAppear { syncImageMenuActions() }
            .onChange(of: imageActionFlags) { syncImageMenuActions() }
            .onDisappear { MenuActions.shared.imageActions = nil }
    }

    private var workspace: some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 20) {
                WorkspaceHeader(mode: $mode)
                WorkspaceSummaryBar(
                    originalTitle: "Original image", originalValue: session.image.map { "\($0.width) × \($0.height) pixels" } ?? "No image",
                    maskedTitle: "Masked areas", maskedValue: "\(session.boxes.filter { $0.enabled }.count) areas",
                    trailingTitle: "OCR time") {
                        OCRTimingView(session: session)
                    }

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(session.original ? "Original image" : "Image for AI").font(.headline)
                        if session.hasQueue {
                            Button { session.previousImage(custom: custom, rules: rules, detectNames: detectNames) } label: {
                                Image(systemName: "chevron.left")
                            }.disabled(!session.canGoPrevious).help("Previous image")
                            Text("\(session.queueIndex + 1) / \(session.queue.count)")
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            Button { session.nextImage(custom: custom, rules: rules, detectNames: detectNames) } label: {
                                Image(systemName: "chevron.right")
                            }.disabled(!session.canGoNext).help("Next image")
                            Button("Export All…") { session.exportAll(custom: custom, rules: rules, detectNames: detectNames) }
                                .disabled(session.exporting || session.loading)
                            Button("Export PDF…") { session.exportPDF(custom: custom, rules: rules, detectNames: detectNames) }
                                .disabled(session.exporting || session.loading)
                            Button("Copy All") { session.copyAll(custom: custom, rules: rules, detectNames: detectNames) }
                                .disabled(session.exporting || session.loading)
                        }
                        Spacer()
                        Button {
                            session.original.toggle()
                        } label: {
                            Label(session.original ? "Back to masked" : "Show original",
                                  systemImage: session.original ? "eye.slash" : "eye")
                        }.buttonStyle(ActionButtonStyle(selected: session.original))
                            .help(session.original ? "Return to the masked image" : "Preview the original image")
                            .disabled(session.image == nil)
                        Button("Open", systemImage: "folder", action: openPanel)
                            .keyboardShortcut("o")
                        Button("Paste", systemImage: "doc.on.clipboard", action: pasteImage)
                            .keyboardShortcut("v")
                        if session.image != nil {
                            Button("Add Image", systemImage: "plus.rectangle.on.rectangle", action: addImageFromPanel)
                                .help("Add another screenshot to this project")
                        }
                        if showAIAssist {
                            AIAssistButton(
                                isDisabled: session.ocrText.isEmpty || session.busy,
                                readyHelp: "Scan OCR text with local Qwen2.5-0.5B for missed sensitive values",
                                action: onAIAssist
                            )
                        }
                    }.frame(height: 36)
                    if session.projectImages.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(Array(session.projectImages.enumerated()), id: \.element.id) { index, slot in
                                    let active = index == session.activeProjectImageIndex
                                    HStack(spacing: 4) {
                                        Button {
                                            session.selectProjectImage(at: index)
                                        } label: {
                                            Text(slot.name)
                                                .font(.caption.weight(active ? .semibold : .regular))
                                                .foregroundStyle(active ? Color.white : Color.primary)
                                        }
                                        .buttonStyle(.plain)
                                        Button {
                                            session.removeProjectImage(at: index)
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 9, weight: .bold))
                                                .foregroundStyle(active ? Color.white.opacity(0.85) : Color.secondary)
                                        }
                                        .buttonStyle(.plain)
                                        .help("Remove \(slot.name)")
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(active ? Theme.blue : Color.white, in: Capsule())
                                    .overlay(Capsule().stroke(active ? Theme.blue : Theme.border))
                                }
                            }
                        }
                    }
                    GeometryReader { proxy in
                        if let image = session.image { canvas(image, proxy.size) }
                        else {
                            ContentUnavailableView("Drop a screenshot here", systemImage: "photo.on.rectangle",
                                description: Text("Paste with ⌘V or open an image."))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }.clipped().padding(12).background(targeted ? Theme.blue.opacity(0.1) : .white, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border))
                }.frame(maxHeight: .infinity)
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label("Left drag to mask • Right drag or Space+drag to pan", systemImage: "rectangle.dashed")
                        Spacer()
                        Slider(value: $session.zoom, in: 1...5).frame(width: 110).accessibilityLabel("Zoom")
                        Button("Fit", systemImage: "arrow.down.right.and.arrow.up.left") { session.zoom = 1 }
                        Button("Undo", systemImage: "arrow.uturn.backward") { session.undo() }
                            .keyboardShortcut("z")
                            .disabled(!session.canUndo || session.busy)
                        Button("Redo", systemImage: "arrow.uturn.forward") { session.redo() }
                            .keyboardShortcut("z", modifiers: [.command, .shift])
                            .disabled(!session.canRedo || session.busy)
                    }
                    HStack {
                        Text("Mask style").font(.callout)
                        HStack(spacing: 4) {
                            ForEach(MaskStyle.allCases) { style in
                                Button {
                                    session.maskStyle = style
                                } label: {
                                    Text(style.rawValue)
                                        .font(.system(size: 13, weight: .semibold))
                                        .padding(.horizontal, 12).frame(height: 32)
                                        .foregroundStyle(session.maskStyle == style ? .white : Theme.blue)
                                        .background(session.maskStyle == style ? Theme.blue : .clear,
                                                    in: RoundedRectangle(cornerRadius: 8))
                                        .contentShape(RoundedRectangle(cornerRadius: 8))
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(session.maskStyle == style ? .isSelected : [])
                                .accessibilityLabel("Mask style: " + style.rawValue)
                            }
                        }
                        .padding(4).background(.white, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border.opacity(0.7)))
                    }
                    HStack(spacing: 10) {
                        Toggle("Detect names & orgs (on-device)", isOn: $detectNames).toggleStyle(ThemeToggleStyle())
                        Toggle("Auto Name", isOn: $smartNaming)
                            .toggleStyle(ThemeToggleStyle())
                            .help("Automatically name placeholders from surrounding config keys (e.g. DB_SERVER)")
                    }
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
                if let notice = session.notice {
                    HStack {
                        Label(notice.text, systemImage: notice.isError ? "exclamationmark.triangle" : "checkmark.circle")
                            .font(.callout).textSelection(.enabled)
                        Spacer()
                        Button { session.notice = nil } label: { Image(systemName: "xmark") }
                            .buttonStyle(.plain).accessibilityLabel("Dismiss notification")
                    }
                    .foregroundStyle(notice.isError ? Color.red : Color.green)
                    .padding(10)
                    .background((notice.isError ? Color.red : Color.green).opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
                }
                HStack {
                    Label("Review before sending. OCR may miss sensitive data.", systemImage: "eye")
                        .font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear image", systemImage: "trash", role: .destructive) { session.clear() }
                    Button("Export PNG") { session.export(copy: false) }
                        .disabled(!ready)
                    if !session.hasQueue {
                        Button("Export PDF…") { session.exportPDF(custom: custom, rules: rules, detectNames: detectNames) }
                            .disabled(!ready)
                    }
                    Button("Copy for AI", systemImage: "doc.on.doc") { session.export(copy: true) }
                        .buttonStyle(ActionButtonStyle(primary: true))
                        .keyboardShortcut("c", modifiers: [.command, .shift])
                        .disabled(!ready)
                }
            }.frame(maxWidth: .infinity)
            sidebar.frame(width: Theme.sidebarWidth).frame(maxHeight: .infinity)
        }.buttonStyle(ActionButtonStyle()).padding(24).frame(minWidth: 1220, minHeight: 780)
            .background(Theme.background).tint(Theme.blue)
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            guard !files.isEmpty else { return false }
            session.loadFiles(files, custom: custom, rules: rules, detectNames: detectNames)
            return true
        } isTargeted: { targeted = $0 }
        .focusable()
        .onKeyPress(.delete) { removeSelectedBox() }
        .onKeyPress(.deleteForward) { removeSelectedBox() }
        .onKeyPress(.escape) {
            guard selected != nil else { return .ignored }
            selected = nil
            return .handled
        }
        .sheet(isPresented: $showingAreasTable) {
            RedactionAreasTableView(session: session)
        }
    }

    private var ready: Bool { session.canExport }

    private func open(_ url: URL) {
        session.loadFile(url, custom: custom, rules: rules, detectNames: detectNames)
    }

    private func openPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .tiff, .heic, .pdf]
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            session.loadFiles(panel.urls, custom: custom, rules: rules, detectNames: detectNames)
        }
    }

    private func addImageFromPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .tiff, .heic]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        for url in panel.urls {
            if let data = try? Data(contentsOf: url) {
                let name = url.deletingPathExtension().lastPathComponent
                session.addProjectImageData(data, name: name, custom: custom, rules: rules, detectNames: detectNames)
            }
        }
    }

    private func pasteImage() {
        let pb = NSPasteboard.general
        session.load(pb.data(forType: .png) ?? pb.data(forType: .tiff), custom: custom, rules: rules, detectNames: detectNames)
    }

    private func removeSelectedBox() -> KeyPress.Result {
        guard let selected,
              session.boxes.contains(where: { $0.id == selected }) else {
            return .ignored
        }
        removeBoxes(ids: [selected])
        return .handled
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Label("Redaction areas", systemImage: "rectangle.stack").font(.headline)
                Spacer(minLength: 0)
                if !session.boxes.isEmpty {
                    MaskAllButton(allMasked: session.boxes.allSatisfy { $0.enabled }) {
                        session.setMask(enabled: !session.boxes.allSatisfy { $0.enabled })
                    }
                    .accessibilityLabel(session.boxes.allSatisfy { $0.enabled } ? "Unmask all areas" : "Mask all areas")
                }
                Button { showingAreasTable = true } label: {
                    Text("\(session.boxes.count)").font(.caption.bold()).foregroundStyle(Theme.blue)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Theme.blue.opacity(0.1), in: Capsule())
                }.buttonStyle(.plain).disabled(session.boxes.isEmpty)
                    .help("Open redaction areas as a table")
                    .accessibilityLabel("Open redaction areas as a table")
            }
            Text("Toggle masking per area. Preview and copied image follow your choices.")
                .font(.caption).foregroundStyle(.secondary)
            if !session.boxes.isEmpty {
                SearchField(prompt: "Filter areas…", text: $areaSearch)
            }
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
                let labels = RedactionBox.placeholderLabels(for: session.boxes)
                let colorIndices = RedactionBox.colorIndices(for: session.boxes)
                let groups = areaGroups(for: session.boxes, labels: labels, colorIndices: colorIndices).filter { group in
                    matchesSidebarSearch(areaSearch, in: group.placeholderLabel, group.label, group.originalText)
                }
                if groups.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 24)).foregroundStyle(.secondary)
                        Text("No matching areas").font(.subheadline.weight(.medium))
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                ScrollView {
                    LazyVStack(spacing: 20) {
                        ForEach(groups) { group in
                            areaGroupCard(group)
                        }
                    }.padding(20)
                }
                .padding(.horizontal, -20)
                }
            }
            HStack {
                if session.busy || session.matching || session.loading || session.exporting { ProgressView().controlSize(.small) }
                if session.loading {
                    Text("Loading image…").font(.caption).foregroundStyle(.secondary)
                } else if session.exporting {
                    Text("Preparing PNG…").font(.caption).foregroundStyle(.secondary)
                } else {
                    OCRTimingView(session: session).font(.caption).foregroundStyle(.secondary)
                        .help("Time from OCR request to recognition completion, including queue and setup. Excludes masking and preview rendering. Cached results retain the last measured OCR time.")
                }
                Spacer(minLength: 0)
                Button("Rescan", systemImage: "arrow.clockwise") { session.scan(custom, rules, detectNames: detectNames, forceOCR: true) }
                    .disabled(session.image == nil || session.busy || session.loading)
            }
            if let index = session.boxes.firstIndex(where: { $0.id == selected }) {
                Text("Selected area (%)").font(.headline)
                coordinate("X", index, \.origin.x, 0...max(0, 1-session.boxes[index].rect.width))
                coordinate("Y", index, \.origin.y, 0...max(0, 1-session.boxes[index].rect.height))
                coordinate("Width", index, \.size.width, 0.001...max(0.001, 1-session.boxes[index].rect.minX))
                coordinate("Height", index, \.size.height, 0.001...max(0.001, 1-session.boxes[index].rect.minY))
            }
            Text("Skipped numbers stay reserved in Unmask until Clear data or New Project.")
                .font(.caption2).foregroundStyle(.secondary)
        }.padding(20).frame(maxHeight: .infinity).background(Color.white.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.border.opacity(0.7)))
    }

    private struct AreaGroup: Identifiable {
        let id: String
        let label: String
        let placeholderLabel: String
        let originalText: String
        let colorIndex: Int
        var items: [(index: Int, box: RedactionBox)]
    }

    private func areaGroups(for boxes: [RedactionBox], labels: [String], colorIndices: [Int]) -> [AreaGroup] {
        var groups: [AreaGroup] = []
        var indexByKey: [String: Int] = [:]
        for (index, box) in boxes.enumerated() {
            let placeholder = labels[index]
            let key = box.originalText.isEmpty ? box.id.uuidString : placeholder
            if let existing = indexByKey[key] {
                groups[existing].items.append((index, box))
            } else {
                indexByKey[key] = groups.count
                groups.append(AreaGroup(
                    id: key,
                    label: box.label,
                    placeholderLabel: placeholder,
                    originalText: box.originalText,
                    colorIndex: colorIndices[index],
                    items: [(index, box)]
                ))
            }
        }
        return groups
    }

    private func removeBoxes(ids: Set<UUID>) {
        if let selected, ids.contains(selected) { self.selected = nil }
        session.boxes.removeAll { ids.contains($0.id) }
    }

    private func maskPill(_ title: String, active: Bool, color: Color, compact: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: active ? "eye.slash" : "eye")
                .font(.caption.weight(.semibold)).foregroundStyle(color)
                .padding(.horizontal, compact ? 8 : 9).padding(.vertical, compact ? 3 : 4)
                .background(color.opacity(0.1), in: Capsule())
                .contentShape(Capsule())
        }.buttonStyle(.plain)
    }

    private func selectButton(for id: UUID, color: Color, label: String, pad: CGFloat) -> some View {
        let isSelected = selected == id
        return Button { selected = id } label: {
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .font(.caption).foregroundStyle(color.opacity(isSelected ? 1 : 0.65))
                .padding(pad)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isSelected ? "Selected" : label)
        .accessibilityLabel(isSelected ? "Selected" : label)
    }

    private func deleteButton(font: Font, pad: CGFloat, label: String, action: @escaping () -> Void) -> some View {
        Button(role: .destructive, action: action) {
            Image(systemName: "trash")
                .font(font).foregroundStyle(.red.opacity(0.85))
                .padding(pad)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    private func areaSubCard(_ box: RedactionBox, subIndex: Int, color: Color) -> some View {
        let isSelected = selected == box.id
        return HStack(spacing: 8) {
            Text("Area \(subIndex + 1)")
                .font(.caption.weight(.medium))
                .foregroundStyle(color)
            Spacer()
            maskPill(box.enabled ? "Mask" : "Unmasked", active: box.enabled, color: color, compact: true) {
                guard let i = session.boxes.firstIndex(where: { $0.id == box.id }) else { return }
                session.boxes[i].enabled.toggle()
            }
            selectButton(for: box.id, color: color, label: "Select Area \(subIndex + 1)", pad: 3)
            deleteButton(font: .caption2, pad: 3, label: "Remove Area \(subIndex + 1)") {
                removeBoxes(ids: [box.id])
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(color.opacity(isSelected ? 0.12 : 0.04), in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(color.opacity(isSelected ? 0.55 : 0.18)))
        .contentShape(RoundedRectangle(cornerRadius: 7))
        .onTapGesture { selected = box.id }
    }

    private func areaGroupCard(_ group: AreaGroup) -> some View {
        let first = group.items[0]
        let color = MaskColors.color(at: group.colorIndex)
        let allEnabled = group.items.allSatisfy { $0.box.enabled }
        let anyEnabled = group.items.contains { $0.box.enabled }
        let isSingle = group.items.count == 1
        let groupIDs = Set(group.items.map { $0.box.id })
        let singleSelected = isSingle && selected == first.box.id
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(group.label.uppercased()).font(.system(size: 10, weight: .bold))
                    .foregroundStyle(color).padding(.horizontal, 8).padding(.vertical, 4)
                    .background(color.opacity(0.09), in: RoundedRectangle(cornerRadius: 5))
                Spacer()
                Text("\(group.items.count) \(isSingle ? "area" : "areas")")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                let title = allEnabled ? "Mask" : (anyEnabled ? "Partial" : "Unmasked")
                maskPill(title, active: anyEnabled, color: color) {
                    if isSingle {
                        guard let i = session.boxes.firstIndex(where: { $0.id == first.box.id }) else { return }
                        session.boxes[i].enabled.toggle()
                    } else {
                        let target = !allEnabled
                        session.beginCoalescedEdit()
                        for i in session.boxes.indices where groupIDs.contains(session.boxes[i].id) {
                            session.boxes[i].enabled = target
                        }
                        session.endCoalescedEdit()
                    }
                }
                Spacer()
                if isSingle {
                    selectButton(for: first.box.id, color: color, label: "Select area", pad: 4)
                }
                deleteButton(font: .caption, pad: 4, label: isSingle ? "Remove area" : "Remove all areas in group") {
                    removeBoxes(ids: groupIDs)
                }
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(group.originalText.isEmpty ? "Manual area" : "Original text")
                    .font(.caption).foregroundStyle(.secondary)
                Text(group.originalText.isEmpty ? "User-drawn redaction" : group.originalText)
                    .font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                    .lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
            }
            EditablePlaceholderBar(
                placeholder: group.placeholderLabel,
                originalValue: group.originalText,
                isMasked: anyEnabled,
                displayText: session.maskStyle == .placeholder ? group.placeholderLabel : session.maskStyle.rawValue,
                canEdit: anyEnabled && session.maskStyle == .placeholder && !group.originalText.isEmpty,
                isCustom: !group.originalText.isEmpty && customPlaceholders[group.originalText] != nil,
                color: color,
                isPlaceholderInUse: isPlaceholderInUse,
                onSave: { newName in
                    onRenamePlaceholder(group.originalText, group.placeholderLabel, newName)
                },
                onReset: {
                    onResetPlaceholder(group.originalText, group.placeholderLabel)
                }
            )
            if !isSingle {
                VStack(spacing: 6) {
                    ForEach(Array(group.items.enumerated()), id: \.element.box.id) { subIndex, item in
                        areaSubCard(item.box, subIndex: subIndex, color: color)
                    }
                }
            }
        }.padding(14).background(.white, in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).stroke(color.opacity(singleSelected ? 0.75 : (anyEnabled ? 0.35 : 0.15)), lineWidth: singleSelected ? 1.5 : 1))
            .shadow(color: .black.opacity(0.035), radius: 3, y: 2)
            .contentShape(RoundedRectangle(cornerRadius: 11))
            .onTapGesture {
                if isSingle {
                    selected = first.box.id
                } else if !groupIDs.contains(where: { $0 == selected }) {
                    selected = first.box.id
                }
            }
    }

    private func preview(_ image: CGImage) -> CGImage {
        session.original ? image : (session.renderedPreview ?? image)
    }

    // index is captured when this view is built; a slider drag held open across an Undo/Redo or a
    // box removal (which can change session.boxes' count mid-gesture) would otherwise still fire
    // its old get/set against a now out-of-range index and crash. Every access is bounds-checked.
    private func coordinate(_ title: String, _ index: Int, _ key: WritableKeyPath<CGRect, CGFloat>, _ limits: ClosedRange<CGFloat>) -> some View {
        HStack {
            Text(title).frame(width: 45, alignment: .leading)
            Slider(value: Binding(
                get: { session.boxes.indices.contains(index) ? session.boxes[index].rect[keyPath: key] : 0 },
                set: { newValue in
                    guard session.boxes.indices.contains(index) else { return }
                    session.boxes[index].rect[keyPath: key] = newValue
                }), in: limits,
                   onEditingChanged: { editing in
                       if editing { session.beginCoalescedEdit() } else { session.endCoalescedEdit() }
                   })
            Text("\(Int((session.boxes.indices.contains(index) ? session.boxes[index].rect[keyPath: key] : 0)*100))")
                .monospacedDigit().frame(width: 28)
        }
    }

    private func canvas(_ image: CGImage, _ viewport: CGSize) -> some View {
        let scale = min(viewport.width / CGFloat(image.width), viewport.height / CGFloat(image.height)) * session.zoom
        let w = CGFloat(image.width) * scale, h = CGFloat(image.height) * scale
        return ImagePanScrollView(contentSize: CGSize(width: max(w, viewport.width), height: max(h, viewport.height)),
            onZoom: { delta in session.zoom = min(5, max(1, session.zoom + delta)) }) {
            ZStack(alignment: .topLeading) {
                Image(decorative: preview(image), scale: 1).resizable().frame(width: w, height: h).background(.white)
                if !session.original {
                    let labels = RedactionBox.placeholderLabels(for: session.boxes)
                    let colorIndices = RedactionBox.colorIndices(for: session.boxes)
                    ForEach(session.boxes.filter { $0.enabled }) { box in
                        boxOverlay(box, w: w, h: h, labels: labels, colorIndices: colorIndices)
                    }
                    if let draft {
                        Rectangle().stroke(Theme.blue, lineWidth: 2).frame(width: draft.width, height: draft.height)
                            .offset(x: draft.minX, y: draft.minY)
                    }
                }
            }.frame(width: w, height: h, alignment: .topLeading).clipped().contentShape(Rectangle())
            .coordinateSpace(name: "maskCanvas")
            // Backstops endCoalescedEdit()/dragExclusion for a drag whose onEnded never runs (the
            // window loses key focus mid-drag, say): @GestureState resets these to nil whenever a
            // gesture ends OR is cancelled, so this always fires eventually, unlike onEnded alone.
            // A no-op when the normal onEnded already cleared both.
            .onChange(of: moveAnchor) { _, anchor in if anchor == nil { session.dragExclusion = nil; session.endCoalescedEdit() } }
            .onChange(of: resizeAnchor) { _, anchor in if anchor == nil { session.dragExclusion = nil; session.endCoalescedEdit() } }
            .onTapGesture { selected = nil }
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

    // Click a mask on the canvas to select it, then drag its body to move it or a corner handle to resize it.
    private func boxOverlay(_ box: RedactionBox, w: CGFloat, h: CGFloat, labels: [String], colorIndices: [Int]) -> some View {
        let isSelected = selected == box.id
        // Placeholder/solid are flat fills we can draw ourselves, so they always track box.rect
        // exactly instead of waiting on the debounced bitmap preview (which still renders, for
        // export and for blur/pixelate, but stays fully hidden under this opaque match).
        let drawsOwnFill = box.enabled && (session.maskStyle == .placeholder || session.maskStyle == .solid)
        let outline = Rectangle()
            .stroke(isSelected ? Theme.blue : Color.clear, lineWidth: 2)
            .contentShape(Rectangle())
            .onTapGesture { selected = box.id }
        return ZStack {
            if drawsOwnFill, let index = session.boxes.firstIndex(where: { $0.id == box.id }) {
                liveMaskFill(colorIndex: colorIndices[index], label: labels[index])
            }
            if isSelected {
                outline.highPriorityGesture(moveGesture(box, w: w, h: h))
                ForEach(ResizeCorner.allCases, id: \.self) { corner in
                    resizeHandle(box, corner: corner, w: w, h: h)
                }
            } else {
                outline
            }
        }
        .frame(width: w * box.rect.width, height: h * box.rect.height)
        .offset(x: w * box.rect.minX, y: h * box.rect.minY)
        .transaction { $0.animation = nil }
    }

    // Mirrors ImageRedaction.render's placeholder/solid look for this one box.
    private func liveMaskFill(colorIndex: Int, label: String) -> some View {
        ZStack {
            session.maskStyle == .placeholder ? MaskColors.color(at: colorIndex) : Color.black
            if session.maskStyle == .placeholder {
                Text(label)
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.3).padding(4)
            }
        }.allowsHitTesting(false)
    }

    // Drag a selected box's body: it follows the finger, clamped so it stays within the image.
    // Pinned to the canvas's own coordinate space (fixed for the whole drag), not the box's own
    // local space (which moves every tick as a direct result of this same gesture) — measuring
    // against a moving reference compounds small errors into a visible lag/jump under a fast drag.
    private func moveGesture(_ box: RedactionBox, w: CGFloat, h: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named("maskCanvas"))
            .updating($moveAnchor) { value, state, _ in
                if state == nil {
                    state = MoveAnchor(boxID: box.id, startOrigin: box.rect.origin, startLocation: value.startLocation)
                }
            }
            .onChanged { value in
                guard let anchor = moveAnchor, anchor.boxID == box.id, w > 0, h > 0,
                      let i = session.boxes.firstIndex(where: { $0.id == box.id }) else { return }
                if session.dragExclusion != box.id {
                    session.dragExclusion = box.id
                    session.beginCoalescedEdit()
                }
                let size = session.boxes[i].rect.size
                let dx = value.location.x - anchor.startLocation.x
                let dy = value.location.y - anchor.startLocation.y
                let x = min(1 - size.width, max(0, anchor.startOrigin.x + dx / w))
                let y = min(1 - size.height, max(0, anchor.startOrigin.y + dy / h))
                session.boxes[i].rect.origin = CGPoint(x: x, y: y)
            }
            .onEnded { _ in
                session.dragExclusion = nil
                session.endCoalescedEdit()
            }
    }

    private func resizeHandle(_ box: RedactionBox, corner: ResizeCorner, w: CGFloat, h: CGFloat) -> some View {
        let dotSize: CGFloat = 10
        let ringSize = dotSize + 4
        return Circle().fill(.white).frame(width: ringSize, height: ringSize)
            .overlay(Circle().fill(Theme.blue).frame(width: dotSize, height: dotSize))
            .overlay(Circle().stroke(Theme.blue.opacity(0.6)).frame(width: ringSize, height: ringSize))
            .contentShape(Circle().inset(by: -6))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: corner.alignment)
            .offset(x: corner.isLeading ? -dotSize / 2 : dotSize / 2,
                    y: corner.isTop ? -dotSize / 2 : dotSize / 2)
            .highPriorityGesture(resizeGesture(box, corner: corner, w: w, h: h))
    }

    // Drag a corner handle: the opposite corner stays put, this one follows the finger.
    // Pinned to the canvas's own coordinate space for the same reason as moveGesture above.
    private func resizeGesture(_ box: RedactionBox, corner: ResizeCorner, w: CGFloat, h: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("maskCanvas"))
            .updating($resizeAnchor) { value, state, _ in
                if state == nil {
                    state = ResizeAnchor(boxID: box.id,
                                          anchor: corner.anchorPoint(in: box.rect),
                                          movingStart: corner.movingPoint(in: box.rect),
                                          startLocation: value.startLocation)
                }
            }
            .onChanged { value in
                guard let anchor = resizeAnchor, anchor.boxID == box.id, w > 0, h > 0,
                      let i = session.boxes.firstIndex(where: { $0.id == box.id }) else { return }
                if session.dragExclusion != box.id {
                    session.dragExclusion = box.id
                    session.beginCoalescedEdit()
                }
                let dx = value.location.x - anchor.startLocation.x
                let dy = value.location.y - anchor.startLocation.y
                let movingX = min(1, max(0, anchor.movingStart.x + dx / w))
                let movingY = min(1, max(0, anchor.movingStart.y + dy / h))
                session.boxes[i].rect = CGRect(x: min(anchor.anchor.x, movingX), y: min(anchor.anchor.y, movingY),
                                                width: max(0.01, abs(anchor.anchor.x - movingX)),
                                                height: max(0.01, abs(anchor.anchor.y - movingY)))
            }
            .onEnded { _ in
                session.dragExclusion = nil
                session.endCoalescedEdit()
            }
    }
}


private enum ResizeCorner: CaseIterable {
    case topLeft, topRight, bottomLeft, bottomRight

    var isLeading: Bool { self == .topLeft || self == .bottomLeft }
    var isTop: Bool { self == .topLeft || self == .topRight }

    var alignment: Alignment {
        switch self {
        case .topLeft: return .topLeading
        case .topRight: return .topTrailing
        case .bottomLeft: return .bottomLeading
        case .bottomRight: return .bottomTrailing
        }
    }

    // The corner under the user's finger, in the box's own normalized (0...1) space.
    func movingPoint(in rect: CGRect) -> CGPoint {
        switch self {
        case .topLeft: return CGPoint(x: rect.minX, y: rect.minY)
        case .topRight: return CGPoint(x: rect.maxX, y: rect.minY)
        case .bottomLeft: return CGPoint(x: rect.minX, y: rect.maxY)
        case .bottomRight: return CGPoint(x: rect.maxX, y: rect.maxY)
        }
    }

    // The opposite corner, which stays put while this one is dragged.
    func anchorPoint(in rect: CGRect) -> CGPoint { opposite.movingPoint(in: rect) }

    private var opposite: ResizeCorner {
        switch self {
        case .topLeft: return .bottomRight
        case .topRight: return .bottomLeft
        case .bottomLeft: return .topRight
        case .bottomRight: return .topLeft
        }
    }
}

private struct ResizeAnchor: Equatable {
    let boxID: RedactionBox.ID
    let anchor: CGPoint
    let movingStart: CGPoint
    let startLocation: CGPoint
}

private struct MoveAnchor: Equatable {
    let boxID: RedactionBox.ID
    let startOrigin: CGPoint
    let startLocation: CGPoint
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
                Text("\(seconds, specifier: "%.2f") s\(session.reusedOCR ? " · Cached" : "")")
            } else {
                Text("—")
            }
        }.monospacedDigit()
    }
}
