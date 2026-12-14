import Testing
@testable import MaskData

@Test func customRegexMasksWholeMatchesAndSharesRepeatedValues() {
    let rule = RegexRule(name: "CUSTOMER", pattern: #"\bCUST-\d{6}\b"#)
    let result = Masker.mask("CUST-123456 CUST-123456 CUST-654321", custom: "", automatic: false, regexRules: [rule])
    #expect(result.replacements.count == 2)
    #expect(!result.text.contains("CUST-"))
    #expect(result.replacements.contains { $0.original == "CUST-123456" && $0.occurrences == 2 })
    #expect(result.segments.map(\.text).joined() == result.text)
}

@Test func regexValidationAndDisabledRules() {
    #expect(RegexRule(name: "OK", pattern: "[").validationError != nil)
    #expect(RegexRule(name: "bad name", pattern: ".+").validationError != nil)
    #expect(RegexRule(name: "OK", pattern: "").validationError != nil)
    let rules = [RegexRule(name: "BAD", pattern: "["), RegexRule(name: "OFF", pattern: "secret", isEnabled: false)]
    #expect(Masker.mask("secret", custom: "", automatic: false, regexRules: rules).text == "secret")
}

@Test func regexZeroLengthMatchesAreIgnored() {
    let result = Masker.mask("abc", custom: "", automatic: false, regexRules: [RegexRule(name: "EMPTY", pattern: "^")])
    #expect(result.text == "abc")
    #expect(result.replacements.isEmpty)
}

@Test func regexExclusionsAndPriority() {
    let rule = RegexRule(name: "MAIL", pattern: #"(?i)client@\w+\.com"#)
    let input = "client@example.com"
    let result = Masker.mask(input, custom: "client", regexRules: [rule])
    #expect(result.replacements.first?.kind == "REGEX_MAIL")
    let unmasked = Masker.mask(input, custom: "client", excluded: [result.replacements[0].id], regexRules: [rule])
    #expect(unmasked.text == input)
    #expect(unmasked.counts.isEmpty)
}
