import Foundation
import Observation

struct LocalAISuggestion: Codable, Equatable, Sendable {
    let value: String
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
        let prompt = """
        <|im_start|>system
        You find missed sensitive values (passwords, PINs, API keys, customer/person names, internal IDs) in text that are NOT already masked like [SECRET_1]. Reply ONLY with a JSON array of {"value":"exact text","label":"SHORT_UPPER_TAG"}. Reply [] if none.<|im_end|>
        <|im_start|>user
        \(clipped)<|im_end|>
        <|im_start|>assistant
        """
        let modelPath = modelFileURL.path
        let raw = await Task.detached(priority: .userInitiated) {
            Self.runLlamaCLI(executable: cli, modelPath: modelPath, prompt: prompt)
        }.value
        guard let raw else { return [] }
        return Self.parseSuggestions(from: raw, sourceText: originalSource)
    }

    nonisolated private static func runLlamaCLI(executable: String, modelPath: String, prompt: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = [
            "-m", modelPath,
            "-n", "192",
            "--temp", "0",
            "--no-display-prompt",
            "-st",
            "-p", prompt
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
        guard let start = rawOutput.firstIndex(of: "["),
              let end = rawOutput.lastIndex(of: "]"),
              start <= end else {
            return []
        }
        let jsonSlice = String(rawOutput[start...end])
        guard let data = jsonSlice.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([LocalAISuggestion].self, from: data) else {
            return []
        }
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
