import Foundation

/// Decides whether a stretch of speech is English or Urdu.
///
/// The English engine is so quick that Bolo always tries it first and looks at how sure it was of
/// every word piece. It is only sure of itself on English: on real recordings its average
/// log-probability was above -0.05 for full English sentences and below -0.3 for Urdu ones. Only
/// when that isn't clear-cut does the slower multilingual engine get asked.
public enum LanguageChooser {
    public enum Language: Equatable, Sendable { case english, urdu }

    /// How sure the English engine was. Log-probabilities: 0 is certain, more negative is less sure.
    public struct Evidence: Equatable, Sendable {
        /// Average over the whole stretch.
        public var average: Double
        /// The least sure run of four word pieces. A few Urdu words inside English show up here.
        public var weakest: Double

        public init(average: Double, weakest: Double) {
            self.average = average
            self.weakest = weakest
        }

        /// From the probability (0...1) of each word piece.
        public init(probabilities: [Float]) {
            let logs = probabilities.map { log(Double(max($0, 1e-6))) }
            guard !logs.isEmpty else {
                self.init(average: -9, weakest: -9)
                return
            }
            let run = min(4, logs.count)
            var weakest = Double.infinity
            for i in 0...(logs.count - run) {
                weakest = min(weakest, logs[i..<(i + run)].reduce(0, +) / Double(run))
            }
            self.init(average: logs.reduce(0, +) / Double(logs.count), weakest: weakest)
        }
    }

    /// True when the English engine alone settles it, so nothing slower needs to run.
    public static func isClearlyEnglish(_ e: Evidence) -> Bool {
        e.average >= -0.08 && e.weakest >= -0.40
    }

    /// The final call, once the multilingual engine has said how English the sound is.
    /// - Parameter englishProbability: its probability of English against Urdu and Hindi together.
    /// - Parameter previous: the language of the sentence just before, if there was one.
    public static func choose(_ e: Evidence, englishProbability p: Double, seconds: Double, previous: Language?) -> Language {
        // Even one-second English clips score above 0.999; short Urdu ones can reach about 0.99.
        if p >= 0.998 { return e.average >= -1.2 ? .english : .urdu }
        if p < 0.5 { return .urdu }
        // In between. Trust the English engine if it was fairly sure, or if we were just speaking English.
        if e.average >= -0.2 { return .english }
        if seconds < 2, let previous { return previous }
        return .urdu
    }
}

/// Finds places to cut a recording that's still going, so finished sentences can be transcribed
/// while you keep talking and only the last few seconds are left to do when you let go.
public enum SpeechSplitter {
    public static let sampleRate = 16_000
    /// Don't cut before this much speech: context makes transcription more accurate.
    static let minimum = 7 * sampleRate
    /// Never go past this. Whisper writes at most about 220 word pieces at a time, and fast Urdu
    /// needs about ten a second.
    static let maximum = 18 * sampleRate
    private static let window = sampleRate / 50   // 20 ms
    private static let pause = 15                 // 300 ms, in windows

    /// Where to cut `samples`, or nil to wait for more.
    /// - Parameter isFinal: you've let go of the key, so only cut if it's too long for one go.
    public static func cut(_ samples: [Float], isFinal: Bool = false) -> Int? {
        if isFinal, samples.count <= maximum { return nil }
        guard samples.count >= minimum + pause * window else { return nil }
        let end = min(samples.count, maximum)
        let loud = loudness(samples, upTo: end)
        let sorted = loud.sorted()
        guard let peak = sorted.dropLast(loud.count / 20).last, peak > 0 else { return nil }
        // Quiet compared with this voice in this room, not in absolute terms.
        let quiet = max(peak * 0.12, min(sorted[loud.count / 10] * 1.5, peak * 0.25))

        // The longest pause wins; later ones win ties.
        var best: (start: Int, length: Int)?
        var start: Int?
        for i in (minimum / window)...loud.count {
            if i < loud.count, loud[i] < quiet {
                if start == nil { start = i }
            } else if let s = start {
                if i - s >= pause, i - s >= (best?.length ?? 0) { best = (s, i - s) }
                start = nil
            }
        }
        if let best { return (best.start + best.length / 2) * window }
        guard samples.count >= maximum else { return nil }

        // No pause at all: cut at the quietest tenth of a second in the second half.
        let run = 5
        var quietest = (index: loud.count - run, level: Float.infinity)
        for i in (loud.count * 3 / 5)...(loud.count - run) {
            let level = loud[i..<(i + run)].reduce(0, +)
            if level < quietest.level { quietest = (i, level) }
        }
        return (quietest.index + run / 2) * window
    }

    /// Cuts a whole recording into pieces short enough to transcribe.
    public static func pieces(_ samples: [Float]) -> [[Float]] {
        var rest = samples
        var out: [[Float]] = []
        while let at = cut(rest, isFinal: true), at > 0, at < rest.count {
            out.append(Array(rest[..<at]))
            rest = Array(rest[at...])
        }
        out.append(rest)
        return out
    }

    /// The loudest tenth of a second.
    public static func peak(_ samples: [Float]) -> Float { smoothed(samples).max() ?? 0 }

    /// True if nobody seems to have said anything. Volume alone can't tell: a soft voice or a distant
    /// microphone can be fainter than another room's hum. Speech rises and falls; hum stays level.
    /// - Parameter loudest: the peak of the recording this is part of, if it's only a part.
    public static func isSilent(_ samples: [Float], loudest: Float = 0) -> Bool {
        let loud = smoothed(samples)
        guard let peak = loud.max(), peak > 0.0004 else { return true }
        guard peak < max(0.005, loudest * 0.15) else { return false }
        let background = loud.sorted()[loud.count / 10]
        return peak < background * 2
    }

    /// Loudness over every 100 ms.
    private static func smoothed(_ samples: [Float]) -> [Float] {
        let loud = loudness(samples, upTo: samples.count)
        guard loud.count >= 5 else { return [] }
        return (0...(loud.count - 5)).map { loud[$0..<($0 + 5)].reduce(0, +) / 5 }
    }

    private static func loudness(_ samples: [Float], upTo end: Int) -> [Float] {
        stride(from: 0, to: max(0, end - window + 1), by: window).map { i in
            var sum: Float = 0
            for j in i..<(i + window) { sum += samples[j] * samples[j] }
            return (sum / Float(window)).squareRoot()
        }
    }
}
