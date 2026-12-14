import Foundation

struct RegexRule: Identifiable, Equatable {
    var id = UUID()
    var name: String
    var pattern: String
    var isEnabled = true

    var kind: String { "REGEX_" + name.uppercased() }

    var validationError: String? {
        guard name.range(of: #"^[A-Za-z][A-Za-z0-9_]{0,29}$"#, options: .regularExpression) != nil else {
            return L("ชื่อกฎใช้ A–Z, 0–9 และ _ โดยเริ่มด้วยตัวอักษร ไม่เกิน 30 ตัว", "Use A–Z, 0–9 and _, starting with a letter (up to 30 characters)")
        }
        guard !pattern.isEmpty else { return L("กรุณากรอก regex", "Enter a regular expression") }
        do { _ = try NSRegularExpression(pattern: pattern) }
        catch { return L("Regex ไม่ถูกต้อง: \(error.localizedDescription)", "Invalid regex: \(error.localizedDescription)") }
        return nil
    }
}
