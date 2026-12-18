import AppKit
import CommonCrypto
import CoreGraphics
import CryptoKit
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

struct SavedProjectImage: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var pngData: Data
    var boxes: [SavedRedactionBox] = []
    var maskStyleRaw: String = MaskStyle.placeholder.rawValue
}

enum ProjectStoreError: LocalizedError, Equatable {
    case passwordRequired
    case invalidPassword
    case corruptedFile

    var errorDescription: String? {
        switch self {
        case .passwordRequired: "This project is encrypted. Enter its password to open it."
        case .invalidPassword: "Incorrect password or corrupted encrypted project."
        case .corruptedFile: "Could not read project file."
        }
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
    var images: [SavedProjectImage] = []
    var selectedImageIndex: Int = 0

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
        maskStyleRaw: String = MaskStyle.placeholder.rawValue,
        images: [SavedProjectImage] = [],
        selectedImageIndex: Int = 0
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
        self.images = images
        self.selectedImageIndex = selectedImageIndex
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
        images = try c.decodeIfPresent([SavedProjectImage].self, forKey: .images) ?? []
        selectedImageIndex = try c.decodeIfPresent(Int.self, forKey: .selectedImageIndex) ?? 0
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
    private static let encryptedMagic = Data("GPZ2".utf8)
    private static let saltLength = 16
    private static let pbkdf2Rounds: UInt32 = 100_000
    private static let recentsKey = "recentGhostPasteProjects"

    static func save(_ project: GhostPasteProject, to url: URL, password: String? = nil) throws {
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try exportData(project, password: password)
        try data.write(to: url, options: .atomic)
    }

    static func isEncryptedFile(at url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let header = (try? handle.read(upToCount: encryptedMagic.count)) ?? Data()
        return header == encryptedMagic
    }

    static func isEncrypted(_ data: Data) -> Bool {
        data.starts(with: encryptedMagic)
    }

    static func load(from url: URL, password: String? = nil) throws -> GhostPasteProject {
        let data = try Data(contentsOf: url)
        return try importProject(from: data, password: password)
    }

    static func exportData(_ project: GhostPasteProject, password: String? = nil) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let jsonData = try encoder.encode(project)
        let compressed = try (jsonData as NSData).compressed(using: .lzfse) as Data
        let payload = compressedMagic + compressed
        guard let password, !password.isEmpty else {
            return payload
        }
        var saltBytes = [UInt8](repeating: 0, count: saltLength)
        let status = SecRandomCopyBytes(kSecRandomDefault, saltLength, &saltBytes)
        guard status == errSecSuccess else { throw ProjectStoreError.corruptedFile }
        let salt = Data(saltBytes)
        let key = try deriveKey(password: password, salt: salt)
        let sealed = try AES.GCM.seal(payload, using: key)
        guard let combined = sealed.combined else { throw ProjectStoreError.corruptedFile }
        return encryptedMagic + salt + combined
    }

    static func importProject(from data: Data, password: String? = nil) throws -> GhostPasteProject {
        let innerData: Data
        if data.starts(with: encryptedMagic) {
            guard let password, !password.isEmpty else {
                throw ProjectStoreError.passwordRequired
            }
            let minLength = encryptedMagic.count + saltLength + 28
            guard data.count >= minLength else {
                throw ProjectStoreError.corruptedFile
            }
            let saltStart = encryptedMagic.count
            let saltEnd = saltStart + saltLength
            let salt = data.subdata(in: saltStart..<saltEnd)
            let sealedData = data.subdata(in: saltEnd..<data.count)
            let key = try deriveKey(password: password, salt: salt)
            do {
                let box = try AES.GCM.SealedBox(combined: sealedData)
                innerData = try AES.GCM.open(box, using: key)
            } catch {
                throw ProjectStoreError.invalidPassword
            }
        } else {
            innerData = data
        }

        let jsonData: Data
        if innerData.starts(with: compressedMagic) {
            let payload = innerData.dropFirst(compressedMagic.count)
            jsonData = try (payload as NSData).decompressed(using: .lzfse) as Data
        } else {
            jsonData = innerData
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(GhostPasteProject.self, from: jsonData)
    }

    private static func deriveKey(password: String, salt: Data) throws -> SymmetricKey {
        let passwordData = Data(password.utf8)
        var derived = [UInt8](repeating: 0, count: kCCKeySizeAES256)
        let status = passwordData.withUnsafeBytes { passwordBytes in
            salt.withUnsafeBytes { saltBytes in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    passwordBytes.bindMemory(to: Int8.self).baseAddress,
                    passwordData.count,
                    saltBytes.bindMemory(to: UInt8.self).baseAddress,
                    salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    pbkdf2Rounds,
                    &derived,
                    kCCKeySizeAES256
                )
            }
        }
        guard status == kCCSuccess else { throw ProjectStoreError.corruptedFile }
        return SymmetricKey(data: derived)
    }

    static func loadRecents(defaults: UserDefaults = .standard) -> [RecentProject] {
        guard let data = defaults.data(forKey: recentsKey) else { return [] }
        let decoded = (try? JSONDecoder().decode([RecentProject].self, from: data)) ?? []
        return decoded
            .filter { FileManager.default.fileExists(atPath: $0.path) }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    static func recordRecent(_ project: GhostPasteProject, url: URL, defaults: UserDefaults = .standard) -> [RecentProject] {
        var items = loadRecents(defaults: defaults).filter { $0.id != project.id && $0.path != url.path }
        items.insert(RecentProject(id: project.id, name: project.name, path: url.path, updatedAt: Date()), at: 0)
        if items.count > 10 { items = Array(items.prefix(10)) }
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
    var activeProjectIsEncrypted = false
    var recentProjects: [RecentProject] = []
    var projectMappings: [UnmaskMapping] = []
    var isDirty = false
    @ObservationIgnored var activeProjectPassword: String?

    @ObservationIgnored var onNewProject: () -> Void = {}
    @ObservationIgnored var onSaveProject: () -> Void = {}
    @ObservationIgnored var onSaveProjectAs: () -> Void = {}
    @ObservationIgnored var onOpenProject: () -> Void = {}
    @ObservationIgnored var onOpenRecentProject: (RecentProject) -> Void = { _ in }
    @ObservationIgnored var onRenameProject: () -> Void = {}
    @ObservationIgnored var onDeleteProject: () -> Void = {}
    @ObservationIgnored var onSetProjectPassword: () -> Void = {}
    @ObservationIgnored var onAddClipboardToProject: () -> Void = {}

    init() {
        refreshList()
    }

    func refreshList() {
        recentProjects = ProjectStore.loadRecents()
    }
}
