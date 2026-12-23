import Foundation
import Testing
@testable import MaskData

@Test func masksPersonalAndLogData() {
    let input = "สมชาย test@example.com 081-234-5678 1-2345-67890-12-3 192.168.1.10 https://client.example/path token=abcdef1234567890"
    let result = Masker.mask(input, custom: "สมชาย")
    for value in ["สมชาย", "test@example.com", "081-234-5678", "1-2345-67890-12-3", "192.168.1.10", "client.example", "abcdef1234567890"] {
        #expect(!result.text.contains(value))
    }
    #expect(result.counts["EMAIL"] == 1)
    #expect(result.counts["CUSTOM"] == 1)
}

@Test func repeatedValuesSharePlaceholder() {
    let result = Masker.mask("a@example.com a@example.com", custom: "")
    #expect(result.text == "[EMAIL_1] [EMAIL_1]")
    #expect(result.replacements.count == 1)
    #expect(result.replacements.first?.original == "a@example.com")
    #expect(result.replacements.first?.replacement == "[EMAIL_1]")
    #expect(result.replacements.first?.occurrences == 2)
}

@Test func comparisonShowsOriginalWhenRulesOverlap() {
    let result = Masker.mask("https://customer.example/path", custom: "customer")
    #expect(result.replacements.count == 1)
    #expect(result.replacements.first?.original == "https://customer.example/path")
    #expect(result.replacements.first?.replacement == "[URL_1]")
    #expect(result.counts == ["URL": 1])
}

@Test func comparisonClearsWithInput() {
    let result = Masker.mask("", custom: "customer")
    #expect(result.replacements.isEmpty)
    #expect(result.counts.isEmpty)
}

@Test func customValuesAreLiteralAndLongestFirst() {
    let result = Masker.mask("คุณสมชาย (a+b) คุณสมชาย", custom: "สมชาย\nคุณสมชาย\n(a+b)", automatic: false)
    #expect(!result.text.contains("สมชาย"))
    #expect(!result.text.contains("a+b"))
    #expect(result.counts["CUSTOM"] == 2)
}

@Test func preservesOrdinaryContext() {
    #expect(Masker.mask("Request failed with status 500 on line 42", custom: "").text == "Request failed with status 500 on line 42")
}

@Test func masksUnderscoredConfigKeysAndVersionedBlobs() {
    let input = """
    DB_SERVER=v2:E78dlQqhxIEk1Hyo04TR
    USERNAME=v2:H5Ribjjk9jwxfjRZ5QrED
    FORM_PASSWORD=70263585C348D64B832
    AUTO_LOGIN_PASSWORD=70263585C348D64B832
    EXT_PASSWORD=sa
    DB_PORT=3306
    """
    let result = Masker.mask(input, custom: "")
    for value in ["v2:E78dlQqhxIEk1Hyo04TR", "v2:H5Ribjjk9jwxfjRZ5QrED", "70263585C348D64B832", "PASSWORD=sa"] {
        #expect(!result.text.contains(value))
    }
    #expect(result.text.contains("DB_PORT=3306"))
}

@Test func masksMultilineKeysAndJSONSecrets() {
    let input = "{\"password\": \"my secret value\"}\n-----BEGIN PRIVATE KEY-----\nabc123\n-----END PRIVATE KEY-----"
    let result = Masker.mask(input, custom: "")
    #expect(!result.text.contains("my secret value"))
    #expect(!result.text.contains("abc123"))
}

@Test func masksBareDomainsInScanReports() {
    let input = """
    Starting Nmap 7.993 ( https://nmap.org )
    Nmap scan report for www.client.example.go.th (192.168.7.100)
    3306/tcp open mysql
    """
    let result = Masker.mask(input, custom: "")
    #expect(result.text.contains("Nmap scan report for [DOMAIN_1] ([IP_1])"))
    #expect(!result.text.contains("client"))
    #expect(result.text.contains("Nmap 7.993"))
    #expect(result.text.contains("3306/tcp open mysql"))
}

@Test func masksDomainVariants() {
    for domain in ["example.com", "api.customer.co.th", "db-01.customer.internal", "EXAMPLE.COM", "xn--bcher-kva.de", "ลูกค้า.ไทย"] {
        let result = Masker.mask("host=\(domain):443 (\(domain).)", custom: "")
        #expect(!result.text.contains(domain))
        #expect(result.text == "host=[DOMAIN_1]:443 ([DOMAIN_1].)")
        #expect(result.counts["DOMAIN"] == 1)
    }
}

@Test func domainRulePreservesOtherCategoriesAndCanBeDisabled() {
    let result = Masker.mask("user@example.com https://example.com/path 192.168.1.1 7.993", custom: "")
    #expect(result.text == "[EMAIL_1] [URL_1] [IP_1] 7.993")
    #expect(Masker.mask("example.com", custom: "", automatic: false).text == "example.com")
}

@Test func canUnmaskOneValueWithoutRemovingItsCard() {
    let input = "a@example.com a@example.com 192.168.1.1"
    let baseline = Masker.mask(input, custom: "")
    let email = baseline.replacements.first { $0.kind == "EMAIL" }!
    let result = Masker.mask(input, custom: "", excluded: [email.id])
    #expect(result.text == "a@example.com a@example.com [IP_1]")
    #expect(result.replacements.count == 2)
    #expect(result.replacements.first { $0.id == email.id }?.isMasked == false)
    #expect(result.replacements.first { $0.id == email.id }?.occurrences == 2)
    #expect(result.counts == ["IP": 1])
    #expect(Masker.mask(input, custom: "").text == baseline.text)
}

@Test func excludedURLIsNotRemaskedByDomainRule() {
    let input = "https://customer.example/path"
    let initial = Masker.mask(input, custom: "customer")
    let result = Masker.mask(input, custom: "customer", excluded: [initial.replacements[0].id])
    #expect(result.text == input)
    #expect(result.counts.isEmpty)
    #expect(result.replacements.count == 1)
}

@Test func exclusionFollowsValueWhenPlaceholderNumberChanges() {
    let initial = Masker.mask("first@example.com", custom: "")
    let result = Masker.mask("first@example.com second@example.com", custom: "", excluded: [initial.replacements[0].id])
    #expect(result.text == "first@example.com [EMAIL_1]")
    #expect(result.replacements.first { $0.original == "second@example.com" }?.isMasked == true)
}

@Test func previewSpansDistinguishGeneratedAndLiteralPlaceholders() {
    let result = Masker.mask("literal [IP_1] and 192.168.1.1 twice 192.168.1.1", custom: "")
    #expect(result.segments.map(\.text).joined() == result.text)
    let marked = result.segments.filter { $0.replacementID != nil }
    #expect(marked.count == 2)
    #expect(marked.allSatisfy { $0.text == "[IP_1]" && $0.replacementID == "IP:192.168.1.1" })
    #expect(result.segments.first?.replacementID == nil)
    #expect(result.segments.first?.text.contains("literal [IP_1]") == true)
}

@Test func unmaskedValuesHaveNoHighlightSpan() {
    let result = Masker.mask("ภาษาไทย 😀 192.168.1.1", custom: "", excluded: ["IP:192.168.1.1"])
    #expect(result.text == "ภาษาไทย 😀 192.168.1.1")
    #expect(result.segments.allSatisfy { $0.replacementID == nil })
}

@Test func distinguishesThaiMobilesFromLongNumbers() {
    for phone in ["0812345678", "081-234-5678", "061 234 5678", "0912345678", "+66812345678", "+66 81 234 5678", "02-123-4567"] {
        #expect(Masker.mask(phone, custom: "").text == "[PHONE_1]")
    }
    for number in ["1234567890", "08123456789", "0812345678-12"] {
        #expect(Masker.mask(number, custom: "").text == "[NUMBER_1]")
    }
    #expect(Masker.mask("ทดสอบ demo@example.com 0812345678", custom: "").text == "ทดสอบ [EMAIL_1] [PHONE_1]")
}

@Test func masksWrappedSecretAcrossNewlineWithoutEatingNextWord() {
    let input = "ข้อความปกติ\nPASSWORD=EC7A1F8E20E0409B028BC4D003F9AAF9834C5318\n62A5482B519D8D43B2D41D77 ข้อความถัดไป"
    let result = Masker.mask(input, custom: "")
    #expect(result.text == "ข้อความปกติ\nPASSWORD=[SECRET_1] ข้อความถัดไป")
    #expect(!result.text.contains("62A5482B519D8D43B2D41D77"))
}

@Test func wrappedURLDoesNotSwallowOrdinaryProseOnNextLine() {
    let input = "https://example.com/very/long/path/token12345678\nPlease check this link"
    let result = Masker.mask(input, custom: "")
    #expect(result.text == "[URL_1]\nPlease check this link")
}

@Test func normalizedCustomPlaceholderHandlesBracketsAndWhitespace() {
    #expect(Masker.normalizedCustomPlaceholder("DB_PASS") == "[DB_PASS]")
    #expect(Masker.normalizedCustomPlaceholder("[DB_PASS]") == "[DB_PASS]")
    #expect(Masker.normalizedCustomPlaceholder("  prod api key  ") == "[prod_api_key]")
    #expect(Masker.normalizedCustomPlaceholder("   ") == nil)
    #expect(Masker.normalizedCustomPlaceholder("[]") == nil)
    #expect(Masker.normalizedCustomPlaceholder("DB_PASS", includeBrackets: false) == "DB_PASS")
    #expect(Masker.normalizedCustomPlaceholder("[DB_PASS]", includeBrackets: false) == "DB_PASS")
    #expect(Masker.normalizedCustomPlaceholder("  prod api key  ", includeBrackets: false) == "prod_api_key")
    #expect(Masker.normalizedCustomPlaceholder("[]", includeBrackets: false) == nil)
}

@Test func customPlaceholderWithoutBracketsMasksAndUnmasks() {
    let input = "password=secret123456 host=10.0.0.1"
    let customMap = ["secret123456": "DB_PASS_CUSTOM"]
    let result = Masker.mask(input, custom: "", customPlaceholders: customMap)

    #expect(result.text == "password=DB_PASS_CUSTOM host=[IP_1]")

    let mappings = result.replacements.map {
        UnmaskMapping(placeholder: $0.replacement, original: $0.original, source: "Text")
    }
    let restored = Masker.unmaskReply("Use DB_PASS_CUSTOM on [IP_1]", using: mappings)
    #expect(restored.text == "Use secret123456 on 10.0.0.1")
    #expect(restored.restoredCount == 2)
}

@Test func maskWithoutBracketsReplacesDirectlyAndUnmasks() {
    let input = "email=test@example.com host=10.0.0.1"
    let result = Masker.mask(input, custom: "", includeBrackets: false)

    #expect(result.text == "email=EMAIL_1 host=IP_1")
    #expect(result.replacements.map(\.replacement) == ["EMAIL_1", "IP_1"])

    let mappings = result.replacements.map {
        UnmaskMapping(placeholder: $0.replacement, original: $0.original, source: "Text")
    }
    let restored = Masker.unmaskReply("Reply: EMAIL_1 on IP_1", using: mappings)
    #expect(restored.text == "Reply: test@example.com on 10.0.0.1")
    #expect(restored.restoredCount == 2)
}

@Test func identicalSecretUnderDifferentSmartKeysGetsSeparatePlaceholdersAndCards() {
    let secret = "70263585C348D64B832438A97AD99A408B8FA5F7B78635F121B38F6B39F5171A"
    let input = "FORM_PASSWORD=\(secret)\nAUTO_LOGIN_PASSWORD=\(secret)"
    let result = Masker.mask(input, custom: "", smartNaming: true)

    #expect(result.replacements.count == 2)
    #expect(Set(result.replacements.map(\.replacement)) == ["[FORM_PASSWORD_1]", "[AUTO_LOGIN_PASSWORD_1]"])
    #expect(result.text == "FORM_PASSWORD=[FORM_PASSWORD_1]\nAUTO_LOGIN_PASSWORD=[AUTO_LOGIN_PASSWORD_1]")

    let mappings = result.replacements.map {
        UnmaskMapping(placeholder: $0.replacement, original: $0.original, source: "Text")
    }
    let restored = Masker.unmaskReply("a=[FORM_PASSWORD_1] b=[AUTO_LOGIN_PASSWORD_1]", using: mappings)
    #expect(restored.text == "a=\(secret) b=\(secret)")
    #expect(restored.restoredCount == 2)
}

@Test func customPlaceholderRenamesValueAvoidsCollisionAndUnmasks() {
    let input = "primary=10.0.0.1 backup=192.168.1.1"
    let customMap = ["10.0.0.1": "[IP_2]"]
    let result = Masker.mask(input, custom: "", customPlaceholders: customMap)

    #expect(result.text == "primary=[IP_2] backup=[IP_1]")
    #expect(Set(result.replacements.map(\.replacement)) == ["[IP_1]", "[IP_2]"])

    let mappings = result.replacements.map {
        UnmaskMapping(placeholder: $0.replacement, original: $0.original, source: "Text")
    }
    let restored = Masker.unmaskReply("Connect to [IP_2] or [IP_1]", using: mappings)
    #expect(restored.text == "Connect to 10.0.0.1 or 192.168.1.1")
    #expect(restored.restoredCount == 2)
}

@Test func imagePlaceholderLabelsRespectCustomPlaceholders() {
    let boxes = [
        RedactionBox(label: "IP", rect: CGRect(x: 0, y: 0, width: 0.2, height: 0.1), originalText: "10.0.0.1"),
        RedactionBox(label: "IP", rect: CGRect(x: 0, y: 0.2, width: 0.2, height: 0.1), originalText: "192.168.1.1")
    ]
    let labels = RedactionBox.placeholderLabels(
        for: boxes,
        customPlaceholders: ["10.0.0.1": "[PROD_IP]"]
    )
    #expect(labels == ["[PROD_IP]", "[IP_1]"])
}

@Test func projectRoundTripAndLegacyDecodeForCustomPlaceholders() throws {
    let project = GhostPasteProject(
        name: "Rename Test",
        textSource: "host=10.0.0.1",
        customPlaceholders: ["10.0.0.1": "[PROD_HOST]"]
    )
    let encoded = try ProjectStore.exportData(project)
    let decoded = try ProjectStore.importProject(from: encoded)
    #expect(decoded.customPlaceholders == ["10.0.0.1": "[PROD_HOST]"])

    let legacyJSON = Data("""
    {"version":1,"name":"Legacy","textSource":"hello"}
    """.utf8)
    let legacyDecoded = try JSONDecoder().decode(GhostPasteProject.self, from: legacyJSON)
    #expect(legacyDecoded.name == "Legacy")
    #expect(legacyDecoded.customPlaceholders.isEmpty)
}

@Test func smartPlaceholderNamingUsesCompoundKeysAndKeepsGenericSecret() {
    let input = "DB_NAME=prod_db API_KEY=sk_live_1234567890abcdef DB_SERVER=v2:abc12345 AUTO_LOGIN_PASSWORD=secret token=abcdef1234567890"
    let result = Masker.mask(input, custom: "", regexRules: RegexRule.presets, smartNaming: true)
    #expect(result.text == "[DB_NAME_1] API_KEY=[API_KEY_1] DB_SERVER=[DB_SERVER_1] AUTO_LOGIN_PASSWORD=[AUTO_LOGIN_PASSWORD_1] token=[SECRET_1]")
}

@Test func consecutiveIniLinesWithV2SecretsKeepLineBreaks() {
    let input = """
    PASSWORD=v2:dlSqsw+OoiYXX1pyMicNKG7Ye6yGn3aqeCkPAM9dY5o=
    DB_SERVER=v2:E78dlQqhxIEk1Hyo04TRtdWgBp1MvcP4v263YiHBGuA=
    USERNAME=v2:H5Ribjjk9jwxfjRZ5QrEDtnjxkNDHFC2fEwciG9rOvg=
    DB_NAME=v2:Qeh0cuMrqx6clkm5PGZM2udPIXogaVpOw+UsbBKtqQY=
    """
    let result = Masker.mask(input, custom: "", smartNaming: true)
    #expect(result.text.components(separatedBy: "\n").count == 4)
    #expect(result.text == """
    PASSWORD=[SECRET_1]
    DB_SERVER=[DB_SERVER_1]
    USERNAME=[SECRET_2]
    DB_NAME=[DB_NAME_1]
    """)
}

@Test func unmaskReplySegmentsMarkRestoredSpans() {
    let mappings = [UnmaskMapping(placeholder: "[DB_PASS]", original: "hunter2", source: "Text")]
    let res = Masker.unmaskReply("Use [DB_PASS] to connect", using: mappings)
    #expect(res.text == "Use hunter2 to connect")
    #expect(res.segments == [
        UnmaskTextSegment(text: "Use ", placeholder: nil),
        UnmaskTextSegment(text: "hunter2", placeholder: "[DB_PASS]"),
        UnmaskTextSegment(text: " to connect", placeholder: nil)
    ])
}

@Test func encryptedProjectRoundTripAndMultiImagePersistence() throws {
    let img1 = SavedProjectImage(name: "Screen 1", pngData: Data([1, 2, 3, 4]), boxes: [])
    let img2 = SavedProjectImage(name: "Screen 2", pngData: Data([5, 6, 7, 8]), boxes: [])
    let project = GhostPasteProject(
        name: "Secret Proj",
        textSource: "hello",
        images: [img1, img2],
        selectedImageIndex: 1
    )
    let encrypted = try ProjectStore.exportData(project, password: "my-strong-password")
    #expect(ProjectStore.isEncrypted(encrypted))

    #expect(throws: ProjectStoreError.passwordRequired) {
        _ = try ProjectStore.importProject(from: encrypted, password: nil)
    }
    #expect(throws: ProjectStoreError.invalidPassword) {
        _ = try ProjectStore.importProject(from: encrypted, password: "wrong-password")
    }
    let decrypted = try ProjectStore.importProject(from: encrypted, password: "my-strong-password")
    #expect(decrypted.name == "Secret Proj")
    #expect(decrypted.images.count == 2)
    #expect(decrypted.selectedImageIndex == 1)
}

@Test func quickUnmaskHotkeyDefaultsAndModifiers() {
    #expect(QuickUnmaskHotkey.ctrlOptionU.title == "⌃⌥U")
    #expect(QuickUnmaskHotkey.off.modifiers == 0)
    #expect(QuickUnmaskHotkey.ctrlOptionU.keyCode != QuickMaskHotkey.ctrlOptionM.keyCode)
}

@Test func showWindowHotkeyDefaultsAndModifiers() {
    #expect(ShowWindowHotkey.ctrlOptionShiftG.title == "⌃⌥⇧G")
    #expect(ShowWindowHotkey.ctrlOptionG.title == "⌃⌥G")
    #expect(ShowWindowHotkey.off.title == "Off")
    #expect(ShowWindowHotkey.off.modifiers == 0)
    #expect(ShowWindowHotkey.ctrlOptionShiftG.modifiers != ShowWindowHotkey.ctrlOptionG.modifiers)
    for option in ShowWindowHotkey.allCases where option != .off {
        #expect(option.modifiers != 0)
        #expect(option.title.hasSuffix("G"))
    }
    #expect(ShowWindowHotkey.ctrlOptionShiftG.keyCode != QuickMaskHotkey.ctrlOptionM.keyCode)
    #expect(ShowWindowHotkey.ctrlOptionShiftG.keyCode != QuickUnmaskHotkey.ctrlOptionU.keyCode)
}

@Test func localAIParseSuggestionsFiltersHallucinationsAndSanitizesLabels() {
    let source = "Customer Somchai has door pin 4499 and [SECRET_1]."
    let raw = """
    Here is the JSON:
    [
      {"value": "Somchai", "label": "customer name"},
      {"value": "4499", "label": "door pin!"},
      {"value": "NonExistentValue", "label": "FAKE"},
      {"value": "[SECRET_1]", "label": "DUP"},
      {"value": "Somchai", "label": "DUPLICATE"}
    ]
    """
    let parsed = LocalAIManager.parseSuggestions(from: raw, sourceText: source)
    #expect(parsed == [
        LocalAISuggestion(value: "Somchai", label: "CUSTOMER_NAME"),
        LocalAISuggestion(value: "4499", label: "DOOR_PIN")
    ])

    let echoedPromptOutput = """
    > Customer Somchai has [SECRET_1] and door pin 4499 on [IP_1].
    ```json
    [
      {"value": "Somchai", "label": "CUSTOMER_NAME"},
      {"value": "4499", "label": "DOOR_PIN"}
    ]
    ```
    [ Prompt: 5604.6 t/s | Generation: 343.0 t/s ]
    """
    let parsedEchoed = LocalAIManager.parseSuggestions(from: echoedPromptOutput, sourceText: source)
    #expect(parsedEchoed == [
        LocalAISuggestion(value: "Somchai", label: "CUSTOMER_NAME"),
        LocalAISuggestion(value: "4499", label: "DOOR_PIN")
    ])
}

@Test func localAIParseRenameSuggestionsKeepsUncertainAndFiltersInvalid() {
    let raw = """
    > Placeholders: [CUSTOM_1], [SECRET_1], [NUMBER_1]
    ```json
    [
      {"placeholder": "[CUSTOM_1]", "label": "customer name"},
      {"placeholder": "[SECRET_1]", "label": "KEEP"},
      {"placeholder": "[NUMBER_1]", "label": "NONE"},
      {"placeholder": "[OTHER_1]", "label": "IGNORED"}
    ]
    ```
    [ Prompt: 5000.0 t/s | Generation: 300.0 t/s ]
    """
    let parsed = LocalAIManager.parseRenameSuggestions(
        from: raw,
        allowedPlaceholders: ["[CUSTOM_1]", "[SECRET_1]", "[NUMBER_1]"]
    )
    #expect(parsed == ["[CUSTOM_1]": "CUSTOMER_NAME"])
}

@Test func detectNamesMasksThaiHospitalAndCompanyNames() {
    let input = "HOSPITAL_NAME=โรงพยาบาลบ้านโป่ง\nCOMPANY=บริษัท ตัวอย่าง จำกัด"
    let result = Masker.mask(input, custom: "", detectNames: true)
    #expect(result.text == "HOSPITAL_NAME=[ORG_2]\nCOMPANY=[ORG_1]")
}

@Test func collapsedLinePaddingPreservesLineAlignmentForMultilineMasks() {
    #expect(MaskablePreviewText.collapsedLinePadding(original: "line1\nline2\nline3", rendered: "[SECRET_1]") == "\n\n")
    #expect(MaskablePreviewText.collapsedLinePadding(original: "line1\r\nline2\r\nline3", rendered: "[SECRET_1]") == "\n\n")
    #expect(MaskablePreviewText.collapsedLinePadding(original: "singleLine", rendered: "[SECRET_1]") == "")
}

@Test func thaiNationalIDChecksumDistinguishesValidIDFromGenericNumber() {
    let validResult = Masker.mask("ID: 1-1017-00203-45-0", custom: "")
    #expect(validResult.counts["ID"] == 1)
    #expect(validResult.text == "ID: [ID_1]")

    let invalidResult = Masker.mask("TXN: 1-1017-00203-45-9", custom: "")
    #expect(invalidResult.counts["ID"] == nil)
    #expect(invalidResult.counts["NUMBER"] == 1)
    #expect(invalidResult.text == "TXN: [NUMBER_1]")
}

@Test func jsonYamlSqlSecretMaskingPreservesQuotesAndKeys() {
    let json = #"{"db_password": "s3cr3tValue", "host": "ok"}"#
    let jsonResult = Masker.mask(json, custom: "")
    #expect(jsonResult.text == #"{"db_password": "[SECRET_1]", "host": "ok"}"#)

    let sql = "UPDATE users SET password = 'sqlSecret99' WHERE id = 1;"
    let sqlResult = Masker.mask(sql, custom: "")
    #expect(sqlResult.text == "UPDATE users SET password = '[SECRET_1]' WHERE id = 1;")
}

@Test func unresolvedPlaceholdersIgnoresINISectionsAndFindsUnknownTokens() {
    let text = "[SECURITY]\nDB=[SECRET_1]\nHOST=[IP_2]\nIP=[IP_2]"
    #expect(Masker.unresolvedPlaceholders(in: text) == ["[SECRET_1]", "[IP_2]"])
}

@Test func jumpToLineRangeFindsExactUTF16LineBounds() {
    let text = "first\nsecond line\nthird"
    let second = ScrollSyncCoordinator.lineRange(forOneBasedLine: 2, in: text)
    #expect((text as NSString).substring(with: second) == "second line")
    let clamped = ScrollSyncCoordinator.lineRange(forOneBasedLine: 99, in: text)
    #expect((text as NSString).substring(with: clamped) == "third")
}

@Test func allocatorKeepsCustomPriorityKindsAndOccupiedLabels() {
    let reserved = ["[EMAIL_1]": "same@example.com", "[CUSTOM_7]": "same@example.com",
                    "[EMAIL_3]": "old@example.com"]
    let custom = ["same@example.com": "[PRIMARY]", "absent": "[EMAIL_2]"]
    let result = Masker.mask("new@example.com same@example.com old@example.com", custom: "",
                             reservedPlaceholders: reserved, customPlaceholders: custom)
    #expect(result.text == "[EMAIL_4] [PRIMARY] [EMAIL_3]")
    let literal = Masker.mask("same@example.com", custom: "same@example.com", automatic: false,
                              reservedPlaceholders: reserved)
    #expect(literal.text == "[CUSTOM_7]")
}

@Test func allocatorPreservesThousandsOfReservedLabels() {
    let reserved = Dictionary(uniqueKeysWithValues: (1...1_000).map {
        ("[EMAIL_\($0)]", "client\($0)@example.com")
    })
    let input = (1...1_000).map { "client\($0)@example.com" }.joined(separator: "\n")
    let result = Masker.mask(input, custom: "", reservedPlaceholders: reserved)
    #expect(result.text == (1...1_000).map { "[EMAIL_\($0)]" }.joined(separator: "\n"))
    #expect(result.replacements.count == 1_000)
}
