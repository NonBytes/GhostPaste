import Foundation
import Observation

struct TextMaskInput: Equatable, Sendable {
    var source: String
    var custom: String
    var automatic: Bool
    var excluded: Set<String>
    var rules: [RegexRule]
    var detectNames: Bool = false
    var reservedPlaceholders: [String: String] = [:]
    var customPlaceholders: [String: String] = [:]
    var smartNaming: Bool = false
    var includeBrackets: Bool = true
}

@MainActor @Observable final class TextMaskSession {
    private(set) var result = MaskResult(text: "", counts: [:], replacements: [], segments: [])
    private(set) var processing = false
    @ObservationIgnored private var desired: TextMaskInput?
    @ObservationIgnored private var pending: TextMaskInput?
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private let calculate: @Sendable (TextMaskInput) -> MaskResult

    init(calculate: @escaping @Sendable (TextMaskInput) -> MaskResult = {
        Masker.mask($0.source, custom: $0.custom, automatic: $0.automatic,
                    excluded: $0.excluded, regexRules: $0.rules, detectNames: $0.detectNames,
                    reservedPlaceholders: $0.reservedPlaceholders,
                    customPlaceholders: $0.customPlaceholders,
                    smartNaming: $0.smartNaming,
                    includeBrackets: $0.includeBrackets)
    }) {
        self.calculate = calculate
    }

    func isCurrent(_ input: TextMaskInput) -> Bool {
        desired == input && !processing
    }

    func update(_ input: TextMaskInput) {
        guard input != desired else { return }
        desired = input
        pending = input
        processing = true
        guard worker == nil else { return }
        worker = Task {
            while let input = pending {
                pending = nil
                let calculate = calculate
                let output = await Task.detached(priority: .userInitiated) { calculate(input) }.value
                if desired == input { result = output }
            }
            processing = false
            worker = nil
        }
    }
}
