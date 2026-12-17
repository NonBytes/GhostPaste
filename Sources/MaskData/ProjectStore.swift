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
    var customPlaceholders: [String: String] = [:]
    var imagePNGData: Data?
    var imageBoxes: [SavedRedactionBox] = []
    var maskStyleRaw = MaskStyle.placeholder.rawValue

    init(
        version: Int = 1,
        id: UUID = UUID(),
        name: String,
        updatedAt: Date = Date(),
        textSource: String = "",
        excludedIDs: [String] = [],
        customWords: String = "",
        regexRules: [RegexRule] = [],
        unmaskMappings: [UnmaskMapping] = [],
        customPlaceholders: [String: String] = [:],
        imagePNGData: Data? = nil,
        imageBoxes: [SavedRedactionBox] = [],
        maskStyleRaw: String = MaskStyle.placeholder.rawValue
    ) {
        self.version = version
        self.id = id
        self.name = name
        self.updatedAt = updatedAt
        self.textSource = textSource
        self.excludedIDs = excludedIDs
        self.customWords = customWords
        self.regexRules = regexRules
        self.unmaskMappings = unmaskMappings
        self.customPlaceholders = customPlaceholders
        self.imagePNGData = imagePNGData
        self.imageBoxes = imageBoxes
        self.maskStyleRaw = maskStyleRaw
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decode(String.self, forKey: .name)
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
        textSource = try c.decodeIfPresent(String.self, forKey: .textSource) ?? ""
        excludedIDs = try c.decodeIfPresent([String].self, forKey: .excludedIDs) ?? []
        customWords = try c.decodeIfPresent(String.self, forKey: .customWords) ?? ""
        regexRules = try c.decodeIfPresent([RegexRule].self, forKey: .regexRules) ?? []
        unmaskMappings = try c.decodeIfPresent([UnmaskMapping].self, forKey: .unmaskMappings) ?? []
        customPlaceholders = try c.decodeIfPresent([String: String].self, forKey: .customPlaceholders) ?? [:]
        imagePNGData = try c.decodeIfPresent(Data.self, forKey: .imagePNGData)
        imageBoxes = try c.decodeIfPresent([SavedRedactionBox].self, forKey: .imageBoxes) ?? []
        maskStyleRaw = try c.decodeIfPresent(String.self, forKey: .maskStyleRaw) ?? MaskStyle.placeholder.rawValue
    }
}

struct RecentProject: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    var name: String
    var path: String
    var updatedAt: Date

    var url: URL { URL(fileURLWithPath: path) }
}

enum ProjectStore {
    private static let compressedMagic = Data("GPZ1".utf8)
    private static let recentsKey = "recentGhostPasteProjects"

    static func save(_ project: GhostPasteProject, to url: URL) throws {
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try exportData(project)
        try data.write(to: url, options: .atomic)
    }

    static func load(from url: URL) throws -> GhostPasteProject {
        let data = try Data(contentsOf: url)
        return try importProject(from: data)
    }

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

    static func loadRecents(defaults: UserDefaults = .standard) -> [RecentProject] {
        guard let data = defaults.data(forKey: recentsKey),
              let items = try? JSONDecoder().decode([RecentProject].self, from: data) else {
            return []
        }
        return items
            .filter { FileManager.default.fileExists(atPath: $0.path) }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    static func recordRecent(_ project: GhostPasteProject, url: URL, defaults: UserDefaults = .standard) -> [RecentProject] {
        var items = loadRecents(defaults: defaults).filter { $0.path != url.path && $0.id != project.id }
        items.insert(RecentProject(id: project.id, name: project.name, path: url.path, updatedAt: project.updatedAt), at: 0)
        if items.count > 12 { items = Array(items.prefix(12)) }
        if let data = try? JSONEncoder().encode(items) {
            defaults.set(data, forKey: recentsKey)
        }
        return items
    }

    static func removeRecent(url: URL, defaults: UserDefaults = .standard) -> [RecentProject] {
        let items = loadRecents(defaults: defaults).filter { $0.path != url.path }
        if let data = try? JSONEncoder().encode(items) {
            defaults.set(data, forKey: recentsKey)
        }
        return items
    }

    static func pngData(from image: CGImage) -> Data? {
        NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }
}

@MainActor @Observable final class ProjectCoordinator {
    var activeProjectID: UUID?
    var activeProjectURL: URL?
    var activeProjectName = "Untitled Project"
    var recentProjects: [RecentProject] = []
    var projectMappings: [UnmaskMapping] = []
    var isDirty = false

    @ObservationIgnored var onNewProject: () -> Void = {}
    @ObservationIgnored var onSaveProject: () -> Void = {}
    @ObservationIgnored var onSaveProjectAs: () -> Void = {}
    @ObservationIgnored var onOpenProject: () -> Void = {}
    @ObservationIgnored var onOpenRecentProject: (RecentProject) -> Void = { _ in }
    @ObservationIgnored var onRenameProject: () -> Void = {}
    @ObservationIgnored var onDeleteProject: () -> Void = {}
    @ObservationIgnored var onAddClipboardToProject: () -> Void = {}

    init() {
        refreshList()
    }

    func refreshList() {
        recentProjects = ProjectStore.loadRecents()
    }
}
