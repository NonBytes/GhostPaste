import Foundation

enum CustomWords {
    static func values(in text: String) -> [String] {
        var seen: Set<String> = []
        return text.components(separatedBy: .newlines).compactMap {
            let value = $0.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}"))
            return !value.isEmpty && seen.insert(value).inserted ? value : nil
        }
    }

    static func merging(_ text: String, into existing: String) -> String {
        values(in: existing + "\n" + text).joined(separator: "\n")
    }
}
