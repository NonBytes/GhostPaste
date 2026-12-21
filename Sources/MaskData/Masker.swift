import Foundation
import NaturalLanguage

struct MaskReplacement: Identifiable, Sendable {
    let original: String
    let replacement: String
    let kind: String
    let occurrences: Int
    let isMasked: Bool
    var id: String { kind + ":" + original }
}

struct MaskTextSegment: Sendable {
    let text: String
    let replacementID: String?
}

struct MaskResult: Sendable {
    let text: String
    let counts: [String: Int]
    let replacements: [MaskReplacement]
    let segments: [MaskTextSegment]
}

struct UnmaskMapping: Codable, Identifiable, Hashable, Sendable {
    let placeholder: String
    let original: String
    var source: String = ""
    var id: String { placeholder + "\u{0}" + original }

    enum CodingKeys: String, CodingKey {
        case placeholder
        case original
        case source
    }

    init(placeholder: String, original: String, source: String = "") {
        self.placeholder = placeholder
        self.original = original
        self.source = source
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        placeholder = try container.decode(String.self, forKey: .placeholder)
        original = try container.decode(String.self, forKey: .original)
        source = try container.decodeIfPresent(String.self, forKey: .source) ?? ""
    }
}

struct UnmaskTextSegment: Sendable, Equatable {
    let text: String
    let placeholder: String?
}

struct UnmaskReplyResult: Sendable, Equatable {
    let text: String
    let restoredCount: Int
    let restoredPlaceholders: [String]
    let segments: [UnmaskTextSegment]
}

enum Masker {
    // Specific patterns run first so broad numeric rules cannot split credentials.
    static let rules: [(String, String)] = [
        ("PRIVATE_KEY", #"-----BEGIN (?:[A-Z]+ )?PRIVATE KEY-----[\s\S]*?-----END (?:[A-Z]+ )?PRIVATE KEY-----"#),
        ("SECRET", #"(?i)\b(?:Bearer|Basic)\s+[A-Za-z0-9._~+/=-]+"#),
        // Letters-only boundaries (not \b) so keys like FORM_PASSWORD or AUTO_LOGIN_PASSWORD
        // still match; \b fails there because "_" counts as a word character.
        ("SECRET", #"(?i)(?<![A-Za-z])(?:api[_-]?key|access[_-]?token|refresh[_-]?token|auth[_-]?token|client[_-]?secret|private[_-]?key|db[_-]?pass(?:word)?|token|password|passwd|secret|authorization|cookie|set-cookie)(?![A-Za-z])["']?\s*[:=]\s*((?:"[^"\r\n]*"|'[^'\r\n]*'|[^\s,;}]+))"#),
        ("SECRET", #"\b(?:sk-[A-Za-z0-9_-]{16,}|gh[pousr]_[A-Za-z0-9_]{20,}|AKIA[A-Z0-9]{16})\b"#),
        ("SECRET", #"\beyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\b"#),
        // Versioned encrypted blobs, e.g. "v2:E78dlQqhx..." config values.
        ("SECRET", #"(?<![\w])v[0-9]+:[A-Za-z0-9+/_-]{6,}={0,2}(?![\w])"#),
        ("EMAIL", #"(?i)[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}"#),
        ("URL", #"(?i)\b(?:https?|postgres(?:ql)?|mysql|mongodb(?:\+srv)?|redis)://[^\s<>"']+"#),
        // Dotted hostnames also appear without a scheme in scan reports, DNS and TLS logs.
        // Require a letter-based or punycode final label to leave IPs and versions to other rules.
        ("DOMAIN", #"(?i)(?<![\p{L}\p{M}\p{N}_-])(?:[\p{L}\p{M}\p{N}](?:[\p{L}\p{M}\p{N}-]{0,61}[\p{L}\p{M}\p{N}])?\.)+(?:[\p{L}][\p{L}\p{M}]{1,62}|xn--[a-z0-9](?:[a-z0-9-]{0,57}[a-z0-9])?)(?![\p{L}\p{M}\p{N}_-])"#),
        ("IP", #"(?<![\w.])(?:(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)\.){3}(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)(?![\w.])"#),
        ("IP", #"(?i)(?<![\w:])(?:[a-f0-9]{1,4}:){7}[a-f0-9]{1,4}(?![\w:])|(?<![\w:])(?:[a-f0-9]{1,4}:){0,6}::(?:[a-f0-9]{1,4}:){0,6}[a-f0-9]{0,4}(?![\w:])"#),
        ("ID", #"(?<!\d)\d[ -]?\d{4}[ -]?\d{5}[ -]?\d{2}[ -]?\d(?!\d)"#),
        // Thai mobiles use a three-digit domestic prefix, or two digits after +66.
        ("PHONE", #"(?<![\w])(?:0|\+66[ -]?)[689]\d[ -]?\d{3}[ -]?\d{4}(?!\d|-\d)"#),
        ("PHONE", #"(?<![\w])(?:\+66[ -]?[1-9]|0[2689])[ -]?\d{3}[ -]?\d{4}(?!\d)"#),
        ("NUMBER", #"(?<![\w])\d(?:[ -]?\d){8,18}(?![\w])"#)
    ]

    private static let compiledRules: [(String, NSRegularExpression)] = rules.compactMap { kind, pattern in
        (try? NSRegularExpression(pattern: pattern)).map { (kind, $0) }
    }

    private static let thaiOrgRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?:บริษัท\s+[^\r\n,;="']+?\s+จำกัด(?:\s*\(มหาชน\))?|(?:โรงพยาบาล|คลินิก|บริษัท|ห้างหุ้นส่วน(?:จำกัด)?|โรงเรียน|มหาวิทยาลัย|วิทยาลัย|สถาบัน|มูลนิธิ|สมาคม|ธนาคาร|สำนักงาน)[^\s\r\n,;="']+)"#
    )

    private static func isTokenChar(_ ch: Character) -> Bool {
        ch.isASCII && (ch.isLetter || ch.isNumber || "._~+/=-".contains(ch))
    }

    private static func looksLikeTokenContinuation(_ s: Substring) -> Bool {
        let hasDigit = s.contains { $0.isASCII && $0.isNumber }
        let hasSymbol = s.contains { "._~+/=-".contains($0) }
        let allUpper = s.count >= 8 && s.allSatisfy { $0.isASCII && $0.isUppercase }
        return hasDigit || hasSymbol || allUpper
    }

    static func isValidThaiNationalID(_ raw: String) -> Bool {
        let digits = raw.compactMap(\.wholeNumberValue)
        guard digits.count == 13 else { return false }
        let sum = (0..<12).reduce(0) { $0 + digits[$1] * (13 - $1) }
        let check = (11 - (sum % 11)) % 10
        return digits[12] == check
    }

    private static func unquotedRangeIfNeeded(_ range: Range<String.Index>, in text: String, kind: String) -> Range<String.Index> {
        guard kind == "SECRET" else { return range }
        let slice = text[range]
        guard slice.count >= 2,
              let first = slice.first, let last = slice.last,
              (first == "\"" && last == "\"") || (first == "'" && last == "'") else {
            return range
        }
        return text.index(after: range.lowerBound)..<text.index(before: range.upperBound)
    }

    private static func extendedWrappedRange(_ range: Range<String.Index>, in text: String, kind: String) -> Range<String.Index> {
        guard kind == "SECRET" || kind == "URL" else { return range }
        let tail = text[range].reversed().prefix(while: isTokenChar)
        guard tail.count >= 16 else { return range }
        var end = range.upperBound
        while end < text.endIndex {
            var afterNewline = end
            if text[afterNewline] == "\r" {
                afterNewline = text.index(after: afterNewline)
            }
            guard afterNewline < text.endIndex, text[afterNewline] == "\n" else { break }
            afterNewline = text.index(after: afterNewline)
            var contEnd = afterNewline
            while contEnd < text.endIndex, isTokenChar(text[contEnd]) {
                contEnd = text.index(after: contEnd)
            }
            let cont = text[afterNewline..<contEnd]
            guard !cont.isEmpty, looksLikeTokenContinuation(cont) else { break }
            let isAssignmentPrefix = cont.contains("=") && (!cont.hasSuffix("=") || (contEnd < text.endIndex && text[contEnd] != "\n" && text[contEnd] != "\r"))
            if isAssignmentPrefix { break }
            var afterSpaces = contEnd
            while afterSpaces < text.endIndex, text[afterSpaces] == " " || text[afterSpaces] == "\t" {
                afterSpaces = text.index(after: afterSpaces)
            }
            if afterSpaces < text.endIndex, text[afterSpaces] == "=" || text[afterSpaces] == ":" {
                break
            }
            end = contEnd
        }
        return range.lowerBound..<end
    }

    static func placeholderKind(_ label: String) -> String? {
        let inner: Substring
        if label.hasPrefix("["), label.hasSuffix("]") {
            inner = label.dropFirst().dropLast()
        } else {
            inner = label[...]
        }
        guard let underscore = inner.lastIndex(of: "_") else { return nil }
        let suffix = inner[inner.index(after: underscore)...]
        guard !suffix.isEmpty, suffix.allSatisfy(\.isNumber) else { return nil }
        return String(inner[..<underscore])
    }

    static func normalizedCustomPlaceholder(_ raw: String, includeBrackets: Bool = true) -> String? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("[") { trimmed.removeFirst() }
        if trimmed.hasSuffix("]") { trimmed.removeLast() }
        trimmed = trimmed.trimmingCharacters(in: .whitespacesAndNewlines)
        trimmed = trimmed.replacingOccurrences(of: "[", with: "")
            .replacingOccurrences(of: "]", with: "")
        let collapsed = trimmed
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: "_")
        guard !collapsed.isEmpty else { return nil }
        return includeBrackets ? "[\(collapsed)]" : collapsed
    }

    static func nextPlaceholder(
        for kind: String,
        original: String,
        counts: inout [String: Int],
        reservedPlaceholders: [String: String],
        customPlaceholders: [String: String] = [:],
        includeBrackets: Bool = true
    ) -> String {
        PlaceholderAllocator(reserved: reservedPlaceholders, custom: customPlaceholders, includeBrackets: includeBrackets)
            .next(for: kind, original: original, counts: &counts)
    }

    /// Build the reverse lookup once per masking run, rather than scanning every
    /// saved mapping and rebuilding the set of custom labels for every value.
    struct PlaceholderAllocator {
        let custom: [String: String]
        let includeBrackets: Bool
        let occupied: Set<String>
        let reservedByKind: [String: [String: String]]

        init(reserved: [String: String], custom: [String: String], includeBrackets: Bool = true) {
            self.custom = custom
            self.includeBrackets = includeBrackets
            occupied = Set(reserved.keys).union(custom.values)
            var index: [String: [String: String]] = [:]
            for (label, original) in reserved {
                let isBracketed = label.hasPrefix("[") && label.hasSuffix("]")
                guard isBracketed == includeBrackets,
                      let kind = placeholderKind(label),
                      index[kind]?[original] == nil else { continue }
                index[kind, default: [:]][original] = label
            }
            reservedByKind = index
        }

        func next(for kind: String, original: String, counts: inout [String: Int]) -> String {
            if !original.isEmpty {
                if let label = custom["\(kind):\(original)"] ?? custom[original], !label.isEmpty { return label }
                if let label = reservedByKind[kind]?[original] { return label }
            }
            var next = counts[kind, default: 0] + 1
            while occupied.contains("[\(kind)_\(next)]") || occupied.contains("\(kind)_\(next)") { next += 1 }
            counts[kind] = next
            return includeBrackets ? "[\(kind)_\(next)]" : "\(kind)_\(next)"
        }
    }

    /// Edits are collected right-to-left to preserve existing placeholder numbering.
    /// Rebuild left-to-right so each replacement does not copy the rest of the string.
    private static func applying(_ edits: [(Range<String.Index>, String)], to text: String) -> String {
        guard !edits.isEmpty else { return text }
        var rebuilt = String()
        rebuilt.reserveCapacity(text.utf8.count)
        var cursor = text.startIndex
        for (range, replacement) in edits.reversed() {
            rebuilt.append(contentsOf: text[cursor..<range.lowerBound])
            rebuilt.append(replacement)
            cursor = range.upperBound
        }
        rebuilt.append(contentsOf: text[cursor...])
        return rebuilt
    }

    static func smartPlaceholderKind(
        for kind: String,
        original: String,
        in fullText: String? = nil,
        matchStart: String.Index? = nil
    ) -> String {
        guard kind == "SECRET" || kind == "REGEX_CONFIG_ENV" else { return kind }
        if let sep = original.firstIndex(where: { $0 == "=" || $0 == ":" }) {
            let rawKey = original[..<sep].trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                .uppercased()
            if rawKey.contains("_"),
               rawKey.count >= 3,
               rawKey.allSatisfy({ ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == "_" }) {
                return String(rawKey.prefix(32))
            }
            if let fullText, let matchStart, matchStart > fullText.startIndex {
                let lineStart = fullText[..<matchStart].lastIndex(of: "\n").map { fullText.index(after: $0) } ?? fullText.startIndex
                let prefixSlice = fullText[lineStart..<matchStart]
                if prefixSlice.last == "_" {
                    let prefixIdent = String(prefixSlice.reversed().prefix { ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == "_" }.reversed()).uppercased()
                    let combined = prefixIdent + rawKey
                    if combined.contains("_"), combined.count >= 3 {
                        return String(combined.prefix(32))
                    }
                }
            }
        }
        if kind == "SECRET", let fullText, let matchStart, matchStart > fullText.startIndex {
            let lineStart = fullText[..<matchStart].lastIndex(of: "\n").map { fullText.index(after: $0) } ?? fullText.startIndex
            let trimmedPrefix = fullText[lineStart..<matchStart].trimmingCharacters(in: .whitespaces)
            if trimmedPrefix.hasSuffix("=") || trimmedPrefix.hasSuffix(":") {
                let beforeSep = trimmedPrefix.dropLast().trimmingCharacters(in: .whitespaces)
                let ident = String(beforeSep.reversed().prefix { ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == "_" }.reversed()).uppercased()
                if ident.contains("_"), ident.count >= 3 {
                    return String(ident.prefix(32))
                }
            }
        }
        return kind
    }

    static func mask(_ input: String, custom: String, automatic: Bool = true,
                     excluded: Set<String> = [], regexRules: [RegexRule] = [],
                     detectNames: Bool = false,
                     reservedPlaceholders: [String: String] = [:],
                     customPlaceholders: [String: String] = [:],
                     smartNaming: Bool = false,
                     includeBrackets: Bool = true) -> MaskResult {
        var text = input
        var counts: [String: Int] = [:]
        var replacements: [String: String] = [:]
        let allocator = PlaceholderAllocator(reserved: reservedPlaceholders, custom: customPlaceholders, includeBrackets: includeBrackets)
        // Private-use sentinels avoid re-matching placeholders and custom values.
        var prefix = "\u{E000}"
        while input.contains(prefix) { prefix += "\u{E000}" }
        var pending: [(sentinel: String, label: String, original: String, kind: String)] = []
        var sentinelToOriginal: [String: String] = [:]
        let sentinelPattern = NSRegularExpression.escapedPattern(for: prefix) + "." + NSRegularExpression.escapedPattern(for: prefix)
        let sentinelRegex = try! NSRegularExpression(pattern: sentinelPattern, options: .dotMatchesLineSeparators)
        func resolveSentinels(in value: String) -> String {
            guard value.contains(prefix) else { return value }
            var resolved = value
            for match in sentinelRegex.matches(in: resolved, range: NSRange(resolved.startIndex..., in: resolved)).reversed() {
                guard let range = Range(match.range, in: resolved),
                      let orig = sentinelToOriginal[String(resolved[range])] else { continue }
                resolved.replaceSubrange(range, with: orig)
            }
            return resolved
        }
        func placeholder(_ value: String, kind: String, at matchStart: String.Index? = nil) -> String {
            let effectiveKind = smartNaming ? smartPlaceholderKind(for: kind, original: value, in: text, matchStart: matchStart) : kind
            let key = effectiveKind + ":" + value
            if let existing = replacements[key] { return existing }
            let original = resolveSentinels(in: value)
            let resolvedKind = smartNaming ? smartPlaceholderKind(for: kind, original: original, in: text, matchStart: matchStart) : kind
            let label = allocator.next(for: resolvedKind, original: original, counts: &counts)
            let sentinel = prefix + String(UnicodeScalar(0xF0000 + pending.count)!) + prefix
            replacements[key] = sentinel
            sentinelToOriginal[sentinel] = original
            pending.append((sentinel, label, original, resolvedKind))
            return sentinel
        }
        // Explicit regex rules run before literal words and built-in detection.
        // Replace the whole match; zero-length matches do not represent data.
        for rule in regexRules where rule.isEnabled && rule.validationError == nil {
            guard let regex = try? NSRegularExpression(pattern: rule.pattern) else { continue }
            let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
            var edits: [(Range<String.Index>, String)] = []
            edits.reserveCapacity(matches.count)
            for match in matches.reversed() {
                guard match.range.length > 0, let range = Range(match.range, in: text) else { continue }
                let value = String(text[range])
                let replacement = placeholder(value, kind: rule.kind, at: range.lowerBound)
                edits.append((range, replacement))
            }
            text = applying(edits, to: text)
        }
        let lines: [String] = custom.components(separatedBy: CharacterSet.newlines)
        let trimmed: [String] = lines.map { $0.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines) }
        let unique: Set<String> = Set(trimmed.filter { !$0.isEmpty })
        let customValues: [String] = unique.sorted { left, right in
            if left.count == right.count { return left < right }
            return left.count > right.count
        }
        for value in customValues where text.contains(value) {
            text = text.replacingOccurrences(of: value, with: placeholder(value, kind: "CUSTOM"))
        }
        if automatic {
            for (kind, regex) in compiledRules {
                let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
                guard !matches.isEmpty else { continue }
                var edits: [(Range<String.Index>, String)] = []
                edits.reserveCapacity(matches.count)
                var nextStart = text.endIndex
                for match in matches.reversed() {
                    let targetNSRange = (match.numberOfRanges > 1 && match.range(at: 1).location != NSNotFound)
                        ? match.range(at: 1)
                        : match.range
                    guard let rawRange = Range(targetNSRange, in: text),
                          rawRange.upperBound <= nextStart else { continue }
                    let range = unquotedRangeIfNeeded(rawRange, in: text, kind: kind)
                    var extended = extendedWrappedRange(range, in: text, kind: kind)
                    if extended.upperBound > nextStart {
                        extended = extended.lowerBound..<nextStart
                    }
                    let value = String(text[extended])
                    if kind == "ID", !isValidThaiNationalID(value) { continue }
                    guard !value.isEmpty else { continue }
                    let replacement = placeholder(value, kind: kind, at: extended.lowerBound)
                    edits.append((extended, replacement))
                    nextStart = extended.lowerBound
                }
                text = applying(edits, to: text)
            }
        }
        if detectNames && !text.isEmpty {
            if let thaiOrgRegex {
                for match in thaiOrgRegex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
                    guard match.range.length > 0, let range = Range(match.range, in: text) else { continue }
                    let value = String(text[range])
                    guard !value.contains(prefix) else { continue }
                    let replacement = placeholder(value, kind: "ORG", at: range.lowerBound)
                    text.replaceSubrange(range, with: replacement)
                }
            }
            let tagger = NLTagger(tagSchemes: [.nameType])
            tagger.string = text
            let options: NLTagger.Options = [.omitWhitespace, .omitPunctuation, .joinNames]
            var matches: [(Range<String.Index>, String)] = []
            tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameType, options: options) { tag, range in
                let kind: String?
                switch tag {
                case .personalName: kind = "NAME"
                case .organizationName: kind = "ORG"
                default: kind = nil
                }
                if let kind {
                    let value = String(text[range])
                    if value.count >= 2 && !value.contains(prefix) {
                        matches.append((range, kind))
                    }
                }
                return true
            }
            for (range, kind) in matches.reversed() {
                let value = String(text[range])
                text.replaceSubrange(range, with: placeholder(value, kind: kind))
            }
        }
        // Resolve exclusions only after detection so an unmasked URL is not
        // immediately matched again as a domain, IP, or custom value.
        var segments: [MaskTextSegment] = []
        // Resolve in one pass and retain which spans were actually generated.
        // Literal text resembling [IP_1] must not be highlighted as a replacement.
        let entries = Dictionary(uniqueKeysWithValues: pending.map { ($0.sentinel, $0) })
        var sentinelCounts: [String: Int] = [:]
        var cursor = text.startIndex
        for match in sentinelRegex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            let token = String(text[range])
            guard let entry = entries[token] else { continue }
            sentinelCounts[token, default: 0] += 1
            if cursor < range.lowerBound {
                segments.append(MaskTextSegment(text: String(text[cursor..<range.lowerBound]), replacementID: nil))
            }
            let id = entry.kind + ":" + entry.original
            let masked = !excluded.contains(id)
            segments.append(MaskTextSegment(text: masked ? entry.label : entry.original,
                                            replacementID: masked ? id : nil))
            cursor = range.upperBound
        }
        if cursor < text.endIndex {
            segments.append(MaskTextSegment(text: String(text[cursor...]), replacementID: nil))
        }
        // Only report replacements still present in the final output. A broader rule
        // can consume an earlier match, such as a custom name inside a URL.
        var visible: [MaskReplacement] = []
        var visibleCounts: [String: Int] = [:]
        for entry in pending {
            let occurrences = sentinelCounts[entry.sentinel, default: 0]
            guard occurrences > 0 else { continue }
            let isMasked = !excluded.contains(entry.kind + ":" + entry.original)
            visible.append(MaskReplacement(original: entry.original, replacement: entry.label,
                                           kind: entry.kind, occurrences: occurrences, isMasked: isMasked))
            if isMasked { visibleCounts[entry.kind, default: 0] += 1 }
        }
        text = segments.map(\.text).joined()
        return MaskResult(text: text, counts: visibleCounts, replacements: visible, segments: segments)
    }

    /// Restores masked placeholders in an AI reply back to their original values in a single pass
    /// so restored values that themselves resemble placeholders are never double-substituted.
    private static let placeholderTokenRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"\[[A-Z][A-Z0-9_]*_[0-9]+\]"#
    )

    static func unresolvedPlaceholders(in text: String) -> [String] {
        guard let regex = placeholderTokenRegex, !text.isEmpty else { return [] }
        var seen: Set<String> = []
        var result: [String] = []
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            let token = String(text[range])
            if seen.insert(token).inserted {
                result.append(token)
            }
        }
        return result
    }

    static func unmaskReply(_ reply: String, using mappings: [UnmaskMapping]) -> UnmaskReplyResult {
        var lookup: [String: String] = [:]
        for item in mappings where !item.placeholder.isEmpty && !item.original.isEmpty {
            if lookup[item.placeholder] == nil {
                lookup[item.placeholder] = item.original
            }
        }
        guard !reply.isEmpty, !lookup.isEmpty else {
            let segments = reply.isEmpty ? [] : [UnmaskTextSegment(text: reply, placeholder: nil)]
            return UnmaskReplyResult(text: reply, restoredCount: 0, restoredPlaceholders: [], segments: segments)
        }
        let sortedPlaceholders = lookup.keys.sorted {
            $0.count == $1.count ? $0 < $1 : $0.count > $1.count
        }
        let alternation = sortedPlaceholders.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
        guard let regex = try? NSRegularExpression(pattern: alternation) else {
            return UnmaskReplyResult(text: reply, restoredCount: 0, restoredPlaceholders: [], segments: [UnmaskTextSegment(text: reply, placeholder: nil)])
        }
        let nsReply = reply as NSString
        let matches = regex.matches(in: reply, range: NSRange(location: 0, length: nsReply.length))
        guard !matches.isEmpty else {
            return UnmaskReplyResult(text: reply, restoredCount: 0, restoredPlaceholders: [], segments: [UnmaskTextSegment(text: reply, placeholder: nil)])
        }
        var output = ""
        output.reserveCapacity(reply.count)
        var segments: [UnmaskTextSegment] = []
        var cursor = 0
        var count = 0
        var restored: [String] = []
        var seen: Set<String> = []
        for match in matches {
            let r = match.range
            if r.location > cursor {
                let plain = nsReply.substring(with: NSRange(location: cursor, length: r.location - cursor))
                output += plain
                segments.append(UnmaskTextSegment(text: plain, placeholder: nil))
            }
            let token = nsReply.substring(with: r)
            if let original = lookup[token] {
                output += original
                segments.append(UnmaskTextSegment(text: original, placeholder: token))
                count += 1
                if seen.insert(token).inserted { restored.append(token) }
            } else {
                output += token
                segments.append(UnmaskTextSegment(text: token, placeholder: nil))
            }
            cursor = r.location + r.length
        }
        if cursor < nsReply.length {
            let tail = nsReply.substring(from: cursor)
            output += tail
            segments.append(UnmaskTextSegment(text: tail, placeholder: nil))
        }
        return UnmaskReplyResult(text: output, restoredCount: count, restoredPlaceholders: restored, segments: segments)
    }
}
