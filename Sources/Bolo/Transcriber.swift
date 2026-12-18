import Combine
import Foundation
import WhisperKit

/// Runs OpenAI's Whisper on-device through WhisperKit (Core ML / Neural Engine).
/// The model is downloaded once from Hugging Face; audio never leaves the Mac.
@MainActor
final class Transcriber: ObservableObject {
    enum State: Equatable {
        case idle
        case downloading(Double)
        case loading
        case ready
        case failed(String)

        var label: String {
            switch self {
            case .idle: return "Not loaded"
            case .downloading(let p): return "Downloading model… \(Int(p * 100))%"
            case .loading: return "Loading model…"
            case .ready: return "Ready"
            case .failed(let msg): return "Model error: \(msg)"
            }
        }

        /// Compact form for tight spaces like the sidebar.
        var shortLabel: String {
            switch self {
            case .idle: return "Model not loaded"
            case .downloading(let p): return "Downloading \(Int(p * 100))%"
            case .loading: return "Loading model…"
            case .ready: return "Ready"
            case .failed: return "Model error"
            }
        }
    }

    enum TranscriberError: LocalizedError {
        case notReady
        var errorDescription: String? { "The speech model isn't loaded yet." }
    }

    @Published private(set) var state: State = .idle
    private var whisper: WhisperKit?
    private var loadedModel: String?
    private var loadTask: Task<Void, Never>?

    var isReady: Bool { state == .ready }

    func load(model: String) {
        if loadedModel == model, whisper != nil { return }
        loadTask?.cancel()
        loadTask = Task { await self.loadModel(model) }
    }

    /// Waits for an in-flight load (used when you talk before the model is ready).
    func waitUntilReady() async {
        await loadTask?.value
    }

    private func loadModel(_ model: String) async {
        whisper = nil
        loadedModel = nil
        do {
            let folder: URL
            if let local = Self.localFolder(for: model) {
                folder = local
            } else {
                state = .downloading(0)
                folder = try await WhisperKit.download(
                    variant: model,
                    downloadBase: AppPaths.models,
                    progressCallback: { progress in
                        let fraction = progress.fractionCompleted
                        Task { @MainActor [weak self] in self?.state = .downloading(fraction) }
                    }
                )
            }
            try Task.checkCancellation()
            state = .loading
            let config = WhisperKitConfig(
                modelFolder: folder.path,
                // Keep the tokenizer next to the model, not in ~/Documents (WhisperKit's default).
                tokenizerFolder: AppPaths.models,
                verbose: false,
                logLevel: .error,
                prewarm: true,
                load: true,
                download: false
            )
            let kit = try await WhisperKit(config)
            try Task.checkCancellation()
            whisper = kit
            loadedModel = model
            state = .ready
        } catch is CancellationError {
            // A newer load replaced this one.
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// A model already on disk, so Bolo works fully offline after the first download.
    static func localFolder(for model: String) -> URL? {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: AppPaths.models, includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return nil }
        for case let url as URL in enumerator {
            if enumerator.level > 6 { enumerator.skipDescendants(); continue }
            guard url.lastPathComponent == model else { continue }
            let encoder = url.appendingPathComponent("AudioEncoder.mlmodelc")
            let decoder = url.appendingPathComponent("TextDecoder.mlmodelc")
            if fm.fileExists(atPath: encoder.path), fm.fileExists(atPath: decoder.path) { return url }
        }
        return nil
    }

    /// Whether the loaded model understands languages other than English.
    var isMultilingual: Bool { !(loadedModel ?? "").hasSuffix(".en") }

    /// Whisper's guess at the spoken language ("en", "ur", "hi"…) and how sure it is (0…1).
    func detectLanguage(_ samples: [Float]) async -> (language: String, confidence: Float)? {
        guard let whisper, isMultilingual else { return nil }
        // (WhisperKit's method name has this spelling.)
        guard let result = try? await whisper.detectLangauge(audioArray: samples) else { return nil }
        let logProb = result.langProbs[result.language] ?? 0
        return (result.language, exp(logProb))
    }

    struct Transcript {
        var text: String
        /// Whisper's average log-probability per token: closer to 0 means more confident.
        var confidence: Float
    }

    func transcribe(_ samples: [Float], prompt: String?, language: String?) async throws -> String {
        try await transcribeScored(samples, prompt: prompt, language: language).text
    }

    func transcribeScored(_ samples: [Float], prompt: String?, language: String?) async throws -> Transcript {
        guard let whisper else { throw TranscriberError.notReady }
        var options = DecodingOptions(
            verbose: false,
            task: .transcribe,
            language: language,
            temperature: 0,
            usePrefillPrompt: true,
            detectLanguage: language == nil,
            skipSpecialTokens: true,
            withoutTimestamps: true,
            suppressBlank: true
        )
        if let prompt, !prompt.isEmpty, let tokenizer = whisper.tokenizer {
            // Priming Whisper with your names makes it spell them right in the first place.
            options.promptTokens = tokenizer.encode(text: " " + prompt)
                .filter { $0 < tokenizer.specialTokens.specialTokenBegin }
        }
        let results = try await whisper.transcribe(audioArray: samples, decodeOptions: options)
        var text = results.map(\.text).joined(separator: " ")
        // Whisper sometimes echoes the prompt back on near-silent audio.
        if let prompt, !prompt.isEmpty { text = text.replacingOccurrences(of: prompt, with: "") }
        let segments = results.flatMap(\.segments)
        let confidence: Float = segments.isEmpty ? -10 : segments.map(\.avgLogprob).reduce(0, +) / Float(segments.count)
        return Transcript(text: text.trimmingCharacters(in: .whitespacesAndNewlines), confidence: confidence)
    }
}
