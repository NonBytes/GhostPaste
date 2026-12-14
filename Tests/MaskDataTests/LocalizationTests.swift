import Testing
@testable import MaskData

@Test func languageSelectionAndFallback() {
    #expect(L("บันทึก", "Save", language: "th") == "บันทึก")
    #expect(L("บันทึก", "Save", language: "en") == "Save")
    #expect(L("บันทึก", "Save", language: "unsupported") == "บันทึก")
}
