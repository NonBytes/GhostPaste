import AppKit
import CoreGraphics
import Foundation

struct SavedRedactionBox: Codable, Equatable, Sendable {
    let label: String
    let rect: CGRect
    let enabled: Bool
    let originalText: String
    let resolvedLabel: String?

    init(box: RedactionBox) {
        self.label = box.label
        self.rect = box.rect
        self.enabled = box.enabled
        self.originalText = box.originalText
        self.resolvedLabel = box.resolvedLabel
    }

    var redactionBox: RedactionBox {
        RedactionBox(
            label: label,
            rect: rect,
            enabled: enabled,
            originalText: originalText,
            resolvedLabel: resolvedLabel
        )
    }
}

struct GhostPasteProject: Codable, Identifiable, Equatable, Sendable {
    var version = 1
    var id = UUID()
    var name: String
    var updatedAt = Date()
    var textSource = ""
    var excludedIDs: [String] = []
    var customWords = ""
    var regexRules: [RegexRule] = []
    var unmaskMappings: [UnmaskMapping] = []
    var imagePNGData: Data?
    var imageBoxes: [SavedRedactionBox] = []
    var maskStyleRaw = MaskStyle.placeholder.rawValue
}

struct ProjectSummary: Identifiable, Equatable, Sendable {
    let id: UUID
    let name: String
    let updatedAt: Date
    let mappingCount: Int
    let hasImage: Bool
}

enum ProjectStore {
    static var defaultDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("RedactLens/Projects", isDirectory: true)
    }

    static func save(_ project: GhostPasteProject, in directory: URL? = nil) throws {
        let dir = directory ?? defaultDirectory
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try exportData(project)
        let file = dir.appendingPathComponent("\(project.id.uuidString).ghostpaste")
        try data.write(to: file, options: .atomic)
    }

    static func load(id: UUID, in directory: URL? = nil) throws -> GhostPasteProject {
        let dir = directory ?? defaultDirectory
        let file = dir.appendingPathComponent("\(id.uuidString).ghostpaste")
        let data = try Data(contentsOf: file)
        return try importProject(from: data)
    }

    static func list(in directory: URL? = nil) -> [ProjectSummary] {
        let dir = directory ?? defaultDirectory
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else {
            return []
        }
        return files
            .filter { $0.pathExtension == "ghostpaste" }
            .compactMap { url -> ProjectSummary? in
                guard let data = try? Data(contentsOf: url),
                      let project = try? importProject(from: data) else {
                    return nil
                }
                return ProjectSummary(
                    id: project.id,
                    name: project.name,
                    updatedAt: project.updatedAt,
                    mappingCount: project.unmaskMappings.count,
                    hasImage: project.imagePNGData != nil
                )
            }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    static func delete(id: UUID, in directory: URL? = nil) {
        let dir = directory ?? defaultDirectory
        let file = dir.appendingPathComponent("\(id.uuidString).ghostpaste")
        try? FileManager.default.removeItem(at: file)
    }

    private static let compressedMagic = Data("GPZ1".utf8)

    static func exportData(_ project: GhostPasteProject) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let jsonData = try encoder.encode(project)
        let compressed = try (jsonData as NSData).compressed(using: .lzfse) as Data
        return compressedMagic + compressed
    }

    static func importProject(from data: Data) throws -> GhostPasteProject {
        let jsonData: Data
        if data.starts(with: compressedMagic) {
            let payload = data.dropFirst(compressedMagic.count)
            jsonData = try (payload as NSData).decompressed(using: .lzfse) as Data
        } else {
            jsonData = data
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(GhostPasteProject.self, from: jsonData)
    }

    static func pngData(from image: CGImage) -> Data? {
        NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }
}

@MainActor @Observable final class ProjectCoordinator {
    var activeProjectID: UUID?
    var activeProjectName = "Untitled Project"
    var savedProjects: [ProjectSummary] = []
    var isDirty = false

    @ObservationIgnored var onNewProject: () -> Void = {}
    @ObservationIgnored var onSaveProject: () -> Void = {}
    @ObservationIgnored var onSaveProjectAs: () -> Void = {}
    @ObservationIgnored var onOpenSavedProject: (UUID) -> Void = { _ in }
    @ObservationIgnored var onOpenProjectFile: () -> Void = {}
    @ObservationIgnored var onExportProjectFile: () -> Void = {}
    @ObservationIgnored var onRenameProject: () -> Void = {}
    @ObservationIgnored var onDeleteProject: (UUID) -> Void = { _ in }

    init() {
        refreshList()
    }

    func refreshList() {
        savedProjects = ProjectStore.list()
    }
}
