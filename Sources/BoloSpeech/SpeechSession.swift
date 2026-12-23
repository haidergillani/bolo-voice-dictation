import BoloCore
import Foundation

/// One dictation. While you talk, every finished sentence or two is transcribed in the background;
/// when you let go only the end is left to do, so long dictations are as quick as short ones.
/// Each part is checked for English or Urdu by itself, so you can switch between sentences.
@MainActor
public final class SpeechSession {
    public struct Result: Equatable {
        public var text: String
        /// Some of it was Urdu (and is now in Roman letters).
        public var hasUrdu: Bool
        /// It all came from the English engine, which doesn't invent words out of silence.
        public var isEnglish: Bool
    }

    private let transcriber: Transcriber
    private var parts: [Task<Transcriber.Utterance?, Error>] = []
    private var done = 0
    private var loudest: Float = 0

    public init(transcriber: Transcriber) { self.transcriber = transcriber }

    /// Call a few times a second with everything recorded since `position`.
    public var position: Int { done }
    public func feed(_ recent: [Float]) {
        guard let cut = SpeechSplitter.cut(recent) else { return }
        add(Array(recent[..<cut]))
        done += cut
    }

    /// You let go of the key. `all` is the whole recording.
    public func finish(_ all: [Float]) async throws -> Result {
        for piece in SpeechSplitter.pieces(Array(all[min(done, all.count)...])) { add(piece) }

        var said: [Transcriber.Utterance] = []
        var failure: Error?
        for part in parts {
            // One failed part shouldn't lose the rest of what you said.
            do { if let utterance = try await part.value { said.append(utterance) } } catch { failure = error }
        }
        if said.isEmpty, let failure { throw failure }

        // All English and not too long: redo it in one go (a fraction of a second), so sentences that
        // were cut at a pause get the right punctuation.
        if said.count > 1, said.allSatisfy(\.isEnglish), all.count < 60 * SpeechSplitter.sampleRate,
           let whole = try? await transcriber.englishOnly(all), !whole.text.isEmpty {
            said = [whole]
        }
        let text = said.map { $0.isUrdu ? RomanUrdu.romanize($0.text) : $0.text }.filter { !$0.isEmpty }.joined(separator: " ")
        return Result(text: text, hasUrdu: said.contains(where: \.isUrdu), isEnglish: said.allSatisfy(\.isEnglish))
    }

    public func cancel() { parts.forEach { $0.cancel() } }

    private func add(_ piece: [Float]) {
        let previous = parts.last
        let transcriber = transcriber
        loudest = max(loudest, SpeechSplitter.peak(piece))
        let isSilent = SpeechSplitter.isSilent(piece, loudest: loudest)
        parts.append(Task {
            let before = try? await previous?.value
            guard !isSilent else { return nil }
            return try await transcriber.transcribe(piece, after: before ?? nil)
        })
    }
}
