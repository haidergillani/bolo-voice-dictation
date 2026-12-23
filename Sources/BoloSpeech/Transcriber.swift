import BoloCore
import Combine
import Foundation

/// Turns speech into text on this Mac. Loads the engines a language needs, once, and keeps them
/// loaded, so there's nothing to switch and nothing to wait for between dictations.
@MainActor
public final class Transcriber: ObservableObject {
    public enum State: Equatable {
        case idle
        case downloading(Double)
        case loading
        case ready
        case failed(String)
    }

    public struct Utterance: Sendable {
        public var text: String
        public var isUrdu: Bool
        /// The English engine was used, which can also do the whole recording in one go.
        var isEnglish: Bool
    }

    @Published public private(set) var english: State = .idle
    @Published public private(set) var multilingual: State = .idle

    /// "en", "en+ur" (either, detected each time), "ur-roman", "auto", or a Whisper language code.
    public private(set) var language = "en+ur"

    private let folder: URL
    private var englishEngine: Task<EnglishEngine, Error>?
    private var multilingualEngine: Task<MultilingualEngine, Error>?
    private var lastWasUrdu = false
    private var lastUsed = Date()

    public init(modelsFolder: URL) { folder = modelsFolder }

    public var usesEnglish: Bool { language == "en" || language == "en+ur" }
    public var usesMultilingual: Bool { language != "en" }

    /// Enough is loaded to dictate. With English + Urdu, either engine will do; English is ready first.
    public var isReady: Bool {
        (usesEnglish && english == .ready) || (usesMultilingual && multilingual == .ready)
    }
    /// The engine you'd be waiting for, if any.
    public var state: State {
        if usesEnglish, english != .ready { return english }
        if usesMultilingual, multilingual != .ready { return multilingual }
        return .ready
    }

    // MARK: Loading

    /// Loads whatever `language` needs and isn't loaded yet. Engines already loaded stay loaded.
    public func use(language: String) {
        self.language = language
        objectWillChange.send()
        if usesEnglish, englishEngine == nil { loadEnglish() }
        if usesMultilingual, multilingualEngine == nil { loadMultilingual() }
    }

    /// Try again after a failed download or load.
    public func retry() {
        if case .failed = english { englishEngine = nil }
        if case .failed = multilingual { multilingualEngine = nil }
        use(language: language)
    }

    private func loadEnglish() {
        english = .loading
        let folder = folder
        englishEngine = Task {
            do {
                let engine = try await EnglishEngine.load(in: folder) { [weak self] progress in
                    Task { @MainActor in self?.show(progress, for: \.english) }
                }
                english = .ready
                return engine
            } catch {
                english = .failed(error.localizedDescription)
                throw error
            }
        }
    }

    private func loadMultilingual() {
        multilingual = .loading
        let folder = folder
        let first = englishEngine
        multilingualEngine = Task {
            // One at a time, so English is usable as soon as possible.
            _ = try? await first?.value
            do {
                let engine = try await MultilingualEngine.load(in: folder) { [weak self] progress in
                    Task { @MainActor in self?.show(progress, for: \.multilingual) }
                }
                multilingual = .ready
                return engine
            } catch {
                multilingual = .failed(error.localizedDescription)
                throw error
            }
        }
    }

    private func show(_ progress: Double?, for engine: ReferenceWritableKeyPath<Transcriber, State>) {
        // Late updates mustn't undo "ready" or "failed".
        switch self[keyPath: engine] {
        case .ready, .failed: return
        default: break
        }
        // Loading reports nothing; a finished download briefly reports 100%.
        if let progress, progress < 1 { self[keyPath: engine] = .downloading(progress) } else { self[keyPath: engine] = .loading }
    }

    /// Call when you press the talk key: after a quiet spell macOS puts models to sleep, and waking
    /// them while you talk hides the delay.
    public func wake() {
        guard Date().timeIntervalSince(lastUsed) > 90 else { return }
        lastUsed = Date()
        let silence = [Float](repeating: 0, count: 16_000)
        if usesEnglish, english == .ready, let engine = englishEngine {
            Task.detached { _ = try? await engine.value.transcribe(silence) }
        }
        if usesMultilingual, multilingual == .ready, let engine = multilingualEngine {
            Task.detached { _ = try? await engine.value.listen(silence) }
        }
    }

    // MARK: Transcribing

    /// Up to about 25 seconds of 16 kHz audio (English can be any length).
    func transcribe(_ samples: [Float], after previous: Utterance?) async throws -> Utterance {
        lastUsed = Date()
        switch language {
        case "en":
            return try await englishOnly(samples)
        case "en+ur":
            let result = try await englishOrUrdu(samples, after: previous)
            lastWasUrdu = result.isUrdu
            return result
        case "ur-roman":
            let engine = try await multilingualReady()
            return Utterance(text: try await engine.write(engine.listen(samples), language: "ur"), isUrdu: true, isEnglish: false)
        case "auto":
            let engine = try await multilingualReady()
            let heard = try await engine.listen(samples)
            let guesses = try await engine.probabilities(of: engine.languages(), in: heard)
            let best = guesses.max { $0.value < $1.value }?.key ?? "en"
            return Utterance(text: try await engine.write(heard, language: best), isUrdu: false, isEnglish: false)
        default:
            let engine = try await multilingualReady()
            return Utterance(text: try await engine.write(engine.listen(samples), language: language), isUrdu: false, isEnglish: false)
        }
    }

    func englishOnly(_ samples: [Float]) async throws -> Utterance {
        guard let englishEngine else { throw CancellationError() }
        return Utterance(text: try await englishEngine.value.transcribe(samples).text, isUrdu: false, isEnglish: true)
    }

    private func multilingualReady() async throws -> MultilingualEngine {
        guard let multilingualEngine else { throw CancellationError() }
        return try await multilingualEngine.value
    }

    private func englishOrUrdu(_ samples: [Float], after previous: Utterance?) async throws -> Utterance {
        // If you were just speaking Urdu, start the slower engine right away instead of after the check.
        var early: Task<MultilingualEngine.Heard, Error>?
        if previous?.isUrdu ?? lastWasUrdu, multilingual == .ready, let engine = multilingualEngine {
            early = Task { try await engine.value.listen(samples) }
        }

        let englishGuess = try? await englishEngine?.value.transcribe(samples)
        if let guess = englishGuess {
            let asEnglish = Utterance(text: guess.text, isUrdu: false, isEnglish: true)
            if LanguageChooser.isClearlyEnglish(guess.evidence) { return asEnglish }
            // Still downloading Urdu, or it failed: English is all there is for now.
            switch multilingual {
            case .ready: break
            case .loading where guess.evidence.average < -0.25: break  // probably Urdu, so worth waiting for
            default: return asEnglish
            }
        }

        let engine = try await multilingualReady()
        let heard: MultilingualEngine.Heard
        if let early { heard = try await early.value } else { heard = try await engine.listen(samples) }
        let guesses = try await engine.probabilities(of: ["en", "hi", "ur"], in: heard)
        let englishProbability = guesses["en"] ?? 0
        guard let guess = englishGuess else {
            let isEnglish = englishProbability >= 0.9
            return Utterance(text: try await engine.write(heard, language: isEnglish ? "en" : "ur"), isUrdu: !isEnglish, isEnglish: false)
        }
        let choice = LanguageChooser.choose(
            guess.evidence, englishProbability: englishProbability,
            seconds: Double(samples.count) / Double(SpeechSplitter.sampleRate),
            previous: previous.map { $0.isUrdu ? .urdu : .english }
        )
        if choice == .english { return Utterance(text: guess.text, isUrdu: false, isEnglish: true) }
        return Utterance(text: try await engine.write(heard, language: "ur"), isUrdu: true, isEnglish: false)
    }
}
