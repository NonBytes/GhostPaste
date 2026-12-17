// Run from the repository root (optimized build, one warmup + five samples):
// swiftc -O Sources/MaskData/Masker.swift Sources/MaskData/RegexRule.swift \
//   scripts/benchmark-masker.swift -o /tmp/ghostpaste-masker-bench
// /tmp/ghostpaste-masker-bench
// Synthetic data only. Measures masking, not OCR or end-to-end UI latency.
import Foundation

@main struct PerformanceBenchmark {
    static func main() {
        let source = (0..<5_000).map { "customer\($0)@example.com" }.joined(separator: "\n")
        let rule = RegexRule(name: "CONTACT", pattern: #"customer\d+@example\.com"#)
        let reserved = Dictionary(uniqueKeysWithValues: (0..<5_000).map { ("[EMAIL_\($0 + 1)]", "customer\($0)@example.com") })
        let scenarios: [(String, () -> MaskResult)] = [
            ("custom-regex-5000", { Masker.mask(source, custom: "", automatic: false, regexRules: [rule]) }),
            ("reserved-mappings-5000", { Masker.mask(source, custom: "", reservedPlaceholders: reserved) })
        ]
        for (name, run) in scenarios {
            _ = run()
            var samples: [Double] = []
            for _ in 0..<5 {
                let start = ContinuousClock.now
                let result = run()
                let elapsed = start.duration(to: .now).components
                samples.append(Double(elapsed.seconds) * 1_000 + Double(elapsed.attoseconds) / 1e15)
                precondition(result.replacements.count == 5_000)
            }
            print("\(name): median \(String(format: "%.2f", samples.sorted()[2])) ms; samples \(samples)")
        }
    }
}
