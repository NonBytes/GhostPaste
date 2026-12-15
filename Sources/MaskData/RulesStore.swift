import Foundation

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
}
