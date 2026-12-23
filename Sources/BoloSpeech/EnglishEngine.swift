import BoloCore
import FluidAudio
import Foundation

/// English, with NVIDIA's open Parakeet model on the Neural Engine (through FluidAudio).
/// Fast enough that Bolo runs it on everything first.
actor EnglishEngine {
    struct Result: Sendable {
        var text: String
        var evidence: LanguageChooser.Evidence
    }

    private let manager: AsrManager

    private init(manager: AsrManager) { self.manager = manager }

    /// Loads from `folder`, downloading the model there first if it isn't complete.
    static func load(in folder: URL, progress: @escaping @Sendable (Double?) -> Void) async throws -> EnglishEngine {
        let directory = folder.appendingPathComponent("parakeet-tdt-0.6b-v2-coreml", isDirectory: true)
        if !AsrModels.modelsExist(at: directory, version: .v2) {
            let stages = StageProgress(report: progress)
            _ = try await AsrModels.download(to: directory, version: .v2) { stages.update($0.fractionCompleted) }
        }
        try Task.checkCancellation()
        progress(nil)
        let models = try await AsrModels.load(from: directory, version: .v2)
        let manager = AsrManager(config: .default)
        try await manager.loadModels(models)
        let engine = EnglishEngine(manager: manager)
        // The first run is slow; get it over with now rather than on your first dictation.
        _ = try? await engine.transcribe([Float](repeating: 0, count: 16_000))
        return engine
    }

    func transcribe(_ samples: [Float]) async throws -> Result {
        // The model needs a moment of audio, and a little silence at the end helps it finish the last word.
        var audio = samples
        audio.append(contentsOf: [Float](repeating: 0, count: max(4_800, 16_000 - samples.count)))
        var state = try TdtDecoderState()
        let result = try await manager.transcribe(audio, decoderState: &state)
        let probabilities = (result.tokenTimings ?? []).map(\.confidence)
        return Result(text: result.text.trimmingCharacters(in: .whitespacesAndNewlines),
                      evidence: .init(probabilities: probabilities))
    }
}

/// The download reports each file from 0 to 1. Nearly all of it is the second one, the encoder.
private final class StageProgress: @unchecked Sendable {
    private let lock = NSLock()
    private var stage = 0
    private var last = 0.0
    private var best = 0.0
    private let report: @Sendable (Double?) -> Void
    private static let starts = [0.0, 0.01, 0.97, 0.99, 1.0]

    init(report: @escaping @Sendable (Double?) -> Void) { self.report = report }

    func update(_ fraction: Double) {
        lock.lock()
        if fraction < last - 0.3, stage < 3 { stage += 1 }
        last = fraction
        let from = Self.starts[stage], to = Self.starts[stage + 1]
        best = max(best, from + (to - from) * min(1, max(0, fraction)))
        let value = best
        lock.unlock()
        report(value)
    }
}
