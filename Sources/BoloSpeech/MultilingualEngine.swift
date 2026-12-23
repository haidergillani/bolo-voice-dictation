import CoreML
import Foundation
import WhisperKit

/// Urdu and every language but English, with OpenAI's open Whisper large-v3-turbo model on the
/// Neural Engine (through WhisperKit).
///
/// Whisper listens (slow) and then writes (one word piece at a time). WhisperKit's ready-made calls
/// listen once to detect the language and again to transcribe. This listens once and does both.
actor MultilingualEngine {
    static let model = "openai_whisper-large-v3-v20240930_turbo_632MB"

    /// What Whisper heard: the slow part, reusable. Never touched by two tasks at once.
    struct Heard: @unchecked Sendable {
        fileprivate let features: any AudioEncoderOutputType
    }

    enum EngineError: LocalizedError {
        case unavailable(String)
        var errorDescription: String? {
            switch self { case .unavailable(let part): return "The speech model gave no \(part)." }
        }
    }

    private let kit: WhisperKit
    private init(kit: WhisperKit) { self.kit = kit }

    static func load(in folder: URL, progress: @escaping @Sendable (Double?) -> Void) async throws -> MultilingualEngine {
        let modelFolder: URL
        if let local = localFolder(for: model, in: folder) {
            modelFolder = local
        } else {
            progress(0)
            modelFolder = try await WhisperKit.download(variant: model, downloadBase: folder) { progress($0.fractionCompleted) }
        }
        try Task.checkCancellation()
        progress(nil)
        let kit = try await WhisperKit(WhisperKitConfig(
            modelFolder: modelFolder.path,
            // Keep the tokenizer next to the model, not in ~/Documents (WhisperKit's default).
            tokenizerFolder: folder,
            verbose: false,
            logLevel: .error,
            // "Prewarm" loads everything, throws it away, and loads it again.
            prewarm: false,
            load: true,
            download: false
        ))
        let engine = MultilingualEngine(kit: kit)
        if let heard = try? await engine.listen([Float](repeating: 0, count: 16_000)) {
            _ = try? await engine.probabilities(of: ["en"], in: heard)
        }
        return engine
    }

    /// A model already on disk, so Bolo works fully offline after the first download.
    static func localFolder(for model: String, in folder: URL) -> URL? {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: folder, includingPropertiesForKeys: [.isDirectoryKey],
                                             options: [.skipsHiddenFiles]) else { return nil }
        for case let url as URL in enumerator {
            if enumerator.level > 6 { enumerator.skipDescendants(); continue }
            guard url.lastPathComponent == model else { continue }
            let parts = ["AudioEncoder", "TextDecoder", "MelSpectrogram"].map {
                url.appendingPathComponent("\($0).mlmodelc/weights/weight.bin").path
            }
            // The weights come last, so a download that was cut short doesn't count.
            if parts.allSatisfy(fm.fileExists(atPath:)) { return url }
        }
        return nil
    }

    /// Up to 30 seconds of 16 kHz audio.
    func listen(_ samples: [Float]) async throws -> Heard {
        let length = kit.featureExtractor.windowSamples ?? 480_000
        guard let audio = kit.audioProcessor.padOrTrim(fromArray: samples, startAt: 0, toLength: length),
              let mel = try await kit.featureExtractor.logMelSpectrogram(fromAudio: audio),
              let features = try await kit.audioEncoder.encodeFeatures(mel) else {
            throw EngineError.unavailable("audio features")
        }
        return Heard(features: features)
    }

    /// How likely each of these languages is, compared only with each other.
    func probabilities(of languages: [String], in heard: Heard) async throws -> [String: Double] {
        guard let tokenizer = kit.tokenizer, let features = heard.features as? MLMultiArray else {
            throw EngineError.unavailable("tokenizer")
        }
        let start = tokenizer.specialTokens.startOfTranscriptToken
        guard let inputs = try kit.textDecoder.prepareDecoderInputs(withPrompt: [start]) as? DecodingInputs else {
            throw EngineError.unavailable("decoder")
        }
        inputs.inputIds[0] = NSNumber(value: start)
        inputs.cacheLength[0] = 0
        let output = try await kit.textDecoder.predictLogits(TextDecoderMLMultiArrayInputType(
            inputIds: inputs.inputIds, cacheLength: inputs.cacheLength, keyCache: inputs.keyCache,
            valueCache: inputs.valueCache, kvCacheUpdateMask: inputs.kvCacheUpdateMask,
            encoderOutputEmbeds: features, decoderKeyPaddingMask: inputs.decoderKeyPaddingMask
        )) as? TextDecoderMLMultiArrayOutputType
        guard let logits = output?.logits else { throw EngineError.unavailable("language guess") }

        var scores: [String: Double] = [:]
        for language in languages {
            guard let token = tokenizer.convertTokenToId("<|\(language)|>") else { continue }
            var index = [NSNumber](repeating: 0, count: logits.shape.count)
            index[index.count - 1] = NSNumber(value: token)
            scores[language] = logits[index].doubleValue
        }
        let top = scores.values.max() ?? 0
        let total = scores.values.reduce(0) { $0 + exp($1 - top) }
        return scores.mapValues { exp($0 - top) / total }
    }

    func write(_ heard: Heard, language: String) async throws -> String {
        guard let tokenizer = kit.tokenizer else { throw EngineError.unavailable("tokenizer") }
        var text = ""
        // No prompt: each prompt word costs as much time as a spoken one, and on real Urdu recordings
        // a prompt made Whisper drop words. Your vocabulary is applied to the text afterwards.
        for temperature: Float in [0, 0.4] {
            let options = DecodingOptions(
                verbose: false, task: .transcribe, language: language, temperature: temperature,
                usePrefillPrompt: true, detectLanguage: false, skipSpecialTokens: true,
                withoutTimestamps: true, suppressBlank: true
            )
            var inputs = try kit.textDecoder.prepareDecoderInputs(withPrompt: [tokenizer.specialTokens.startOfTranscriptToken])
            inputs = try await kit.textDecoder.prefillDecoderInputs(inputs, withOptions: options)
            let sampler = GreedyTokenSampler(temperature: FloatType(temperature), eotToken: tokenizer.specialTokens.endToken,
                                             decodingOptions: options)
            let result = try await kit.textDecoder.decodeText(from: heard.features, using: inputs, sampler: sampler,
                                                              options: options, callback: nil)
            let words = result.tokens.filter { $0 < tokenizer.specialTokens.specialTokenBegin }
            text = tokenizer.decode(tokens: words).trimmingCharacters(in: .whitespacesAndNewlines)
            // Whisper occasionally gets stuck repeating itself; a second try with some randomness fixes that.
            if words.count < 30 || result.compressionRatio < 2.4 { break }
        }
        return text
    }

    func languages() -> [String] {
        (kit.tokenizer?.allLanguageTokens ?? []).compactMap { token in
            kit.tokenizer?.convertIdToToken(token)?.trimmingCharacters(in: CharacterSet(charactersIn: "<|>"))
        }
    }
}
