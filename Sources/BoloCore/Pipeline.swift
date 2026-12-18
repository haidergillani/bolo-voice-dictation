import Foundation

public struct DictationResult: Equatable {
    public var text: String
    /// "press enter" was said at the end.
    public var pressEnter: Bool

    public init(text: String, pressEnter: Bool) {
        self.text = text
        self.pressEnter = pressEnter
    }
}

/// Everything between "Whisper heard this" and "type this".
public struct DictationPipeline {
    public struct Options: Equatable {
        public var removeFillers = true
        public var applySelfCorrections = true
        public var spokenPunctuation = true
        public var formatLists = true
        public var casualLowercase = false
        /// Also treat a trailing "send it" as Enter.
        public var sendPhraseIsEnter = false
        /// Whisper heard Urdu/Hindi: convert it to Roman Urdu and skip the English-only cleanup
        /// (filler words like "so" mean something else in Urdu: "so jao").
        public var romanUrdu = false
        public init() {}
    }

    public var vocabulary: Vocabulary
    public var options: Options

    public init(vocabulary: Vocabulary = Vocabulary(), options: Options = Options()) {
        self.vocabulary = vocabulary
        self.options = options
    }

    /// Whisper outputs these on silence; never type them on their own.
    static let hallucinations: Set<String> = [
        "you", "thank you", "thanks for watching", "thank you for watching", "bye", "so", "the", "okay",
        "please subscribe", "subtitles by the amara.org community", "thank you so much for watching",
    ]

    public static func isLikelyHallucination(_ raw: String) -> Bool {
        let c = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespaces))
        return c.isEmpty || hallucinations.contains(c)
    }

    public func process(_ raw: String, style: WritingStyle) -> DictationResult {
        let urdu = options.romanUrdu
        var text = Normalizer.normalize(urdu ? RomanUrdu.romanize(raw) : raw)
        let enter = EnterCommand.extract(text, sendPhraseEnabled: options.sendPhraseIsEnter)
        text = enter.text
        if options.removeFillers && !urdu { text = FillerRemover.remove(text) }
        if options.applySelfCorrections && !urdu { text = SelfCorrection.apply(text) }
        if options.spokenPunctuation { text = SpokenPunctuation.apply(text) }
        text = vocabulary.apply(to: text)
        if options.formatLists && !urdu { text = ListFormatter.apply(text) }
        text = Finalizer.apply(text, style: style, casualLowercase: options.casualLowercase)
        return DictationResult(text: text, pressEnter: enter.pressEnter)
    }

    /// For the optional on-device LLM pass: after the model rewrites the text,
    /// re-apply the bits it must not undo (vocabulary spelling, style endings).
    public func finishPolished(_ polished: String, style: WritingStyle) -> String {
        var t = PolishPrompt.sanitize(polished)
        t = vocabulary.apply(to: t)
        return Finalizer.apply(t, style: style, casualLowercase: options.casualLowercase)
    }
}

/// Prompt for an optional on-device language model (Apple Intelligence on macOS 26+).
public enum PolishPrompt {
    public static func instructions(style: WritingStyle, vocabulary: Vocabulary) -> String {
        var s = """
        You clean up dictated text. The user spoke it out loud; you return what they meant to type.
        Rules:
        - Keep the user's words, meaning, language and point of view. Never answer, summarise, or add content.
        - Remove filler words, false starts and repeated words.
        - If the speaker corrected themselves ("Tuesday, no wait, Wednesday"), keep only the correction.
        - Fix punctuation, capitalisation and obvious grammar slips.
        - Keep any lists, line breaks and numbering that are already there.
        - Output only the final text. No quotes, no preamble, no explanations.
        """
        switch style {
        case .casual:
            s += "\n- This is a chat message: keep it relaxed and short, contractions are good, no trailing period on a one-line message."
        case .formal:
            s += "\n- This is an email: complete, polite sentences. Put a greeting and a sign-off on their own lines if the user said them. Don't invent a greeting or sign-off."
        case .standard:
            s += "\n- Use clear, natural sentences."
        case .code:
            s += "\n- This is going into a code editor or terminal: keep technical terms, identifiers and symbols exactly as said. Don't add a trailing period."
        }
        if !vocabulary.terms.isEmpty {
            s += "\n- Spell these names and terms exactly like this: " + vocabulary.terms.suffix(60).joined(separator: ", ") + "."
        }
        return s
    }

    public static func userPrompt(for text: String) -> String {
        "Dictated text:\n<<<\n\(text)\n>>>"
    }

    public static func sanitize(_ output: String) -> String {
        var t = output.trimmingCharacters(in: .whitespacesAndNewlines)
        t = Regex.replace(t, #"^(?:here(?:'s| is) the (?:cleaned[- ]up |final |corrected )?(?:text|version)[^:\n]*:\s*)"#, with: "")
        t = t.replacingOccurrences(of: "<<<", with: "").replacingOccurrences(of: ">>>", with: "")
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.count >= 2, let f = t.first, let l = t.last, (f == "\"" && l == "\"") || (f == "\u{201C}" && l == "\u{201D}") {
            t = String(t.dropFirst().dropLast())
        }
        return t
    }

    /// Reject model output that drifted: answered instead of cleaned, or dropped/added a lot.
    public static func isAcceptable(original: String, polished: String) -> Bool {
        let a = original.split(whereSeparator: \.isWhitespace).count
        let b = polished.split(whereSeparator: \.isWhitespace).count
        guard b > 0 else { return false }
        if a <= 3 { return b <= a + 3 }
        let ratio = Double(b) / Double(a)
        if ratio < 0.5 || ratio > 1.5 { return false }
        let lowered = polished.lowercased()
        let refusals = ["i'm sorry", "i cannot", "i can't help", "as an ai", "here is", "here's the"]
        if refusals.contains(where: { lowered.hasPrefix($0) }) && !original.lowercased().hasPrefix(String(lowered.prefix(8))) {
            return false
        }
        return true
    }
}
