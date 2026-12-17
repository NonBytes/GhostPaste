import Foundation
import Observation

struct LocalAISuggestion: Codable, Equatable, Sendable {
    let value: String
    let label: String
}

struct LocalAIRenameSuggestion: Codable, Equatable, Sendable {
    let placeholder: String
    let label: String
}

@MainActor @Observable final class LocalAIManager {
    static let shared = LocalAIManager()

    static let modelFileName = "qwen2.5-0.5b-instruct-q4_k_m.gguf"
    static let modelDownloadURL = URL(string: "https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/main/qwen2.5-0.5b-instruct-q4_k_m.gguf")!

    var isDownloading = false
    var downloadProgress: Double = 0
    var statusMessage: String?
    var isScanning = false
    private(set) var isModelDownloaded = false
    private(set) var runtimePath: String?

    @ObservationIgnored private var downloadTask: URLSessionDownloadTask?
    @ObservationIgnored private var downloadDelegate: DownloadDelegate?

    var isRuntimeAvailable: Bool { runtimePath != nil }
    var isReady: Bool { isModelDownloaded && isRuntimeAvailable }

    var modelsDirectoryURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("GhostPaste/Models", isDirectory: true)
    }

    var modelFileURL: URL {
        modelsDirectoryURL.appendingPathComponent(Self.modelFileName)
    }

    init() {
        refreshStatus()
    }

    func refreshStatus() {
        isModelDownloaded = FileManager.default.fileExists(atPath: modelFileURL.path)
        runtimePath = Self.findLlamaCLI()
    }

    static func findLlamaCLI() -> String? {
        var candidates: [String] = []
        if let resourceURL = Bundle.main.resourceURL {
            candidates.append(resourceURL.appendingPathComponent("llama-cli").path)
        }
        candidates.append(contentsOf: [
            "/opt/homebrew/bin/llama-cli",
            "/usr/local/bin/llama-cli",
            "/usr/bin/llama-cli"
        ])
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    func downloadModel() {
        guard !isDownloading else { return }
        statusMessage = nil
        downloadProgress = 0
        isDownloading = true

        let targetURL = modelFileURL
        let dirURL = modelsDirectoryURL
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)

        let delegate = DownloadDelegate(
            onProgress: { [weak self] progress in
                Task { @MainActor in
                    self?.downloadProgress = progress
                }
            },
            onFinish: { [weak self] tempURL, error in
                Task { @MainActor in
                    guard let self else { return }
                    self.isDownloading = false
                    self.downloadTask = nil
                    self.downloadDelegate = nil
                    if let error {
                        if (error as NSError).code != NSURLErrorCancelled {
                            self.statusMessage = "Download failed: \(error.localizedDescription)"
                        }
                        return
                    }
                    guard let tempURL else {
                        self.statusMessage = "Download failed."
                        return
                    }
                    do {
                        if FileManager.default.fileExists(atPath: targetURL.path) {
                            try FileManager.default.removeItem(at: targetURL)
                        }
                        try FileManager.default.moveItem(at: tempURL, to: targetURL)
                        self.refreshStatus()
                        self.statusMessage = nil
                    } catch {
                        self.statusMessage = "Could not save model: \(error.localizedDescription)"
                    }
                }
            }
        )
        downloadDelegate = delegate
        let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
        let task = session.downloadTask(with: Self.modelDownloadURL)
        downloadTask = task
        task.resume()
    }

    func cancelDownload() {
        downloadTask?.cancel()
        downloadTask = nil
        downloadDelegate = nil
        isDownloading = false
        downloadProgress = 0
    }

    func deleteModel() {
        cancelDownload()
        try? FileManager.default.removeItem(at: modelFileURL)
        refreshStatus()
        statusMessage = nil
    }

    func suggestSensitiveValues(in maskedText: String, originalSource: String) async -> [LocalAISuggestion] {
        refreshStatus()
        guard isReady,
              let cli = runtimePath,
              !maskedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return []
        }
        isScanning = true
        defer { isScanning = false }

        let clipped = String(maskedText.prefix(2500))
        let systemPrompt = """
        Extract missed sensitive values (customer/person names, PINs, passwords, internal hosts/IDs) not already masked as [TAG_1]. Output ONLY a JSON array like [{"value":"Somchai","label":"CUSTOMER_NAME"},{"value":"4499","label":"DOOR_PIN"}], or [] if none.
        """
        let modelPath = modelFileURL.path
        let raw = await Task.detached(priority: .userInitiated) {
            Self.runLlamaCLI(executable: cli, modelPath: modelPath, systemPrompt: systemPrompt, userPrompt: clipped)
        }.value
        guard let raw else { return [] }
        return Self.parseSuggestions(from: raw, sourceText: originalSource)
    }

    func suggestPlaceholderRenames(for placeholders: [String], in maskedText: String) async -> [String: String] {
        refreshStatus()
        guard isReady,
              let cli = runtimePath,
              !placeholders.isEmpty,
              !maskedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return [:]
        }
        isScanning = true
        defer { isScanning = false }

        let clipped = String(maskedText.prefix(2500))
        let list = placeholders.prefix(15).joined(separator: ", ")
        let systemPrompt = """
        Suggest a short UPPER_SNAKE_CASE label ONLY for placeholders whose meaning is clearly obvious from the surrounding text (e.g. CUSTOMER_NAME, DOOR_PIN, DB_HOST). If not clearly obvious, omit it. Output ONLY a JSON array like [{"placeholder":"[CUSTOM_1]","label":"CUSTOMER_NAME"}], or [] if none.
        """
        let userPrompt = "Placeholders: \(list)\nText:\n\(clipped)"
        let modelPath = modelFileURL.path
        let raw = await Task.detached(priority: .userInitiated) {
            Self.runLlamaCLI(executable: cli, modelPath: modelPath, systemPrompt: systemPrompt, userPrompt: userPrompt)
        }.value
        guard let raw else { return [:] }
        return Self.parseRenameSuggestions(from: raw, allowedPlaceholders: Set(placeholders))
    }

    nonisolated private static func runLlamaCLI(executable: String, modelPath: String, systemPrompt: String, userPrompt: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = [
            "-m", modelPath,
            "-n", "192",
            "--temp", "0",
            "--no-display-prompt",
            "-st",
            "-sys", systemPrompt,
            "-p", userPrompt
        ]
        let outPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return nil
        }

        let deadline = Date().addingTimeInterval(20)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if process.isRunning {
            process.terminate()
            return nil
        }
        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8)
    }

    nonisolated static func parseSuggestions(from rawOutput: String, sourceText: String) -> [LocalAISuggestion] {
        var cleaned = rawOutput
        if let footer = cleaned.range(of: "[ Prompt:") {
            cleaned = String(cleaned[..<footer.lowerBound])
        }
        if let assistantTag = cleaned.range(of: "<|im_start|>assistant", options: .backwards) {
            cleaned = String(cleaned[assistantTag.upperBound...])
        }

        let decoded = decodeSuggestionsJSON(from: cleaned)
        guard !decoded.isEmpty else { return [] }
        var seen: Set<String> = []
        return decoded.compactMap { item in
            let value = item.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard value.count >= 2,
                  !(value.hasPrefix("[") && value.hasSuffix("]")),
                  sourceText.contains(value),
                  seen.insert(value).inserted else {
                return nil
            }
            let rawLabel = item.label
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .uppercased()
                .replacingOccurrences(of: " ", with: "_")
            let cleanedLabel = String(rawLabel.filter { ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == "_" }.prefix(24))
            let finalLabel = cleanedLabel.isEmpty ? "AI_MASK" : cleanedLabel
            return LocalAISuggestion(value: value, label: finalLabel)
        }
    }

    nonisolated private static func decodeSuggestionsJSON(from text: String) -> [LocalAISuggestion] {
        let decoder = JSONDecoder()
        if let fence = text.range(of: "```json", options: [.backwards, .caseInsensitive]) {
            let afterFence = String(text[fence.upperBound...])
            let body = afterFence.components(separatedBy: "```").first ?? afterFence
            if let found = decodeFirstArrayOrObject(in: body, using: decoder) {
                return found
            }
        }
        return decodeFirstArrayOrObject(in: text, using: decoder) ?? []
    }

    nonisolated private static func decodeFirstArrayOrObject(in text: String, using decoder: JSONDecoder) -> [LocalAISuggestion]? {
        if let end = text.lastIndex(of: "]") {
            var idx = text.startIndex
            while idx <= end {
                if text[idx] == "[",
                   let data = String(text[idx...end]).data(using: .utf8),
                   let array = try? decoder.decode([LocalAISuggestion].self, from: data) {
                    return array
                }
                idx = text.index(after: idx)
            }
        }
        if let end = text.lastIndex(of: "}") {
            var idx = text.startIndex
            while idx <= end {
                if text[idx] == "{",
                   let data = String(text[idx...end]).data(using: .utf8),
                   let single = try? decoder.decode(LocalAISuggestion.self, from: data) {
                    return [single]
                }
                idx = text.index(after: idx)
            }
        }
        return nil
    }

    nonisolated static func parseRenameSuggestions(from rawOutput: String, allowedPlaceholders: Set<String>) -> [String: String] {
        var cleaned = rawOutput
        if let footer = cleaned.range(of: "[ Prompt:") {
            cleaned = String(cleaned[..<footer.lowerBound])
        }
        if let assistantTag = cleaned.range(of: "<|im_start|>assistant", options: .backwards) {
            cleaned = String(cleaned[assistantTag.upperBound...])
        }
        let ignoredLabels: Set<String> = [
            "KEEP", "NONE", "UNKNOWN", "SAME", "UNCHANGED", "CUSTOM", "SECRET", "NUMBER", "AI_MASK", "SHORT_UPPER_TAG"
        ]
        let decoder = JSONDecoder()
        var decoded: [LocalAIRenameSuggestion] = []
        if let fence = cleaned.range(of: "```json", options: [.backwards, .caseInsensitive]) {
            let afterFence = String(cleaned[fence.upperBound...])
            let body = afterFence.components(separatedBy: "```").first ?? afterFence
            if let arr = decodeRenameArrayOrObject(in: body, using: decoder) {
                decoded = arr
            }
        }
        if decoded.isEmpty, let arr = decodeRenameArrayOrObject(in: cleaned, using: decoder) {
            decoded = arr
        }
        var result: [String: String] = [:]
        for item in decoded {
            let placeholder = item.placeholder.trimmingCharacters(in: .whitespacesAndNewlines)
            guard allowedPlaceholders.contains(placeholder), result[placeholder] == nil else { continue }
            let rawLabel = item.label
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .uppercased()
                .replacingOccurrences(of: " ", with: "_")
            let cleanedLabel = String(rawLabel.filter { ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == "_" }.prefix(24))
            guard cleanedLabel.count >= 3, !ignoredLabels.contains(cleanedLabel) else { continue }
            result[placeholder] = cleanedLabel
        }
        return result
    }

    nonisolated private static func decodeRenameArrayOrObject(in text: String, using decoder: JSONDecoder) -> [LocalAIRenameSuggestion]? {
        if let end = text.lastIndex(of: "]") {
            var idx = text.startIndex
            while idx <= end {
                if text[idx] == "[",
                   let data = String(text[idx...end]).data(using: .utf8),
                   let array = try? decoder.decode([LocalAIRenameSuggestion].self, from: data) {
                    return array
                }
                idx = text.index(after: idx)
            }
        }
        if let end = text.lastIndex(of: "}") {
            var idx = text.startIndex
            while idx <= end {
                if text[idx] == "{",
                   let data = String(text[idx...end]).data(using: .utf8),
                   let single = try? decoder.decode(LocalAIRenameSuggestion.self, from: data) {
                    return [single]
                }
                idx = text.index(after: idx)
            }
        }
        return nil
    }
}

private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let onProgress: @Sendable (Double) -> Void
    private let onFinish: @Sendable (URL?, Error?) -> Void

    init(onProgress: @escaping @Sendable (Double) -> Void, onFinish: @escaping @Sendable (URL?, Error?) -> Void) {
        self.onProgress = onProgress
        self.onFinish = onFinish
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        onProgress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // Copy out before URLSession removes the temp file on return.
        let copyURL = FileManager.default.temporaryDirectory.appendingPathComponent("qwen-\(UUID().uuidString).gguf")
        do {
            try FileManager.default.copyItem(at: location, to: copyURL)
            onFinish(copyURL, nil)
        } catch {
            onFinish(nil, error)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            onFinish(nil, error)
        }
    }
}
