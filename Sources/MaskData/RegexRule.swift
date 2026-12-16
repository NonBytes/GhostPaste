import Foundation

struct RegexRule: Identifiable, Equatable, Codable, Sendable {
    var id = UUID()
    var name: String
    var pattern: String
    var isEnabled = true

    var kind: String { "REGEX_" + name.uppercased() }

    var validationError: String? {
        guard name.range(of: #"^[A-Za-z][A-Za-z0-9_]{0,29}$"#, options: .regularExpression) != nil else {
            return "Use A–Z, 0–9 and _, starting with a letter (up to 30 characters)"
        }
        guard !pattern.isEmpty else { return "Enter a regular expression" }
        do { _ = try NSRegularExpression(pattern: pattern) }
        catch { return "Invalid regex: \(error.localizedDescription)" }
        return nil
    }

    static let presets: [RegexRule] = [
        RegexRule(name: "CONFIG_ENV", pattern: #"(?im)^[A-Z0-9_]*(?:HOST|SERVER|DB_NAME|USERNAME|USER|HOSPCODE|CLIENT_ID|TENANT_ID)\s*=\s*\S+"#),
        RegexRule(name: "CREDIT_CARD", pattern: #"(?<![A-Za-z0-9])(?:\d[ -]?){13,16}(?![A-Za-z0-9])"#),
        RegexRule(name: "UUID", pattern: #"(?i)\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b"#),
        RegexRule(name: "BANK_ACCT", pattern: #"(?<![A-Za-z0-9])\d{3}[ -]?\d[ -]?\d{5}[ -]?\d(?![A-Za-z0-9])"#)
    ]
}
