import Foundation

/// Turns raw Whisper output into something clean enough to work with:
/// strips sound tags, turns pauses ("...") into punctuation, tidies spacing.
public enum Normalizer {
    public static func normalize(_ raw: String) -> String {
        var t = raw
        // Whisper sound tags and special tokens.
        t = Regex.replace(t, #"<\|[^|]*\|>"#, with: " ")
        t = Regex.replace(t, #"\[[^\]]*\]"#, with: " ")
        t = Regex.replace(t, #"\((?:[^)]*?)(?:music|silence|applause|laugh|inaudible|blank|noise|sigh|cough|breath|static)[^)]*\)"#, with: " ")
        t = Regex.replace(t, #"\*[^*\n]{1,30}\*"#, with: " ")
        t = t.replacingOccurrences(of: "\u{2026}", with: "...")
        // Pauses: "Tuesday... no wait" -> "Tuesday, no wait"; "... So" -> ". So"
        t = Regex.replace(t, #"[ \t]*\.{3,}[ \t]*(?=[a-z])"#, with: ", ", caseInsensitive: false)
        t = Regex.replace(t, #"[ \t]*\.{3,}[ \t]*$"#, with: ".")
        t = Regex.replace(t, #"[ \t]*\.{3,}[ \t]*"#, with: ". ")
        t = Regex.replace(t, #"[ \t]+"#, with: " ")
        return Tidy.apply(t)
    }
}

/// Fixes the little punctuation messes that removing words leaves behind.
public enum Tidy {
    public static func apply(_ text: String) -> String {
        var t = text
        t = Regex.replace(t, #"[ \t]+([,.!?;:])"#, with: "$1")
        t = Regex.replace(t, #",(?:[ \t]*,)+"#, with: ",")
        t = Regex.replace(t, #"[,;:][ \t]*([.!?])"#, with: "$1")
        t = Regex.replace(t, #"([.!?])[ \t]*[,;:]+"#, with: "$1")
        t = Regex.replace(t, #"\.(?:[ \t]*\.)+"#, with: ".")
        t = Regex.replace(t, #"^[ \t,;:.!?]+"#, with: "")
        t = Regex.replace(t, #"\n[ \t,;:.!?]+"#, with: "\n")
        t = Regex.replace(t, #"[ \t]+\n"#, with: "\n")
        t = Regex.replace(t, #"[ \t]{2,}"#, with: " ")
        // A word directly glued after punctuation: "today,we" -> "today, we" (not decimals/URLs).
        t = Regex.replace(t, #"([a-z]{2,}[,;!?])([A-Za-z])"#, with: "$1 $2")
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Removes "um", "uh", stray "so"s, "you know"s and stutters ("I I think").
public enum FillerRemover {
    static let start = #"(^|[.!?][ \t]+|\n)"#

    public static func remove(_ text: String) -> String {
        var t = text
        // Pure filler sounds, anywhere. Whisper often wraps them in commas: "we should, uh, ship".
        let sounds = #"(?:u+m+|u+h+m*|e+r+m+|e+r+|a+h+|h+m+|m+h*m+)"#
        let soft = #"(?:you know|like|basically|kind of like)"#
        // Keep the comma when a spoken correction follows: "Tuesday, um, no wait, Wednesday".
        t = Regex.replace(t, #",[ \t]*\b(?:"# + sounds + "|" + soft + #")\b[ \t]*,[ \t]*(?=(?:no|wait|sorry|i mean|i meant|actually|scratch|or rather)\b)"#, with: ", ")
        // ...and when the next words start a new clause: "really good, like, honestly".
        t = Regex.replace(t, #",[ \t]*\b(?:"# + sounds + "|" + soft + #")\b[ \t]*,[ \t]*(?=(?:honestly|but|and|so|though|which|because|anyway|actually|then|or|if|when|right|okay|please|the|a|an|i|we|it|they|he|she|you|this|that|there|my|our)\b)"#, with: ", ")
        t = Regex.replace(t, #",[ \t]*\b(?:"# + sounds + "|" + soft + #")\b[ \t]*,"#, with: "")
        t = Regex.replace(t, #"\b"# + sounds + #"\b,?"#, with: "")
        t = Tidy.apply(t)

        // Discourse fillers at the start of a sentence.
        t = Regex.replace(t, start + #"(?:(?:okay|ok|yeah|alright|right|well)[,]?[ \t]+)?so,[ \t]*"#, with: "$1")
        t = Regex.replace(t, start + #"(?:(?:okay|ok|yeah|alright|well)[,]?[ \t]+)?so[ \t]+(?=(?:i|i'm|i've|i'll|we|we're|you|they|he|she|it|it's|basically|the|this|that|let's|lets|let|my|our|there|here)\b)"#, with: "$1")
        t = Regex.replace(t, start + #"(?:basically|like|i mean|you know|anyway|anyways),[ \t]*"#, with: "$1")
        t = Regex.replace(t, start + #"basically[ \t]+"#, with: "$1")
        t = Regex.replace(t, #",[ \t]*(?:you know|you know what i mean)(?=[.!?]|$)"#, with: "")
        t = Tidy.apply(t)

        return Tokens.join(removeStutters(Tokens.split(t)))
    }

    /// Words people really do say twice on purpose.
    static let repeatOK: Set<String> = [
        "had", "that", "bye", "very", "so", "no", "yes", "yeah", "ha", "haha", "really", "more",
        "many", "far", "long", "again", "over", "out", "knock", "now", "go", "chop", "tsk", "hey",
        "please", "wait", "ok", "okay", "is", "do", "boo", "mm", "hip", "night", "well", "there", "too",
    ]

    static func removeStutters(_ tokens: [String]) -> [String] {
        var out: [String] = []
        for token in tokens {
            if let last = out.last, !Tokens.isBreak(token), !Tokens.isBreak(last),
               !Tokens.endsSentence(last) {
                let a = Tokens.core(last), b = Tokens.core(token)
                if !a.isEmpty, a == b, !repeatOK.contains(a), !a.allSatisfy(\.isNumber) {
                    out[out.count - 1] = mergeRepeat(earlier: last, later: token)
                    continue
                }
            }
            out.append(token)
            // Two-word repeats: "I think I think we should" -> "I think we should"
            let n = out.count
            if n >= 4 {
                let a = out[n - 4], b = out[n - 3], c = out[n - 2], d = out[n - 1]
                if ![a, b, c, d].contains(where: Tokens.isBreak), !Tokens.endsSentence(b),
                   Tokens.core(a) == Tokens.core(c), Tokens.core(b) == Tokens.core(d),
                   !Tokens.core(a).isEmpty, !Tokens.core(b).isEmpty,
                   !(repeatOK.contains(Tokens.core(a)) && repeatOK.contains(Tokens.core(b))) {
                    let first = mergeRepeat(earlier: a, later: c)
                    out.removeLast(4)
                    out.append(contentsOf: [first, d])
                }
            }
        }
        return out
    }

    private static func mergeRepeat(earlier: String, later: String) -> String {
        var result = later
        let e = Tokens.parts(earlier), l = Tokens.parts(later)
        if let f = e.body.first, f.isUppercase { result = Tokens.capitalizeFirst(result) }
        if !e.lead.isEmpty && l.lead.isEmpty { result = e.lead + result }
        return result
    }
}
