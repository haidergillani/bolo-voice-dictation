import Foundation
import MurmurCore
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Optional second pass with Apple's on-device language model (Apple Intelligence,
/// macOS 26+). It smooths grammar and tone a bit more than the rules can.
/// Runs entirely on the Mac. If it's unavailable, slow, or drifts from what you
/// said, Murmur quietly keeps the rule-based result.
enum Polisher {
    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability { return true }
        }
        #endif
        return false
    }

    static var unavailableReason: String {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return ""
            case .unavailable(let reason):
                switch reason {
                case .deviceNotEligible: return "This Mac doesn't support Apple Intelligence."
                case .appleIntelligenceNotEnabled: return "Turn on Apple Intelligence in System Settings to use this."
                case .modelNotReady: return "Apple Intelligence is still downloading its model."
                @unknown default: return "Apple Intelligence isn't available."
                }
            }
        }
        return "Needs macOS 26 with Apple Intelligence."
        #else
        return "This build was made without Apple Intelligence support (needs the macOS 26 SDK)."
        #endif
    }

    /// Returns polished text, or nil to keep the original.
    static func polish(_ text: String, style: WritingStyle, vocabulary: Vocabulary, timeout: TimeInterval = 4) async -> String? {
        #if canImport(FoundationModels)
        guard #available(macOS 26.0, *), isAvailable else { return nil }
        // Very short dictations don't need it, and the rules handle them fine.
        guard text.split(separator: " ").count >= 4 else { return nil }

        let instructions = PolishPrompt.instructions(style: style, vocabulary: vocabulary)
        let prompt = PolishPrompt.userPrompt(for: text)

        let output: String? = await withTaskGroup(of: String?.self) { group in
            group.addTask {
                do {
                    let session = LanguageModelSession(instructions: instructions)
                    let response = try await session.respond(to: prompt, options: GenerationOptions(temperature: 0))
                    return response.content
                } catch {
                    return nil
                }
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        guard let output else { return nil }
        let cleaned = PolishPrompt.sanitize(output)
        guard PolishPrompt.isAcceptable(original: text, polished: cleaned) else { return nil }
        return cleaned
        #else
        return nil
        #endif
    }
}
