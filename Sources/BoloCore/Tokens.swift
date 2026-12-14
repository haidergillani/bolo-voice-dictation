import Foundation

/// Small helpers for working on dictated text one word at a time.
///
/// A token is a run of non-space characters ("Tuesday,", "I'm", "3.") or a
/// line break token ("\n" or "\n\n"). Punctuation stays attached to its word,
/// which is how Whisper writes it.
enum Tokens {
    static let sentenceEnders: Set<Character> = [".", "!", "?"]
    static let clausePunct: Set<Character> = [",", ";", ":", "\u{2014}", "-"]
    static let closingPunct: Set<Character> = [",", ".", "!", "?", ";", ":", ")", "]", "}", "\u{201D}", "\u{2019}"]

    static func split(_ text: String) -> [String] {
        var result: [String] = []
        // Keep paragraph and line breaks as their own tokens.
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
        var current = ""
        var newlineRun = 0
        func flushWord() {
            if !current.isEmpty { result.append(current); current = "" }
        }
        func flushNewlines() {
            if newlineRun > 0 {
                result.append(newlineRun >= 2 ? "\n\n" : "\n")
                newlineRun = 0
            }
        }
        for ch in normalized {
            if ch == "\n" {
                flushWord()
                newlineRun += 1
            } else if ch.isWhitespace {
                flushWord()
            } else {
                flushNewlines()
                current.append(ch)
            }
        }
        flushWord()
        flushNewlines()
        return result
    }

    static func join(_ tokens: [String]) -> String {
        var out = ""
        var previous: String? = nil
        for token in tokens where !token.isEmpty {
            if token.hasPrefix("\n") {
                // Drop trailing spaces before a line break.
                while out.hasSuffix(" ") { out.removeLast() }
                out += token
            } else if let prev = previous {
                let noSpaceBefore = token.first.map { closingPunct.contains($0) } ?? false
                let noSpaceAfterPrev = prev.hasPrefix("\n") || prev == "(" || prev == "\u{201C}"
                if noSpaceBefore || noSpaceAfterPrev {
                    out += token
                } else {
                    out += " " + token
                }
            } else {
                out += token
            }
            previous = token
        }
        return out
    }

    static func isBreak(_ token: String) -> Bool { token.hasPrefix("\n") }

    /// Lowercased letters and digits only: "Tuesday," -> "tuesday", "I'm" -> "im".
    static func core(_ token: String) -> String {
        String(token.lowercased().filter { $0.isLetter || $0.isNumber })
    }

    /// Lowercased word with apostrophes kept: "I'm," -> "i'm".
    static func word(_ token: String) -> String {
        let lowered = token.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        return String(lowered.drop(while: { !$0.isLetter && !$0.isNumber })
            .reversed().drop(while: { !$0.isLetter && !$0.isNumber }).reversed())
    }

    static func endsSentence(_ token: String) -> Bool {
        guard let last = token.last else { return false }
        return sentenceEnders.contains(last) || isBreak(token)
    }

    static func endsClause(_ token: String) -> Bool {
        guard let last = token.last else { return false }
        return clausePunct.contains(last) || sentenceEnders.contains(last) || last == "\u{2026}"
    }

    /// Splits a token into (leading punctuation, word, trailing punctuation).
    static func parts(_ token: String) -> (lead: String, body: String, trail: String) {
        let chars = Array(token)
        var start = 0
        var end = chars.count
        while start < end, !(chars[start].isLetter || chars[start].isNumber) { start += 1 }
        while end > start, !(chars[end - 1].isLetter || chars[end - 1].isNumber) { end -= 1 }
        return (String(chars[0..<start]), String(chars[start..<end]), String(chars[end..<chars.count]))
    }

    static func stripTrailingPunct(_ token: String) -> String {
        let p = parts(token)
        return p.lead + p.body
    }

    static func capitalizeFirst(_ token: String) -> String {
        guard let idx = token.firstIndex(where: { $0.isLetter }) else { return token }
        return token.replacingCharacters(in: idx...idx, with: String(token[idx]).uppercased())
    }

    static func lowercaseFirst(_ token: String) -> String {
        guard let idx = token.firstIndex(where: { $0.isLetter }) else { return token }
        return token.replacingCharacters(in: idx...idx, with: String(token[idx]).lowercased())
    }
}

enum Regex {
    static func replace(_ text: String, _ pattern: String, with template: String, caseInsensitive: Bool = true) -> String {
        var options: NSRegularExpression.Options = []
        if caseInsensitive { options.insert(.caseInsensitive) }
        guard let re = try? NSRegularExpression(pattern: pattern, options: options) else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return re.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: template)
    }

    static func matches(_ text: String, _ pattern: String, caseInsensitive: Bool = true) -> Bool {
        var options: NSRegularExpression.Options = []
        if caseInsensitive { options.insert(.caseInsensitive) }
        guard let re = try? NSRegularExpression(pattern: pattern, options: options) else { return false }
        return re.firstMatch(in: text, options: [], range: NSRange(text.startIndex..., in: text)) != nil
    }

    static func escape(_ s: String) -> String { NSRegularExpression.escapedPattern(for: s) }
}

/// Levenshtein distance on Characters.
func editDistance(_ a: String, _ b: String) -> Int {
    let a = Array(a), b = Array(b)
    if a.isEmpty { return b.count }
    if b.isEmpty { return a.count }
    var prev = Array(0...b.count)
    var cur = [Int](repeating: 0, count: b.count + 1)
    for i in 1...a.count {
        cur[0] = i
        for j in 1...b.count {
            let cost = a[i - 1] == b[j - 1] ? 0 : 1
            cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
        }
        swap(&prev, &cur)
    }
    return prev[b.count]
}
