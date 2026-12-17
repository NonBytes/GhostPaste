import Foundation

struct RulesProfile: Codable, Equatable, Sendable {
    var version: Int = 1
    var customWords: [String]
    var regexRules: [RegexRule]
}

/// Persists custom words and regex rules in Application Support only when the user opts in.
enum RulesStore {
    static let defaultDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("RedactLens", isDirectory: true)
    }()

    static func load(from directory: URL = defaultDirectory) -> (custom: String, rules: [RegexRule]) {
        let wordsURL = directory.appendingPathComponent("custom_words.txt")
        let rulesURL = directory.appendingPathComponent("regex_rules.json")
        let custom = (try? String(contentsOf: wordsURL, encoding: .utf8)) ?? ""
        let rules: [RegexRule]
        if let data = try? Data(contentsOf: rulesURL),
           let decoded = try? JSONDecoder().decode([RegexRule].self, from: data) {
            rules = decoded
        } else {
            rules = []
        }
        return (custom, rules)
    }

    static func save(custom: String, rules: [RegexRule], to directory: URL = defaultDirectory) {
        let fm = FileManager.default
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let wordsURL = directory.appendingPathComponent("custom_words.txt")
        let rulesURL = directory.appendingPathComponent("regex_rules.json")
        try? Data(custom.utf8).write(to: wordsURL, options: .atomic)
        if let data = try? JSONEncoder().encode(rules) {
            try? data.write(to: rulesURL, options: .atomic)
        }
    }

    static func clear(in directory: URL = defaultDirectory) {
        let fm = FileManager.default
        try? fm.removeItem(at: directory.appendingPathComponent("custom_words.txt"))
        try? fm.removeItem(at: directory.appendingPathComponent("regex_rules.json"))
    }

    static func exportProfileData(custom: String, rules: [RegexRule]) throws -> Data {
        let words = CustomWords.values(in: custom)
        let profile = RulesProfile(customWords: words, regexRules: rules)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(profile)
    }

    static func importProfile(from data: Data) throws -> RulesProfile {
        try JSONDecoder().decode(RulesProfile.self, from: data)
    }

    static func mergeRegexRules(existing: [RegexRule], imported: [RegexRule]) -> [RegexRule] {
        var result = existing
        var seen = Set(existing.map { "\($0.name)\u{0}\($0.pattern)" })
        for rule in imported {
            let key = "\(rule.name)\u{0}\(rule.pattern)"
            if seen.insert(key).inserted {
                result.append(RegexRule(name: rule.name, pattern: rule.pattern, isEnabled: rule.isEnabled))
            }
        }
        return result
    }

    struct UnmaskProfile: Codable, Equatable, Sendable {
        var version = 1
        var mappings: [UnmaskMapping]
    }

    static func exportUnmaskData(mappings: [UnmaskMapping]) throws -> Data {
        let profile = UnmaskProfile(mappings: mappings)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(profile)
    }

    static func importUnmaskMappings(from data: Data) throws -> [UnmaskMapping] {
        let profile = try JSONDecoder().decode(UnmaskProfile.self, from: data)
        var seen: Set<String> = []
        return profile.mappings.compactMap { item in
            let placeholder = item.placeholder.trimmingCharacters(in: .whitespacesAndNewlines)
            let original = item.original
            guard !placeholder.isEmpty, !original.isEmpty, seen.insert(placeholder).inserted else { return nil }
            let source = item.source.isEmpty ? "Imported" : item.source
            return UnmaskMapping(placeholder: placeholder, original: original, source: source)
        }
    }
}
