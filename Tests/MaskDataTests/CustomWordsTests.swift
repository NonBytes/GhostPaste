import Testing
@testable import MaskData

@Test func importedWordsIgnoreBOMBlankLinesAndDuplicates() {
    let imported = "\u{FEFF}สมชาย\r\n\r\n บริษัท ตัวอย่าง \r\nสมชาย\nCustomer\ncustomer"
    #expect(CustomWords.values(in: imported) == ["สมชาย", "บริษัท ตัวอย่าง", "Customer", "customer"])
}

@Test func importedWordsMergeWithoutReplacingExistingWords() {
    let merged = CustomWords.merging("บริษัท\nสมชาย\n", into: "สมชาย\nชื่อเดิม")
    #expect(merged == "สมชาย\nชื่อเดิม\nบริษัท")
    let result = Masker.mask("สมชาย ทำงานที่ บริษัท", custom: merged, automatic: false)
    #expect(!result.text.contains("สมชาย"))
    #expect(!result.text.contains("บริษัท"))
}
