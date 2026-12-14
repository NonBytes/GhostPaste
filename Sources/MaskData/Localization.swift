import Foundation

/// App-owned labels use the selected language; customer text is never translated.
func L(_ thai: String, _ english: String, language: String? = nil) -> String {
    let selected = language ?? UserDefaults.standard.string(forKey: "appLanguage") ?? "th"
    return selected == "en" ? english : thai
}
